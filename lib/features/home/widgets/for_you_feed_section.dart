import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../data/models/media_item.dart';
import '../../../data/repositories/app_preferences_repository.dart';
import '../../../data/repositories/library_repository.dart';
import '../../content/content_detail_screen.dart';
import '../../content/media_collection_view.dart';

/// Two-layer horizontal recommendation section placed directly below the
/// squircle Updates & News strip:
/// - Upper layer: favorable picks aligned with what the user reads & likes.
/// - Lower layer: neutral, untried picks exploring beyond usual reads while
///   avoiding disliked tags.
///
/// Renders standard Mangrin items matching the user's Settings layout
/// (`list`, `cards`, `grid`, `compactGrid`, `coverOnlyGrid`) with no reason
/// labels, unlimited horizontal pagination, and a compact top-right refresh button.
class ForYouFeedSection extends StatefulWidget {
  const ForYouFeedSection({
    super.key,
    required this.title,
    required this.upperItems,
    required this.lowerItems,
    required this.layout,
    required this.library,
    required this.onRefresh,
    required this.onLoadMoreUpper,
    required this.onLoadMoreLower,
    this.onTapItem,
    this.refreshing = false,
    this.loadingMoreUpper = false,
    this.loadingMoreLower = false,
    this.refreshSeed = 0,
  });

  final String title;
  final List<MediaItem> upperItems;
  final List<MediaItem> lowerItems;
  final ContentViewLayout layout;
  final LibraryRepository library;
  final VoidCallback onRefresh;
  final VoidCallback onLoadMoreUpper;
  final VoidCallback onLoadMoreLower;
  final ValueChanged<MediaItem>? onTapItem;
  final bool refreshing;
  final bool loadingMoreUpper;
  final bool loadingMoreLower;
  final int refreshSeed;

  @override
  State<ForYouFeedSection> createState() => _ForYouFeedSectionState();
}

class _ForYouFeedSectionState extends State<ForYouFeedSection> {
  final ScrollController _upperCtrl = ScrollController();
  final ScrollController _lowerCtrl = ScrollController();

  @override
  void initState() {
    super.initState();
    _upperCtrl.addListener(_onUpperScroll);
    _lowerCtrl.addListener(_onLowerScroll);
  }

  @override
  void didUpdateWidget(covariant ForYouFeedSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshSeed != widget.refreshSeed) {
      if (_upperCtrl.hasClients && _upperCtrl.offset > 0) {
        unawaited(
          _upperCtrl.animateTo(
            0,
            duration: MangrinSpecs.fastAnim,
            curve: Curves.easeOutCubic,
          ),
        );
      }
      if (_lowerCtrl.hasClients && _lowerCtrl.offset > 0) {
        unawaited(
          _lowerCtrl.animateTo(
            0,
            duration: MangrinSpecs.fastAnim,
            curve: Curves.easeOutCubic,
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _upperCtrl.removeListener(_onUpperScroll);
    _lowerCtrl.removeListener(_onLowerScroll);
    _upperCtrl.dispose();
    _lowerCtrl.dispose();
    super.dispose();
  }

  void _onUpperScroll() {
    if (!_upperCtrl.hasClients) return;
    final pos = _upperCtrl.position;
    if (pos.maxScrollExtent - pos.pixels < 420) {
      widget.onLoadMoreUpper();
    }
  }

  void _onLowerScroll() {
    if (!_lowerCtrl.hasClients) return;
    final pos = _lowerCtrl.position;
    if (pos.maxScrollExtent - pos.pixels < 420) {
      widget.onLoadMoreLower();
    }
  }

  void _handleTap(MediaItem item) {
    widget.onTapItem?.call(item);
    ContentDetailScreen.open(
      context,
      media: item,
      library: widget.library,
    );
  }

  Widget _buildLayer({
    required Key listKey,
    required ScrollController controller,
    required List<MediaItem> items,
    required bool loadingMore,
    required MangrinColors colors,
  }) {
    if (items.isEmpty) return const SizedBox.shrink();
    final rowHeight = HorizontalMediaCard.heightFor(widget.layout);
    final gap = widget.layout == ContentViewLayout.compactGrid ? 8.0 : 12.0;

    return SizedBox(
      height: rowHeight,
      child: ListView.separated(
        key: listKey,
        controller: controller,
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: items.length + (loadingMore ? 1 : 0),
        separatorBuilder: (_, _) => SizedBox(width: gap),
        itemBuilder: (context, index) {
          if (index >= items.length) {
            return SizedBox(
              width: 44,
              height: rowHeight,
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: colors.primary,
                  ),
                ),
              ),
            );
          }
          final item = items[index];
          return HorizontalMediaCard(
            item: item,
            layout: widget.layout,
            onTap: () => _handleTap(item),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.upperItems.isEmpty && widget.lowerItems.isEmpty) {
      return const SizedBox.shrink();
    }
    final colors = MangrinColors.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 14, 10),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.title,
                  key: const ValueKey('for_you_section_title'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: colors.onBackground,
                  ),
                ),
              ),
              Semantics(
                button: true,
                label: 'Refresh suggestions',
                child: Material(
                  color: Colors.transparent,
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: const ValueKey('for_you_refresh_btn'),
                    onTap: widget.refreshing ? null : widget.onRefresh,
                    customBorder: const CircleBorder(),
                    child: SizedBox(
                      width: 34,
                      height: 34,
                      child: AnimatedRotation(
                        turns: widget.refreshing ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 520),
                        curve: Curves.easeOutCubic,
                        child: Icon(
                          Icons.refresh_rounded,
                          size: 20,
                          color: widget.refreshing
                              ? colors.primary
                              : colors.mutedInk,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        _buildLayer(
          listKey: const ValueKey('for_you_upper_list'),
          controller: _upperCtrl,
          items: widget.upperItems,
          loadingMore: widget.loadingMoreUpper,
          colors: colors,
        ),
        if (widget.upperItems.isNotEmpty && widget.lowerItems.isNotEmpty)
          const SizedBox(height: 12),
        _buildLayer(
          listKey: const ValueKey('for_you_lower_list'),
          controller: _lowerCtrl,
          items: widget.lowerItems,
          loadingMore: widget.loadingMoreLower,
          colors: colors,
        ),
      ],
    );
  }
}
