import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'providers/library_provider.dart';
import 'providers/media_provider.dart';
import 'providers/settings_provider.dart';
import 'services/anilist_service.dart';
import 'services/app_web_view.dart';
import 'services/app_window.dart';
import 'services/drama_service.dart';
import 'services/storage_service.dart';
import 'services/tmdb_service.dart';
import 'services/update_service.dart';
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

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => SettingsProvider(storageService)),
        ChangeNotifierProvider(create: (_) => LibraryProvider(storageService)),
        Provider(create: (ctx) => TmdbService(apiKey: ctx.read<SettingsProvider>().apiKey)),
        Provider(create: (_) => AnilistService()),
        Provider(create: (_) => DramaService()),
        Provider(create: (_) => UpdateService(storageService)),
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
        // Works on every page while the app has the keyboard. Web pages pass these on.
        builder: (context, child) => ValueListenableBuilder(
          valueListenable: AppWindow.fullScreen,
          builder: (context, isFullScreen, child) => CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.f11, includeRepeats: false):
                  AppWindow.toggleFullScreen,
              // Only bound in full screen, so Esc still closes menus and dialogs.
              if (isFullScreen)
                const SingleActivator(LogicalKeyboardKey.escape): () =>
                    AppWindow.setFullScreen(false),
            },
            child: child!,
          ),
          child: child,
        ),
        home: const MainScreen(),
      ),
    );
  }
}
