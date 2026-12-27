import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/navigation/mangrin_page_route.dart';
import '../../../core/theme/mangrin_theme.dart';
import '../../../data/models/media_format.dart';
import '../../../data/models/media_item.dart';
import '../../../data/repositories/app_preferences_repository.dart';
import '../../../data/repositories/library_repository.dart';
import '../../content/content_detail_screen.dart';
import '../../content/media_collection_view.dart';
import '../../shell/widgets/header_search_controller.dart';
import '../../shell/widgets/mangrin_header.dart';
import '../../shell/widgets/mangrin_image.dart';
import '../../shell/widgets/mangrin_motion.dart';

/// Full Top 50 Rankings screen with morphed "Rankings" header, expandable search/
/// filter/sort, Top 3 showcase carousel, #4-#50 layout-aware list, and invisible
/// edge-hold quick-jump slider.
class RankingsScreen extends StatefulWidget {
  const RankingsScreen({
    super.key,
    required this.top50,
    required this.library,
    this.prefs,
  });

  final List<MediaItem> top50;
  final LibraryRepository library;
  final AppPreferencesRepository? prefs;

  static Future<void> open(
    BuildContext context, {
    required List<MediaItem> top50,
    required LibraryRepository library,
    AppPreferencesRepository? prefs,
  }) {
    return Navigator.of(context).push<void>(
      MangrinPageRoute<void>(
        builder: (_) => RankingsScreen(
          top50: top50,
          library: library,
          prefs: prefs,
        ),
      ),
    );
  }

  @override
  State<RankingsScreen> createState() => _RankingsScreenState();
}

class _RankingsScreenState extends State<RankingsScreen> {
  final _scrollController = ScrollController();
  late final HeaderSearchController _searchController;

  Timer? _holdTimer;
  bool _sliderActive = false;
  bool _sliderOnRight = true;
  int _sliderRank = 1;

  @override
  void initState() {
    super.initState();
    _searchController = HeaderSearchController(
      filterOptions: [
        'All',
        ...MediaFormat.values.map((f) => f.label),
      ],
      sortOptions: const ['Default', 'Rank', 'Score', 'Title'],
    );
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  List<({int rank, MediaItem item})> get _indexedItems {
    final q = _searchController.query.trim().toLowerCase();
    final filter = _searchController.activeFilter;
    final list = <({int rank, MediaItem item})>[];

    for (var i = 0; i < widget.top50.length; i++) {
      final item = widget.top50[i];
      if (filter != null &&
          filter != 'All' &&
          item.format.label.toLowerCase() != filter.toLowerCase()) {
        continue;
      }
      if (q.isEmpty ||
          item.title.toLowerCase().contains(q) ||
          (item.subtitle ?? '').toLowerCase().contains(q)) {
        list.add((rank: i + 1, item: item));
      }
    }

    switch (_searchController.activeSort) {
      case 'Score':
        list.sort(
          (a, b) =>
              (b.item.averageScore ?? 0).compareTo(a.item.averageScore ?? 0),
        );
        break;
      case 'Title':
        list.sort(
          (a, b) => a.item.title
              .toLowerCase()
              .compareTo(b.item.title.toLowerCase()),
        );
        break;
      case 'Rank':
      default:
        break;
    }

    return list;
  }

  double? _holdStartY;

  void _startEdgeHold(bool isRight, double dy, double screenHeight) {
    if (_indexedItems.isEmpty) return;
    _holdTimer?.cancel();
    _holdStartY = dy;
    _holdTimer = Timer(const Duration(milliseconds: 1200), () {
      if (!mounted || _indexedItems.isEmpty) return;
      HapticFeedback.mediumImpact();
      setState(() {
        _sliderActive = true;
        _sliderOnRight = isRight;
      });
      _updateSliderPosition(dy, screenHeight);
    });
  }

  void _updateSliderPosition(double dy, double screenHeight) {
    if (!_sliderActive) {
      if (_holdStartY != null && (dy - _holdStartY!).abs() > 10) {
        _holdTimer?.cancel();
        _holdStartY = null;
      }
      return;
    }
    if (!_scrollController.hasClients) return;
    final entriesCount = _indexedItems.length;
    if (entriesCount == 0) return;
    final mediaPad = MediaQuery.paddingOf(context);
    final topPad = mediaPad.top + 90;
    final bottomPad = 60.0 + mediaPad.bottom;
    final usable = (screenHeight - topPad - bottomPad).clamp(120.0, screenHeight);
    final fraction = ((dy - topPad) / usable).clamp(0.0, 1.0);
    final span = (entriesCount - 1).clamp(1, entriesCount);
    final targetRank = (1 + fraction * span).round().clamp(1, entriesCount);

    setState(() => _sliderRank = targetRank);

    final maxScroll = _scrollController.position.maxScrollExtent;
    _scrollController.jumpTo(fraction * maxScroll);
  }

  void _endEdgeHold() {
    _holdTimer?.cancel();
    _holdStartY = null;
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
    final mq = MediaQuery.of(context);
    final screenHeight = mq.size.height;
    final topEdgeOffset = mq.padding.top + 116;
    final bottomInset = mq.padding.bottom;

    return Scaffold(
      backgroundColor: colors.background,
      body: ListenableBuilder(
        listenable: Listenable.merge([_searchController, ?widget.prefs]),
        builder: (context, _) {
          final entries = _indexedItems;
          final isFiltering = _searchController.isActive;
          final top3 = isFiltering
              ? const <({int rank, MediaItem item})>[]
              : entries.take(3).toList();
          final rest = isFiltering ? entries : entries.skip(3).toList();
          final layout = widget.prefs?.preferredLayout ?? ContentViewLayout.list;

          return Stack(
            children: [
              CustomScrollView(
                controller: _scrollController,
                physics: _sliderActive
                    ? const NeverScrollableScrollPhysics()
                    : const BouncingScrollPhysics(),
                slivers: [
                  MangrinSliverHeader(
                    searchController: _searchController,
                    primaryPrefix: 'Rank',
                    contrastSuffix: 'ings',
                    underlineFromPrefix: 'Ran',
                    wordmarkKey: const ValueKey('rankings_wordmark'),
                    trailingActions: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.14),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Material(
                          color: colors.background.withValues(alpha: 0.94),
                          shape: const CircleBorder(),
                          child: InkWell(
                            onTap: () => Navigator.of(context).maybePop(),
                            customBorder: const CircleBorder(),
                            child: SizedBox(
                              width: MangrinSpecs.circleButtonSize,
                              height: MangrinSpecs.circleButtonSize,
                              child: Icon(
                                Icons.arrow_back_rounded,
                                size: 22,
                                color: colors.onBackground,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (top3.isNotEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 10, bottom: 18),
                        child: SizedBox(
                          height: 304,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            itemCount: top3.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 14),
                            itemBuilder: (context, index) {
                              final entry = top3[index];
                              final isFirst = entry.rank == 1;
                              return _Top3Card(
                                rank: entry.rank,
                                item: entry.item,
                                width: isFirst ? 210 : 168,
                                height: isFirst ? 296 : 244,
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
                  if (entries.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: Text(
                          'No matching rankings',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: colors.mutedInk,
                          ),
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        20,
                        4,
                        20,
                        24 + bottomInset,
                      ),
                      sliver: SliverToBoxAdapter(
                        child: MediaCollectionView(
                          items: rest.map((e) => e.item).toList(),
                          ranks: rest.map((e) => e.rank).toList(),
                          layout: layout,
                          gridColumns: widget.prefs?.gridColumns ?? 3,
                          onTapItem: (item) => ContentDetailScreen.open(
                            context,
                            media: item,
                            library: widget.library,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              Positioned(
                left: 0,
                top: topEdgeOffset,
                bottom: 40 + bottomInset,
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
              Positioned(
                right: 0,
                top: topEdgeOffset,
                bottom: 40 + bottomInset,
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
              if (_sliderActive)
                Positioned(
                  right: _sliderOnRight ? 14 : null,
                  left: _sliderOnRight ? null : 14,
                  top: mq.padding.top + 90,
                  bottom: 60 + bottomInset,
                  child: IgnorePointer(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!_sliderOnRight) ...[
                          _SliderTrack(
                            colors: colors,
                            rank: _sliderRank,
                            totalCount: entries.length,
                          ),
                          const SizedBox(width: 10),
                        ],
                        Container(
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
                            style: TextStyle(
                              color: colors.onPrimary,
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        if (_sliderOnRight) ...[
                          const SizedBox(width: 10),
                          _SliderTrack(
                            colors: colors,
                            rank: _sliderRank,
                            totalCount: entries.length,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _SliderTrack extends StatelessWidget {
  const _SliderTrack({
    required this.colors,
    required this.rank,
    required this.totalCount,
  });

  final MangrinColors colors;
  final int rank;
  final int totalCount;

  @override
  Widget build(BuildContext context) {
    final denom = (totalCount - 1).clamp(1, 999);
    final alignmentY = (((rank - 1) / denom).clamp(0.0, 1.0)) * 2 - 1;
    return Container(
      width: 6,
      decoration: BoxDecoration(
        color: colors.tertiary.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(999),
      ),
      alignment: Alignment(0, alignmentY),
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
      child: MangrinPressScale(
        pressedScale: 0.96,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: SizedBox(
            width: width,
            height: height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                MangrinNetworkImage(
                  url: item.coverUrl,
                  fit: BoxFit.cover,
                  cacheWidth: (width * 3).round(),
                  fallbackColor: colors.surfaceElevated,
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
                      style: TextStyle(
                        color: colors.onPrimary,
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
                Material(
                  type: MaterialType.transparency,
                  child: InkWell(onTap: onTap),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
