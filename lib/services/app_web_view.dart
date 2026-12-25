import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';
import 'package:window_manager/window_manager.dart';

/// Browser engine shared by every WebView in the app.
class AppWebView {
  static bool get _isWindows => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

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
    if (!_isWindows) return;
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

  /// The plugin has no fullscreen events on Windows, so the page reports them itself.
  static final UserScript fullscreenScript = UserScript(
    source: '''
      document.addEventListener('fullscreenchange', function() {
        var bridge = window.flutter_inappwebview;
        if (bridge && bridge.callHandler) {
          bridge.callHandler('$_fullscreenHandler', !!document.fullscreenElement);
        }
      });
    ''',
    injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
    forMainFrameOnly: true,
    contentWorld: ContentWorld.PAGE,
  );

  /// Makes the app window follow the page in and out of fullscreen.
  static void handleFullscreen(InAppWebViewController controller) {
    if (!_isWindows) return;
    controller.addJavaScriptHandler(
      handlerName: _fullscreenHandler,
      callback: (args) => windowManager.setFullScreen(args.isNotEmpty && args.first == true),
    );
  }
}
