import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/episode.dart';
import '../models/media_item.dart';
import '../models/streaming_source.dart';
import '../providers/library_provider.dart';
import '../providers/media_provider.dart';
import '../providers/settings_provider.dart';
import 'screens/details_screen.dart';
import 'screens/player_screen.dart';

bool get isDesktopPlatform =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.linux);

/// Room for a side rail and larger artwork: desktop windows and tablets.
bool isWideLayout(BuildContext context) => MediaQuery.sizeOf(context).width >= 840;

enum AppTab { home, search, youtube, library, settings }

/// Which main tab is showing. Lives above the Navigator so pushed pages can switch tabs.
class MainNavigation extends ChangeNotifier {
  AppTab _tab = AppTab.home;
  AppTab get tab => _tab;

  /// The video the YouTube tab was last asked to open. A new object for each request, so
  /// the same video can be opened twice.
  YouTubeRequest? _youTubeRequest;
  YouTubeRequest? get youTubeRequest => _youTubeRequest;

  void goTo(AppTab tab) {
    if (_tab == tab) return;
    _tab = tab;
    notifyListeners();
  }

  void openYouTubeVideo(String videoId) {
    _youTubeRequest = YouTubeRequest(videoId);
    _tab = AppTab.youtube;
    notifyListeners();
  }
}

class YouTubeRequest {
  final String videoId;
  YouTubeRequest(this.videoId);
}

/// Opens a title: YouTube videos play in the YouTube tab, everything else gets a details page.
void openMediaItem(BuildContext context, MediaItem item) {
  if (item.isYouTube) {
    context.read<LibraryProvider>().recordWatchHistory(item);
    Navigator.popUntil(context, (route) => route.isFirst);
    context.read<MainNavigation>().openYouTubeVideo(item.id);
    return;
  }
  Navigator.push(context, MaterialPageRoute(builder: (_) => DetailsScreen(item: item)));
}

Future<void> openPlayer(BuildContext context, MediaItem item, {Episode? episode}) async {
  final library = context.read<LibraryProvider>();
  final media = context.read<MediaProvider>();
  final source = StreamingSource.byId(context.read<SettingsProvider>().defaultSource);
  await Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => PlayerScreen(item: item, episode: episode, source: source),
    ),
  );
  library.refreshHistory();
  media.refreshRecommendations();
}

/// Continues a watch history entry where it stopped.
void resumeHistoryEntry(BuildContext context, Map<String, dynamic> entry) {
  final item = MediaItem.fromJson(entry['item']);
  if (item.isYouTube) return openMediaItem(context, item);
  final number = entry['episode'] as int? ?? 1;
  openPlayer(
    context,
    item,
    episode: item.isMovie
        ? null
        : Episode(
            id: number,
            episodeNumber: number,
            seasonNumber: entry['season'] as int? ?? 1,
            name: 'Episode $number',
            overview: '',
          ),
  );
}
