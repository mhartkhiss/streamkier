import '../models/media_item.dart';

/// Combines search results from several catalogs into one list with no repeats, best
/// match first.
class SearchMerger {
  /// How many results a catalog may contribute that don't contain the search words.
  /// These are usually alternate titles ("Kimi no na wa" finds "Your Name.").
  static const int _maxUnmatched = 3;

  static List<MediaItem> merge(
    String query, {
    List<MediaItem> tmdb = const [],
    List<MediaItem> movies = const [],
    List<MediaItem> series = const [],
    List<MediaItem> anime = const [],
    List<MediaItem> tvMaze = const [],
  }) {
    final wanted = _normalize(query);
    final sources = [tmdb, movies, series, anime, tvMaze]
        .map((list) => list.where((i) => _isWatchable(i, wanted)).toList())
        .toList();

    // TVMaze lists some films as unaired series under the film's own IMDb id.
    final movieIds = {
      for (final item in [...sources[0], ...sources[1]])
        if (item.isMovie && (item.imdbId ?? '').isNotEmpty) item.imdbId,
    };
    sources[4].removeWhere((i) => movieIds.contains(i.imdbId));

    final anyMatch = sources.any((l) => l.any((i) => _tier(i, wanted) != null));
    final ranked = <({MediaItem item, int tier, int index, int source})>[];

    for (var s = 0; s < sources.length; s++) {
      var matchSeen = false;
      for (var i = 0; i < sources[s].length; i++) {
        final item = sources[s][i];
        var tier = _tier(item, wanted);
        if (tier == null) {
          if (anyMatch) {
            // TVMaze matches loosely by spelling ("Deception" for "Inception").
            if (s == 4 || matchSeen || i >= _maxUnmatched) continue;
          }
          tier = i == 0 ? 1 : 3;
        } else {
          matchSeen = true;
        }
        ranked.add((item: item, tier: tier, index: i, source: s));
      }
    }

    ranked.sort((a, b) {
      if (a.tier != b.tier) return a.tier.compareTo(b.tier);
      if (a.index != b.index) return a.index.compareTo(b.index);
      return a.source.compareTo(b.source);
    });

    final merged = <MediaItem>[];
    for (final entry in ranked) {
      final existing = merged.indexWhere((m) => _isDuplicate(m, entry.item));
      if (existing == -1) {
        merged.add(entry.item);
      } else {
        merged[existing] = _combine(merged[existing], entry.item);
      }
    }
    return merged;
  }

  static bool _isWatchable(MediaItem item, String wanted) {
    if (item.title == '#DUPE#') return false;
    // No release date means it hasn't come out, so there is nothing to play.
    if (item.year.isEmpty) return false;
    // Fan reaction shows are catalogued under the name of the show they react to.
    final isReaction = RegExp(r'\breactions?\b', caseSensitive: false).hasMatch(item.title);
    return !isReaction || wanted.contains('reaction');
  }

  /// 0 exact, 1 starts with the query, 2 contains it, null for no match.
  static int? _tier(MediaItem item, String wanted) {
    if (wanted.isEmpty) return null;
    final title = _normalize(item.title);
    if (title == wanted) return 0;
    if (title.startsWith(wanted)) return 1;

    final compactTitle = title.replaceAll(' ', '');
    final compactWanted = wanted.replaceAll(' ', '');
    if (compactTitle == compactWanted) return 0;
    // Short queries would match inside unrelated words ("it" in "Titans").
    if (compactWanted.length >= 5 && compactTitle.contains(compactWanted)) {
      return compactTitle.startsWith(compactWanted) ? 1 : 2;
    }

    final words = title.split(' ');
    final containsAll =
        wanted.split(' ').every((token) => words.any((word) => word.startsWith(token)));
    return containsAll ? 2 : null;
  }

  static bool _isDuplicate(MediaItem a, MediaItem b) {
    if (a.isMovie != b.isMovie) return false;
    final aImdb = a.imdbId ?? '';
    final bImdb = b.imdbId ?? '';
    if (aImdb.isNotEmpty && bImdb.isNotEmpty) return aImdb == bImdb;
    if (a.source == b.source) return a.id == b.id;
    if (_normalize(a.title) != _normalize(b.title)) return false;
    final aYear = int.tryParse(a.year);
    final bYear = int.tryParse(b.year);
    // Catalogs disagree by a year when a premiere falls around New Year.
    return aYear != null && bYear != null && (aYear - bYear).abs() <= 1;
  }

  /// Keeps one entry, filling its gaps from the other.
  static MediaItem _combine(MediaItem first, MediaItem second) {
    // The AniList entry knows it is anime and has the right episode count.
    final keepSecond = second.source == 'anilist' && first.source != 'anilist';
    final base = keepSecond ? second : first;
    final other = keepSecond ? first : second;
    return base.copyWith(
      imdbId: base.imdbId ?? other.imdbId,
      tmdbId: base.tmdbId ?? other.tmdbId,
      posterPath: base.posterPath ?? other.posterPath,
      backdropPath: base.backdropPath ?? other.backdropPath,
      overview: base.overview.isEmpty ? other.overview : base.overview,
      rating: base.rating > 0 ? base.rating : other.rating,
      genres: base.genres.isEmpty ? other.genres : base.genres,
      mediaType: base.mediaType == MediaType.tv && other.mediaType == MediaType.drama
          ? MediaType.drama
          : base.mediaType,
    );
  }

  static String _normalize(String text) => text
      .toLowerCase()
      .replaceAll(RegExp(r"['’`]"), '')
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();
}
