import 'dart:collection';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:provider/provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/ad_blocker_service.dart';
import '../../services/app_web_view.dart';
import '../app_navigation.dart';

/// YouTube itself, with nothing around it. Sign-in and preferences persist like in a browser.
class YouTubeScreen extends StatefulWidget {
  final bool isActive;
  final YouTubeRequest? request;

  const YouTubeScreen({super.key, this.isActive = false, this.request});

  @override
  State<YouTubeScreen> createState() => YouTubeScreenState();
}

class YouTubeScreenState extends State<YouTubeScreen> {
  static String get _homeUrl =>
      isDesktopPlatform ? 'https://www.youtube.com' : 'https://m.youtube.com';

  InAppWebViewController? _controller;
  VoidCallback? _stopFollowingFullscreen;
  bool _hasActivated = false;
  late String _initialUrl;

  static String _urlFor(YouTubeRequest? request) =>
      request == null ? _homeUrl : '$_homeUrl/watch?v=${request.videoId}';

  @override
  void initState() {
    super.initState();
    _hasActivated = widget.isActive;
    _initialUrl = _urlFor(widget.request);
  }

  @override
  void didUpdateWidget(covariant YouTubeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.request != oldWidget.request) {
      _initialUrl = _urlFor(widget.request);
      _controller?.loadUrl(urlRequest: URLRequest(url: WebUri(_initialUrl)));
    }
    if (widget.isActive == oldWidget.isActive) return;

    if (widget.isActive) {
      _hasActivated = true;
      if (!isDesktopPlatform) _controller?.resumeTimers();
      _controller?.evaluateJavascript(source: 'window.__streamkierTabInactive = false;');
    } else {
      if (!isDesktopPlatform) SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      // Pause rather than calling pauseTimers(), which would freeze PlayerScreen's WebView.
      _controller?.evaluateJavascript(source: '''
        window.__streamkierTabInactive = true;
        document.querySelectorAll('video, audio').forEach(function(el) {
          try { el.pause(); } catch (_) {}
        });
      ''');
    }
  }

  @override
  void dispose() {
    _stopFollowingFullscreen?.call();
    super.dispose();
  }

  /// Goes back one page. Returns false if there is nothing to go back to.
  Future<bool> goBack() async {
    final controller = _controller;
    if (controller == null || !await controller.canGoBack()) return false;
    await controller.goBack();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    if (!_hasActivated) return const ColoredBox(color: Colors.black);

    return ColoredBox(
      color: Colors.black,
      child: SafeArea(
        bottom: false,
        child: InAppWebView(
          webViewEnvironment: AppWebView.youTube,
          initialUrlRequest: URLRequest(url: WebUri(_initialUrl)),
          initialUserScripts: UnmodifiableListView([
            UserScript(
              source: AdBlockerService.youtubeBackgroundPlayScript,
              injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
              forMainFrameOnly: false,
              contentWorld: ContentWorld.PAGE,
            ),
            UserScript(
              source: AdBlockerService.youtubeAdBlockScript,
              injectionTime: UserScriptInjectionTime.AT_DOCUMENT_END,
              forMainFrameOnly: true,
              contentWorld: ContentWorld.PAGE,
            ),
            AppWebView.fullscreenScript,
          ]),
          initialSettings: InAppWebViewSettings(
            javaScriptEnabled: true,
            domStorageEnabled: true,
            databaseEnabled: true,
            thirdPartyCookiesEnabled: true, // Google sign-in spans several domains.
            mediaPlaybackRequiresUserGesture: false,
            allowsInlineMediaPlayback: true,
            supportMultipleWindows: false,
            javaScriptCanOpenWindowsAutomatically: false,
            useShouldOverrideUrlLoading: true,
            useShouldInterceptRequest: false,
            contentBlockers: AdBlockerService.getContentBlockers(),
          ),
          onWebViewCreated: (controller) {
            _controller = controller;
            AdBlockerService.applyDesktopAdBlock(controller);
            _stopFollowingFullscreen?.call();
            _stopFollowingFullscreen = AppWebView.handleFullscreen(controller);
          },
          onEnterFullscreen: (_) {
            if (isDesktopPlatform) return;
            SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
            SystemChrome.setPreferredOrientations([
              DeviceOrientation.landscapeLeft,
              DeviceOrientation.landscapeRight,
            ]);
          },
          onExitFullscreen: (_) {
            if (isDesktopPlatform) return;
            SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
            SystemChrome.setPreferredOrientations(const []);
          },
          onCreateWindow: (_, _) async => false,
          shouldOverrideUrlLoading: (_, navigationAction) async {
            final url = navigationAction.request.url?.toString();
            if (url == null) return NavigationActionPolicy.CANCEL;
            if (AdBlockerService.isBlockedUrl(url)) {
              if (mounted) context.read<SettingsProvider>().incrementAdsBlocked();
              return NavigationActionPolicy.CANCEL;
            }
            return NavigationActionPolicy.ALLOW;
          },
          onLoadStop: (controller, _) => controller.evaluateJavascript(source: '''
            window.__streamkierTabInactive = ${!widget.isActive};
            ${AdBlockerService.youtubeBackgroundPlayScript}
            ${AdBlockerService.youtubeAdBlockScript}
          '''),
        ),
      ),
    );
  }
}
