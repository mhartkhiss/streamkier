import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:streambert_flutter/main.dart';
import 'package:streambert_flutter/models/media_item.dart';
import 'package:streambert_flutter/providers/library_provider.dart';
import 'package:streambert_flutter/providers/media_provider.dart';
import 'package:streambert_flutter/providers/settings_provider.dart';
import 'package:streambert_flutter/services/anilist_service.dart';
import 'package:streambert_flutter/services/drama_service.dart';
import 'package:streambert_flutter/services/storage_service.dart';
import 'package:streambert_flutter/services/tmdb_service.dart';
import 'package:streambert_flutter/services/youtube_service.dart';
import 'package:streambert_flutter/ui/widgets/continue_card.dart';

List<MediaItem> _items(String name, MediaType type) => [
      for (var i = 0; i < 12; i++)
        MediaItem(
          id: '$name$i',
          imdbId: 'tt$name$i',
          title: '$name title number $i with a rather long name',
          overview: 'A synopsis that is long enough to wrap over several lines on a phone. ' * 3,
          mediaType: type,
          rating: 8.1,
          releaseDate: '2026',
          genres: const ['Drama', 'Romance'],
          source: 'cinemeta',
        ),
    ];

class _FakeDramas extends DramaService {
  @override
  Future<List<MediaItem>> getAsianDramas() async => _items('Asian', MediaType.drama);
  @override
  Future<List<MediaItem>> getTrendingDramas() async => _items('Drama', MediaType.drama);
  @override
  Future<List<MediaItem>> getPopularMoviesFallback() async => _items('Movie', MediaType.movie);
  @override
  Future<List<MediaItem>> getPopularTvFallback() async => _items('Show', MediaType.tv);
  @override
  Future<List<MediaItem>> getSimilar(MediaItem item) async => _items('Similar', item.mediaType);
  @override
  Future<({MediaItem details, Map<int, List<Never>> seasons})?> getDetailsAndSeasons(
    MediaItem item,
  ) async =>
      (details: item.copyWith(numberOfSeasons: 3, numberOfEpisodes: 8), seasons: <int, List<Never>>{});
}

class _FakeAnime extends AnilistService {
  @override
  Future<List<MediaItem>> getTrendingAnime({int page = 1, int perPage = 30}) async =>
      _items('Anime', MediaType.anime);
  @override
  Future<List<MediaItem>> getPopularAnime({int page = 1, int perPage = 30}) async => [];
  @override
  Future<List<MediaItem>> getTopRatedAnime({int page = 1, int perPage = 30}) async => [];
}

class _FakeYouTube extends YouTubeService {
  @override
  Future<List<MediaItem>> getAiDramas() async => [
        for (var i = 0; i < 6; i++)
          MediaItem(
            id: 'video$i',
            title: 'AI drama $i with a very long video title that has to be cut short',
            overview: '',
            mediaType: MediaType.drama,
            genres: const ['AI Drama', 'Some Channel'],
            source: 'youtube',
            runtime: '52:37',
          ),
      ];
}

void main() {
  Future<void> pumpApp(WidgetTester tester, Size size, {double textScale = 1}) async {
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.init();
    final show = _items('Show', MediaType.tv).first;
    await storage.recordWatchHistory(item: show, season: 2, episode: 5);
    await storage.savePosition(show, 2, 5, position: 300, duration: 1200);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => SettingsProvider(storage)),
          ChangeNotifierProvider(create: (_) => LibraryProvider(storage)),
          Provider(create: (_) => TmdbService(apiKey: '')),
          Provider<AnilistService>(create: (_) => _FakeAnime()),
          Provider<DramaService>(create: (_) => _FakeDramas()),
          ChangeNotifierProvider(
            create: (ctx) => MediaProvider(
              tmdbService: ctx.read<TmdbService>(),
              anilistService: ctx.read<AnilistService>(),
              dramaService: ctx.read<DramaService>(),
              youTubeService: _FakeYouTube(),
              storage: storage,
            )..fetchHomeContent(),
          ),
        ],
        child: const StreambertApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  const sizes = {
    'Windows': Size(1360, 820),
    'small window': Size(840, 560),
    'phone': Size(360, 740),
    'phone on its side': Size(800, 360),
  };

  final layouts = [
    for (final MapEntry(:key, :value) in sizes.entries) (key, value, 1.0),
    ('phone with large text', sizes['phone']!, 1.5),
  ];
  for (final (name, size, textScale) in layouts) {
    testWidgets('every screen fits on $name', (tester) async {
      await pumpApp(tester, size, textScale: textScale);
      final isWide = size.width >= 840;
      expect(find.byType(NavigationRail), isWide ? findsOneWidget : findsNothing);
      expect(find.byType(NavigationBar), isWide ? findsNothing : findsOneWidget);

      expect(find.byType(ContinueCard), findsOneWidget);
      expect(find.text('Season 2 · Episode 5'), findsOneWidget);

      // Scroll the whole feed so every row is laid out.
      final feed = find.byType(SingleChildScrollView).hitTestable().first;
      for (var i = 0; i < 12; i++) {
        await tester.drag(feed, const Offset(0, -400), warnIfMissed: false);
        await tester.pump();
      }
      expect(find.text('AI-Generated Dramas'), findsOneWidget);

      for (final tab in ['Search', 'Library', 'Settings', 'Home']) {
        await tester.tap(find.text(tab).last);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$tab on $name');
      }
    });
  }

  for (final (name, size, textScale) in layouts) {
    testWidgets('details page fits on $name', (tester) async {
      await pumpApp(tester, size, textScale: textScale);
      await tester.ensureVisible(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Episodes & details'));
      await tester.pumpAndSettle();
      for (var i = 0; i < 6; i++) {
        await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -400));
        await tester.pump();
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('resizing the window never overflows', (tester) async {
    await pumpApp(tester, sizes['Windows']!);
    for (final tab in ['Search', 'Home']) {
      await tester.tap(find.text(tab).last);
      await tester.pumpAndSettle();
      for (final size in [sizes['phone']!, sizes['Windows']!, sizes['small window']!]) {
        tester.view.physicalSize = size;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 30));
        expect(tester.takeException(), isNull, reason: '$tab at $size');
      }
      await tester.pumpAndSettle();
    }
  });

  testWidgets('details open on the season last watched', (tester) async {
    await pumpApp(tester, sizes['Windows']!);
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Episodes & details'));
    await tester.pumpAndSettle();
    expect(find.text('Resume S2 E5'), findsOneWidget);
    final chip = tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Season 2'));
    expect(chip.selected, isTrue);
  });

  testWidgets('back returns to Home before leaving the app', (tester) async {
    await pumpApp(tester, sizes['phone']!);
    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();
    expect(find.text('My Library'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex, 0);
  });
}
