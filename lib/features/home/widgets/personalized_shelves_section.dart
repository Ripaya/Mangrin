import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/personalization/on_device_personalization_engine.dart';
import '../../../core/personalization/personalization_store_models.dart';
import '../../../core/theme/mangrin_theme.dart';
import '../../../core/utils/mangrin_snackbar.dart';
import '../../../data/repositories/library_repository.dart';
import '../../content/content_detail_screen.dart';
import '../../shell/widgets/mangrin_glass.dart';
import '../../shell/widgets/mangrin_image.dart';
import '../../shell/widgets/mangrin_motion.dart';

/// Renders cached personalized shelves produced by [OnDevicePersonalizationEngine]
/// with each item's short `"Why this"` reason label and a quick `"Not interested"`
/// dismiss action.
class PersonalizedShelvesSection extends StatefulWidget {
  const PersonalizedShelvesSection({
    super.key,
    required this.shelves,
    required this.library,
    required this.engine,
    this.enabled = true,
    this.incognito = false,
  });

  final List<RankedFeedShelf> shelves;
  final LibraryRepository library;
  final OnDevicePersonalizationEngine engine;
  final bool enabled;
  final bool incognito;

  @override
  State<PersonalizedShelvesSection> createState() =>
      _PersonalizedShelvesSectionState();
}

class _PersonalizedShelvesSectionState
    extends State<PersonalizedShelvesSection> {
  final Set<String> _recordedImpressions = {};

  void _recordShelfImpressions(List<RankedFeedItem> items) {
    if (!widget.enabled || widget.incognito) return;
    for (final item in items.take(4)) {
      if (_recordedImpressions.add(item.titleId)) {
        unawaited(
          widget.engine.recordImpression(
            item.toMediaItem(),
            enabled: widget.enabled,
            incognito: widget.incognito,
            library: widget.library,
          ),
        );
      }
    }
  }

  void _onTapItem(RankedFeedItem item) {
    final media = item.toMediaItem();
    unawaited(
      widget.engine.recordDetailTap(
        media,
        enabled: widget.enabled,
        incognito: widget.incognito,
        library: widget.library,
      ),
    );
    ContentDetailScreen.open(
      context,
      media: media,
      library: widget.library,
    );
  }

  Future<void> _onNotInterested(RankedFeedItem item) async {
    await widget.engine.recordNotInterested(
      item.toMediaItem(),
      enabled: widget.enabled,
      incognito: widget.incognito,
      library: widget.library,
    );
    if (!mounted) return;
    showMangrinSnackBar(
      context,
      'Hidden from recommendations',
      duration: const Duration(seconds: 2),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || widget.shelves.isEmpty) {
      return const SizedBox.shrink();
    }
    final colors = MangrinColors.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var sIdx = 0; sIdx < widget.shelves.length; sIdx++) ...[
          if (sIdx > 0) const SizedBox(height: 22),
          Builder(
            builder: (context) {
              final shelf = widget.shelves[sIdx];
              final items = shelf.items;
              if (items.isEmpty) return const SizedBox.shrink();
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _recordShelfImpressions(items);
              });
              return Column(
                key: ValueKey('pers_shelf_${shelf.shelfId}'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Text(
                      shelf.shelfTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: colors.onBackground,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 236,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 12),
                      itemBuilder: (context, index) {
                        final item = items[index];
                        return _PersonalizedShelfCard(
                          item: item,
                          colors: colors,
                          onTap: () => _onTapItem(item),
                          onDismiss: () => unawaited(_onNotInterested(item)),
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ],
    );
  }
}

class _PersonalizedShelfCard extends StatelessWidget {
  const _PersonalizedShelfCard({
    required this.item,
    required this.colors,
    required this.onTap,
    required this.onDismiss,
  });

  final RankedFeedItem item;
  final MangrinColors colors;
  final VoidCallback onTap;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      width: 146,
      child: MangrinPressScale(
        pressedScale: 0.96,
        child: MangrinGlassSurface(
          borderRadius: BorderRadius.circular(20),
          blurSigma: 0,
          tintColor: colors.surfaceElevated,
          tintOpacity: isDark ? 0.90 : 0.92,
          rimWidth: 0.0,
          shadows: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.05),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
          child: Material(
            type: MaterialType.transparency,
            borderRadius: BorderRadius.circular(20),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: 158,
                    width: double.infinity,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ClipRRect(
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(20),
                          ),
                          child: MangrinNetworkImage(
                            url: item.coverUrl,
                            fit: BoxFit.cover,
                            cacheWidth: 320,
                            fallbackColor: colors.surfaceControl,
                          ),
                        ),
                        Positioned(
                          top: 6,
                          right: 6,
                          child: Semantics(
                            button: true,
                            label: 'Not interested in ${item.title}',
                            child: Material(
                              color: Colors.black.withValues(alpha: 0.52),
                              shape: const CircleBorder(),
                              child: InkWell(
                                key: ValueKey('pers_dismiss_${item.titleId}'),
                                onTap: onDismiss,
                                customBorder: const CircleBorder(),
                                child: const SizedBox(
                                  width: 28,
                                  height: 28,
                                  child: Icon(
                                    Icons.close_rounded,
                                    size: 16,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.8,
                              fontWeight: FontWeight.w800,
                              color: colors.onBackground,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            item.reason,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.6,
                              height: 1.2,
                              fontWeight: FontWeight.w700,
                              color: colors.mutedInk,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
