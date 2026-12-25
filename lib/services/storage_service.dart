import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/media_item.dart';

class StorageService {
  static const String _keyApiKey = 'streambert_tmdb_api_key';
  static const String _keyDefaultSource = 'streambert_default_source';
  static const String _keyWatchlist = 'streambert_watchlist';
  static const String _keyHistory = 'streambert_history';
  static const String _keyAdsBlocked = 'streambert_ads_blocked';
  static const String _keyPlayerVolume = 'streambert_player_volume';
  static const String _keyPlayerMuted = 'streambert_player_muted';
  static const String _keyHomeCategory = 'streambert_home_category';
  static const String _keySearchFilter = 'streambert_search_filter';
  static const String _keyLibraryTab = 'streambert_library_tab';
  static const String _keyWindow = 'streambert_window';

  final SharedPreferences _prefs;

  StorageService(this._prefs);

  static Future<StorageService> init() async {
    final prefs = await SharedPreferences.getInstance();
    return StorageService(prefs);
  }

  // TMDB API Key (Optional; empty by default since app works key-free)
  String getTmdbApiKey() {
    final stored = _prefs.getString(_keyApiKey) ?? '';
    if (stored == 'e3f0efdcfb767eb2d8b5c9dc7265be00') {
      return '';
    }
    return stored;
  }

  Future<void> setTmdbApiKey(String key) async {
    await _prefs.setString(_keyApiKey, key.trim());
  }

  // Default streaming source
  String getDefaultSource() {
    return _prefs.getString(_keyDefaultSource) ?? 'vidlink';
  }

  Future<void> setDefaultSource(String sourceId) async {
    await _prefs.setString(_keyDefaultSource, sourceId);
  }

  // Player volume
  double getPlayerVolume() => _prefs.getDouble(_keyPlayerVolume) ?? 1.0;
  bool getPlayerMuted() => _prefs.getBool(_keyPlayerMuted) ?? false;

  Future<void> setPlayerVolume(double volume, {required bool muted}) async {
    await _prefs.setDouble(_keyPlayerVolume, volume);
    await _prefs.setBool(_keyPlayerMuted, muted);
  }

  // Last used tabs and filters
  String getHomeCategory() => _prefs.getString(_keyHomeCategory) ?? 'all';
  Future<void> setHomeCategory(String category) => _prefs.setString(_keyHomeCategory, category);

  String getSearchFilter() => _prefs.getString(_keySearchFilter) ?? 'all';
  Future<void> setSearchFilter(String filter) => _prefs.setString(_keySearchFilter, filter);

  int getLibraryTab() => _prefs.getInt(_keyLibraryTab) ?? 0;
  Future<void> setLibraryTab(int index) => _prefs.setInt(_keyLibraryTab, index);

  // Window size (Windows only)
  ({double width, double height, bool maximized})? getWindowSize() {
    final parts = _prefs.getStringList(_keyWindow);
    if (parts == null || parts.length != 3) return null;
    final width = double.tryParse(parts[0]);
    final height = double.tryParse(parts[1]);
    if (width == null || height == null || width < 420 || height < 560) return null;
    return (width: width, height: height, maximized: parts[2] == 'true');
  }

  Future<void> setWindowSize(double width, double height, {required bool maximized}) =>
      _prefs.setStringList(_keyWindow, ['$width', '$height', '$maximized']);

  // Watchlist
  List<MediaItem> getWatchlist() {
    final raw = _prefs.getStringList(_keyWatchlist) ?? [];
    return raw
        .map((item) {
          try {
            return MediaItem.fromJson(jsonDecode(item));
          } catch (_) {
            return null;
          }
        })
        .whereType<MediaItem>()
        .toList();
  }

  Future<void> toggleWatchlist(MediaItem item) async {
    final list = getWatchlist();
    final index = list.indexWhere((i) => i.isSameTitle(item));
    if (index >= 0) {
      list.removeAt(index);
    } else {
      list.insert(0, item);
    }
    final encoded = list.map((i) => jsonEncode(i.toJson())).toList();
    await _prefs.setStringList(_keyWatchlist, encoded);
  }

  // Watch History
  List<Map<String, dynamic>> getHistory() {
    final raw = _prefs.getStringList(_keyHistory) ?? [];
    return raw
        .map((item) {
          try {
            return jsonDecode(item) as Map<String, dynamic>;
          } catch (_) {
            return null;
          }
        })
        .whereType<Map<String, dynamic>>()
        .toList();
  }

  Future<void> recordWatchHistory({
    required MediaItem item,
    int season = 1,
    int episode = 1,
  }) async {
    final history = getHistory();
    final index = _indexInHistory(history, item);
    final previous = index >= 0 ? history.removeAt(index) : null;
    history.insert(0, {
      'id': item.id,
      'item': item.toJson(),
      'season': season,
      'episode': episode,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
      'positions': previous?['positions'] ?? <String, dynamic>{},
    });
    // Keep max 50 items
    if (history.length > 50) history.removeLast();
    await _saveHistory(history);
  }

  static int _indexInHistory(List<Map<String, dynamic>> history, MediaItem item) =>
      history.indexWhere((e) => MediaItem.fromJson(e['item']).isSameTitle(item));

  Future<void> _saveHistory(List<Map<String, dynamic>> history) =>
      _prefs.setStringList(_keyHistory, history.map(jsonEncode).toList());

  /// Where playback stopped, and how long the video is, in seconds. Null once finished.
  ({double position, double duration})? getPosition(MediaItem item, int season, int episode) {
    final history = getHistory();
    final index = _indexInHistory(history, item);
    if (index < 0) return null;
    return positionIn(history[index], season, episode);
  }

  static ({double position, double duration})? positionIn(
    Map<String, dynamic> entry,
    int season,
    int episode,
  ) {
    final saved = (entry['positions'] as Map?)?['${season}x$episode'] as List?;
    if (saved == null || saved.length != 2) return null;
    return (
      position: (saved[0] as num).toDouble(),
      duration: (saved[1] as num).toDouble(),
    );
  }

  Future<void> savePosition(
    MediaItem item,
    int season,
    int episode, {
    required double position,
    required double duration,
  }) async {
    final history = getHistory();
    final index = _indexInHistory(history, item);
    if (index < 0) return;
    final positions = Map<String, dynamic>.of(
      (history[index]['positions'] as Map?)?.cast<String, dynamic>() ?? {},
    );
    if (position >= duration * 0.95) {
      positions.remove('${season}x$episode'); // Finished, so start over next time.
    } else {
      positions['${season}x$episode'] = [position.roundToDouble(), duration.roundToDouble()];
    }
    history[index]['positions'] = positions;
    await _saveHistory(history);
  }

  Future<void> removeFromHistory(MediaItem item) async {
    final history = getHistory();
    final index = _indexInHistory(history, item);
    if (index < 0) return;
    history.removeAt(index);
    await _saveHistory(history);
  }

  // Ad stats
  int getAdsBlockedCount() {
    return _prefs.getInt(_keyAdsBlocked) ?? 0;
  }

  Future<void> incrementAdsBlocked([int count = 1]) async {
    final current = getAdsBlockedCount();
    await _prefs.setInt(_keyAdsBlocked, current + count);
  }
}
