import 'dart:async';
import 'package:flutter/material.dart';
import '../services/storage_service.dart';

class SettingsProvider extends ChangeNotifier {
  final StorageService _storageService;

  late String _apiKey;
  late String _defaultSource;
  late int _adsBlocked;
  late double _playerVolume;
  late bool _playerMuted;
  late String _searchFilter;
  late int _libraryTab;
  int _pendingAdIncrements = 0;
  Timer? _adBatchTimer;

  SettingsProvider(this._storageService) {
    _apiKey = _storageService.getTmdbApiKey();
    _defaultSource = _storageService.getDefaultSource();
    const validIds = {'vidlink', 'autoembed', '2embed', 'vidsrc'};
    if (!validIds.contains(_defaultSource)) {
      _defaultSource = 'vidlink';
      _storageService.setDefaultSource('vidlink');
    }
    _adsBlocked = _storageService.getAdsBlockedCount();
    _playerVolume = _storageService.getPlayerVolume();
    _playerMuted = _storageService.getPlayerMuted();
    _searchFilter = _storageService.getSearchFilter();
    _libraryTab = _storageService.getLibraryTab();
  }

  String get apiKey => _apiKey;
  String get defaultSource => _defaultSource;
  int get adsBlocked => _adsBlocked;
  double get playerVolume => _playerVolume;
  bool get playerMuted => _playerMuted;
  String get searchFilter => _searchFilter;
  int get libraryTab => _libraryTab;

  // No widget shows these three live, so changing them doesn't notify.
  Future<void> setPlayerVolume(double volume, {required bool muted}) {
    _playerVolume = volume.clamp(0.0, 1.0);
    _playerMuted = muted;
    return _storageService.setPlayerVolume(_playerVolume, muted: muted);
  }

  Future<void> setSearchFilter(String filter) {
    _searchFilter = filter;
    return _storageService.setSearchFilter(filter);
  }

  Future<void> setLibraryTab(int index) {
    _libraryTab = index;
    return _storageService.setLibraryTab(index);
  }

  Future<void> setApiKey(String key) async {
    _apiKey = key.trim();
    await _storageService.setTmdbApiKey(_apiKey);
    notifyListeners();
  }

  Future<void> setDefaultSource(String sourceId) async {
    _defaultSource = sourceId;
    await _storageService.setDefaultSource(sourceId);
    notifyListeners();
  }

  void incrementAdsBlocked([int count = 1]) {
    _adsBlocked += count;
    _pendingAdIncrements += count;
    _adBatchTimer ??= Timer(const Duration(seconds: 3), () {
      final delta = _pendingAdIncrements;
      _pendingAdIncrements = 0;
      _adBatchTimer = null;
      if (delta > 0) {
        _storageService.incrementAdsBlocked(delta);
        notifyListeners();
      }
    });
  }

  @override
  void dispose() {
    _adBatchTimer?.cancel();
    if (_pendingAdIncrements > 0) _storageService.incrementAdsBlocked(_pendingAdIncrements);
    super.dispose();
  }
}
