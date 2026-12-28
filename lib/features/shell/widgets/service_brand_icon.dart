import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Official external services recognized across Mangrin.
enum ServiceBrand {
  anilist('AniList'),
  mal('MyAnimeList'),
  kitsu('Kitsu'),
  google('Google'),
  googleDrive('Google Drive'),
  github('GitHub'),
  mangadex('MangaDex'),
  mangaupdates('MangaUpdates'),
  webtoon('WEBTOON'),
  mangaPlus('MANGA Plus'),
  reddit('Reddit'),
  x('X'),
  discord('Discord'),
  wikipedia('Wikipedia');

  const ServiceBrand(this.label);

  final String label;

  /// Matches a service display name, source ID, or URL to its official [ServiceBrand].
  static ServiceBrand? tryParse({String? site, String? url}) {
    final s = (site ?? '').trim().toLowerCase();
    final u = (url ?? '').trim().toLowerCase();

    bool has(String needle) => s.contains(needle) || u.contains(needle);

    if (has('anilist')) return ServiceBrand.anilist;
    if (has('myanimelist') ||
        s == 'mal' ||
        s.startsWith('mal ') ||
        u.contains('myanimelist.net')) {
      return ServiceBrand.mal;
    }
    if (has('kitsu')) return ServiceBrand.kitsu;
    if (has('drive.google') || has('google drive')) {
      return ServiceBrand.googleDrive;
    }
    if (has('google')) return ServiceBrand.google;
    if (has('github')) return ServiceBrand.github;
    if (has('mangadex')) return ServiceBrand.mangadex;
    if (has('mangaupdates') || has('baka-updates') || s == 'mu') {
      return ServiceBrand.mangaupdates;
    }
    if (has('webtoon')) return ServiceBrand.webtoon;
    if (has('mangaplus') || has('manga plus') || has('shonenjumpplus')) {
      return ServiceBrand.mangaPlus;
    }
    if (has('reddit')) return ServiceBrand.reddit;
    if (has('twitter') ||
        s == 'x' ||
        u.contains('//x.com') ||
        u.contains('.x.com')) {
      return ServiceBrand.x;
    }
    if (has('discord')) return ServiceBrand.discord;
    if (has('wikipedia')) return ServiceBrand.wikipedia;
    return null;
  }
}

/// Offline-first vector brand icon widget rendering official logos and brand
/// colors for external services (AniList, MyAnimeList, Kitsu, Google, Google
/// Drive, GitHub, MangaDex, MangaUpdates, WEBTOON, MANGA Plus, Reddit, X,
/// Discord, Wikipedia) with zero network dependencies.
class ServiceBrandIcon extends StatelessWidget {
  const ServiceBrandIcon({
    super.key,
    required this.brand,
    this.size = 24,
    this.borderRadius,
  });

  final ServiceBrand brand;
  final double size;
  final double? borderRadius;

  /// Builds an official brand icon when [site] or [url] matches a known
  /// service, or `null` otherwise.
  static Widget? maybeForLink({
    String? site,
    String? url,
    double size = 18,
    double? borderRadius,
  }) {
    final brand = ServiceBrand.tryParse(site: site, url: url);
    if (brand == null) return null;
    return ServiceBrandIcon(
      brand: brand,
      size: size,
      borderRadius: borderRadius,
    );
  }

  /// Builds an official brand icon when recognized, falling back to [fallback]
  /// (defaulting to [Icons.open_in_new_rounded]).
  static Widget forLinkOrFallback({
    String? site,
    String? url,
    double size = 18,
    IconData fallback = Icons.open_in_new_rounded,
    Color? fallbackColor,
  }) {
    return maybeForLink(site: site, url: url, size: size) ??
        Icon(fallback, size: size, color: fallbackColor);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final radius = borderRadius ?? (size * 0.24);
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _ServiceBrandPainter(
          brand: brand,
          isDark: isDark,
          radius: radius,
        ),
      ),
    );
  }
}

class _ServiceBrandPainter extends CustomPainter {
  const _ServiceBrandPainter({
    required this.brand,
    required this.isDark,
    required this.radius,
  });

  final ServiceBrand brand;
  final bool isDark;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius));

    switch (brand) {
      case ServiceBrand.anilist:
        _paintAniList(canvas, rrect, w, h);
        break;
      case ServiceBrand.mal:
        _paintBadgeWordmark(
          canvas,
          rrect,
          w,
          h,
          bg: const Color(0xFF2E51A2),
          text: 'MAL',
          fontScale: 0.36,
          letterSpacing: -0.4,
        );
        break;
      case ServiceBrand.kitsu:
        _paintKitsu(canvas, rrect, w, h);
        break;
      case ServiceBrand.google:
        _paintGoogle(canvas, w, h);
        break;
      case ServiceBrand.googleDrive:
        _paintGoogleDrive(canvas, w, h);
        break;
      case ServiceBrand.github:
        _paintGitHub(canvas, w, h);
        break;
      case ServiceBrand.mangadex:
        _paintMangaDex(canvas, rrect, w, h);
        break;
      case ServiceBrand.mangaupdates:
        _paintBadgeWordmark(
          canvas,
          rrect,
          w,
          h,
          bg: const Color(0xFF4B7BB6),
          text: 'MU',
          fontScale: 0.43,
          letterSpacing: -0.3,
          accentDotColor: const Color(0xFFF7941D),
        );
        break;
      case ServiceBrand.webtoon:
        _paintWebtoon(canvas, w, h);
        break;
      case ServiceBrand.mangaPlus:
        _paintBadgeWordmark(
          canvas,
          rrect,
          w,
          h,
          bg: const Color(0xFFDC002C),
          text: 'M+',
          fontScale: 0.44,
          letterSpacing: -0.3,
        );
        break;
      case ServiceBrand.reddit:
        _paintReddit(canvas, w, h);
        break;
      case ServiceBrand.x:
        _paintX(canvas, rrect, w, h);
        break;
      case ServiceBrand.discord:
        _paintDiscord(canvas, rrect, w, h);
        break;
      case ServiceBrand.wikipedia:
        _paintBadgeWordmark(
          canvas,
          rrect,
          w,
          h,
          bg: isDark ? const Color(0xFF2B2B2E) : const Color(0xFFF2F2F2),
          fg: isDark ? Colors.white : const Color(0xFF1A1A1A),
          text: 'W',
          fontScale: 0.56,
          letterSpacing: 0,
        );
        break;
    }
  }

  /// AniList official mark: dark navy tile (`#191D26`), white slanted `A`,
  /// cyan `#02A9FF` `L`.
  void _paintAniList(Canvas canvas, RRect rrect, double w, double h) {
    canvas.drawRRect(rrect, Paint()..color = const Color(0xFF191D26));

    // White stylized 'A'
    final aPath = Path()
      ..moveTo(w * 0.34, h * 0.22)
      ..lineTo(w * 0.45, h * 0.22)
      ..lineTo(w * 0.60, h * 0.78)
      ..lineTo(w * 0.48, h * 0.78)
      ..lineTo(w * 0.45, h * 0.66)
      ..lineTo(w * 0.30, h * 0.66)
      ..lineTo(w * 0.26, h * 0.78)
      ..lineTo(w * 0.14, h * 0.78)
      ..close();
    final aCut = Path()
      ..moveTo(w * 0.39, h * 0.39)
      ..lineTo(w * 0.43, h * 0.56)
      ..lineTo(w * 0.33, h * 0.56)
      ..close();
    final aCombined = Path.combine(PathOperation.difference, aPath, aCut);
    canvas.drawPath(aCombined, Paint()..color = Colors.white);

    // Cyan 'L'
    final lPath = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.56, h * 0.22, w * 0.125, h * 0.56),
          Radius.circular(w * 0.03),
        ),
      )
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.56, h * 0.655, w * 0.30, h * 0.125),
          Radius.circular(w * 0.03),
        ),
      );
    canvas.drawPath(lPath, Paint()..color = const Color(0xFF02A9FF));
  }

  /// Kitsu official mark: warm coral-orange tile (`#F75239`) with stylized
  /// white fox head.
  void _paintKitsu(Canvas canvas, RRect rrect, double w, double h) {
    canvas.drawRRect(rrect, Paint()..color = const Color(0xFFF75239));

    final fox = Path()
      ..moveTo(w * 0.24, h * 0.22)
      ..lineTo(w * 0.40, h * 0.39)
      ..quadraticBezierTo(w * 0.50, h * 0.36, w * 0.60, h * 0.39)
      ..lineTo(w * 0.76, h * 0.22)
      ..lineTo(w * 0.79, h * 0.52)
      ..quadraticBezierTo(w * 0.79, h * 0.73, w * 0.50, h * 0.80)
      ..quadraticBezierTo(w * 0.21, h * 0.73, w * 0.21, h * 0.52)
      ..close();
    canvas.drawPath(fox, Paint()..color = Colors.white);

    // Subtle ear accents + eyes in brand coral.
    final accent = Paint()..color = const Color(0xFFF75239);
    final leftEar = Path()
      ..moveTo(w * 0.28, h * 0.32)
      ..lineTo(w * 0.37, h * 0.42)
      ..lineTo(w * 0.28, h * 0.46)
      ..close();
    final rightEar = Path()
      ..moveTo(w * 0.72, h * 0.32)
      ..lineTo(w * 0.63, h * 0.42)
      ..lineTo(w * 0.72, h * 0.46)
      ..close();
    canvas.drawPath(leftEar, accent);
    canvas.drawPath(rightEar, accent);
    canvas.drawCircle(Offset(w * 0.39, h * 0.57), w * 0.048, accent);
    canvas.drawCircle(Offset(w * 0.61, h * 0.57), w * 0.048, accent);
    canvas.drawCircle(Offset(w * 0.50, h * 0.66), w * 0.036, accent);
  }

  /// Official 4-color Google 'G'.
  void _paintGoogle(Canvas canvas, double w, double h) {
    final center = Offset(w / 2, h / 2);
    // Clean white circular backing so colors stay true on dark surfaces.
    canvas.drawCircle(
      center,
      w * 0.50,
      Paint()..color = isDark ? Colors.white : const Color(0xFFF6F6F6),
    );
    if (!isDark) {
      canvas.drawCircle(
        center,
        w * 0.49,
        Paint()
          ..color = const Color(0x18000000)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.6, w * 0.025),
      );
    }

    final stroke = w * 0.165;
    final arcRect = Rect.fromCircle(center: center, radius: w * 0.295);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;

    // Red top
    paint.color = const Color(0xFFEA4335);
    canvas.drawArc(arcRect, -math.pi * 0.80, math.pi * 0.58, false, paint);
    // Yellow left
    paint.color = const Color(0xFFFBBC05);
    canvas.drawArc(arcRect, math.pi * 0.78, math.pi * 0.44, false, paint);
    // Green bottom
    paint.color = const Color(0xFF34A853);
    canvas.drawArc(arcRect, math.pi * 0.18, math.pi * 0.62, false, paint);
    // Blue right
    paint.color = const Color(0xFF4285F4);
    canvas.drawArc(arcRect, -math.pi * 0.06, math.pi * 0.27, false, paint);

    // Blue horizontal crossbar
    final barPaint = Paint()..color = const Color(0xFF4285F4);
    canvas.drawRect(
      Rect.fromLTRB(w * 0.50, h * 0.425, w * 0.86, h * 0.575),
      barPaint,
    );
  }

  /// Official 3-color Google Drive triangle ribbon.
  void _paintGoogleDrive(Canvas canvas, double w, double h) {
    final bg = isDark ? const Color(0xFF23262B) : Colors.white;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & Size(w, h), Radius.circular(radius)),
      Paint()..color = bg,
    );

    // Left green ribbon
    final green = Path()
      ..moveTo(w * 0.36, h * 0.18)
      ..lineTo(w * 0.50, h * 0.42)
      ..lineTo(w * 0.26, h * 0.80)
      ..lineTo(w * 0.14, h * 0.60)
      ..close();
    canvas.drawPath(green, Paint()..color = const Color(0xFF0F9D58));

    // Right yellow ribbon
    final yellow = Path()
      ..moveTo(w * 0.36, h * 0.18)
      ..lineTo(w * 0.64, h * 0.18)
      ..lineTo(w * 0.86, h * 0.60)
      ..lineTo(w * 0.60, h * 0.60)
      ..close();
    canvas.drawPath(yellow, Paint()..color = const Color(0xFFFFBA00));

    // Bottom blue ribbon
    final blue = Path()
      ..moveTo(w * 0.38, h * 0.60)
      ..lineTo(w * 0.86, h * 0.60)
      ..lineTo(w * 0.74, h * 0.80)
      ..lineTo(w * 0.26, h * 0.80)
      ..close();
    canvas.drawPath(blue, Paint()..color = const Color(0xFF4285F4));
  }

  /// Official GitHub Octocat silhouette disc.
  void _paintGitHub(Canvas canvas, double w, double h) {
    final fg = isDark ? Colors.white : const Color(0xFF181717);
    final inner = isDark ? const Color(0xFF181717) : Colors.white;
    canvas.drawCircle(Offset(w / 2, h / 2), w * 0.48, Paint()..color = fg);

    // Minimalist Octocat negative cutout: head + ears + shoulders + neck.
    final cat = Path()
      // Left shoulder up to head
      ..moveTo(w * 0.36, h * 0.96)
      ..lineTo(w * 0.36, h * 0.77)
      ..quadraticBezierTo(w * 0.28, h * 0.77, w * 0.25, h * 0.71)
      ..quadraticBezierTo(w * 0.23, h * 0.67, w * 0.19, h * 0.64)
      ..quadraticBezierTo(w * 0.23, h * 0.63, w * 0.27, h * 0.68)
      ..quadraticBezierTo(w * 0.30, h * 0.73, w * 0.37, h * 0.71)
      ..quadraticBezierTo(w * 0.37, h * 0.66, w * 0.40, h * 0.63)
      // Head outline left
      ..cubicTo(w * 0.27, h * 0.62, w * 0.21, h * 0.56, w * 0.21, h * 0.43)
      ..quadraticBezierTo(w * 0.21, h * 0.35, w * 0.26, h * 0.30)
      // Left ear
      ..quadraticBezierTo(w * 0.25, h * 0.22, w * 0.28, h * 0.17)
      ..quadraticBezierTo(w * 0.35, h * 0.17, w * 0.41, h * 0.23)
      ..quadraticBezierTo(w * 0.50, h * 0.21, w * 0.59, h * 0.23)
      // Right ear
      ..quadraticBezierTo(w * 0.65, h * 0.17, w * 0.72, h * 0.17)
      ..quadraticBezierTo(w * 0.75, h * 0.22, w * 0.74, h * 0.30)
      // Head outline right
      ..quadraticBezierTo(w * 0.79, h * 0.35, w * 0.79, h * 0.43)
      ..cubicTo(w * 0.79, h * 0.56, w * 0.73, h * 0.62, w * 0.60, h * 0.63)
      // Right shoulder down
      ..quadraticBezierTo(w * 0.64, h * 0.67, w * 0.64, h * 0.74)
      ..lineTo(w * 0.64, h * 0.96)
      ..close();

    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: Offset(w / 2, h / 2), radius: w * 0.48)));
    canvas.drawPath(cat, Paint()..color = inner);
    canvas.restore();
  }

  /// MangaDex official orange geometric cat/fox emblem.
  void _paintMangaDex(Canvas canvas, RRect rrect, double w, double h) {
    canvas.drawRRect(rrect, Paint()..color = const Color(0xFFFF6740));
    final mark = Path()
      ..moveTo(w * 0.22, h * 0.28)
      ..lineTo(w * 0.40, h * 0.22)
      ..lineTo(w * 0.50, h * 0.34)
      ..lineTo(w * 0.60, h * 0.22)
      ..lineTo(w * 0.78, h * 0.28)
      ..lineTo(w * 0.74, h * 0.64)
      ..lineTo(w * 0.50, h * 0.82)
      ..lineTo(w * 0.26, h * 0.64)
      ..close();
    canvas.drawPath(mark, Paint()..color = Colors.white);
    final inner = Path()
      ..moveTo(w * 0.35, h * 0.46)
      ..lineTo(w * 0.50, h * 0.38)
      ..lineTo(w * 0.65, h * 0.46)
      ..lineTo(w * 0.50, h * 0.68)
      ..close();
    canvas.drawPath(inner, Paint()..color = const Color(0xFFFF6740));
  }

  /// WEBTOON official green speech bubble badge.
  void _paintWebtoon(Canvas canvas, double w, double h) {
    final bubble = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.04, h * 0.10, w * 0.92, h * 0.68),
          Radius.circular(w * 0.18),
        ),
      )
      ..moveTo(w * 0.56, h * 0.74)
      ..lineTo(w * 0.76, h * 0.74)
      ..lineTo(w * 0.52, h * 0.94)
      ..close();
    canvas.drawPath(bubble, Paint()..color = const Color(0xFF00D564));
    _drawCenteredText(
      canvas,
      text: 'WT',
      rect: Rect.fromLTWH(0, h * 0.09, w, h * 0.69),
      color: Colors.white,
      fontSize: w * 0.39,
      letterSpacing: -0.4,
    );
  }

  /// Reddit official orange circle + minimalist Snoo silhouette.
  void _paintReddit(Canvas canvas, double w, double h) {
    canvas.drawCircle(
      Offset(w / 2, h / 2),
      w * 0.49,
      Paint()..color = const Color(0xFFFF4500),
    );
    final white = Paint()..color = Colors.white;
    final whiteStroke = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.0, w * 0.055)
      ..strokeCap = StrokeCap.round;

    // Ears
    canvas.drawCircle(Offset(w * 0.25, h * 0.48), w * 0.075, white);
    canvas.drawCircle(Offset(w * 0.75, h * 0.48), w * 0.075, white);
    // Head oval
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.50, h * 0.56),
        width: w * 0.54,
        height: h * 0.38,
      ),
      white,
    );
    // Antenna
    canvas.drawLine(
      Offset(w * 0.50, h * 0.37),
      Offset(w * 0.57, h * 0.22),
      whiteStroke,
    );
    canvas.drawLine(
      Offset(w * 0.57, h * 0.22),
      Offset(w * 0.69, h * 0.26),
      whiteStroke,
    );
    canvas.drawCircle(Offset(w * 0.71, h * 0.26), w * 0.06, white);

    // Eyes & smile
    final orange = Paint()..color = const Color(0xFFFF4500);
    canvas.drawCircle(Offset(w * 0.40, h * 0.53), w * 0.048, orange);
    canvas.drawCircle(Offset(w * 0.60, h * 0.53), w * 0.048, orange);
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(w * 0.50, h * 0.59),
        width: w * 0.26,
        height: h * 0.14,
      ),
      math.pi * 0.15,
      math.pi * 0.70,
      false,
      Paint()
        ..color = const Color(0xFFFF4500)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.0, w * 0.045)
        ..strokeCap = StrokeCap.round,
    );
  }

  /// Official X (formerly Twitter) mark.
  void _paintX(Canvas canvas, RRect rrect, double w, double h) {
    final bg = isDark ? Colors.white : const Color(0xFF0A0A0A);
    final fg = isDark ? const Color(0xFF0A0A0A) : Colors.white;
    canvas.drawRRect(rrect, Paint()..color = bg);

    final mainDiag = Path()
      ..moveTo(w * 0.23, h * 0.22)
      ..lineTo(w * 0.36, h * 0.22)
      ..lineTo(w * 0.77, h * 0.78)
      ..lineTo(w * 0.64, h * 0.78)
      ..close();
    canvas.drawPath(mainDiag, Paint()..color = fg);

    final crossStroke = Paint()
      ..color = fg
      ..strokeWidth = w * 0.085
      ..strokeCap = StrokeCap.butt;
    canvas.drawLine(
      Offset(w * 0.73, h * 0.22),
      Offset(w * 0.26, h * 0.78),
      crossStroke,
    );
  }

  /// Discord official Blurple rounded tile + white Clyde silhouette.
  void _paintDiscord(Canvas canvas, RRect rrect, double w, double h) {
    canvas.drawRRect(rrect, Paint()..color = const Color(0xFF5865F2));
    final body = Path()
      ..moveTo(w * 0.30, h * 0.30)
      ..quadraticBezierTo(w * 0.39, h * 0.27, w * 0.44, h * 0.31)
      ..quadraticBezierTo(w * 0.50, h * 0.29, w * 0.56, h * 0.31)
      ..quadraticBezierTo(w * 0.61, h * 0.27, w * 0.70, h * 0.30)
      ..quadraticBezierTo(w * 0.82, h * 0.45, w * 0.82, h * 0.67)
      ..quadraticBezierTo(w * 0.73, h * 0.74, w * 0.63, h * 0.74)
      ..lineTo(w * 0.58, h * 0.67)
      ..quadraticBezierTo(w * 0.50, h * 0.70, w * 0.42, h * 0.67)
      ..lineTo(w * 0.37, h * 0.74)
      ..quadraticBezierTo(w * 0.27, h * 0.74, w * 0.18, h * 0.67)
      ..quadraticBezierTo(w * 0.18, h * 0.45, w * 0.30, h * 0.30)
      ..close();
    canvas.drawPath(body, Paint()..color = Colors.white);
    final blurple = Paint()..color = const Color(0xFF5865F2);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.39, h * 0.52),
        width: w * 0.12,
        height: h * 0.15,
      ),
      blurple,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.61, h * 0.52),
        width: w * 0.12,
        height: h * 0.15,
      ),
      blurple,
    );
  }

  void _paintBadgeWordmark(
    Canvas canvas,
    RRect rrect,
    double w,
    double h, {
    required Color bg,
    Color fg = Colors.white,
    required String text,
    required double fontScale,
    required double letterSpacing,
    Color? accentDotColor,
  }) {
    canvas.drawRRect(rrect, Paint()..color = bg);
    _drawCenteredText(
      canvas,
      text: text,
      rect: Offset.zero & Size(w, h),
      color: fg,
      fontSize: w * fontScale,
      letterSpacing: letterSpacing,
    );
    if (accentDotColor != null) {
      canvas.drawCircle(
        Offset(w * 0.78, h * 0.22),
        w * 0.11,
        Paint()..color = accentDotColor,
      );
    }
  }

  void _drawCenteredText(
    Canvas canvas, {
    required String text,
    required Rect rect,
    required Color color,
    required double fontSize,
    required double letterSpacing,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: FontWeight.w900,
          letterSpacing: letterSpacing,
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final dx = rect.left + (rect.width - tp.width) / 2;
    final dy = rect.top + (rect.height - tp.height) / 2;
    tp.paint(canvas, Offset(dx, dy));
  }

  @override
  bool shouldRepaint(covariant _ServiceBrandPainter oldDelegate) {
    return oldDelegate.brand != brand ||
        oldDelegate.isDark != isDark ||
        oldDelegate.radius != radius;
  }
}
