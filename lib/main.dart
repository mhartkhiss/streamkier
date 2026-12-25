import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';
import 'providers/library_provider.dart';
import 'providers/media_provider.dart';
import 'providers/settings_provider.dart';
import 'services/anilist_service.dart';
import 'services/app_web_view.dart';
import 'services/drama_service.dart';
import 'services/storage_service.dart';
import 'services/tmdb_service.dart';
import 'ui/app_navigation.dart';
import 'ui/screens/main_screen.dart';
import 'ui/theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Set system navigation colors
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: AppTheme.surface,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  final (storageService, _) = await (StorageService.init(), AppWebView.init()).wait;
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
    await _WindowMemory(storageService).restore();
  }

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => SettingsProvider(storageService)),
        ChangeNotifierProvider(create: (_) => LibraryProvider(storageService)),
        Provider(create: (ctx) => TmdbService(apiKey: ctx.read<SettingsProvider>().apiKey)),
        Provider(create: (_) => AnilistService()),
        Provider(create: (_) => DramaService()),
        ChangeNotifierProvider(
          create: (ctx) => MediaProvider(
            tmdbService: ctx.read<TmdbService>(),
            anilistService: ctx.read<AnilistService>(),
            dramaService: ctx.read<DramaService>(),
            storage: storageService,
          )..fetchHomeContent(),
        ),
      ],
      child: const StreambertApp(),
    ),
  );
}

/// Reopens the Windows app at the size it was last closed at.
class _WindowMemory with WindowListener {
  final StorageService _storage;
  _WindowMemory(this._storage);

  Future<void> restore() async {
    await windowManager.ensureInitialized();
    await windowManager.setMinimumSize(const Size(420, 560));
    final saved = _storage.getWindowSize();
    if (saved != null) {
      await windowManager.setSize(Size(saved.width, saved.height));
      await windowManager.center();
      if (saved.maximized) await windowManager.maximize();
    }
    windowManager.addListener(this);
  }

  @override
  void onWindowResized() => _save();

  @override
  void onWindowMaximize() => _save();

  @override
  void onWindowUnmaximize() => _save();

  Future<void> _save() async {
    if (await windowManager.isFullScreen()) return;
    final maximized = await windowManager.isMaximized();
    final previous = _storage.getWindowSize();
    // Keep the restored size, so un-maximizing after a restart works as expected.
    final size = maximized && previous != null
        ? Size(previous.width, previous.height)
        : await windowManager.getSize();
    await _storage.setWindowSize(size.width, size.height, maximized: maximized);
  }
}

class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
        PointerDeviceKind.unknown,
      };
}

class StreambertApp extends StatelessWidget {
  const StreambertApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => MainNavigation(),
      child: MaterialApp(
        title: 'Streamkier',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkTheme,
        scrollBehavior: const AppScrollBehavior(),
        home: const MainScreen(),
      ),
    );
  }
}
