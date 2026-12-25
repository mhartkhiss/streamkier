import 'package:flutter/material.dart';
import '../models/media_item.dart';
import '../services/anilist_service.dart';
import '../services/drama_service.dart';
import '../services/search_merger.dart';
import '../services/storage_service.dart';
import '../services/tmdb_service.dart';
import '../services/youtube_service.dart';

class MediaProvider extends ChangeNotifier {
  final TmdbService _tmdbService;
  final AnilistService _anilistService;
  final DramaService _dramaService;
  final YouTubeService _youTubeService;
  final StorageService? _storage;

  /// How old the home feed may get before returning to the app reloads it.
  static const Duration _maxFeedAge = Duration(minutes: 30);
  DateTime? _lastFetched;
  Future<void>? _pendingFetch;
  int _searchId = 0;

  List<MediaItem> _trending = [];
  List<MediaItem> _popularMovies = [];
  List<MediaItem> _popularTv = [];
  List<MediaItem> _asianDramas = [];
  List<MediaItem> _aiDramas = [];
  List<MediaItem> _topDramas = [];
  List<MediaItem> _topAnime = [];
  List<MediaItem> _popularAnime = [];
  List<MediaItem> _topRatedAnime = [];
  List<MediaItem> _recommended = [];
  String _recommendedFor = '';

  List<MediaItem> _searchResults = [];
  bool _isLoading = false;
  bool _isSearching = false;
  String? _errorMessage;
  String _selectedCategory; // 'all', 'drama', 'movie', 'tv', 'anime'

  MediaProvider({
    required TmdbService tmdbService,
    required AnilistService anilistService,
    DramaService? dramaService,
    YouTubeService? youTubeService,
    StorageService? storage,
  })  : _tmdbService = tmdbService,
        _anilistService = anilistService,
        _dramaService = dramaService ?? DramaService(),
        _youTubeService = youTubeService ?? YouTubeService(),
        _storage = storage,
        _selectedCategory = storage?.getHomeCategory() ?? 'all';

  List<MediaItem> get trending => _trending;
  List<MediaItem> get popularMovies => _popularMovies;
  List<MediaItem> get popularTv => _popularTv;
  List<MediaItem> get asianDramas => _asianDramas;
  List<MediaItem> get aiDramas => _aiDramas;
  List<MediaItem> get topDramas => _topDramas;
  List<MediaItem> get topAnime => _topAnime;
  List<MediaItem> get popularAnime => _popularAnime;
  List<MediaItem> get topRatedAnime => _topRatedAnime;
  List<MediaItem> get searchResults => _searchResults;

  /// Titles like the ones watched or saved most recently. Empty for a new user.
  List<MediaItem> get recommended => _recommended;
  bool get isLoading => _isLoading;
  bool get isSearching => _isSearching;
  String? get errorMessage => _errorMessage;
  String get selectedCategory => _selectedCategory;

  List<MediaItem> get filteredTrending {
    if (_selectedCategory == 'drama') {
      return _asianDramas.isNotEmpty ? _asianDramas : _topDramas;
    } else if (_selectedCategory == 'movie') {
      final movies = _trending.where((m) => m.mediaType == MediaType.movie).toList();
      return movies.isNotEmpty ? movies : _popularMovies;
    } else if (_selectedCategory == 'tv') {
      final shows = _trending.where((m) => m.mediaType == MediaType.tv).toList();
      return shows.isNotEmpty ? shows : _popularTv;
    } else if (_selectedCategory == 'anime') {
      return _topAnime;
    }
    return _trending;
  }

  void setCategory(String category) {
    _selectedCategory = category;
    _storage?.setHomeCategory(category);
    notifyListeners();
  }

  /// Reloads the feed if it is older than [_maxFeedAge].
  Future<void> refreshIfStale() async {
    final last = _lastFetched;
    if (last != null && DateTime.now().difference(last) < _maxFeedAge) return;
    await fetchHomeContent();
  }

  Future<void> fetchHomeContent() =>
      _pendingFetch ??= _fetchHomeContent().whenComplete(() => _pendingFetch = null);

  Future<void> _fetchHomeContent() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    Future<List<MediaItem>> orEmpty(Future<List<MediaItem>> request) =>
        request.catchError((_) => <MediaItem>[]);

    try {
      final results = await Future.wait([
        orEmpty(_dramaService.getAsianDramas()),
        orEmpty(_dramaService.getTrendingDramas()),
        orEmpty(_anilistService.getTrendingAnime()),
        orEmpty(_anilistService.getPopularAnime()),
        orEmpty(_anilistService.getTopRatedAnime()),
        orEmpty(_youTubeService.getAiDramas()),
        // These four are empty without a TMDB key.
        orEmpty(_tmdbService.getTrending()),
        orEmpty(_tmdbService.getPopularMovies()),
        orEmpty(_tmdbService.getPopularTv()),
        orEmpty(_tmdbService.getPopularDramas()),
      ]);

      var movies = results[7];
      var tv = results[8];
      if (movies.isEmpty || tv.isEmpty) {
        final fallback = await Future.wait([
          orEmpty(_dramaService.getPopularMoviesFallback()),
          orEmpty(_dramaService.getPopularTvFallback()),
        ]);
        if (movies.isEmpty) movies = fallback[0];
        if (tv.isEmpty) tv = fallback[1];
      }

      // Keep what is already on screen for any feed that failed to load this time.
      List<MediaItem> latest(List<MediaItem> fresh, List<MediaItem> current) =>
          fresh.isNotEmpty ? fresh : current;
      _asianDramas = latest(_withoutRepeats([...results[9], ...results[0]]), _asianDramas);
      _topDramas = latest(results[1], _topDramas);
      _topAnime = latest(results[2], _topAnime);
      _popularAnime = latest(results[3], _popularAnime);
      _topRatedAnime = latest(results[4], _topRatedAnime);
      _aiDramas = latest(results[5], _aiDramas);
      _popularMovies = latest(movies, _popularMovies);
      _popularTv = latest(tv, _popularTv);
      _trending = results[6].isNotEmpty
          ? results[6]
          : _withoutRepeats(_interleave([
              _popularMovies.take(8),
              _popularTv.take(8),
              _asianDramas.take(5),
              _topAnime.take(5),
            ]));

      if (_trending.isEmpty) {
        _errorMessage = 'Failed to load content. Check your internet connection.';
      } else {
        _lastFetched = DateTime.now();
      }
    } finally {
      _isLoading = false;
      notifyListeners();
    }
    await refreshRecommendations();
  }

  static List<MediaItem> _interleave(List<Iterable<MediaItem>> lists) {
    final columns = lists.map((l) => l.toList()).toList();
    return [
      for (var i = 0; columns.any((c) => i < c.length); i++)
        for (final column in columns)
          if (i < column.length) column[i],
    ];
  }

  static List<MediaItem> _withoutRepeats(List<MediaItem> items) {
    final unique = <MediaItem>[];
    for (final item in items) {
      if (!unique.any((u) => u.isSameTitle(item))) unique.add(item);
    }
    return unique;
  }

  Future<List<MediaItem>> getSimilar(MediaItem item) async {
    try {
      if (item.source == 'anilist') return await _anilistService.getRecommendations(item.id);
      if (_tmdbService.hasValidKey && item.effectiveTmdbId.isNotEmpty) {
        final similar = await _tmdbService.getSimilar(item.mediaType, item.effectiveTmdbId);
        if (similar.isNotEmpty) return similar;
      }
      return await _dramaService.getSimilar(item);
    } catch (_) {
      return [];
    }
  }

  /// Rebuilds [recommended] from the latest history and watchlist, if they changed.
  Future<void> refreshRecommendations() async {
    final storage = _storage;
    if (storage == null) return;
    final known = [
      ...storage.getHistory().map((e) => MediaItem.fromJson(e['item'])),
      ...storage.getWatchlist(),
    ].where((i) => !i.isYouTube).toList();
    final seeds = _withoutRepeats(known).take(4).toList();
    final key = seeds.map((s) => '${s.source}:${s.id}').join(',');
    if (key == _recommendedFor && _recommended.isNotEmpty) return;

    final lists = await Future.wait(seeds.map(getSimilar));
    _recommendedFor = key;
    _recommended = _withoutRepeats(_interleave(lists))
        .where((i) => !known.any((k) => k.isSameTitle(i)))
        .take(24)
        .toList();
    notifyListeners();
  }

  Future<void> search(String query) async {
    if (query.trim().isEmpty) {
      clearSearch();
      return;
    }

    // A slow reply to an earlier query must not replace the current results.
    final id = ++_searchId;
    _isSearching = true;
    notifyListeners();

    List<MediaItem> results;
    try {
      final (catalogs, tmdb, anime) = await (
        _dramaService.search(query),
        _tmdbService.search(query).catchError((_) => <MediaItem>[]),
        _anilistService.searchAnime(query).catchError((_) => <MediaItem>[]),
      ).wait;
      results = SearchMerger.merge(
        query,
        tmdb: tmdb,
        movies: catalogs.movies,
        series: catalogs.series,
        anime: anime,
        tvMaze: catalogs.tvMaze,
      );
    } catch (_) {
      results = [];
    }
    if (id != _searchId) return;
    _searchResults = results;
    _isSearching = false;
    notifyListeners();
  }

  void clearSearch() {
    _searchId++;
    _searchResults = [];
    _isSearching = false;
    notifyListeners();
  }
}
