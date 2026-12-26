import 'dart:async';
import 'dart:collection';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:provider/provider.dart';
import '../../models/episode.dart';
import '../../models/media_item.dart';
import '../../models/streaming_source.dart';
import '../../providers/library_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/ad_blocker_service.dart';
import '../../services/anilist_service.dart';
import '../../services/app_web_view.dart';
import '../../services/app_window.dart';
import '../../services/drama_service.dart';
import '../../services/player_script.dart';
import '../app_navigation.dart';
import '../theme.dart';

class PlayerScreen extends StatefulWidget {
  final MediaItem item;
  final Episode? episode;
  final StreamingSource source;

  const PlayerScreen({super.key, required this.item, this.episode, required this.source});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  static const Duration _autoHideDelay = Duration(seconds: 4);
  static const Duration _stuckDelay = Duration(seconds: 20);

  InAppWebViewController? _webViewController;
  late StreamingSource _currentSource;
  late MediaItem _item;
  bool _isLoading = true;
  bool _isResolvingId = false;
  bool _showControls = true;
  String? _capturedStreamUrl;
  bool _lookupFailed = false;
  Timer? _hideControlsTimer;
  Timer? _stuckTimer;
  PointerDownEvent? _tapDown;
  VoidCallback? _stopFollowingFullscreen;
  final Set<String> _failedSources = {};

  int get _season => widget.episode?.seasonNumber ?? 1;
  int get _episode => widget.episode?.episodeNumber ?? 1;

  /// Shows or hides the overlay. When shown, it hides again after [_autoHideDelay].
  void _setControls(bool visible) {
    _hideControlsTimer?.cancel();
    if (visible) {
      _hideControlsTimer = Timer(_autoHideDelay, () => _setControls(false));
    }
    if (mounted && visible != _showControls) setState(() => _showControls = visible);
  }

  void _toggleControls() => _setControls(!_showControls);

  /// Restarts the countdown while the user is busy with the overlay.
  void _keepControls() => _setControls(true);

  // Taps are detected from raw pointer events because the WebView consumes gestures.
  void _onPlayerPointerDown(PointerDownEvent event) {
    // A second finger or a non-primary mouse button is not a tap.
    _tapDown = _tapDown == null && event.buttons == kPrimaryButton ? event : null;
  }

  void _onPlayerPointerUp(PointerUpEvent event) {
    final down = _tapDown;
    _tapDown = null;
    if (down == null || down.pointer != event.pointer) return;
    // Ignore drags (e.g. seeking) and long presses.
    if ((event.position - down.position).distance < kTouchSlop &&
        event.timeStamp - down.timeStamp < kLongPressTimeout) {
      _toggleControls();
    }
  }

  // On desktop, clicking the video also pauses it, so the top edge reveals the overlay too.
  void _onPlayerHover(PointerHoverEvent event) {
    if (!_showControls && event.localDelta.dy < 0 && event.localPosition.dy < 80) {
      _setControls(true);
    }
  }

  Map<String, dynamic>? _onPlayerMessage(List<dynamic> args) {
    final message = args.isNotEmpty ? args.first : null;
    if (message is! Map || !mounted) return null;
    final settings = context.read<SettingsProvider>();
    final library = context.read<LibraryProvider>();

    switch (message['type']) {
      case 'hello':
        return {
          'volume': settings.playerVolume,
          'muted': settings.playerMuted,
          'position': library.resumePosition(_item, season: _season, episode: _episode),
        };
      case 'playing':
        _stuckTimer?.cancel();
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
      case 'volume':
        final volume = message['volume'];
        final muted = message['muted'];
        if (volume is num && muted is bool) {
          settings.setPlayerVolume(volume.toDouble(), muted: muted);
        }
      case 'progress':
        final position = message['position'];
        final duration = message['duration'];
        if (position is num && duration is num) {
          library.savePosition(
            _item,
            season: _season,
            episode: _episode,
            position: position.toDouble(),
            duration: duration.toDouble(),
          );
        }
    }
    return null;
  }

  void _toggleFullscreen() {
    _keepControls();
    AppWindow.toggleFullScreen();
  }

  @override
  void initState() {
    super.initState();
    _item = widget.item;
    _currentSource = widget.source;
    _isResolvingId = !_item.isStreamable;
    _setControls(true);

    // Enable immersive cinema mode while keeping orientation unspecified (const [])
    // so Android's sensor and native corner "Rotate to landscape" button work freely.
    if (!isDesktopPlatform) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      SystemChrome.setPreferredOrientations(const []);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<LibraryProvider>().recordWatchHistory(_item, season: _season, episode: _episode);
      if (_isResolvingId) _resolveId();
    });
  }

  /// Finds the id the servers know this title by. Tries twice, since one request timing
  /// out is common right after launch while everything else is loading.
  Future<void> _resolveId() async {
    if (_lookupFailed) setState(() => _lookupFailed = false);
    var resolved = _item;
    for (var attempt = 0; attempt < 2 && mounted && !resolved.isStreamable; attempt++) {
      resolved = await _lookUp(_item);
    }
    if (!mounted) return;
    setState(() {
      if (resolved.isStreamable) {
        _item = resolved;
        _isResolvingId = false;
      } else {
        _lookupFailed = true;
      }
    });
  }

  Future<MediaItem> _lookUp(MediaItem item) async {
    if (item.source == 'anilist') {
      final id = await context.read<AnilistService>().resolveTmdbId(
        item.id,
        allowRelated: !item.isMovie,
      );
      return item.copyWith(tmdbId: id);
    }
    final found = await context.read<DramaService>().getDetailsAndSeasons(item);
    return found?.details ?? item;
  }

  /// Offers another server if nothing has started playing after a while. A server that is
  /// down or refusing requests otherwise just spins forever.
  void _watchForStuckServer() {
    _stuckTimer?.cancel();
    _stuckTimer = Timer(_stuckDelay, () {
      if (!mounted) return;
      const all = StreamingSource.allSources;
      final next = all[(all.indexWhere((s) => s.id == _currentSource.id) + 1) % all.length];
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('${_currentSource.name} is slow to respond.'),
            duration: const Duration(seconds: 10),
            persist: false,
            action: SnackBarAction(
              label: 'Try ${next.name.split(' ').first}',
              onPressed: () => _switchSource(next, isAutoFallback: true),
            ),
          ),
        );
    });
  }

  @override
  void dispose() {
    _hideControlsTimer?.cancel();
    _stuckTimer?.cancel();
    // Restore edge-to-edge UI and leave orientation unlocked (const [])
    // so YouTube and other screens can rotate freely and show Android's rotate button.
    if (!isDesktopPlatform) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      SystemChrome.setPreferredOrientations(const []);
    }
    _stopFollowingFullscreen?.call();
    // Later, because widgets that listen for this can't rebuild during dispose.
    Future.microtask(() => AppWindow.setFullScreen(false));
    super.dispose();
  }

  void _toggleOrientation() {
    if (isDesktopPlatform) return;
    _keepControls();
    final isLandscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    if (isLandscape) {
      SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
      // Unlock back to sensor after rotation settles so phone rotate button still appears
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) SystemChrome.setPreferredOrientations(const []);
      });
    } else {
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    }
  }

  String _buildStreamUrl() {
    return _currentSource.getUrl(
      tmdbId: _item.effectiveTmdbId,
      mediaType: _item.mediaType,
      season: _season,
      episode: _episode,
    );
  }

  void _switchSource(StreamingSource newSource, {bool isAutoFallback = false}) {
    if (!isAutoFallback) {
      _failedSources.clear();
      context.read<SettingsProvider>().setDefaultSource(newSource.id);
    }
    _keepControls();
    setState(() {
      _currentSource = newSource;
      _isLoading = true;
    });
    _watchForStuckServer();
    _webViewController?.loadUrl(urlRequest: URLRequest(url: WebUri(_buildStreamUrl())));
  }

  bool _isCurrentMainHost(Uri reqUri) {
    final currentHost = Uri.parse(_buildStreamUrl()).host.toLowerCase();
    final reqHost = reqUri.host.toLowerCase();
    return reqHost.isEmpty || reqHost == currentHost || reqHost.endsWith('.$currentHost');
  }

  void _tryAutoFallback(String reason) {
    _failedSources.add(_currentSource.id);
    final fallbackId = _currentSource.id == 'vidlink' ? 'autoembed' : 'vidlink';
    if (_failedSources.contains(fallbackId)) {
      if (mounted && _isLoading) {
        setState(() => _isLoading = false);
      }
      return;
    }
    final fallback = StreamingSource.allSources.firstWhere((s) => s.id == fallbackId);
    _switchSource(fallback, isAutoFallback: true);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Auto-switched to ${fallback.name} ($reason).'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  Widget _buildWebView() {
    return InAppWebView(
      webViewEnvironment: AppWebView.player,
      initialUrlRequest: URLRequest(url: WebUri(_buildStreamUrl())),
      initialUserScripts: UnmodifiableListView([
        UserScript(
          source: '''
            (function() {
              function noop() {}
              window.DisableDevtool = noop;
              window.disableDevtool = noop;
              try {
                Object.defineProperty(window, 'DisableDevtool', {
                  get: function() { return noop; },
                  set: function(_) {}
                });
                Object.defineProperty(window, 'disableDevtool', {
                  get: function() { return noop; },
                  set: function(_) {}
                });
              } catch(e) {}

              // Block popups and popunders at DOM level
              window.open = function() { return null; };
              try {
                Object.defineProperty(window, 'open', {
                  get: function() { return function() { return null; }; },
                  set: function(_) {}
                });
              } catch(e) {}

              // Prevent false DevTools detection from DPI scaling on desktop
              try {
                Object.defineProperty(window, 'outerWidth', {
                  get: function() { return window.innerWidth; }
                });
                Object.defineProperty(window, 'outerHeight', {
                  get: function() { return window.innerHeight; }
                });
              } catch(e) {}
            })();
          ''',
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
          forMainFrameOnly: false,
          contentWorld: ContentWorld.PAGE,
        ),
        UserScript(
          source: PlayerScript.source,
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
          forMainFrameOnly: false,
          contentWorld: ContentWorld.PAGE,
        ),
        AppWebView.fullscreenScript,
      ]),
      initialSettings: InAppWebViewSettings(
        javaScriptEnabled: true,
        domStorageEnabled: true,
        databaseEnabled: true,
        mixedContentMode: MixedContentMode.MIXED_CONTENT_ALWAYS_ALLOW,
        mediaPlaybackRequiresUserGesture: false,
        allowsInlineMediaPlayback: true,
        transparentBackground: false,
        useWideViewPort: true,
        loadWithOverviewMode: true,
        supportMultipleWindows: false,
        javaScriptCanOpenWindowsAutomatically: false,
        useShouldOverrideUrlLoading: true,
        useShouldInterceptRequest: false,
        contentBlockers: AdBlockerService.getContentBlockers(),
      ),
      onWebViewCreated: (controller) {
        _webViewController = controller;
        _watchForStuckServer();
        if (!isDesktopPlatform) {
          controller.resumeTimers();
        }
        controller.addJavaScriptHandler(
          handlerName: PlayerScript.handlerName,
          callback: _onPlayerMessage,
        );
        _stopFollowingFullscreen?.call();
        _stopFollowingFullscreen = AppWebView.handleFullscreen(controller);
        AdBlockerService.applyDesktopAdBlock(controller);
      },
      onEnterFullscreen: (_) {
        if (!isDesktopPlatform) {
          SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
          SystemChrome.setPreferredOrientations([
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight,
          ]);
        }
      },
      onExitFullscreen: (_) {
        if (!isDesktopPlatform) {
          SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
          SystemChrome.setPreferredOrientations(const []);
        }
      },
      onCreateWindow: (controller, createWindowAction) async {
        // Reject opening new windows/tabs (e.g. ad popunders)
        return false;
      },
      shouldOverrideUrlLoading: (controller, navigationAction) async {
        final uri = navigationAction.request.url;
        if (uri == null) return NavigationActionPolicy.CANCEL;
        final url = uri.toString();

        // Always block known ad/tracker URLs in both main frame and iframes
        if (AdBlockerService.isBlockedUrl(url)) {
          if (mounted) {
            context.read<SettingsProvider>().incrementAdsBlocked();
          }
          return NavigationActionPolicy.CANCEL;
        }

        // Allow nested video player iframes (!isForMainFrame) so internal stream CDNs
        // (e.g. vidsrc.sh, cloudnestra, megacloud, rabbitstream) load immediately without timing out.
        if (!navigationAction.isForMainFrame) {
          return NavigationActionPolicy.ALLOW;
        }

        // Restrict top-level main-frame navigation to allowed streaming domains
        const allowedMainDomains = [
          'vidlink.pro',
          'vidsrc.sh',
          'vidsrc.to',
          'vidsrc.me',
          'vidsrc.net',
          'autoembed.co',
          'autoembed.me', // autoembed.co redirects here
          'multiembed.mov',
          'streamingnow.mov',
          'vsembed.ru',
          '2embed.cc',
          '2embed.org',
        ];

        final host = uri.host.toLowerCase();
        final isAllowedHost = allowedMainDomains.any((d) => host == d || host.endsWith('.$d'));

        if (!isAllowedHost) {
          if (mounted) {
            context.read<SettingsProvider>().incrementAdsBlocked();
          }
          return NavigationActionPolicy.CANCEL;
        }

        return NavigationActionPolicy.ALLOW;
      },
      onPermissionRequest: (controller, request) async {
        return PermissionResponse(
          resources: request.resources,
          action: PermissionResponseAction.GRANT,
        );
      },
      onLoadResource: (controller, resource) {
        final url = resource.url.toString();
        if (url.contains('.m3u8') && _capturedStreamUrl != url) {
          if (mounted) {
            setState(() => _capturedStreamUrl = url);
          }
        }
      },
      onLoadStart: (controller, url) {
        if (!isDesktopPlatform) {
          controller.resumeTimers();
        }
        if (mounted && !_isLoading) {
          setState(() => _isLoading = true);
        }
      },
      onLoadStop: (controller, url) {
        if (mounted && _isLoading) {
          setState(() => _isLoading = false);
        }
        _keepControls();
      },
      onReceivedError: (controller, request, error) {
        if (!(request.isForMainFrame ?? false)) return;
        final desc = error.description.toLowerCase();
        if (error.type == WebResourceErrorType.CANCELLED ||
            desc.contains('aborted') ||
            desc.contains('canceled')) {
          return;
        }
        if (!_isCurrentMainHost(request.url)) return;
        _tryAutoFallback('connection error');
      },
      onReceivedHttpError: (controller, request, errorResponse) {
        if (!(request.isForMainFrame ?? false) || (errorResponse.statusCode ?? 200) < 400) {
          return;
        }
        if (!_isCurrentMainHost(request.url)) return;
        _tryAutoFallback('server error');
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.item.title;
    final epLabel = widget.episode != null
        ? 'S${widget.episode!.seasonNumber} E${widget.episode!.episodeNumber} - ${widget.episode!.name}'
        : null;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // The InAppWebView with Ad-blocking, DOM storage, and fast iframe pass-through
          Positioned.fill(
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: _onPlayerPointerDown,
              onPointerUp: _onPlayerPointerUp,
              onPointerCancel: (_) => _tapDown = null,
              onPointerHover: isDesktopPlatform ? _onPlayerHover : null,
              child: _isResolvingId ? null : _buildWebView(),
            ),
          ),

          // Buffering Spinner (IgnorePointer so it doesn't block touches)
          if (_lookupFailed)
            _buildLookupError()
          else if (_isLoading || _isResolvingId)
            IgnorePointer(
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  decoration: BoxDecoration(
                    color: Colors.black87,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(color: AppTheme.primary),
                      SizedBox(height: 12),
                      Text(
                        'Connecting to streaming server…',
                        style: TextStyle(color: Colors.white70, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          // Controls Overlay: Top Bar & Bottom Bar (tap to show or hide, auto-hides after 4s)
          Positioned.fill(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: _showControls ? _buildOverlay(title, epLabel) : const SizedBox.shrink(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLookupError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_rounded, size: 44, color: AppTheme.textSecondary),
            const SizedBox(height: 14),
            const Text(
              "Couldn't find this title on the streaming servers. "
              'Check your connection, then try again.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 16),
            ElevatedButton(onPressed: _resolveId, child: const Text('Try again')),
            // Some servers also accept IMDb ids, for titles TMDB doesn't list.
            if (_item.effectiveTmdbId.isNotEmpty)
              TextButton(
                onPressed: () => setState(() => _lookupFailed = _isResolvingId = false),
                child: const Text('Play anyway'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildOverlay(String title, String? epLabel) {
    return Stack(
      children: [
        // Top Bar
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: MouseRegion(
            // Don't hide the bar from under the mouse.
            onEnter: (_) => _hideControlsTimer?.cancel(),
            onExit: (_) {
              if (_showControls) _keepControls();
            },
            child: GestureDetector(
              onTap: _toggleControls,
              child: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Colors.black87, Colors.transparent],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.arrow_back, color: Colors.white),
                          tooltip: 'Back',
                          onPressed: () => Navigator.pop(context),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              if (epLabel != null)
                                Text(
                                  epLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                                ),
                            ],
                          ),
                        ),
                        if (_capturedStreamUrl != null)
                          IconButton(
                            icon: const Icon(Icons.link, color: Colors.greenAccent),
                            tooltip: 'M3U8 Stream Detected',
                            onPressed: () {
                              _keepControls();
                              Clipboard.setData(ClipboardData(text: _capturedStreamUrl!));
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Direct M3U8 stream copied to clipboard!'),
                                ),
                              );
                            },
                          ),
                        if (!isDesktopPlatform)
                          IconButton(
                            icon: const Icon(Icons.screen_rotation_rounded, color: Colors.white),
                            tooltip: 'Rotate Screen',
                            onPressed: _toggleOrientation,
                          ),
                        IconButton(
                          icon: const Icon(Icons.refresh, color: Colors.white),
                          tooltip: 'Reload',
                          onPressed: () {
                            _keepControls();
                            _watchForStuckServer();
                            _webViewController?.reload();
                          },
                        ),
                        PopupMenuButton<StreamingSource>(
                          icon: const Icon(Icons.dns, color: Colors.white),
                          tooltip: 'Switch Server',
                          initialValue: _currentSource,
                          onOpened: () => _hideControlsTimer?.cancel(),
                          onCanceled: _keepControls,
                          onSelected: _switchSource,
                          itemBuilder: (context) {
                            return StreamingSource.allSources
                                .where((s) => !s.isAnimeOnly || _item.mediaType == MediaType.anime)
                                .map((source) {
                                  return PopupMenuItem<StreamingSource>(
                                    value: source,
                                    child: Row(
                                      children: [
                                        if (source.id == _currentSource.id)
                                          const Icon(Icons.check, color: AppTheme.primary, size: 16)
                                        else
                                          const SizedBox(width: 16),
                                        const SizedBox(width: 8),
                                        Text(source.name),
                                      ],
                                    ),
                                  );
                                })
                                .toList();
                          },
                        ),
                        if (AppWindow.isSupported)
                          ValueListenableBuilder(
                            valueListenable: AppWindow.fullScreen,
                            builder: (_, isFullScreen, _) => IconButton(
                              icon: Icon(
                                isFullScreen
                                    ? Icons.fullscreen_exit_rounded
                                    : Icons.fullscreen_rounded,
                                color: Colors.white,
                              ),
                              tooltip: isFullScreen ? 'Exit Full Screen (Esc)' : 'Full Screen (F11)',
                              onPressed: _toggleFullscreen,
                            ),
                          ),
                        IconButton(
                          icon: const Icon(Icons.visibility_off, color: Colors.white70),
                          tooltip: 'Hide Controls',
                          onPressed: _toggleControls,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),

        // Bottom Bar (IgnorePointer so it never blocks bottom player seekbars)
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Colors.transparent, Colors.black87],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.shield, color: Colors.greenAccent, size: 16),
                          const SizedBox(width: 6),
                          Consumer<SettingsProvider>(
                            builder: (_, settings, _) => Text(
                              'AdBlock Active (${settings.adsBlocked} blocked)',
                              style: const TextStyle(color: Colors.white70, fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        'Server: ${_currentSource.name}',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
