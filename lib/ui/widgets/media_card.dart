import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../models/media_item.dart';
import '../../providers/library_provider.dart';
import '../app_navigation.dart';
import '../theme.dart';

/// Space for the two lines of text under a card, at the user's text size.
double captionHeight(BuildContext context) => 9 + MediaQuery.textScalerOf(context).scale(40);

/// Adds or removes [item] from the watchlist and offers to undo it.
void toggleWatchlistWithNotice(BuildContext context, MediaItem item) {
  final library = context.read<LibraryProvider>();
  final wasSaved = library.isInWatchlist(item);
  library.toggleWatchlist(item);
  HapticFeedback.selectionClick();
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          '${wasSaved ? 'Removed' : 'Added'} "${item.title}" ${wasSaved ? 'from' : 'to'} Watchlist',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        duration: const Duration(seconds: 3),
        persist: false,
        action: SnackBarAction(label: 'Undo', onPressed: () => library.toggleWatchlist(item)),
      ),
    );
}

/// Highlights its child on hover and keyboard focus, and handles tap, Enter, long press
/// and right click.
class HoverTile extends StatefulWidget {
  final VoidCallback onTap;
  final VoidCallback? onSecondary;
  final String label;
  final Widget Function(BuildContext context, bool highlighted) builder;

  const HoverTile({
    super.key,
    required this.onTap,
    required this.label,
    required this.builder,
    this.onSecondary,
  });

  @override
  State<HoverTile> createState() => _HoverTileState();
}

class _HoverTileState extends State<HoverTile> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.label,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (value) => setState(() => _hovered = value),
        onShowFocusHighlight: (value) => setState(() => _focused = value),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap();
              return null;
            },
          ),
        },
        child: GestureDetector(
          onTap: widget.onTap,
          onLongPress: widget.onSecondary,
          onSecondaryTap: widget.onSecondary,
          child: widget.builder(context, _hovered || _focused),
        ),
      ),
    );
  }
}

class MediaCard extends StatelessWidget {
  final MediaItem item;
  final double width;
  final double height;
  final EdgeInsetsGeometry? margin;

  const MediaCard({
    super.key,
    required this.item,
    this.width = 132,
    this.height = 195,
    this.margin,
  });

  String get _typeLabel {
    if (item.isYouTube) return 'AI DRAMA';
    return switch (item.mediaType) {
      MediaType.movie => 'MOVIE',
      MediaType.tv => 'SERIES',
      MediaType.drama => 'DRAMA',
      MediaType.anime => 'ANIME',
    };
  }

  @override
  Widget build(BuildContext context) {
    // YouTube videos can't be bookmarked here: the watchlist opens streaming pages.
    final canSave = !item.isYouTube;
    final isSaved =
        canSave && context.select<LibraryProvider, bool>((l) => l.isInWatchlist(item));
    final caption = item.isYouTube ? item.genres.skip(1).join() : item.year;

    return RepaintBoundary(
      child: Container(
        width: width,
        margin: margin ?? const EdgeInsets.only(right: 12),
        child: HoverTile(
          label: '${item.title}, ${_typeLabel.toLowerCase()}',
          onTap: () => openMediaItem(context, item),
          onSecondary: canSave ? () => toggleWatchlistWithNotice(context, item) : null,
          builder: (context, highlighted) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: width,
                height: height,
                decoration: BoxDecoration(
                  color: AppTheme.surfaceLight,
                  borderRadius: BorderRadius.circular(12),
                ),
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
                      AnimatedScale(
                        scale: highlighted ? 1.05 : 1,
                        duration: const Duration(milliseconds: 180),
                        curve: Curves.easeOut,
                        child: _buildPoster(),
                      ),
                      const Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: 48,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [Colors.transparent, Color(0xBF000000)],
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        top: 7,
                        left: 7,
                        child: _Tag(
                          color: AppTheme.colorForMediaType(item.mediaType.name),
                          child: Text(_typeLabel, style: _tagStyle),
                        ),
                      ),
                      if (item.runtime != null)
                        Positioned(
                          bottom: 7,
                          right: 7,
                          child: _Tag(
                            color: Colors.black.withValues(alpha: 0.8),
                            child: Text(item.runtime!, style: _tagStyle),
                          ),
                        ),
                      if (item.rating > 0)
                        Positioned(
                          bottom: 7,
                          right: 7,
                          child: _Tag(
                            color: Colors.black.withValues(alpha: 0.8),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.star_rounded, color: AppTheme.accent, size: 12),
                                const SizedBox(width: 2),
                                Text(item.rating.toStringAsFixed(1), style: _tagStyle),
                              ],
                            ),
                          ),
                        ),
                      if (canSave && (isSaved || (highlighted && isDesktopPlatform)))
                        Positioned(
                          top: 3,
                          right: 3,
                          child: IconButton(
                            tooltip: isSaved ? 'Remove from Watchlist' : 'Add to Watchlist',
                            visualDensity: VisualDensity.compact,
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.black.withValues(alpha: 0.65),
                            ),
                            icon: Icon(
                              isSaved ? Icons.bookmark_rounded : Icons.bookmark_add_outlined,
                              color: isSaved ? AppTheme.primary : Colors.white,
                              size: 17,
                            ),
                            onPressed: () => toggleWatchlistWithNotice(context, item),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 7),
              Text(
                item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPrimary,
                ),
              ),
              if (caption.isNotEmpty)
                Text(
                  caption,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPoster() {
    const fallback = Center(child: Icon(Icons.movie_outlined, color: AppTheme.textSecondary));
    final url = item.posterUrl;
    if (url == null) return fallback;
    return CachedNetworkImage(
      imageUrl: url,
      fit: BoxFit.cover,
      memCacheWidth: item.isYouTube ? 560 : 340,
      fadeInDuration: const Duration(milliseconds: 120),
      placeholder: (_, _) => const ColoredBox(color: AppTheme.surfaceLight),
      errorWidget: (_, _, _) => fallback,
    );
  }

  static const _tagStyle = TextStyle(
    fontSize: 10,
    fontWeight: FontWeight.w800,
    letterSpacing: 0.3,
    color: Colors.white,
  );
}

class _Tag extends StatelessWidget {
  final Color color;
  final Widget child;
  const _Tag({required this.color, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(5)),
      child: child,
    );
  }
}

/// Poster grid used by search, the library and "See All" pages.
class MediaGrid extends StatelessWidget {
  final List<MediaItem> items;
  final EdgeInsets padding;
  final bool shrinkWrap;

  const MediaGrid({
    super.key,
    required this.items,
    this.padding = const EdgeInsets.all(16),
    this.shrinkWrap = false,
  });

  @override
  Widget build(BuildContext context) {
    final landscape = items.isNotEmpty && items.every((i) => i.isYouTube);
    final maxExtent = landscape ? 300.0 : (isWideLayout(context) ? 180.0 : 150.0);
    final caption = captionHeight(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 14.0;
        final available = constraints.maxWidth - padding.horizontal;
        final columns = ((available + spacing) / (maxExtent + spacing)).ceil().clamp(1, 20);
        final width = (available - spacing * (columns - 1)) / columns;
        final height = landscape ? width * 9 / 16 : width * 1.48;
        return GridView.builder(
          padding: padding,
          shrinkWrap: shrinkWrap,
          physics: shrinkWrap ? const NeverScrollableScrollPhysics() : null,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisExtent: height + caption,
            crossAxisSpacing: spacing,
            mainAxisSpacing: spacing,
          ),
          itemCount: items.length,
          itemBuilder: (context, index) => MediaCard(
            item: items[index],
            width: width,
            height: height,
            margin: EdgeInsets.zero,
          ),
        );
      },
    );
  }
}
