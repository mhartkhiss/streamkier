import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/media_item.dart';
import '../../providers/library_provider.dart';
import '../../providers/settings_provider.dart';
import '../app_navigation.dart';
import '../theme.dart';
import '../widgets/continue_card.dart';
import '../widgets/media_card.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs;

  @override
  void initState() {
    super.initState();
    final settings = context.read<SettingsProvider>();
    _tabs = TabController(length: 2, vsync: this, initialIndex: settings.libraryTab.clamp(0, 1));
    _tabs.addListener(() {
      if (!_tabs.indexIsChanging) settings.setLibraryTab(_tabs.index);
    });
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('My Library'),
        bottom: TabBar(
          controller: _tabs,
          indicatorColor: AppTheme.primary,
          indicatorWeight: 3,
          dividerColor: Colors.white10,
          labelColor: Colors.white,
          unselectedLabelColor: AppTheme.textSecondary,
          tabs: const [
            Tab(text: 'Watchlist'),
            Tab(text: 'History'),
          ],
        ),
      ),
      body: TabBarView(controller: _tabs, children: const [_WatchlistView(), _HistoryView()]),
    );
  }
}

class _WatchlistView extends StatelessWidget {
  const _WatchlistView();

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final items = library.watchlist;

    if (items.isEmpty) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.bookmark_border, size: 64, color: AppTheme.textSecondary),
            SizedBox(height: 12),
            Text(
              'Your Watchlist is empty',
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 16),
            ),
            SizedBox(height: 4),
            Text(
              'Save shows & movies to watch later',
              style: TextStyle(color: Colors.white38, fontSize: 13),
            ),
          ],
        ),
      );
    }

    return MediaGrid(items: items);
  }
}

class _HistoryView extends StatelessWidget {
  const _HistoryView();

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final history = library.history;

    if (history.isEmpty) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.history_rounded, size: 64, color: AppTheme.textSecondary),
            SizedBox(height: 12),
            Text(
              'No watch history yet',
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 16),
            ),
            SizedBox(height: 4),
            Text(
              'Start playing content to track your progress',
              style: TextStyle(color: Colors.white38, fontSize: 13),
            ),
          ],
        ),
      );
    }

    final width = MediaQuery.sizeOf(context).width;
    final gutter = width > 1000 ? (width - 968) / 2 : 16.0;
    return ListView.builder(
      padding: EdgeInsets.symmetric(horizontal: gutter, vertical: 12),
      itemCount: history.length,
      itemBuilder: (context, index) {
        final entry = history[index];
        final item = MediaItem.fromJson(entry['item']);
        final season = entry['season'] ?? 1;
        final episode = entry['episode'] ?? 1;
        final badgeColor = AppTheme.colorForMediaType(item.mediaType.name);
        final progress = historyProgress(entry);

        return Card(
          clipBehavior: Clip.antiAlias,
          margin: const EdgeInsets.only(bottom: 10),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            onTap: () => openMediaItem(context, item),
            leading: item.posterUrl != null
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: CachedNetworkImage(
                      imageUrl: item.posterUrl!,
                      width: 46,
                      height: 68,
                      memCacheWidth: 140,
                      fit: BoxFit.cover,
                      errorWidget: (_, _, _) => const Icon(Icons.movie_outlined),
                    ),
                  )
                : const Icon(Icons.movie_outlined),
            title: Text(
              item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: badgeColor.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          item.mediaType.name.toUpperCase(),
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.bold,
                            color: badgeColor,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        item.isYouTube
                            ? 'YouTube'
                            : item.isMovie
                            ? 'Movie'
                            : 'Season $season • Episode $episode',
                        style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                      ),
                    ],
                  ),
                  if (progress != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 3,
                        color: AppTheme.primary,
                        backgroundColor: Colors.white12,
                      ),
                    ),
                ],
              ),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Resume',
                  icon: const Icon(
                    Icons.play_circle_fill_rounded,
                    color: AppTheme.primary,
                    size: 30,
                  ),
                  onPressed: () => resumeHistoryEntry(context, entry),
                ),
                IconButton(
                  tooltip: 'Remove from history',
                  icon: const Icon(Icons.close_rounded, color: AppTheme.textSecondary, size: 20),
                  onPressed: () => removeFromHistoryWithNotice(context, item),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
