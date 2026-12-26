import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/mangrin_theme.dart';

/// Resilient, smoothly animated network image with CDN-friendly headers,
/// memory-bounded decoding, and graceful fallback when offline or blocked.
class MangrinNetworkImage extends StatelessWidget {
  const MangrinNetworkImage({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
    this.cacheWidth,
    this.cacheHeight,
    this.fallbackColor,
    this.fallbackIcon = Icons.auto_stories_rounded,
    this.fallbackIconSize = 26,
  });

  final String? url;
  final BoxFit fit;
  final double? width;
  final double? height;
  final int? cacheWidth;
  final int? cacheHeight;
  final Color? fallbackColor;
  final IconData fallbackIcon;
  final double fallbackIconSize;

  static const Map<String, String> _headers = {
    'User-Agent': AppConstants.userAgent,
    'Accept': 'image/webp,image/png,image/jpeg,*/*;q=0.8',
  };

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final bg = fallbackColor ?? colors.surfaceElevated;
    final trimmed = url?.trim();

    if (trimmed == null || trimmed.isEmpty) {
      return _FallbackBox(
        width: width,
        height: height,
        color: bg,
        icon: fallbackIcon,
        iconSize: fallbackIconSize,
        iconColor: colors.tertiary.withValues(alpha: 0.65),
      );
    }

    final dpr = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 3.0);
    final effectiveCacheWidth = cacheWidth ??
        (width != null && width!.isFinite && width! > 0
            ? (width! * dpr).round().clamp(64, 960)
            : 420);
    // Avoid supplying both cacheWidth and cacheHeight simultaneously because
    // Flutter's ResizeImage defaults to ResizeImagePolicy.exact (stretches ratio).
    final effectiveCacheHeight =
        cacheWidth == null && width == null ? cacheHeight : null;

    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(color: bg),
        child: Image.network(
          trimmed,
          width: width,
          height: height,
          fit: fit,
          headers: _headers,
          cacheWidth: effectiveCacheWidth,
          cacheHeight: effectiveCacheHeight,
          gaplessPlayback: true,
          filterQuality: FilterQuality.low,
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
            if (wasSynchronouslyLoaded) return child;
            return AnimatedOpacity(
              opacity: frame == null ? 0.0 : 1.0,
              duration: const Duration(milliseconds: 140),
              curve: Curves.easeOutCubic,
              child: child,
            );
          },
          errorBuilder: (_, _, _) => _FallbackBox(
            width: width,
            height: height,
            color: bg,
            icon: fallbackIcon,
            iconSize: fallbackIconSize,
            iconColor: colors.tertiary.withValues(alpha: 0.65),
          ),
        ),
      ),
    );
  }
}

class _FallbackBox extends StatelessWidget {
  const _FallbackBox({
    required this.width,
    required this.height,
    required this.color,
    required this.icon,
    required this.iconSize,
    required this.iconColor,
  });

  final double? width;
  final double? height;
  final Color color;
  final IconData icon;
  final double iconSize;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      color: color,
      alignment: Alignment.center,
      child: Icon(icon, size: iconSize, color: iconColor),
    );
  }
}

/// Safe in-memory user avatar widget with gapless playback and fallback.
class MangrinAvatar extends StatelessWidget {
  const MangrinAvatar({
    super.key,
    required this.bytes,
    required this.size,
    this.fallbackIconSize,
  });

  final Uint8List? bytes;
  final double size;
  final double? fallbackIconSize;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final iconSize = fallbackIconSize ?? (size * 0.45);

    if (bytes == null || bytes!.isEmpty) {
      return Container(
        width: size,
        height: size,
        color: colors.surfaceElevated,
        alignment: Alignment.center,
        child: Icon(
          Icons.person_rounded,
          size: iconSize,
          color: colors.tertiary,
        ),
      );
    }

    final dpr = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 3.0);
    final avatarCacheWidth = (size * dpr).round().clamp(48, 512);
    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: FittedBox(
          fit: BoxFit.cover,
          clipBehavior: Clip.hardEdge,
          child: Image.memory(
            bytes!,
            cacheWidth: avatarCacheWidth,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, _, _) => Container(
              width: size,
              height: size,
              color: colors.surfaceElevated,
              alignment: Alignment.center,
              child: Icon(
                Icons.person_rounded,
                size: iconSize,
                color: colors.tertiary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
