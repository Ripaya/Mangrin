import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../data/models/media_item.dart';
import '../../shell/mangrin_shell_scope.dart';
import '../../shell/widgets/brand_primitives.dart';
import '../../shell/widgets/mangrin_image.dart';
import 'trailer_banner_player.dart';

/// Feathered banner/poster backdrop with optional delayed trailer overlay,
/// separated so screens can keep the banner pinned during pull-to-refresh.
class ContentPinnedBanner extends StatelessWidget {
  const ContentPinnedBanner({
    super.key,
    required this.media,
    required this.hasBanner,
    required this.dominantColor,
    required this.topPad,
    this.trailerEnabled = false,
    this.externalScrollListenable,
  });

  final MediaItem media;
  final bool hasBanner;
  final Color dominantColor;
  final double topPad;
  final bool trailerEnabled;
  final Listenable? externalScrollListenable;

  static double bannerHeightFor(double topPad) => topPad + 245;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final bannerHeight = bannerHeightFor(topPad);

    return ClipRect(
      child: SizedBox(
        height: bannerHeight,
        width: double.infinity,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ShaderMask(
              shaderCallback: (rect) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0.0, 0.52, 0.88, 1.0],
                colors: [
                  Colors.white,
                  Colors.white,
                  Color(0x44FFFFFF),
                  Colors.transparent,
                ],
              ).createShader(rect),
              blendMode: BlendMode.dstIn,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  hasBanner
                      ? MangrinNetworkImage(
                          url: media.bannerUrl,
                          fit: BoxFit.cover,
                          fallbackColor: dominantColor,
                        )
                      : DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                dominantColor,
                                Color.lerp(
                                      dominantColor,
                                      colors.background,
                                      0.45,
                                    ) ??
                                    dominantColor,
                              ],
                            ),
                          ),
                        ),
                  Builder(
                    builder: (context) {
                      final prefs = MangrinShellScope.maybeOf(context)?.prefs;
                      if (prefs == null) {
                        return TrailerBannerOverlay(
                          media: media,
                          enabled: trailerEnabled,
                          externalScrollListenable: externalScrollListenable,
                        );
                      }
                      return ListenableBuilder(
                        listenable: prefs,
                        builder: (context, _) => TrailerBannerOverlay(
                          media: media,
                          enabled: trailerEnabled && prefs.showTrailers,
                          externalScrollListenable: externalScrollListenable,
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 88,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        dominantColor.withValues(alpha: 0.0),
                        colors.background.withValues(alpha: 0.72),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: topPad + 70,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.26),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Foreground cover art slot aligned to overlap the bottom of
/// [ContentPinnedBanner] inside the scrollable body.
class ContentHeroCover extends StatelessWidget {
  const ContentHeroCover({
    super.key,
    required this.media,
    required this.dominantColor,
    required this.topPad,
    this.customCoverPath,
  });

  final MediaItem media;
  final String? customCoverPath;
  final Color dominantColor;
  final double topPad;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final bannerHeight = ContentPinnedBanner.bannerHeightFor(topPad);

    return SizedBox(
      height: bannerHeight + 132,
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          Positioned(
            top: bannerHeight - 96,
            child: Container(
              width: 156,
              height: 226,
              padding: const EdgeInsets.all(2.5),
              decoration: BoxDecoration(
                color: colors.background,
                borderRadius: BorderRadius.circular(22),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.24),
                    blurRadius: 22,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(19.5),
                child: (customCoverPath != null &&
                        customCoverPath!.trim().isNotEmpty)
                    ? Image.file(
                        File(customCoverPath!),
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => MangrinNetworkImage(
                          url: media.coverUrl,
                          fit: BoxFit.cover,
                          fallbackColor: dominantColor.withValues(alpha: 0.35),
                        ),
                      )
                    : MangrinNetworkImage(
                        url: media.coverUrl,
                        fit: BoxFit.cover,
                        fallbackColor: dominantColor.withValues(alpha: 0.35),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Feathered banner/poster backdrop with optional delayed trailer overlay and
/// elevated cover art overlapping into the detail body.
class PosterAndCoverHero extends StatelessWidget {
  const PosterAndCoverHero({
    super.key,
    required this.media,
    required this.hasBanner,
    required this.dominantColor,
    required this.topPad,
    this.customCoverPath,
    this.trailerEnabled = false,
  });

  final MediaItem media;
  final String? customCoverPath;
  final bool hasBanner;
  final Color dominantColor;
  final double topPad;
  final bool trailerEnabled;

  @override
  Widget build(BuildContext context) {
    final bannerHeight = ContentPinnedBanner.bannerHeightFor(topPad);
    return SizedBox(
      height: bannerHeight + 132,
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: ContentPinnedBanner(
              media: media,
              hasBanner: hasBanner,
              dominantColor: dominantColor,
              topPad: topPad,
              trailerEnabled: trailerEnabled,
            ),
          ),
          ContentHeroCover(
            media: media,
            customCoverPath: customCoverPath,
            dominantColor: dominantColor,
            topPad: topPad,
          ),
        ],
      ),
    );
  }
}

/// Circular elevated back button overlaid on hero media and morph header.
class OpaqueBackButton extends StatelessWidget {
  const OpaqueBackButton({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return Material(
      color: colors.background,
      shape: const CircleBorder(),
      elevation: 2,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: SizedBox(
          width: MangrinSpecs.circleButtonSize,
          height: MangrinSpecs.circleButtonSize,
          child: Icon(
            Icons.arrow_back_rounded,
            size: 20,
            color: colors.onBackground,
          ),
        ),
      ),
    );
  }
}

/// Inverted-capsule header revealed once the hero title scrolls off screen.
class ContentMorphHeader extends StatelessWidget {
  const ContentMorphHeader({
    super.key,
    required this.title,
    required this.topPad,
    required this.onBack,
    this.active = true,
    this.rightInset = 20,
  });

  final String title;
  final double topPad;
  final VoidCallback onBack;
  final bool active;
  final double rightInset;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isDefaultTertiary =
        colors.tertiary.toARGB32() == MangrinColors.brandTertiary.toARGB32();
    final headerBg = isDefaultTertiary
        ? (isDark ? const Color(0xFF161614) : const Color(0xFFECEAE4))
        : colors.tertiary;
    final headerFg = isDefaultTertiary ? colors.onBackground : colors.onTertiary;
    const curveRadius = 24.0;
    return CustomPaint(
      painter: InvertedCapsulePainter(
        color: headerBg,
        curveRadius: curveRadius,
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16 + MangrinSpecs.circleButtonSize + 12,
          topPad + 10,
          rightInset,
          curveRadius + 10,
        ),
        child: SizedBox(
          height: MangrinSpecs.circleButtonSize,
          child: Align(
            alignment: Alignment.centerLeft,
            child: SlidingMarqueeTitle(
              title: title,
              active: active,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: headerFg,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Slides long titles across 4 times once visible, or 3 times on tap,
/// then settles back to normal truncated start view.
class SlidingMarqueeTitle extends StatefulWidget {
  const SlidingMarqueeTitle({
    super.key,
    required this.title,
    required this.style,
    this.active = true,
  });

  final String title;
  final TextStyle style;
  final bool active;

  @override
  State<SlidingMarqueeTitle> createState() => _SlidingMarqueeTitleState();
}

class _SlidingMarqueeTitleState extends State<SlidingMarqueeTitle> {
  final ScrollController _scrollController = ScrollController();
  bool _animating = false;
  bool _hasPlayed = false;

  @override
  void initState() {
    super.initState();
    if (widget.active) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeStartInitial());
    }
  }

  @override
  void didUpdateWidget(covariant SlidingMarqueeTitle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.title != widget.title) {
      _hasPlayed = false;
      if (_scrollController.hasClients) _scrollController.jumpTo(0);
    }
    if (widget.active && !_hasPlayed) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeStartInitial());
    }
  }

  void _maybeStartInitial() {
    if (!mounted || !widget.active || _hasPlayed) return;
    if (MediaQuery.disableAnimationsOf(context)) return;
    _hasPlayed = true;
    _playCycles(4);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _playCycles(int cycles) async {
    if (_animating || !mounted || !_scrollController.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) return;
    final maxExtent = _scrollController.position.maxScrollExtent;
    if (maxExtent <= 4) return;

    _animating = true;
    try {
      for (var i = 0; i < cycles; i++) {
        if (!mounted || !_scrollController.hasClients) break;
        await Future<void>.delayed(const Duration(milliseconds: 500));
        if (!mounted || !_scrollController.hasClients) break;
        await _scrollController.animateTo(
          maxExtent,
          duration: Duration(
            milliseconds: (maxExtent * 14).round().clamp(900, 3200),
          ),
          curve: Curves.easeInOut,
        );
        await Future<void>.delayed(const Duration(milliseconds: 450));
        if (!mounted || !_scrollController.hasClients) break;
        await _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 550),
          curve: Curves.easeOutCubic,
        );
      }
    } finally {
      _animating = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => _playCycles(3),
      child: ShaderMask(
        shaderCallback: (bounds) => const LinearGradient(
          colors: [Colors.white, Colors.white, Colors.transparent],
          stops: [0.0, 0.92, 1.0],
        ).createShader(bounds),
        blendMode: BlendMode.dstIn,
        child: SingleChildScrollView(
          controller: _scrollController,
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          child: Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Text(
              widget.title,
              maxLines: 1,
              softWrap: false,
              style: widget.style,
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact pill chip used for format, tracking status, genres, and tags.
class BadgeChip extends StatelessWidget {
  const BadgeChip({
    super.key,
    required this.label,
    required this.bg,
    required this.fg,
    this.icon,
    this.onTap,
  });

  final String label;
  final Color bg;
  final Color fg;
  final IconData? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final inner = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: onTap == null
          ? inner
          : InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(18),
              child: inner,
            ),
    );
  }
}

/// Rounded stat tile used for score, publishing status, chapter count, and dates.
class StatBox extends StatelessWidget {
  const StatBox({
    super.key,
    required this.label,
    required this.value,
    this.accent,
  });

  final String label;
  final String value;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: colors.surfaceElevated,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: colors.mutedInk,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: accent ?? colors.onBackground,
            ),
          ),
        ],
      ),
    );
  }
}
