import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/episode.dart';
import '../models/media_item.dart';

class DramaService {
  static const String _cinemetaBase = 'https://v3-cinemeta.strem.io';
  static const String _tvmazeBase = 'https://api.tvmaze.com';

  // Cache of resolved details & seasons per item key (imdbId or id)
  static final Map<String, ({MediaItem details, Map<int, List<Episode>> seasons})>
      _detailsCache = {};

  static const List<String> _asianCountries = [
    'korea', 'china', 'japan', 'taiwan', 'thailand', 'hong kong', 'philippines',
  ];

  /// One page (50 titles) of Cinemeta's popularity ranking, which it updates daily.
  Future<List<Map<String, dynamic>>> _fetchCatalog(
    String type, {
    String? genre,
    int skip = 0,
  }) async {
    final extra = [
      if (genre != null) 'genre=${Uri.encodeComponent(genre)}',
      if (skip > 0) 'skip=$skip',
    ].join('&');
    final path = extra.isEmpty ? 'top' : 'top/$extra';
    try {
      final response = await http
          .get(Uri.parse('$_cinemetaBase/catalog/$type/$path.json'))
          .timeout(const Duration(seconds: 8));
      if (response.statusCode < 200 || response.statusCode >= 300) return [];
      // Pages are large because they include every episode, so parse off the UI thread.
      return await compute(_parseCatalog, response.body);
    } catch (_) {
      return [];
    }
  }

  static List<Map<String, dynamic>> _parseCatalog(String body) {
    final metas = jsonDecode(body)['metas'] as List? ?? [];
    final currentYear = DateTime.now().year;
    return metas.whereType<Map<String, dynamic>>().where((m) {
      if ((m['name'] ?? '').toString() == '#DUPE#') return false;
      // The ranking includes announced titles that can't be streamed yet.
      final year = int.tryParse(
        RegExp(r'\d{4}').stringMatch((m['releaseInfo'] ?? m['year'] ?? '').toString()) ?? '',
      );
      return year != null && year <= currentYear;
    }).map((m) => Map<String, dynamic>.of(m)..remove('videos')).toList();
  }

  /// Popular drama series right now.
  Future<List<MediaItem>> getTrendingDramas() async {
    final metas = await _fetchCatalog('series', genre: 'Drama');
    return metas
        .map((m) => MediaItem.fromCinemetaJson(m, explicitType: MediaType.drama))
        .toList();
  }

  /// Popular live-action dramas from Korea, China, Japan and South-East Asia right now.
  Future<List<MediaItem>> getAsianDramas() async {
    // Cinemeta can't filter by country, so scan the genres where these dramas rank.
    final pages = await Future.wait([
      for (var skip = 0; skip <= 250; skip += 50)
        _fetchCatalog('series', genre: 'Romance', skip: skip),
      for (var skip = 0; skip <= 150; skip += 50)
        _fetchCatalog('series', genre: 'Drama', skip: skip),
    ]);

    final byId = <String, Map<String, dynamic>>{};
    for (final meta in pages.expand((p) => p)) {
      // The first country listed is the main one; later ones are co-producers.
      final country = (meta['country'] ?? '').toString().toLowerCase().split(',').first;
      final genres = (meta['genres'] ?? meta['genre']) as List? ?? [];
      if (!_asianCountries.any(country.contains) || genres.contains('Animation')) continue;
      byId[meta['id'].toString()] = meta;
    }

    num popularity(Map<String, dynamic> m) => m['popularity'] as num? ?? 0;
    final ranked = byId.values.toList()
      ..sort((a, b) => popularity(b).compareTo(popularity(a)));
    return ranked
        .take(40)
        .map((m) => MediaItem.fromCinemetaJson(m, explicitType: MediaType.drama))
        .toList();
  }

  /// Key-free fallback for Popular Movies using Cinemeta.
  Future<List<MediaItem>> getPopularMoviesFallback() async {
    final metas = await _fetchCatalog('movie');
    return metas
        .take(40)
        .map((m) => MediaItem.fromCinemetaJson(m, explicitType: MediaType.movie))
        .toList();
  }

  /// Key-free fallback for Popular TV Shows using Cinemeta.
  Future<List<MediaItem>> getPopularTvFallback() async {
    final metas = await _fetchCatalog('series');
    return metas
        .take(40)
        .map((m) => MediaItem.fromCinemetaJson(m, explicitType: MediaType.tv))
        .toList();
  }

  /// Popular titles sharing the most genres with [item].
  Future<List<MediaItem>> getSimilar(MediaItem item) async {
    const catalogGenres = {
      'Action', 'Adventure', 'Animation', 'Comedy', 'Crime', 'Documentary', 'Drama',
      'Family', 'Fantasy', 'History', 'Horror', 'Mystery', 'Romance', 'Sci-Fi',
      'Thriller', 'War', 'Western',
    };
    final genres = item.genres
        .map((g) => g == 'Science-Fiction' || g == 'Science Fiction' ? 'Sci-Fi' : g)
        .where(catalogGenres.contains)
        .toSet();
    if (genres.isEmpty) return [];

    final type = item.isMovie ? 'movie' : 'series';
    final pages = await Future.wait(
      genres.take(3).map((g) => _fetchCatalog(type, genre: g)),
    );

    final scored = <String, ({MediaItem item, int shared, int rank})>{};
    for (final page in pages) {
      for (var i = 0; i < page.length; i++) {
        final candidate = MediaItem.fromCinemetaJson(
          page[i],
          explicitType: item.isMovie ? MediaType.movie : null,
        );
        if (candidate.isSameTitle(item)) continue;
        scored.putIfAbsent(
          page[i]['id'].toString(),
          () => (
            item: candidate,
            shared: candidate.genres.where(genres.contains).length,
            rank: i,
          ),
        );
      }
    }
    final ranked = scored.values.toList()
      ..sort((a, b) =>
          a.shared != b.shared ? b.shared.compareTo(a.shared) : a.rank.compareTo(b.rank));
    return ranked.take(20).map((s) => s.item).toList();
  }

  /// Searches TVMaze and Cinemeta without an API key. Results are kept apart so that
  /// [SearchMerger] can weigh each catalog.
  Future<({List<MediaItem> movies, List<MediaItem> series, List<MediaItem> tvMaze})> search(
    String query,
  ) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return (movies: <MediaItem>[], series: <MediaItem>[], tvMaze: <MediaItem>[]);
    final encoded = Uri.encodeComponent(trimmed);
    final results = await Future.wait([
      _searchCinemeta('movie', encoded),
      _searchCinemeta('series', encoded),
      _searchTvMaze(encoded),
    ]);
    return (movies: results[0], series: results[1], tvMaze: results[2]);
  }

  Future<List<MediaItem>> _searchTvMaze(String encodedQuery) async {
    try {
      final response = await http
          .get(Uri.parse('$_tvmazeBase/search/shows?q=$encodedQuery'))
          .timeout(const Duration(seconds: 5));

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final list = jsonDecode(response.body) as List? ?? [];
        return list.whereType<Map<String, dynamic>>().map((entry) {
          final show = entry['show'] as Map<String, dynamic>? ?? entry;
          final lang = (show['language'] ?? '').toString();
          final genres = (show['genres'] as List?)?.map((g) => g.toString()).toList() ?? [];
          final isDrama = const {'Korean', 'Chinese', 'Japanese', 'Thai'}.contains(lang) ||
              genres.any((g) => g.toLowerCase().contains('drama') || g.toLowerCase().contains('romance'));
          return MediaItem.fromTvMazeJson(
            show,
            explicitType: isDrama ? MediaType.drama : MediaType.tv,
          );
        }).toList();
      }
    } catch (_) {}
    return [];
  }

  Future<List<MediaItem>> _searchCinemeta(String type, String encodedQuery) async {
    try {
      final response = await http
          .get(Uri.parse('$_cinemetaBase/catalog/$type/top/search=$encodedQuery.json'))
          .timeout(const Duration(seconds: 5));

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final data = jsonDecode(response.body);
        final metas = data['metas'] as List? ?? [];
        return metas
            .whereType<Map<String, dynamic>>()
            .where((m) => (m['name'] ?? '').toString() != '#DUPE#')
            .map((m) => MediaItem.fromCinemetaJson(
                  m,
                  explicitType: type == 'movie' ? MediaType.movie : null,
                ))
            .toList();
      }
    } catch (_) {}
    return [];
  }

  /// Resolves full details, TMDB ID, and all seasons/episodes for a Drama, TV Show, or Movie.
  Future<({MediaItem details, Map<int, List<Episode>> seasons})?> getDetailsAndSeasons(
    MediaItem item,
  ) async {
    final cacheKey = item.imdbId ?? '${item.source}_${item.id}';
    if (_detailsCache.containsKey(cacheKey)) {
      return _detailsCache[cacheKey];
    }

    String? imdbId = item.imdbId ?? (item.id.startsWith('tt') ? item.id : null);

    // If from TVMaze without imdbId, try searching Cinemeta by title to find imdbId/tmdbId
    if (imdbId == null || imdbId.isEmpty) {
      final searchMatches = await _searchCinemeta(
        item.mediaType == MediaType.movie ? 'movie' : 'series',
        Uri.encodeComponent(item.title),
      );
      if (searchMatches.isNotEmpty) {
        // Prefer the same name and year; the top hit can be a namesake.
        final match = searchMatches.firstWhere(
          (m) => m.title.toLowerCase() == item.title.toLowerCase() && m.year == item.year,
          orElse: () => searchMatches.first,
        );
        imdbId = match.imdbId;
      }
    }

    final Map<int, List<Episode>> seasonsMap = {};
    MediaItem updatedItem = item;

    if (imdbId != null && imdbId.isNotEmpty) {
      try {
        final metaType = item.mediaType == MediaType.movie ? 'movie' : 'series';
        final response = await http
            .get(Uri.parse('$_cinemetaBase/meta/$metaType/$imdbId.json'))
            .timeout(const Duration(seconds: 6));

        if (response.statusCode >= 200 && response.statusCode < 300) {
          final data = jsonDecode(response.body);
          final meta = data['meta'] as Map<String, dynamic>?;
          if (meta != null) {
            final parsedMeta = MediaItem.fromCinemetaJson(
              meta,
              explicitType: item.mediaType,
            );

            final videos = meta['videos'] as List? ?? [];
            for (final v in videos.whereType<Map<String, dynamic>>()) {
              final ep = Episode.fromCinemetaJson(v);
              if (ep.seasonNumber <= 0) continue; // Skip specials (Season 0)
              seasonsMap.putIfAbsent(ep.seasonNumber, () => []).add(ep);
            }

            for (final list in seasonsMap.values) {
              list.sort((a, b) => a.episodeNumber.compareTo(b.episodeNumber));
            }

            updatedItem = item.copyWith(
              overview: parsedMeta.overview.isNotEmpty ? parsedMeta.overview : item.overview,
              posterPath: item.posterPath ?? parsedMeta.posterPath,
              backdropPath: parsedMeta.backdropPath ?? item.backdropPath,
              rating: parsedMeta.rating > 0 ? parsedMeta.rating : item.rating,
              releaseDate: (item.releaseDate == null || item.releaseDate!.isEmpty)
                  ? parsedMeta.releaseDate
                  : item.releaseDate,
              genres: parsedMeta.genres.isNotEmpty ? parsedMeta.genres : item.genres,
              numberOfSeasons: seasonsMap.isNotEmpty ? seasonsMap.keys.length : item.numberOfSeasons,
              tmdbId: parsedMeta.tmdbId ?? item.tmdbId,
              imdbId: imdbId,
            );
          }
        }
      } catch (_) {}
    }

    // Fallback to TVMaze episodes if seasonsMap is still empty and source is tvmaze
    if (seasonsMap.isEmpty && item.source == 'tvmaze') {
      try {
        final response = await http
            .get(Uri.parse('$_tvmazeBase/shows/${item.id}/episodes'))
            .timeout(const Duration(seconds: 5));

        if (response.statusCode >= 200 && response.statusCode < 300) {
          final list = jsonDecode(response.body) as List? ?? [];
          for (final e in list.whereType<Map<String, dynamic>>()) {
            final ep = Episode.fromTvMazeJson(e);
            if (ep.seasonNumber <= 0) continue;
            seasonsMap.putIfAbsent(ep.seasonNumber, () => []).add(ep);
          }
          if (seasonsMap.isNotEmpty) {
            updatedItem = updatedItem.copyWith(
              numberOfSeasons: seasonsMap.keys.length,
            );
          }
        }
      } catch (_) {}
    }

    final result = (details: updatedItem, seasons: seasonsMap);
    // Don't cache a failed lookup, or the title stays empty until the app restarts.
    if (seasonsMap.isNotEmpty || !identical(updatedItem, item)) {
      _detailsCache[cacheKey] = result;
    }
    return result;
  }
}
