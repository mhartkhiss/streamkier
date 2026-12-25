import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/media_item.dart';
import '../../providers/media_provider.dart';
import '../../providers/settings_provider.dart';
import '../theme.dart';
import '../widgets/media_card.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => SearchScreenState();
}

class SearchScreenState extends State<SearchScreen> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  Timer? _debounce;
  late String _selectedFilter;

  @override
  void initState() {
    super.initState();
    _selectedFilter = context.read<SettingsProvider>().searchFilter;
  }

  void focusField() => _focusNode.requestFocus();

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onQueryChanged(String query) {
    setState(() {});
    _debounce?.cancel();
    if (query.trim().isEmpty) {
      context.read<MediaProvider>().clearSearch();
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) {
        context.read<MediaProvider>().search(query);
      }
    });
  }

  void _selectQuickTag(String tag) {
    _controller.text = tag;
    setState(() {});
    context.read<MediaProvider>().search(tag);
  }

  List<MediaItem> _filterResults(List<MediaItem> list) {
    if (_selectedFilter == 'all') return list;
    return list.where((item) => item.mediaType.name == _selectedFilter).toList();
  }

  @override
  Widget build(BuildContext context) {
    final media = context.watch<MediaProvider>();
    final hasQuery = _controller.text.trim().isNotEmpty;
    final filteredResults = _filterResults(media.searchResults);
    final hasHistory = media.recommended.isNotEmpty;
    final discoveryItems = hasHistory ? media.recommended : media.trending;

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('Explore & Search'),
      ),
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Search Input Field
            TextField(
              controller: _controller,
              focusNode: _focusNode,
              textInputAction: TextInputAction.search,
              onSubmitted: (query) {
                _debounce?.cancel();
                context.read<MediaProvider>().search(query);
              },
              style: const TextStyle(color: Colors.white, fontSize: 14.5),
              decoration: InputDecoration(
                hintText: 'Search movies, dramas, series, or anime…',
                prefixIcon: const Icon(Icons.search_rounded, color: AppTheme.textSecondary),
                suffixIcon: hasQuery
                    ? IconButton(
                        icon: const Icon(Icons.close_rounded, color: AppTheme.textSecondary),
                        onPressed: () {
                          _controller.clear();
                          setState(() {});
                          context.read<MediaProvider>().clearSearch();
                        },
                      )
                    : null,
              ),
              onChanged: _onQueryChanged,
            ),
            const SizedBox(height: 12),

            if (hasQuery) ...[
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  children: [
                    _buildFilterChip('All', 'all'),
                    const SizedBox(width: 8),
                    _buildFilterChip('Dramas', 'drama'),
                    const SizedBox(width: 8),
                    _buildFilterChip('Movies', 'movie'),
                    const SizedBox(width: 8),
                    _buildFilterChip('TV Shows', 'tv'),
                    const SizedBox(width: 8),
                    _buildFilterChip('Anime', 'anime'),
                  ],
                ),
              ),
            ],

            // Search Results or Discovery View
            Expanded(
              child: media.isSearching
                  ? const Center(
                      child: CircularProgressIndicator(color: AppTheme.primary),
                    )
                  : !hasQuery
                      ? _buildDiscoveryView(discoveryItems, media, hasHistory: hasHistory)
                      : filteredResults.isEmpty
                          ? Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.search_off_rounded,
                                    size: 56,
                                    color: AppTheme.textSecondary.withValues(alpha: 0.4),
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    'No matches found for "${_controller.text}"',
                                    style: const TextStyle(color: AppTheme.textSecondary),
                                  ),
                                  // The filter is remembered, so point out when it hides results.
                                  if (media.searchResults.isNotEmpty)
                                    TextButton(
                                      onPressed: () {
                                        setState(() => _selectedFilter = 'all');
                                        context.read<SettingsProvider>().setSearchFilter('all');
                                      },
                                      child: Text('Show all ${media.searchResults.length} results'),
                                    ),
                                ],
                              ),
                            )
                          : MediaGrid(
                              items: filteredResults,
                              padding: const EdgeInsets.only(bottom: 24),
                            ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDiscoveryView(
    List<MediaItem> discoveryItems,
    MediaProvider media, {
    required bool hasHistory,
  }) {
    final popular = media.trending.take(10).map((i) => i.title);
    return ListView(
      children: [
        const Text(
          'TRENDING NOW',
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.0,
            color: AppTheme.textSecondary,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: popular.map((tag) {
            return ActionChip(
              backgroundColor: AppTheme.surfaceLight,
              side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              avatar: const Icon(Icons.trending_up_rounded, size: 14, color: AppTheme.primary),
              label: Text(
                tag,
                style: const TextStyle(fontSize: 12, color: Colors.white),
              ),
              onPressed: () => _selectQuickTag(tag),
            );
          }).toList(),
        ),
        if (discoveryItems.isNotEmpty) ...[
          const SizedBox(height: 22),
          Text(
            hasHistory ? 'BECAUSE OF WHAT YOU WATCHED' : 'POPULAR RIGHT NOW',
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
              color: AppTheme.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          MediaGrid(
            items: discoveryItems,
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: 24),
          ),
        ],
      ],
    );
  }

  Widget _buildFilterChip(String label, String key) {
    final isSelected = _selectedFilter == key;
    final activeColor = key == 'all' ? AppTheme.primary : AppTheme.colorForMediaType(key);
    return ChoiceChip(
      selected: isSelected,
      showCheckmark: false,
      label: Text(label),
      labelStyle: TextStyle(
        fontSize: 13,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
        color: isSelected ? Colors.white : AppTheme.textSecondary,
      ),
      backgroundColor: AppTheme.surfaceLight,
      selectedColor: activeColor,
      side: BorderSide(color: isSelected ? activeColor : Colors.white10),
      shape: const StadiumBorder(),
      onSelected: (_) {
        setState(() => _selectedFilter = key);
        context.read<SettingsProvider>().setSearchFilter(key);
      },
    );
  }
}
