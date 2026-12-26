import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../providers/media_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/app_window.dart';
import '../../services/update_service.dart';
import '../app_navigation.dart';
import '../theme.dart';
import '../widgets/update_dialog.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import 'youtube_screen.dart';

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> with WidgetsBindingObserver {
  static const _tabs = [
    (label: 'Home', icon: Icons.home_outlined, activeIcon: Icons.home_rounded),
    (label: 'Search', icon: Icons.search_outlined, activeIcon: Icons.search_rounded),
    (
      label: 'YouTube',
      icon: Icons.smart_display_outlined,
      activeIcon: Icons.smart_display_rounded,
    ),
    (label: 'Library', icon: Icons.bookmark_border_rounded, activeIcon: Icons.bookmark_rounded),
    (label: 'Settings', icon: Icons.settings_outlined, activeIcon: Icons.settings_rounded),
  ];

  final _youTubeKey = GlobalKey<YouTubeScreenState>();
  final _searchKey = GlobalKey<SearchScreenState>();
  AppUpdate? _update;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _offerUpdate());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    context.read<MediaProvider>().refreshIfStale();
    _offerUpdate();
  }

  /// Offers a new version, but never on top of a video or another page. If one is found while
  /// something is playing, it waits for the next time the user is back here.
  Future<void> _offerUpdate() async {
    final service = context.read<UpdateService>();
    final update = _update ??= await service.updateToOffer();
    if (update == null || !mounted) return;
    final isBusy = ModalRoute.of(context)?.isCurrent != true ||
        context.read<MainNavigation>().tab == AppTab.youtube;
    if (isBusy) return;
    _update = null;
    await showUpdateDialog(context, service: service, update: update);
  }

  void _goTo(AppTab tab) {
    final nav = context.read<MainNavigation>();
    if (nav.tab != tab) AppWindow.setFullScreen(false);
    nav.goTo(tab);
    if (tab == AppTab.home) {
      context.read<MediaProvider>().refreshIfStale();
      _offerUpdate();
    }
  }

  void _openSearch() {
    _goTo(AppTab.search);
    WidgetsBinding.instance.addPostFrameCallback((_) => _searchKey.currentState?.focusField());
  }

  /// Back steps through YouTube's pages, then returns to Home, then leaves the app.
  Future<void> _onBack(AppTab tab) async {
    if (tab == AppTab.youtube && await (_youTubeKey.currentState?.goBack() ?? Future.value(false))) {
      return;
    }
    if (mounted) _goTo(AppTab.home);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: AppWindow.fullScreen,
        builder: (context, isFullScreen, _) => _buildShell(context, isFullScreen),
      );

  Widget _buildShell(BuildContext context, bool isFullScreen) {
    final nav = context.watch<MainNavigation>();
    final tab = nav.tab;
    final isWide = isWideLayout(context);
    final isLandscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    // Full screen video, or a phone on its side, where the video needs all the height.
    final hideNavigation =
        tab == AppTab.youtube && (isFullScreen || (!isDesktopPlatform && isLandscape));

    final body = IndexedStack(
      index: tab.index,
      children: [
        const HomeScreen(),
        SearchScreen(key: _searchKey),
        YouTubeScreen(
          key: _youTubeKey,
          isActive: tab == AppTab.youtube,
          request: nav.youTubeRequest,
        ),
        const LibraryScreen(),
        const SettingsScreen(),
      ],
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): _openSearch,
        const SingleActivator(LogicalKeyboardKey.f5): () =>
            context.read<MediaProvider>().fetchHomeContent(),
        for (final t in AppTab.values)
          SingleActivator(
            LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + t.index),
            control: true,
          ): () => _goTo(t),
      },
      child: Focus(
        autofocus: true,
        child: PopScope(
          canPop: tab == AppTab.home,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _onBack(tab);
          },
          child: Scaffold(
            backgroundColor: AppTheme.background,
            appBar: tab == AppTab.home && !isWide ? _buildHomeBar() : null,
            // Always a Row, so the pages keep their state when the rail comes and goes.
            body: Row(
              children: [
                if (isWide && !hideNavigation) _buildRail(tab) else const SizedBox.shrink(),
                Expanded(child: body),
              ],
            ),
            bottomNavigationBar: isWide || hideNavigation
                ? null
                : NavigationBar(
                    selectedIndex: tab.index,
                    onDestinationSelected: (i) => _goTo(AppTab.values[i]),
                    destinations: [
                      for (final t in _tabs)
                        NavigationDestination(
                          icon: Icon(t.icon),
                          selectedIcon: Icon(t.activeIcon, color: AppTheme.primary),
                          label: t.label,
                        ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildRail(AppTab tab) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppTheme.surface,
        border: Border(right: BorderSide(color: Colors.white.withValues(alpha: 0.06))),
      ),
      child: SafeArea(
        right: false,
        child: LayoutBuilder(
          // The rail doesn't scroll by itself, so let it when the window is short.
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: IntrinsicHeight(
                child: NavigationRail(
                  selectedIndex: tab.index,
                  onDestinationSelected: (i) => _goTo(AppTab.values[i]),
                  labelType: NavigationRailLabelType.all,
                  minWidth: 84,
                  leading: const Padding(
                    padding: EdgeInsets.only(top: 10, bottom: 14),
                    child: _Logo(compact: true),
                  ),
                  destinations: [
                    for (final (i, t) in _tabs.indexed)
                      NavigationRailDestination(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        icon: Tooltip(message: 'Ctrl+${i + 1}', child: Icon(t.icon)),
                        selectedIcon: Icon(t.activeIcon, color: AppTheme.primary),
                        label: Text(t.label),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _buildHomeBar() {
    return AppBar(
      title: const _Logo(),
      actions: [
        _AdBlockBadge(onTap: () => _goTo(AppTab.settings)),
        const SizedBox(width: 4),
        IconButton(
          tooltip: 'Search',
          icon: const Icon(Icons.search_rounded, color: Colors.white),
          onPressed: _openSearch,
        ),
        const SizedBox(width: 4),
      ],
    );
  }
}

class _Logo extends StatelessWidget {
  /// Icon only, for the side rail.
  final bool compact;
  const _Logo({this.compact = false});

  @override
  Widget build(BuildContext context) {
    final decoration = BoxDecoration(
      gradient: const LinearGradient(colors: [AppTheme.primary, Color(0xFFB80710)]),
      borderRadius: BorderRadius.circular(compact ? 12 : 7),
      boxShadow: [
        BoxShadow(
          color: AppTheme.primary.withValues(alpha: 0.35),
          blurRadius: 8,
          offset: const Offset(0, 2),
        ),
      ],
    );
    if (compact) {
      return Container(
        width: 44,
        height: 44,
        decoration: decoration,
        child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 28),
      );
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: decoration,
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.play_circle_fill, color: Colors.white, size: 15),
              SizedBox(width: 5),
              Text(
                'STREAMKIER',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.3,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AdBlockBadge extends StatelessWidget {
  final VoidCallback onTap;
  const _AdBlockBadge({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Ads and trackers blocked',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.greenAccent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.greenAccent.withValues(alpha: 0.3)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.shield, color: Colors.greenAccent, size: 13),
              const SizedBox(width: 4),
              Selector<SettingsProvider, int>(
                selector: (_, s) => s.adsBlocked,
                builder: (_, adsBlocked, _) => Text(
                  adsBlocked > 0 ? '$adsBlocked' : 'AdBlock',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Colors.greenAccent,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
