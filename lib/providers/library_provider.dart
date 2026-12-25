import 'package:flutter/material.dart';
import '../models/media_item.dart';
import '../services/storage_service.dart';

class LibraryProvider extends ChangeNotifier {
  final StorageService _storageService;

  List<MediaItem> _watchlist = [];
  List<Map<String, dynamic>> _history = [];

  LibraryProvider(this._storageService) {
    loadData();
  }

  List<MediaItem> get watchlist => _watchlist;
  List<Map<String, dynamic>> get history => _history;

  void loadData() {
    _watchlist = _storageService.getWatchlist();
    _history = _storageService.getHistory();
    notifyListeners();
  }

  bool isInWatchlist(MediaItem item) {
    return _watchlist.any((i) => i.isSameTitle(item));
  }

  Future<void> toggleWatchlist(MediaItem item) async {
    await _storageService.toggleWatchlist(item);
    _watchlist = _storageService.getWatchlist();
    notifyListeners();
  }

  Future<void> recordWatchHistory(MediaItem item, {int season = 1, int episode = 1}) async {
    await _storageService.recordWatchHistory(item: item, season: season, episode: episode);
    _history = _storageService.getHistory();
    notifyListeners();
  }

  /// The watch history entry for [item], even if it was opened from another catalog.
  Map<String, dynamic>? historyFor(MediaItem item) {
    for (final entry in _history) {
      if (MediaItem.fromJson(entry['item']).isSameTitle(item)) return entry;
    }
    return null;
  }

  Future<void> removeFromHistory(MediaItem item) async {
    await _storageService.removeFromHistory(item);
    _history = _storageService.getHistory();
    notifyListeners();
  }

  double resumePosition(MediaItem item, {required int season, required int episode}) =>
      _storageService.getPosition(item, season, episode)?.position ?? 0;

  /// Saves how far the user got. Called every few seconds during playback, so it doesn't
  /// notify; [refreshHistory] updates the UI when the player closes.
  Future<void> savePosition(
    MediaItem item, {
    required int season,
    required int episode,
    required double position,
    required double duration,
  }) =>
      _storageService.savePosition(
        item,
        season,
        episode,
        position: position,
        duration: duration,
      );

  void refreshHistory() {
    _history = _storageService.getHistory();
    notifyListeners();
  }
}
