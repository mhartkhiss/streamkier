import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/media_item.dart';
import '../../providers/library_provider.dart';
import '../../providers/media_provider.dart';
import '../app_navigation.dart';
import '../theme.dart';
import '../widgets/continue_card.dart';
import '../widgets/media_card.dart';
import '../widgets/media_row.dart';

/// Leaves room for the first row of posters below the hero on short windows.
double heroHeight(BuildContext context) => isWideLayout(context)
    ? (MediaQuery.sizeOf(context).height * 0.56).clamp(340.0, 520.0)
    : 390;

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final PageController _heroPageController = PageController();
  int _currentHeroIndex = 0;

  @override
  void dispose() {
    _heroPageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = context.watch<MediaProvider>();
    final library = context.watch<LibraryProvider>();

    if (media.isLoading && media.trending.isEmpty) {
      return const _HomeSkeleton();
    }

    if (media.errorMessage != null && media.trending.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 48, color: AppTheme.primary),
            const SizedBox(height: 12),
            Text(media.errorMessage!, style: const TextStyle(color: Colors.white70)),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => media.fetchHomeContent(),
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    final featuredList = (media.filteredTrending.isNotEmpty
            ? media.filteredTrending
            : media.trending)
        .take(5)
        .toList();

    return RefreshIndicator(
      color: AppTheme.primary,
      backgroundColor: AppTheme.surface,
      onRefresh: () => media.fetchHomeContent(),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Hero Featured Carousel ────────────────────────────────
            if (featuredList.isNotEmpty)
              _buildFeaturedCarousel(context, featuredList, library),

            // ── Category Filters ──────────────────────────────────────
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
              child: Row(
                children: [
                  _buildCategoryChip(
                    context,
                    'All',
                    'all',
                    Icons.grid_view_rounded,
                    media.selectedCategory,
                  ),
                  const SizedBox(width: 8),
                  _buildCategoryChip(
                    context,
                    'Dramas',
                    'drama',
                    Icons.theater_comedy_rounded,
                    media.selectedCategory,
                  ),
                  const SizedBox(width: 8),
                  _buildCategoryChip(
                    context,
                    'Movies',
                    'movie',
                    Icons.local_movies_rounded,
                    media.selectedCategory,
                  ),
                  const SizedBox(width: 8),
                  _buildCategoryChip(
                    context,
                    'TV Shows',
                    'tv',
                    Icons.tv_rounded,
                    media.selectedCategory,
                  ),
                  const SizedBox(width: 8),
                  _buildCategoryChip(
                    context,
                    'Anime',
                    'anime',
                    Icons.auto_awesome_rounded,
                    media.selectedCategory,
                  ),
                ],
              ),
            ),

            // ── Continue Watching (History) ───────────────────────────
            if (library.history.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: AppTheme.secondary.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.history_rounded, color: AppTheme.secondary, size: 16),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Continue Watching',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Builder(
                builder: (context) {
                  final width = isWideLayout(context) ? 280.0 : 220.0;
                  return SizedBox(
                    height: width * 9 / 16 + math.max(52, captionHeight(context)),
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16.0),
                      itemCount: library.history.length,
                      itemBuilder: (_, index) =>
                          ContinueCard(entry: library.history[index], width: width),
                    ),
                  );
                },
              ),
            ],

            // ── Trending Section ──────────────────────────────────────
            MediaRow(
              title: 'Trending Today',
              items: media.filteredTrending,
              icon: Icons.trending_up_rounded,
              iconColor: AppTheme.primary,
            ),

            // ── Asian & K-Dramas ──────────────────────────────────────
            if (media.selectedCategory == 'all' || media.selectedCategory == 'drama')
              MediaRow(
                title: 'Asian & K-Dramas',
                items: media.asianDramas,
                icon: Icons.theater_comedy_rounded,
                iconColor: AppTheme.dramaColor,
              ),

            // ── AI-Generated Dramas (YouTube) ─────────────────────────
            if (media.selectedCategory == 'all' || media.selectedCategory == 'drama')
              MediaRow(
                title: 'AI-Generated Dramas',
                items: media.aiDramas,
                icon: Icons.smart_toy_rounded,
                iconColor: AppTheme.secondary,
              ),

            // ── Trending Dramas ───────────────────────────────────────
            if (media.selectedCategory == 'all' || media.selectedCategory == 'drama')
              MediaRow(
                title: 'Popular Drama Series',
                items: media.topDramas,
                icon: Icons.live_tv_rounded,
                iconColor: AppTheme.dramaColor,
              ),

            // ── Popular Movies ────────────────────────────────────────
            if (media.selectedCategory == 'all' || media.selectedCategory == 'movie')
              MediaRow(
                title: 'Popular Movies',
                items: media.popularMovies,
                icon: Icons.local_movies_rounded,
                iconColor: AppTheme.primary,
              ),

            // ── Popular TV Series ─────────────────────────────────────
            if (media.selectedCategory == 'all' || media.selectedCategory == 'tv')
              MediaRow(
                title: 'Popular TV Shows',
                items: media.popularTv,
                icon: Icons.tv_rounded,
                iconColor: AppTheme.secondary,
              ),

            // ── Top Anime ─────────────────────────────────────────────
            if (media.selectedCategory == 'all' || media.selectedCategory == 'anime') ...[
              MediaRow(
                title: 'Trending Anime',
                items: media.topAnime,
                icon: Icons.auto_awesome_rounded,
                iconColor: AppTheme.animeColor,
              ),
              MediaRow(
                title: 'All-Time Popular Anime',
                items: media.popularAnime,
                icon: Icons.whatshot_rounded,
                iconColor: AppTheme.animeColor,
              ),
              MediaRow(
                title: 'Top Rated Anime',
                items: media.topRatedAnime,
                icon: Icons.workspace_premium_rounded,
                iconColor: AppTheme.animeColor,
              ),
            ],

            const SizedBox(height: 36),
          ],
        ),
      ),
    );
  }

  Widget _buildFeaturedCarousel(
    BuildContext context,
    List<MediaItem> items,
    LibraryProvider library,
  ) {
    final safeIndex = _currentHeroIndex < items.length ? _currentHeroIndex : 0;

    return Column(
      children: [
        SizedBox(
          height: heroHeight(context),
          child: Stack(
            children: [
              PageView.builder(
                controller: _heroPageController,
                itemCount: items.length,
                onPageChanged: (idx) => setState(() => _currentHeroIndex = idx),
                itemBuilder: (context, index) {
                  return _buildFeaturedHeroItem(context, items[index], library);
                },
              ),
              if (isDesktopPlatform && isWideLayout(context) && items.length > 1) ...[
                _buildHeroArrow(Icons.chevron_left_rounded, 'Previous', safeIndex - 1, items.length),
                _buildHeroArrow(Icons.chevron_right_rounded, 'Next', safeIndex + 1, items.length),
              ],
            ],
          ),
        ),
        if (items.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 2),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(items.length, (i) {
                final isActive = i == safeIndex;
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: isActive ? 20 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: isActive ? AppTheme.primary : Colors.white24,
                    borderRadius: BorderRadius.circular(4),
                  ),
                );
              }),
            ),
          ),
      ],
    );
  }

  Widget _buildHeroArrow(IconData icon, String tooltip, int target, int count) {
    final isNext = tooltip == 'Next';
    return Align(
      alignment: isNext ? Alignment.centerRight : Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: IconButton(
          tooltip: tooltip,
          iconSize: 30,
          style: IconButton.styleFrom(backgroundColor: Colors.black.withValues(alpha: 0.45)),
          icon: Icon(icon, color: Colors.white),
          onPressed: () => _heroPageController.animateToPage(
            (target + count) % count,
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutCubic,
          ),
        ),
      ),
    );
  }

  Widget _buildFeaturedHeroItem(
    BuildContext context,
    MediaItem item,
    LibraryProvider library,
  ) {
    final isSaved = library.isInWatchlist(item);
    final badgeColor = AppTheme.colorForMediaType(item.mediaType.name);
    final isWide = isWideLayout(context);

    return GestureDetector(
      onTap: () => openMediaItem(context, item),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Container(
            color: AppTheme.surface,
            child: item.backdropUrl != null
                ? CachedNetworkImage(
                    imageUrl: item.backdropUrl!,
                    fit: BoxFit.cover,
                    memCacheWidth: isWide ? 1600 : 960,
                    alignment: const Alignment(0, -0.4),
                    fadeInDuration: const Duration(milliseconds: 150),
                    errorWidget: (_, _, _) => const SizedBox(),
                  )
                : null,
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  AppTheme.background.withValues(alpha: 0.25),
                  Colors.transparent,
                  AppTheme.background.withValues(alpha: 0.82),
                  AppTheme.background,
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0.0, 0.25, 0.72, 1.0],
              ),
            ),
          ),
          if (isWide)
            // Artwork is brightest on desktop, so shade the side the text sits on.
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [AppTheme.background.withValues(alpha: 0.85), Colors.transparent],
                  stops: const [0.0, 0.6],
                ),
              ),
            ),
          Positioned(
            left: isWide ? 72 : 20,
            right: isWide ? null : 20,
            width: isWide ? 560 : null,
            bottom: isWide ? 36 : 16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: badgeColor,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        item.mediaType.name.toUpperCase(),
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                    if (item.rating > 0) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(color: Colors.white12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.star_rounded, color: AppTheme.accent, size: 13),
                            const SizedBox(width: 3),
                            Text(
                              item.rating.toStringAsFixed(1),
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (item.year.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Text(
                        item.year,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.white70,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: isWide ? 38 : 26,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                    height: 1.15,
                  ),
                ),
                if (item.genres.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    item.genres.take(3).join('  •  '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                Text(
                  item.overview,
                  maxLines: isWide ? 3 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: isWide ? 14 : 12.5,
                    color: Colors.white70,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    ElevatedButton.icon(
                      icon: const Icon(Icons.play_arrow_rounded, size: 20),
                      label: const Text('Watch Now'),
                      onPressed: () => openMediaItem(context, item),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        backgroundColor: Colors.white.withValues(alpha: 0.08),
                        side: const BorderSide(color: Colors.white24),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      ),
                      icon: Icon(
                        isSaved ? Icons.bookmark_rounded : Icons.bookmark_add_outlined,
                        size: 18,
                        color: isSaved ? AppTheme.primary : Colors.white,
                      ),
                      label: Text(isSaved ? 'Saved' : 'Watchlist'),
                      onPressed: () => toggleWatchlistWithNotice(context, item),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryChip(
    BuildContext context,
    String label,
    String categoryKey,
    IconData icon,
    String activeCategory,
  ) {
    final isSelected = activeCategory == categoryKey;
    final activeColor = categoryKey == 'all'
        ? AppTheme.primary
        : AppTheme.colorForMediaType(categoryKey);

    return ChoiceChip(
      selected: isSelected,
      showCheckmark: false,
      avatar: Icon(icon, size: 16, color: isSelected ? Colors.white : AppTheme.textSecondary),
      label: Text(label),
      labelStyle: TextStyle(
        fontSize: 13,
        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
        color: isSelected ? Colors.white : AppTheme.textSecondary,
      ),
      backgroundColor: AppTheme.surfaceLight,
      selectedColor: activeColor,
      side: BorderSide(
        color: isSelected ? activeColor : Colors.white.withValues(alpha: 0.07),
      ),
      shape: const StadiumBorder(),
      onSelected: (_) {
        setState(() => _currentHeroIndex = 0);
        if (_heroPageController.hasClients) _heroPageController.jumpToPage(0);
        context.read<MediaProvider>().setCategory(categoryKey);
      },
    );
  }
}

/// Placeholder shapes shown while the first load is in progress.
class _HomeSkeleton extends StatelessWidget {
  const _HomeSkeleton();

  @override
  Widget build(BuildContext context) {
    final isWide = isWideLayout(context);
    Widget block(double width, double height) => Container(
          width: width,
          height: height,
          margin: const EdgeInsets.only(right: 12),
          decoration: BoxDecoration(
            color: AppTheme.surfaceLight,
            borderRadius: BorderRadius.circular(12),
          ),
        );

    return Semantics(
      label: 'Loading',
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(height: heroHeight(context), color: AppTheme.surface),
            const LinearProgressIndicator(minHeight: 2, color: AppTheme.primary),
            for (var row = 0; row < 3; row++)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 22, 0, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    block(170, 18),
                    const SizedBox(height: 14),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      physics: const NeverScrollableScrollPhysics(),
                      child: Row(
                        children: [
                          for (var i = 0; i < 12; i++)
                            block(isWide ? 154 : 132, isWide ? 228 : 195),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
