import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';
import 'app_window.dart';

/// Browser engine shared by every WebView in the app.
class AppWebView {
  /// Browser profiles, null everywhere except Windows. They are separate so that streaming
  /// sites never share one with the user's YouTube sign-in.
  static WebViewEnvironment? youTube;
  static WebViewEnvironment? player;

  // The plugin ignores mediaPlaybackRequiresUserGesture on Windows.
  static const String _autoplay = '--autoplay-policy=no-user-gesture-required';

  // Most servers nest the video in frames from other sites. Chromium runs those in their
  // own processes, which the plugin's scripts and ad blocking can't reach.
  static const String _reachNestedFrames =
      '--disable-site-isolation-trials --disable-features=IsolateOrigins,site-per-process';

  static Future<void> init() async {
    if (!AppWindow.isSupported) return;
    try {
      // WebView2 defaults to a folder beside the .exe, so sign-ins and site storage were
      // lost whenever the app was rebuilt or moved.
      final dir = (await getApplicationCacheDirectory()).path;
      final (youTubeProfile, playerProfile) = await (
        _create('$dir\\webview', _autoplay),
        _create('$dir\\player', '$_autoplay $_reachNestedFrames'),
      ).wait;
      youTube = youTubeProfile;
      player = playerProfile;
    } catch (e) {
      debugPrint('WebView environments unavailable, using defaults: $e');
    }
  }

  static Future<WebViewEnvironment> _create(String folder, String arguments) =>
      WebViewEnvironment.create(
        settings: WebViewEnvironmentSettings(
          userDataFolder: folder,
          additionalBrowserArguments: arguments,
        ),
      );

  static const String _fullscreenHandler = 'streamkierFullscreen';

  /// Reports full screen from the page, since the plugin has no events for it on Windows.
  /// Also passes on Esc and F11, which the app can't see while the page has the keyboard.
  /// Runs in every frame; only the top one can reach the app, so the others go through it.
  static final UserScript fullscreenScript = UserScript(
    source: '''
      (function() {
        if (window.__streamkierFullscreen) return;
        window.__streamkierFullscreen = true;
        var isTop = window.top === window;

        function tell(value) {
          if (!isTop) return window.top.postMessage({ __streamkierKey: value }, '*');
          var bridge = window.flutter_inappwebview;
          if (bridge && bridge.callHandler) bridge.callHandler('$_fullscreenHandler', value);
        }

        if (isTop) {
          document.addEventListener('fullscreenchange', function() {
            tell(document.fullscreenElement ? 'enter' : 'exit');
          });
          window.addEventListener('message', function(e) {
            var value = e.data && e.data.__streamkierKey;
            if (value === 'exit' || value === 'toggle') tell(value);
          }, true);
        }
        window.addEventListener('keydown', function(e) {
          if (e.key === 'Escape' && !document.fullscreenElement) tell('exit');
          if (e.key === 'F11') {
            e.preventDefault();
            if (!e.repeat) tell('toggle');
          }
        }, true);
      })();
    ''',
    injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
    forMainFrameOnly: false,
    contentWorld: ContentWorld.PAGE,
  );

  /// Makes the app window follow the page in and out of full screen, and the page follow
  /// the window out of it. Returns a function that stops this.
  static VoidCallback handleFullscreen(InAppWebViewController controller) {
    if (!AppWindow.isSupported) return () {};
    controller.addJavaScriptHandler(
      handlerName: _fullscreenHandler,
      callback: (args) => switch (args.firstOrNull) {
        'enter' => AppWindow.setFullScreen(true),
        'exit' => AppWindow.setFullScreen(false),
        'toggle' => AppWindow.toggleFullScreen(),
        _ => null,
      },
    );
    void leavePageFullscreen() {
      if (AppWindow.fullScreen.value) return;
      controller.evaluateJavascript(
        source: 'if (document.fullscreenElement) document.exitFullscreen();',
      );
    }

    AppWindow.fullScreen.addListener(leavePageFullscreen);
    return () => AppWindow.fullScreen.removeListener(leavePageFullscreen);
  }
}
