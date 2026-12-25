import 'package:flutter/material.dart';
import '../../models/media_item.dart';
import '../app_navigation.dart';
import '../theme.dart';
import 'media_card.dart';

class MediaRow extends StatefulWidget {
  final String title;
  final List<MediaItem> items;
  final IconData? icon;
  final Color? iconColor;

  const MediaRow({
    super.key,
    required this.title,
    required this.items,
    this.icon,
    this.iconColor,
  });

  @override
  State<MediaRow> createState() => _MediaRowState();
}

class _MediaRowState extends State<MediaRow> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollBy(double delta) {
    if (!_scrollController.hasClients) return;
    final max = _scrollController.position.maxScrollExtent;
    final target = (_scrollController.offset + delta).clamp(0.0, max);
    _scrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  void _openSeeAll(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: AppTheme.background,
          appBar: AppBar(
            title: Text(widget.title),
          ),
          body: MediaGrid(items: widget.items),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    final isWide = isWideLayout(context);
    final isVideo = widget.items.every((i) => i.isYouTube);
    final cardWidth = isVideo ? (isWide ? 290.0 : 232.0) : (isWide ? 154.0 : 132.0);
    final cardHeight = isVideo ? cardWidth * 9 / 16 : cardWidth * 1.48;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
          child: Row(
            children: [
              if (widget.icon != null) ...[
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: (widget.iconColor ?? AppTheme.primary).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(widget.icon, size: 16, color: widget.iconColor ?? AppTheme.primary),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Text(
                  widget.title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.textPrimary,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
              if (isWide) ...[
                IconButton(
                  icon: const Icon(Icons.chevron_left_rounded, size: 20),
                  color: AppTheme.textSecondary,
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Scroll Left',
                  onPressed: () => _scrollBy(-840),
                ),
                IconButton(
                  icon: const Icon(Icons.chevron_right_rounded, size: 20),
                  color: AppTheme.textSecondary,
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Scroll Right',
                  onPressed: () => _scrollBy(840),
                ),
              ],
              if (widget.items.length > 4)
                TextButton(
                  onPressed: () => _openSeeAll(context),
                  style: TextButton.styleFrom(
                    foregroundColor: AppTheme.textSecondary,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'See All',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                      SizedBox(width: 2),
                      Icon(Icons.chevron_right, size: 16),
                    ],
                  ),
                ),
            ],
          ),
        ),
        SizedBox(
          height: cardHeight + captionHeight(context),
          child: ListView.builder(
            controller: _scrollController,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16.0),
            itemCount: widget.items.length,
            itemBuilder: (context, index) {
              return MediaCard(
                item: widget.items[index],
                width: cardWidth,
                height: cardHeight,
              );
            },
          ),
        ),
      ],
    );
  }
}
