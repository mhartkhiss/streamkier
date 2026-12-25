import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/media_item.dart';
import '../../providers/library_provider.dart';
import '../../services/storage_service.dart';
import '../app_navigation.dart';
import '../theme.dart';
import 'media_card.dart';

/// How far through a history entry the user is, from 0 to 1. Null if not started.
double? historyProgress(Map<String, dynamic> entry) {
  final saved = StorageService.positionIn(
    entry,
    entry['season'] as int? ?? 1,
    entry['episode'] as int? ?? 1,
  );
  if (saved == null || saved.duration <= 0) return null;
  return (saved.position / saved.duration).clamp(0.0, 1.0);
}

void removeFromHistoryWithNotice(BuildContext context, MediaItem item) {
  context.read<LibraryProvider>().removeFromHistory(item);
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text('Removed "${item.title}" from history')));
}

/// A Continue Watching tile: tap to carry on playing, with the title's page one tap away.
class ContinueCard extends StatelessWidget {
  final Map<String, dynamic> entry;
  final double width;

  const ContinueCard({super.key, required this.entry, required this.width});

  @override
  Widget build(BuildContext context) {
    final item = MediaItem.fromJson(entry['item']);
    final progress = historyProgress(entry);
    final image = item.backdropUrl ?? item.posterUrl;
    final caption = item.isYouTube
        ? 'YouTube'
        : item.isMovie
            ? 'Movie'
            : 'Season ${entry['season'] ?? 1} · Episode ${entry['episode'] ?? 1}';

    return Container(
      width: width,
      margin: const EdgeInsets.only(right: 12),
      child: HoverTile(
        label: 'Continue ${item.title}, $caption',
        onTap: () => resumeHistoryEntry(context, entry),
        onSecondary: () => removeFromHistoryWithNotice(context, item),
        builder: (context, highlighted) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              height: width * 9 / 16,
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: highlighted ? Colors.white : Colors.white.withValues(alpha: 0.08),
                  width: highlighted ? 2 : 1,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const ColoredBox(color: AppTheme.surfaceLight),
                    if (image != null)
                      CachedNetworkImage(
                        imageUrl: image,
                        fit: BoxFit.cover,
                        memCacheWidth: 560,
                        errorWidget: (_, _, _) => const SizedBox.shrink(),
                      ),
                    ColoredBox(color: Colors.black.withValues(alpha: highlighted ? 0.4 : 0.2)),
                    Center(
                      child: Icon(
                        Icons.play_circle_fill_rounded,
                        size: 42,
                        color: Colors.white.withValues(alpha: highlighted ? 1 : 0.85),
                      ),
                    ),
                    if (progress != null)
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 4,
                          color: AppTheme.primary,
                          backgroundColor: Colors.black54,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                      Text(
                        caption,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<VoidCallback>(
                  tooltip: 'More',
                  icon: const Icon(Icons.more_vert, size: 18, color: AppTheme.textSecondary),
                  onSelected: (action) => action(),
                  itemBuilder: (_) => [
                    if (!item.isYouTube)
                      PopupMenuItem(
                        value: () => openMediaItem(context, item),
                        child: const Text('Episodes & details'),
                      ),
                    PopupMenuItem(
                      value: () => removeFromHistoryWithNotice(context, item),
                      child: const Text('Remove from history'),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
