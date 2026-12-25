import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:streambert_flutter/models/media_item.dart';
import 'package:streambert_flutter/providers/library_provider.dart';
import 'package:streambert_flutter/providers/settings_provider.dart';
import 'package:streambert_flutter/services/search_merger.dart';
import 'package:streambert_flutter/services/storage_service.dart';
import 'package:streambert_flutter/services/youtube_service.dart';

MediaItem _item(
  String title, {
  String year = '2010',
  MediaType type = MediaType.movie,
  String source = 'cinemeta',
  String? id,
  String? imdb,
  String? tmdb,
}) =>
    MediaItem(
      id: id ?? imdb ?? title,
      title: title,
      overview: '',
      releaseDate: year,
      mediaType: type,
      source: source,
      imdbId: imdb,
      tmdbId: tmdb,
    );

void main() {
  group('SearchMerger', () {
    test('drops the fake series TVMaze lists for a film', () {
      final results = SearchMerger.merge(
        'your name',
        movies: [_item('Your Name.', year: '2016', imdb: 'tt5311514')],
        anime: [_item('Your Name.', year: '2016', source: 'anilist', id: '21519')],
        tvMaze: [
          _item('Your Name', year: '', type: MediaType.tv, source: 'tvmaze', imdb: 'tt5311514'),
          _item('Your Name', type: MediaType.tv, source: 'tvmaze', id: '9', imdb: 'tt5311514'),
        ],
      );
      expect(results, hasLength(1));
      expect(results.single.isMovie, isTrue);
      expect(results.single.imdbId, 'tt5311514');
    });

    test('merges one show found in several catalogs', () {
      final results = SearchMerger.merge(
        'one piece',
        series: [
          _item('One Piece', year: '2023', type: MediaType.tv, imdb: 'tt11737520'),
          _item('One Piece', year: '1999', type: MediaType.tv, imdb: 'tt0388629'),
        ],
        anime: [_item('ONE PIECE', year: '1999', type: MediaType.anime, source: 'anilist', id: '21')],
        tvMaze: [
          _item('One Piece', year: '2023', type: MediaType.drama, source: 'tvmaze', imdb: 'tt11737520'),
          _item('One Piece', year: '1999', type: MediaType.drama, source: 'tvmaze', imdb: 'tt0388629'),
        ],
      );
      // The live-action remake and the anime are different shows, so both stay.
      expect(results.map((r) => r.year), unorderedEquals(['2023', '1999']));
      expect(results.singleWhere((r) => r.year == '1999').mediaType, MediaType.anime);
    });

    test('puts the film first and drops lookalike series', () {
      final results = SearchMerger.merge(
        'Inception',
        movies: [
          _item('Inception', imdb: 'tt1375666'),
          _item('Inception Premiere', imdb: 'tt12960252'),
        ],
        series: [
          _item('Backrooms: Inception', year: '2026', type: MediaType.tv, imdb: 'tt43662578'),
          _item('Inventing Anna', year: '2022', type: MediaType.tv, imdb: 'tt8740976'),
        ],
        tvMaze: [_item('Deception', year: '2018', type: MediaType.drama, source: 'tvmaze', imdb: 'tt6461812')],
      );
      expect(results.first.imdbId, 'tt1375666');
      expect(results.map((r) => r.title), isNot(contains('Deception')));
      expect(results.map((r) => r.title), isNot(contains('Inventing Anna')));
    });

    test('keeps alternate titles, typos and unhyphenated names working', () {
      expect(
        SearchMerger.merge('kimi no na wa', movies: [
          _item('Your Name.', year: '2016', imdb: 'tt5311514'),
          _item('Kimi no na wa no shison-tachi', year: '1955', imdb: 'tt23633610'),
        ]).map((r) => r.title),
        contains('Your Name.'),
      );
      expect(
        SearchMerger.merge('squd game', series: [_item('Squid Game', type: MediaType.tv, imdb: 'a')]),
        hasLength(1),
      );
      expect(
        SearchMerger.merge('spiderman', movies: [_item('Spider-Man', imdb: 'b')]).single.title,
        'Spider-Man',
      );
    });
  });

  group('AI dramas', () {
    Map<String, dynamic> video(String id, String title, String length, String views, String channel) => {
          'videoId': id,
          'title': {'runs': [{'text': title}]},
          'ownerText': {'runs': [{'text': channel}]},
          'lengthText': {'simpleText': length},
          'viewCountText': {'simpleText': '$views views'},
        };

    test('keeps AI-made dramas only, most viewed first', () {
      final items = YouTubeService.parseAiDramas([
        video('a', 'GINAMIT MO LANG AKO | AI DRAMA', '32:24', '42,459', 'Weekend Drama'),
        video('b', 'She Married a Stranger #ai', '1:08:55', '237,194', 'Drama Diary'),
        video('b', 'She Married a Stranger #ai', '1:08:55', '237,194', 'Drama Diary'),
        video('c', 'He returns after five years', '1:23:43', '5,146,513', 'Hot MiniDrama777'),
        video('d', 'How to make an AI drama', '7:47', '900,000', 'Tips'),
        video('e', 'AI drama teaser clip', '0:58', '900,000', 'Clips'),
        video('f', 'Hotel Billionaire', '34:14', '709,685', 'CineAI'),
        video('g', 'Doctor Ai & Kirin | Want it | Lyrics', '3:49', '9,000,000', 'Records'),
        video('h', 'Broken Hearts (AI Song)', '4:10', '8,000,000', 'Records'),
      ]);
      expect(items.map((i) => i.id), ['f', 'b', 'a']);
      expect(items.first.isYouTube, isTrue);
      expect(items.first.runtime, '34:14');
    });
  });

  group('Remembered state', () {
    late StorageService storage;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      storage = await StorageService.init();
    });

    test('volume, server, category, filter and tab survive a restart', () async {
      final settings = SettingsProvider(storage);
      expect((settings.playerVolume, settings.playerMuted), (1.0, false));
      await settings.setPlayerVolume(0.35, muted: false);
      await settings.setDefaultSource('2embed');
      await settings.setSearchFilter('anime');
      await settings.setLibraryTab(1);
      await storage.setHomeCategory('movie');

      final restarted = SettingsProvider(await StorageService.init());
      expect(restarted.playerVolume, 0.35);
      expect(restarted.playerMuted, isFalse);
      expect(restarted.defaultSource, '2embed');
      expect(restarted.searchFilter, 'anime');
      expect(restarted.libraryTab, 1);
      expect(storage.getHomeCategory(), 'movie');
    });

    test('resume position is kept per episode and cleared when finished', () async {
      final library = LibraryProvider(storage);
      final show = _item('Show', type: MediaType.tv, imdb: 'tt1', tmdb: '100', id: '100');
      Future<void> watch(int episode, double position) => library.savePosition(
            show, season: 1, episode: episode, position: position, duration: 1000);

      await library.recordWatchHistory(show, episode: 1);
      await watch(1, 400);
      await library.recordWatchHistory(show, episode: 2);
      await watch(2, 250);
      expect(library.resumePosition(show, season: 1, episode: 1), 400);
      expect(library.resumePosition(show, season: 1, episode: 2), 250);

      await watch(2, 980);
      expect(library.resumePosition(show, season: 1, episode: 2), 0);
      expect(library.history, hasLength(1));
    });

    test('a saved title is recognised when found through another catalog', () async {
      final library = LibraryProvider(storage);
      await library.toggleWatchlist(_item('Dune', imdb: 'tt1160419', tmdb: '438631', id: '438631'));
      expect(library.isInWatchlist(_item('Dune', imdb: 'tt1160419')), isTrue);
      expect(library.isInWatchlist(_item('Dune', source: 'tmdb', id: '438631')), isTrue);
      // Same number, but a TV show on TVMaze.
      expect(
        library.isInWatchlist(_item('Other', source: 'tvmaze', id: '438631', type: MediaType.tv)),
        isFalse,
      );
    });
  });
}
