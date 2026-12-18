import 'dart:async';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../data/models/media_item.dart';
import '../../../data/repositories/library_repository.dart';
import '../../content/content_detail_screen.dart';
import '../../shell/widgets/mangrin_header.dart';

/// Full Top 50 Rankings screen with morphed "Rankings" header, in-ranking search,
/// Top 3 showcase carousel, #4-#50 list, and invisible edge-hold quick-jump slider.
class RankingsScreen extends StatefulWidget {
  const RankingsScreen({
    super.key,
    required this.top50,
    required this.library,
  });

  final List<MediaItem> top50;
  final LibraryRepository library;

  static Future<void> open(
    BuildContext context, {
    required List<MediaItem> top50,
    required LibraryRepository library,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => RankingsScreen(top50: top50, library: library),
      ),
    );
  }

  @override
  State<RankingsScreen> createState() => _RankingsScreenState();
}

class _RankingsScreenState extends State<RankingsScreen> {
  final _scrollController = ScrollController();
  String _searchQuery = '';

  // Invisible edge-hold slider state
  Timer? _holdTimer;
  bool _sliderActive = false;
  bool _sliderOnRight = true;
  int _sliderRank = 1;

  @override
  void dispose() {
    _holdTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  List<({int rank, MediaItem item})> get _indexedItems {
    final q = _searchQuery.trim().toLowerCase();
    final list = <({int rank, MediaItem item})>[];
    for (var i = 0; i < widget.top50.length; i++) {
      final item = widget.top50[i];
      if (q.isEmpty ||
          item.title.toLowerCase().contains(q) ||
          (item.subtitle ?? '').toLowerCase().contains(q)) {
        list.add((rank: i + 1, item: item));
      }
    }
    return list;
  }

  void _openRankingsSearch() {
    final colors = MangrinColors.of(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        final bottomInset = MediaQuery.of(context).viewInsets.bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 20 + bottomInset),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colors.background.withValues(alpha: 0.88),
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(
                    color: colors.tertiary.withValues(alpha: 0.30),
                  ),
                ),
                child: TextField(
                  autofocus: true,
                  onChanged: (val) => setState(() => _searchQuery = val),
                  controller: TextEditingController(text: _searchQuery)
                    ..selection = TextSelection.collapsed(
                      offset: _searchQuery.length,
                    ),
                  decoration: InputDecoration(
                    hintText: 'Search Top 50',
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      color: colors.primary,
                    ),
                    suffixIcon: IconButton(
                      onPressed: () {
                        setState(() => _searchQuery = '');
                        Navigator.of(context).pop();
                      },
                      icon: Icon(Icons.close_rounded, color: colors.tertiary),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _startEdgeHold(bool isRight, double dy, double screenHeight) {
    _holdTimer?.cancel();
    _holdTimer = Timer(const Duration(milliseconds: 1200), () {
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() {
        _sliderActive = true;
        _sliderOnRight = isRight;
      });
      _updateSliderPosition(dy, screenHeight);
    });
  }

  void _updateSliderPosition(double dy, double screenHeight) {
    if (!_sliderActive || !_scrollController.hasClients) return;
    final topPad = MediaQuery.paddingOf(context).top + 90;
    final bottomPad = 60.0;
    final usable = (screenHeight - topPad - bottomPad).clamp(120.0, 900.0);
    final fraction = ((dy - topPad) / usable).clamp(0.0, 1.0);
    final targetRank = (1 + fraction * 49).round().clamp(1, widget.top50.length);

    setState(() => _sliderRank = targetRank);

    final maxScroll = _scrollController.position.maxScrollExtent;
    _scrollController.jumpTo(fraction * maxScroll);
  }

  void _endEdgeHold() {
    _holdTimer?.cancel();
    if (_sliderActive) {
      setState(() => _sliderActive = false);
    }
  }

  String _rankMilestoneLabel(int rank) {
    if (rank <= 5) return 'Top 5';
    if (rank <= 10) return 'Top 10';
    if (rank <= 20) return 'Top 20';
    if (rank <= 30) return 'Top 30';
    if (rank <= 40) return 'Top 40';
    return 'Top 50';
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final screenHeight = MediaQuery.sizeOf(context).height;
    final entries = _indexedItems;
    final isFiltering = _searchQuery.trim().isNotEmpty;
    final top3 = isFiltering ? const <({int rank, MediaItem item})>[] : entries.take(3).toList();
    final rest = isFiltering ? entries : entries.skip(3).toList();

    return Scaffold(
      backgroundColor: colors.background,
      body: Stack(
        children: [
          CustomScrollView(
            controller: _scrollController,
            physics: const BouncingScrollPhysics(),
            slivers: [
              MangrinSliverHeader(
                primaryPrefix: 'Rank',
                contrastSuffix: 'ings',
                underlineFromPrefix: 'Ran',
                wordmarkKey: const ValueKey('rankings_wordmark'),
                onSearchTap: _openRankingsSearch,
              ),
              if (top3.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 10, bottom: 18),
                    child: SizedBox(
                      height: 264,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        itemCount: top3.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 14),
                        itemBuilder: (context, index) {
                          final entry = top3[index];
                          final isFirst = entry.rank == 1;
                          return _Top3Card(
                            rank: entry.rank,
                            item: entry.item,
                            width: isFirst ? 176 : 148,
                            height: isFirst ? 256 : 226,
                            onTap: () => ContentDetailScreen.open(
                              context,
                              media: entry.item,
                              library: widget.library,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
                sliver: SliverList.separated(
                  itemCount: rest.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final entry = rest[index];
                    return _RankListTile(
                      rank: entry.rank,
                      item: entry.item,
                      onTap: () => ContentDetailScreen.open(
                        context,
                        media: entry.item,
                        library: widget.library,
                      ),
                    );
                  },
                ),
              ),
            ],
          ),

          // Left invisible edge-hold sensor
          Positioned(
            left: 0,
            top: 120,
            bottom: 40,
            width: 26,
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (e) =>
                  _startEdgeHold(false, e.position.dy, screenHeight),
              onPointerMove: (e) =>
                  _updateSliderPosition(e.position.dy, screenHeight),
              onPointerUp: (_) => _endEdgeHold(),
              onPointerCancel: (_) => _endEdgeHold(),
            ),
          ),

          // Right invisible edge-hold sensor
          Positioned(
            right: 0,
            top: 120,
            bottom: 40,
            width: 26,
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (e) =>
                  _startEdgeHold(true, e.position.dy, screenHeight),
              onPointerMove: (e) =>
                  _updateSliderPosition(e.position.dy, screenHeight),
              onPointerUp: (_) => _endEdgeHold(),
              onPointerCancel: (_) => _endEdgeHold(),
            ),
          ),

          // Active edge slider overlay (visible only while held)
          if (_sliderActive)
            Positioned(
              right: _sliderOnRight ? 14 : null,
              left: _sliderOnRight ? null : 14,
              top: MediaQuery.paddingOf(context).top + 90,
              bottom: 60,
              child: IgnorePointer(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!_sliderOnRight) ...[
                      _SliderTrack(colors: colors, rank: _sliderRank),
                      const SizedBox(width: 10),
                    ],
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: colors.primary,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${_rankMilestoneLabel(_sliderRank)} • #$_sliderRank',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (_sliderOnRight) ...[
                      const SizedBox(width: 10),
                      _SliderTrack(colors: colors, rank: _sliderRank),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SliderTrack extends StatelessWidget {
  const _SliderTrack({required this.colors, required this.rank});

  final MangrinColors colors;
  final int rank;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 6,
      decoration: BoxDecoration(
        color: colors.tertiary.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(999),
      ),
      alignment: Alignment(0, ((rank - 1) / 49) * 2 - 1),
      child: Container(
        width: 6,
        height: 36,
        decoration: BoxDecoration(
          color: colors.primary,
          borderRadius: BorderRadius.circular(999),
        ),
      ),
    );
  }
}

class _Top3Card extends StatelessWidget {
  const _Top3Card({
    required this.rank,
    required this.item,
    required this.width,
    required this.height,
    required this.onTap,
  });

  final int rank;
  final MediaItem item;
  final double width;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return Align(
      alignment: Alignment.bottomCenter,
      child: GestureDetector(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: Container(
            width: width,
            height: height,
            color: colors.surfaceElevated,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (item.coverUrl != null && item.coverUrl!.isNotEmpty)
                  Image.network(
                    item.coverUrl!,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) =>
                        Container(color: colors.surfaceElevated),
                  ),
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.85),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  top: 10,
                  left: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: colors.primary,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '#$rank',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 12,
                  child: Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      height: 1.15,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RankListTile extends StatelessWidget {
  const _RankListTile({
    required this.rank,
    required this.item,
    required this.onTap,
  });

  final int rank;
  final MediaItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return Material(
      color: colors.surfaceElevated,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              SizedBox(
                width: 36,
                child: Text(
                  '$rank',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: colors.primary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  width: 52,
                  height: 72,
                  color: colors.background,
                  child: item.coverUrl != null && item.coverUrl!.isNotEmpty
                      ? Image.network(
                          item.coverUrl!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        )
                      : null,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: colors.onBackground,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                        item.format.label,
                        if (item.averageScore != null)
                          '★ ${item.averageScore!.toStringAsFixed(1)}',
                        if (item.totalChapters != null)
                          '${item.totalChapters} ch',
                      ].join('  •  '),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.tertiary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
