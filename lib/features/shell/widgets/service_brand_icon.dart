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

/// Offline-first vector brand icon widget rendering exact official SVG path
/// geometries and brand colors (AniList, MyAnimeList, Kitsu, Google, Google
/// Drive, GitHub, MangaDex, MangaUpdates, WEBTOON, MANGA Plus, Reddit, X,
/// Discord, Wikipedia) with zero network or third-party package dependencies.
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

  /// Exposes cached SVG path parsing for unit verification.
  @visibleForTesting
  static Path parseSvgPath(
    String d, {
    PathFillType fillType = PathFillType.nonZero,
  }) => _BrandPaths._get(d, fillType: fillType);

  /// Exposes all built-in official SVG paths for unit verification.
  @visibleForTesting
  static Map<String, String> get debugSvgPaths => const {
    'anilistL': _BrandPaths.anilistL,
    'anilistA': _BrandPaths.anilistA,
    'malWordmark': _BrandPaths.malWordmark,
    'kitsuFox': _BrandPaths.kitsuFox,
    'googleBlue': _BrandPaths.googleBlue,
    'googleGreen': _BrandPaths.googleGreen,
    'googleYellow': _BrandPaths.googleYellow,
    'googleRed': _BrandPaths.googleRed,
    'driveYellow': _BrandPaths.driveYellow,
    'driveGreen': _BrandPaths.driveGreen,
    'driveBlue': _BrandPaths.driveBlue,
    'github': _BrandPaths.github,
    'mdDark': _BrandPaths.mdDark,
    'mdBaseOrange': _BrandPaths.mdBaseOrange,
    'mdWhite': _BrandPaths.mdWhite,
    'mdFaceOrange': _BrandPaths.mdFaceOrange,
    'mdHairWhite': _BrandPaths.mdHairWhite,
    'mdBlush': _BrandPaths.mdBlush,
    'webtoon': _BrandPaths.webtoon,
    'reddit': _BrandPaths.reddit,
    'x': _BrandPaths.x,
    'discord': _BrandPaths.discord,
    'wikipedia': _BrandPaths.wikipedia,
  };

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

/// Official vector SVG `d` path definitions from Simple Icons & official brand
/// favicons, parsed once and cached in memory.
class _BrandPaths {
  const _BrandPaths._();

  static final Map<String, Path> _cache = {};

  static Path _get(String d, {PathFillType fillType = PathFillType.nonZero}) {
    final key = '${fillType.index}:$d';
    return _cache.putIfAbsent(key, () {
      final path = _SvgPathParser.parse(d);
      path.fillType = fillType;
      return path;
    });
  }

  // AniList (Simple Icons, 24x24) — split into cyan 'L' and white 'A' with cutout.
  static const String anilistL =
      'M24 17.53v2.421c0 .71-.391 1.101-1.1 1.101h-5l-.057-.165L11.84 3.736c.106-.502.46-.788 1.053-.788h2.422c.71 0 1.1.391 1.1 1.1v12.38H22.9c.71 0 1.1.392 1.1 1.101z';
  static const String anilistA =
      'M11.034 2.947l6.337 18.104h-4.918l-1.052-3.131H6.019l-1.077 3.131H0L6.361 2.948h4.673zm-.66 10.96-1.69-5.014-1.541 5.015h3.23z';

  // MyAnimeList (Simple Icons, 24x24)
  static const String malWordmark =
      'M14.921 6.479c-.82 0-3.683 0-4.947 3.156-.662 1.652-.986 4.812.876 7.886l1.934-1.41s-.767-1.095-1.083-3.191h2.897l.022 3.19h2.604V8.835h-2.581v2.043l-2.46-.023s.413-2.408 2.877-2.336h2.454l-.572-2.04ZM0 6.528v9.624h2.348v-5.84l2.031 2.664 2.047-2.652v5.828h2.336V6.528H6.437L4.368 9.474 2.31 6.528Zm18.447.022v9.583h5.022L24 14.09h-3.232V6.55Z';

  // Kitsu (Simple Icons, 24x24)
  static const String kitsuFox =
      'M1.429 5.441a12.478 12.478 0 0 0 1.916 2.056c.011.011.022.011.022.022.452.387 1.313.947 1.937 1.173 0 0 3.886 1.496 4.091 1.582a1.4 1.4 0 0 0 .237.075.694.694 0 0 0 .808-.549c.011-.065.022-.172.022-.248V5.161c.011-.667-.205-1.679-.398-2.239 0-.011-.011-.022-.011-.032A11.979 11.979 0 0 0 8.824.36L8.781.285a.697.697 0 0 0-.958-.162c-.054.032-.086.075-.129.119L7.608.36a4.743 4.743 0 0 0-.786 3.412 8.212 8.212 0 0 0-.775.463c-.043.032-.42.291-.71.56A4.803 4.803 0 0 0 1.87 4.3c-.043.011-.097.021-.14.032-.054.022-.107.043-.151.076a.702.702 0 0 0-.193.958l.043.075zM8.222 1.07c.366.614.678 1.249.925 1.917-.495.086-.98.215-1.453.388a3.918 3.918 0 0 1 .528-2.305zM4.658 5.463a7.467 7.467 0 0 0-.893 1.216 11.68 11.68 0 0 1-1.453-1.55 3.825 3.825 0 0 1 2.346.334zm13.048-.302a7.673 7.673 0 0 0-2.347-.474 7.583 7.583 0 0 0-3.811.818l-.215.108v3.918c0 .054 0 .258-.032.431a1.535 1.535 0 0 1-.646.98 1.545 1.545 0 0 1-1.152.247 2.618 2.618 0 0 1-.409-.118 747.6 747.6 0 0 1-3.402-1.313 8.9 8.9 0 0 0-.323-.129 30.597 30.597 0 0 0-3.822 3.832l-.075.086a.698.698 0 0 0 .538 1.098.676.676 0 0 0 .42-.118c.011-.011.022-.022.043-.032 1.313-.947 2.756-1.712 4.284-2.325a.7.7 0 0 1 .818.13.704.704 0 0 1 .054.915l-.237.388a20.277 20.277 0 0 0-1.97 4.306l-.032.129a.646.646 0 0 0 .108.538.713.713 0 0 0 .549.301.657.657 0 0 0 .42-.118c.054-.043.108-.086.151-.14l.043-.065a18.95 18.95 0 0 1 1.765-2.153 20.156 20.156 0 0 1 10.797-6.018c.032-.011.065-.011.097-.011.237.011.42.215.409.452a.424.424 0 0 1-.344.398c-3.908.829-10.948 5.469-8.483 12.208.043.108.075.172.129.269a.71.71 0 0 0 .538.301.742.742 0 0 0 .657-.398c.398-.754 1.152-1.593 3.326-2.497 6.061-2.508 7.062-6.093 7.17-8.364v-.129a7.716 7.716 0 0 0-5.016-7.451zm-6.083 17.762c-.56-1.669-.506-3.283.151-4.823 1.26 2.035 3.456 2.207 3.456 2.207-2.25.937-3.133 1.863-3.607 2.616z';

  // Official Google 'G' (viewBox 256x262)
  static const String googleBlue =
      'M255.878,133.451 C255.878,122.717 255.007,114.884 253.122,106.761 L130.55,106.761 L130.55,155.209 L202.497,155.209 C201.047,167.249 193.214,185.381 175.807,197.565 L175.563,199.187 L214.318,229.21 L217.003,229.478 C241.662,206.704 255.878,173.196 255.878,133.451';
  static const String googleGreen =
      'M130.55,261.1 C165.798,261.1 195.389,249.495 217.003,229.478 L175.807,197.565 C164.783,205.253 149.987,210.62 130.55,210.62 C96.027,210.62 66.726,187.847 56.281,156.37 L54.75,156.5 L14.452,187.687 L13.925,189.152 C35.393,231.798 79.49,261.1 130.55,261.1';
  static const String googleYellow =
      'M56.281,156.37 C53.525,148.247 51.93,139.543 51.93,130.55 C51.93,121.556 53.525,112.853 56.136,104.73 L56.063,103 L15.26,71.312 L13.925,71.947 C5.077,89.644 0,109.517 0,130.55 C0,151.583 5.077,171.455 13.925,189.152 L56.281,156.37';
  static const String googleRed =
      'M130.55,50.479 C155.064,50.479 171.6,61.068 181.029,69.917 L217.873,33.943 C195.245,12.91 165.798,0 130.55,0 C79.49,0 35.393,29.301 13.925,71.947 L56.136,104.73 C66.726,73.253 96.027,50.479 130.55,50.479';

  // Google Drive (Simple Icons, 24x24 — 3 ribbons)
  static const String driveYellow =
      'M12.01 1.485c-2.082 0-3.754.02-3.743.047.01.02 1.708 3.001 3.774 6.62l3.76 6.574h3.76c2.081 0 3.753-.02 3.742-.047-.005-.02-1.708-3.001-3.775-6.62l-3.76-6.574z';
  static const String driveGreen =
      'M7.25 3.215a789.828 789.861 0 0 0-3.63 6.319L0 15.868l1.89 3.298 1.885 3.297 3.62-6.335 3.618-6.33-1.88-3.287C8.1 4.704 7.255 3.22 7.25 3.214z';
  static const String driveBlue =
      'M9.509 15.868l-.203.348c-.114.198-.96 1.672-1.88 3.287a423.93 423.948 0 0 1-1.698 2.97c-.01.026 3.24.042 7.222.042h7.244l1.796-3.157c.992-1.734 1.85-3.23 1.906-3.323l.104-.167h-7.249z';

  // GitHub (Simple Icons, 24x24)
  static const String github =
      'M12 .297c-6.63 0-12 5.373-12 12 0 5.303 3.438 9.8 8.205 11.385.6.113.82-.258.82-.577 0-.285-.01-1.04-.015-2.04-3.338.724-4.042-1.61-4.042-1.61C4.422 18.07 3.633 17.7 3.633 17.7c-1.087-.744.084-.729.084-.729 1.205.084 1.838 1.236 1.838 1.236 1.07 1.835 2.809 1.305 3.495.998.108-.776.417-1.305.76-1.605-2.665-.3-5.466-1.332-5.466-5.93 0-1.31.465-2.38 1.235-3.22-.135-.303-.54-1.523.105-3.176 0 0 1.005-.322 3.3 1.23.96-.267 1.98-.399 3-.405 1.02.006 2.04.138 3 .405 2.28-1.552 3.285-1.23 3.285-1.23.645 1.653.24 2.873.12 3.176.765.84 1.23 1.91 1.23 3.22 0 4.61-2.805 5.625-5.475 5.92.42.36.81 1.096.81 2.22 0 1.606-.015 2.896-.015 3.286 0 .315.21.69.825.57C20.565 22.092 24 17.592 24 12.297c0-6.627-5.373-12-12-12';

  // MangaDex official favicon (viewBox 48x48)
  static const String mdDark =
      'M42.517 39.253A23.9 23.9 0 0 0 48 23.984c0-13.254-10.746-24-24-24s-24 10.746-24 24a23.9 23.9 0 0 0 5.483 15.27h37.034Z';
  static const String mdBaseOrange =
      'M5.483 39.253a24 24 0 0 0 2.022 2.163H40.5a24 24 0 0 0 2.021-2.163zm7.908 6.263H34.61a24 24 0 0 0 3.562-2.162H9.83a24 24 0 0 0 3.562 2.162Z';
  static const String mdWhite =
      'M36.697 27.006a11 11 0 0 1-2.34-2.84l-.016-.032a10.9 10.9 0 0 1-1.332-3.978c-.008-.086-.02-.172-.027-.26v-.015a2.8 2.8 0 0 0-.603-1.34 2 2 0 0 0-.093-.1 19.28 19.28 0 0 0-9.8-5.911 12.15 12.15 0 0 1 1.499-6.436.699.699 0 0 0-.78-1.013A25.47 25.47 0 0 0 5.189 17.795a23 23 0 0 0-3.18-1.412c-.23-.082-.463-.157-.696-.233a24.05 24.05 0 0 0 2.51 20.834H31.01a2.81 2.81 0 0 0 2.666-1.94 2.8 2.8 0 0 1 .976-1.494h.005q.052-.044.108-.081c.05-.039.1-.07.151-.103a5.51 5.51 0 0 0 2.218-4.428 5.5 5.5 0 0 0-.31-1.826c-.046-.039-.087-.07-.127-.106m-6.322-2.05a.7.7 0 0 1-.324-.081 3.76 3.76 0 0 0-1.894-.506 3.9 3.9 0 0 0-1.835.47c-.005 0-.01.008-.016.01a.3.3 0 0 0-.059.035.68.68 0 0 1-.616-1.213 5.16 5.16 0 0 1 2.526-.656 5.1 5.1 0 0 1 2.267.524q.133.06.261.135l.068.041a.678.678 0 0 1-.375 1.242z';
  static const String mdFaceOrange =
      'M5.258 17.676c1.304 6.245 6.718 10.93 13.21 10.93 3.822 0 7.27-1.625 9.727-4.235h-.04a3.9 3.9 0 0 0-1.835.47c-.004 0-.01.008-.016.01a.3.3 0 0 0-.059.035.68.68 0 0 1-.616-1.213 5.16 5.16 0 0 1 3.608-.544 13.9 13.9 0 0 0 2.42-5.356 19.25 19.25 0 0 0-9.167-5.239 12.15 12.15 0 0 1 1.496-6.44.699.699 0 0 0-.781-1.013A25.47 25.47 0 0 0 5.258 17.676';
  static const String mdHairWhite =
      'M21.87 13.455v.254a19.2 19.2 0 0 0-5.85 3.729 10.27 10.27 0 0 1 8.032-11.514 14 14 0 0 0-2.182 7.531';
  static const String mdBlush =
      'M36.697 27.006q-.305-.267-.591-.554a1.788 1.788 0 0 0 .925 3.32h.027c.012-.075.029-.148.037-.225a5.46 5.46 0 0 0-.276-2.437c-.04-.037-.082-.069-.122-.104';

  // WEBTOON (Simple Icons, 24x24)
  static const String webtoon =
      'M15.023 15.26c.695 0 1.014-.404 1.014-1.051 0-.551-.308-1.01-.984-1.01-.58 0-.912.404-.912 1.016 0 .543.32 1.045.882 1.045zM10.135 15.447c.764 0 1.113-.443 1.113-1.154 0-.604-.338-1.109-1.082-1.109-.637 0-1.002.445-1.002 1.115 0 .597.352 1.148.971 1.148zM24 10.201l-3.15.029.83-9.686L1.958 3.605l1.686 6.248H0l3.734 11.488 8.713-1.283v3.396l10.113-4.641L24 10.201zm-9.104-3.594c0-.049.039-.092.088-.094l1.879-.125.446-.029c.524-.035 1.634.063 1.634 1.236 0 .83-.619 1.184-.619 1.184s.75.189.707 1.092c0 1.602-1.943 1.389-1.943 1.389l-.225-.006-1.908-.053a.089.089 0 0 1-.086-.09l.027-4.504zm-3.675.243c0-.047.039-.09.088-.092l3.064-.203a.08.08 0 0 1 .087.08v.943c0 .049-.039.09-.087.092l-1.9.08a.094.094 0 0 0-.088.09l-.005.394a.083.083 0 0 0 .086.084l1.646-.066a.082.082 0 0 1 .086.084l-.02 1.012a.089.089 0 0 1-.089.086h-1.63a.089.089 0 0 0-.088.088v.416c0 .047.039.088.088.088l1.87.033a.09.09 0 0 1 .087.09v.951a.084.084 0 0 1-.087.084l-3.063-.123a.09.09 0 0 1-.087-.09l.042-4.121zm-6.01.312l.975-.064a.101.101 0 0 1 .105.08l.458 2.205c.01.047.027.047.039 0l.576-2.281a.132.132 0 0 1 .108-.09l.921-.061a.108.108 0 0 1 .109.078l.564 2.342c.012.047.029.047.041 0l.6-2.424a.131.131 0 0 1 .108-.092l.996-.064c.048-.004.077.031.065.078l-1.09 4.104a.113.113 0 0 1-.109.082l-1.121-.031a.12.12 0 0 1-.109-.086l-.535-1.965c-.012-.047-.033-.047-.045 0l-.522 1.934a.12.12 0 0 1-.11.082l-1.109-.031a.123.123 0 0 1-.108-.088l-.873-3.618c-.011-.047.019-.088.066-.09zm-.288 9.623v-3.561a.089.089 0 0 0-.087-.088l-1.252-.029a.095.095 0 0 1-.091-.09l-.046-1.125a.082.082 0 0 1 .083-.086l4.047.096c.048 0 .087.041.085.088l-.022 1.088a.093.093 0 0 1-.089.088l-1.139.004a.09.09 0 0 0-.087.088v3.447c0 .049-.039.09-.087.092l-1.227.07a.08.08 0 0 1-.088-.082zm2.834-2.379c0-1.918 1.321-2.482 2.416-2.482s2.339.73 2.339 2.316c0 1.9-1.383 2.482-2.416 2.482-1.033.001-2.339-.724-2.339-2.316zm5.139-.115c0-1.746 1.166-2.238 2.162-2.238s2.129.664 2.129 2.107c0 1.729-1.259 2.26-2.198 2.26s-2.093-.68-2.093-2.129zm7.259 1.711a.175.175 0 0 1-.139-.064l-1.187-1.631c-.029-.039-.053-.031-.053.018v1.67c0 .047-.039.09-.086.092l-1.052.061a.082.082 0 0 1-.087-.082l.039-3.842c0-.047.039-.086.088-.084l.881.02a.2.2 0 0 1 .137.074l1.293 1.902c.027.041.051.033.051-.014l.032-1.846a.087.087 0 0 1 .089-.086l.963.029c.047 0 .085.041.083.09l-.138 3.555a.097.097 0 0 1-.091.092l-.823.046zM16.258 8.23l.724-.014s.47.018.47-.434c0-.357-.411-.33-.411-.33l-.782.008a.09.09 0 0 0-.088.088v.598a.083.083 0 0 0 .087.084zM16.229 10.191h.99c.024 0 .35-.051.35-.404 0-.293-.229-.402-.441-.398l-.898.029a.089.089 0 0 0-.087.09v.596a.086.086 0 0 0 .086.087z';

  // Reddit (Simple Icons, 24x24)
  static const String reddit =
      'M12 0C5.373 0 0 5.373 0 12c0 3.314 1.343 6.314 3.515 8.485l-2.286 2.286C.775 23.225 1.097 24 1.738 24H12c6.627 0 12-5.373 12-12S18.627 0 12 0Zm4.388 3.199c1.104 0 1.999.895 1.999 1.999 0 1.105-.895 2-1.999 2-.946 0-1.739-.657-1.947-1.539v.002c-1.147.162-2.032 1.15-2.032 2.341v.007c1.776.067 3.4.567 4.686 1.363.473-.363 1.064-.58 1.707-.58 1.547 0 2.802 1.254 2.802 2.802 0 1.117-.655 2.081-1.601 2.531-.088 3.256-3.637 5.876-7.997 5.876-4.361 0-7.905-2.617-7.998-5.87-.954-.447-1.614-1.415-1.614-2.538 0-1.548 1.255-2.802 2.803-2.802.645 0 1.239.218 1.712.585 1.275-.79 2.881-1.291 4.64-1.365v-.01c0-1.663 1.263-3.034 2.88-3.207.188-.911.993-1.595 1.959-1.595Zm-8.085 8.376c-.784 0-1.459.78-1.506 1.797-.047 1.016.64 1.429 1.426 1.429.786 0 1.371-.369 1.418-1.385.047-1.017-.553-1.841-1.338-1.841Zm7.406 0c-.786 0-1.385.824-1.338 1.841.047 1.017.634 1.385 1.418 1.385.785 0 1.473-.413 1.426-1.429-.046-1.017-.721-1.797-1.506-1.797Zm-3.703 4.013c-.974 0-1.907.048-2.77.135-.147.015-.241.168-.183.305.483 1.154 1.622 1.964 2.953 1.964 1.33 0 2.47-.81 2.953-1.964.057-.137-.037-.29-.184-.305-.863-.087-1.795-.135-2.769-.135Z';

  // X (Simple Icons, 24x24)
  static const String x =
      'M14.234 10.162 22.977 0h-2.072l-7.591 8.824L7.251 0H.258l9.168 13.343L.258 24H2.33l8.016-9.318L16.749 24h6.993zm-2.837 3.299-.929-1.329L3.076 1.56h3.182l5.965 8.532.929 1.329 7.754 11.09h-3.182z';

  // Discord (Simple Icons, 24x24)
  static const String discord =
      'M20.317 4.3698a19.7913 19.7913 0 00-4.8851-1.5152.0741.0741 0 00-.0785.0371c-.211.3753-.4447.8648-.6083 1.2495-1.8447-.2762-3.68-.2762-5.4868 0-.1636-.3933-.4058-.8742-.6177-1.2495a.077.077 0 00-.0785-.037 19.7363 19.7363 0 00-4.8852 1.515.0699.0699 0 00-.0321.0277C.5334 9.0458-.319 13.5799.0992 18.0578a.0824.0824 0 00.0312.0561c2.0528 1.5076 4.0413 2.4228 5.9929 3.0294a.0777.0777 0 00.0842-.0276c.4616-.6304.8731-1.2952 1.226-1.9942a.076.076 0 00-.0416-.1057c-.6528-.2476-1.2743-.5495-1.8722-.8923a.077.077 0 01-.0076-.1277c.1258-.0943.2517-.1923.3718-.2914a.0743.0743 0 01.0776-.0105c3.9278 1.7933 8.18 1.7933 12.0614 0a.0739.0739 0 01.0785.0095c.1202.099.246.1981.3728.2924a.077.077 0 01-.0066.1276 12.2986 12.2986 0 01-1.873.8914.0766.0766 0 00-.0407.1067c.3604.698.7719 1.3628 1.225 1.9932a.076.076 0 00.0842.0286c1.961-.6067 3.9495-1.5219 6.0023-3.0294a.077.077 0 00.0313-.0552c.5004-5.177-.8382-9.6739-3.5485-13.6604a.061.061 0 00-.0312-.0286zM8.02 15.3312c-1.1825 0-2.1569-1.0857-2.1569-2.419 0-1.3332.9555-2.4189 2.157-2.4189 1.2108 0 2.1757 1.0952 2.1568 2.419 0 1.3332-.9555 2.4189-2.1569 2.4189zm7.9748 0c-1.1825 0-2.1569-1.0857-2.1569-2.419 0-1.3332.9554-2.4189 2.1569-2.4189 1.2108 0 2.1757 1.0952 2.1568 2.419 0 1.3332-.946 2.4189-2.1568 2.4189Z';

  // Wikipedia (Simple Icons, 24x24)
  static const String wikipedia =
      'M12.09 13.119c-.936 1.932-2.217 4.548-2.853 5.728-.616 1.074-1.127.931-1.532.029-1.406-3.321-4.293-9.144-5.651-12.409-.251-.601-.441-.987-.619-1.139-.181-.15-.554-.24-1.122-.271C.103 5.033 0 4.982 0 4.898v-.455l.052-.045c.924-.005 5.401 0 5.401 0l.051.045v.434c0 .119-.075.176-.225.176l-.564.031c-.485.029-.727.164-.727.436 0 .135.053.33.166.601 1.082 2.646 4.818 10.521 4.818 10.521l.136.046 2.411-4.81-.482-1.067-1.658-3.264s-.318-.654-.428-.872c-.728-1.443-.712-1.518-1.447-1.617-.207-.023-.313-.05-.313-.149v-.468l.06-.045h4.292l.113.037v.451c0 .105-.076.15-.227.15l-.308.047c-.792.061-.661.381-.136 1.422l1.582 3.252 1.758-3.504c.293-.64.233-.801.111-.947-.07-.084-.305-.22-.812-.24l-.201-.021c-.052 0-.098-.015-.145-.051-.045-.031-.067-.076-.067-.129v-.427l.061-.045c1.247-.008 4.043 0 4.043 0l.059.045v.436c0 .121-.059.178-.193.178-.646.03-.782.095-1.023.439-.12.186-.375.589-.646 1.039l-2.301 4.273-.065.135 2.792 5.712.17.048 4.396-10.438c.154-.422.129-.722-.064-.895-.197-.172-.346-.273-.857-.295l-.42-.016c-.061 0-.105-.014-.152-.045-.043-.029-.072-.075-.072-.119v-.436l.059-.045h4.961l.041.045v.437c0 .119-.074.18-.209.18-.648.03-1.127.18-1.443.421-.314.255-.557.616-.736 1.067 0 0-4.043 9.258-5.426 12.339-.525 1.007-1.053.917-1.503-.031-.571-1.171-1.773-3.786-2.646-5.71l.053-.036z';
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

  void _drawScaled(
    Canvas canvas, {
    required Path path,
    required Size size,
    required Color color,
    double viewBoxWidth = 24,
    double viewBoxHeight = 24,
    double inset = 0.0,
  }) {
    final drawW = size.width * (1.0 - inset * 2.0);
    final drawH = size.height * (1.0 - inset * 2.0);
    final scale = math.min(drawW / viewBoxWidth, drawH / viewBoxHeight);
    final dx = (size.width - viewBoxWidth * scale) / 2.0;
    final dy = (size.height - viewBoxHeight * scale) / 2.0;

    canvas.save();
    canvas.translate(dx, dy);
    canvas.scale(scale, scale);
    canvas.drawPath(path, Paint()..color = color);
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius));

    switch (brand) {
      case ServiceBrand.anilist:
        canvas.drawRRect(rrect, Paint()..color = const Color(0xFF0B1622));
        _drawScaled(
          canvas,
          path: _BrandPaths._get(_BrandPaths.anilistL),
          size: size,
          color: const Color(0xFF02A9FF),
          inset: 0.14,
        );
        _drawScaled(
          canvas,
          path: _BrandPaths._get(
            _BrandPaths.anilistA,
            fillType: PathFillType.evenOdd,
          ),
          size: size,
          color: Colors.white,
          inset: 0.14,
        );
        break;

      case ServiceBrand.mal:
        canvas.drawRRect(rrect, Paint()..color = const Color(0xFF2E51A2));
        _drawScaled(
          canvas,
          path: _BrandPaths._get(_BrandPaths.malWordmark),
          size: size,
          color: Colors.white,
          inset: 0.12,
        );
        break;

      case ServiceBrand.kitsu:
        canvas.drawRRect(rrect, Paint()..color = const Color(0xFFF75239));
        _drawScaled(
          canvas,
          path: _BrandPaths._get(
            _BrandPaths.kitsuFox,
            fillType: PathFillType.evenOdd,
          ),
          size: size,
          color: Colors.white,
          inset: 0.13,
        );
        break;

      case ServiceBrand.google:
        final center = Offset(size.width / 2, size.height / 2);
        canvas.drawCircle(center, size.width * 0.50, Paint()..color = Colors.white);
        if (!isDark) {
          canvas.drawCircle(
            center,
            size.width * 0.49,
            Paint()
              ..color = const Color(0x1A000000)
              ..style = PaintingStyle.stroke
              ..strokeWidth = math.max(0.6, size.width * 0.024),
          );
        }
        _drawScaled(
          canvas,
          path: _BrandPaths._get(_BrandPaths.googleBlue),
          size: size,
          viewBoxWidth: 256,
          viewBoxHeight: 262,
          color: const Color(0xFF4285F4),
          inset: 0.15,
        );
        _drawScaled(
          canvas,
          path: _BrandPaths._get(_BrandPaths.googleGreen),
          size: size,
          viewBoxWidth: 256,
          viewBoxHeight: 262,
          color: const Color(0xFF34A853),
          inset: 0.15,
        );
        _drawScaled(
          canvas,
          path: _BrandPaths._get(_BrandPaths.googleYellow),
          size: size,
          viewBoxWidth: 256,
          viewBoxHeight: 262,
          color: const Color(0xFFFBBC05),
          inset: 0.15,
        );
        _drawScaled(
          canvas,
          path: _BrandPaths._get(_BrandPaths.googleRed),
          size: size,
          viewBoxWidth: 256,
          viewBoxHeight: 262,
          color: const Color(0xFFEB4335),
          inset: 0.15,
        );
        break;

      case ServiceBrand.googleDrive:
        canvas.drawRRect(
          rrect,
          Paint()..color = isDark ? const Color(0xFF23262C) : Colors.white,
        );
        _drawScaled(
          canvas,
          path: _BrandPaths._get(_BrandPaths.driveYellow),
          size: size,
          color: const Color(0xFFFFBA00),
          inset: 0.12,
        );
        _drawScaled(
          canvas,
          path: _BrandPaths._get(_BrandPaths.driveGreen),
          size: size,
          color: const Color(0xFF00AC47),
          inset: 0.12,
        );
        _drawScaled(
          canvas,
          path: _BrandPaths._get(_BrandPaths.driveBlue),
          size: size,
          color: const Color(0xFF2684FC),
          inset: 0.12,
        );
        break;

      case ServiceBrand.github:
        _drawScaled(
          canvas,
          path: _BrandPaths._get(
            _BrandPaths.github,
            fillType: PathFillType.evenOdd,
          ),
          size: size,
          color: isDark ? Colors.white : const Color(0xFF181717),
          inset: 0.02,
        );
        break;

      case ServiceBrand.mangadex:
        canvas.save();
        canvas.clipPath(
          Path()
            ..addOval(
              Rect.fromCircle(
                center: Offset(size.width / 2, size.height / 2),
                radius: size.width * 0.49,
              ),
            ),
        );
        _drawScaled(
          canvas,
          path: _BrandPaths._get(_BrandPaths.mdDark),
          size: size,
          viewBoxWidth: 48,
          viewBoxHeight: 48,
          color: const Color(0xFF272B30),
        );
        _drawScaled(
          canvas,
          path: _BrandPaths._get(_BrandPaths.mdBaseOrange),
          size: size,
          viewBoxWidth: 48,
          viewBoxHeight: 48,
          color: const Color(0xFFFF6740),
        );
        _drawScaled(
          canvas,
          path: _BrandPaths._get(
            _BrandPaths.mdWhite,
            fillType: PathFillType.evenOdd,
          ),
          size: size,
          viewBoxWidth: 48,
          viewBoxHeight: 48,
          color: const Color(0xFFF1F1F1),
        );
        _drawScaled(
          canvas,
          path: _BrandPaths._get(_BrandPaths.mdFaceOrange),
          size: size,
          viewBoxWidth: 48,
          viewBoxHeight: 48,
          color: const Color(0xFFFF6740),
        );
        _drawScaled(
          canvas,
          path: _BrandPaths._get(_BrandPaths.mdHairWhite),
          size: size,
          viewBoxWidth: 48,
          viewBoxHeight: 48,
          color: const Color(0xFFF1F1F1),
        );
        _drawScaled(
          canvas,
          path: _BrandPaths._get(_BrandPaths.mdBlush),
          size: size,
          viewBoxWidth: 48,
          viewBoxHeight: 48,
          color: const Color(0xFFFF7BAC),
        );
        canvas.restore();
        break;

      case ServiceBrand.mangaupdates:
        canvas.drawRRect(rrect, Paint()..color = const Color(0xFF4B7BB6));
        _drawCenteredText(
          canvas,
          text: 'MU',
          rect: rect,
          color: Colors.white,
          fontSize: size.width * 0.42,
          letterSpacing: -0.4,
        );
        canvas.drawCircle(
          Offset(size.width * 0.78, size.height * 0.22),
          size.width * 0.11,
          Paint()..color = const Color(0xFFF7941D),
        );
        break;

      case ServiceBrand.webtoon:
        canvas.drawRRect(
          rrect,
          Paint()..color = isDark ? const Color(0xFF132419) : Colors.white,
        );
        _drawScaled(
          canvas,
          path: _BrandPaths._get(
            _BrandPaths.webtoon,
            fillType: PathFillType.evenOdd,
          ),
          size: size,
          color: const Color(0xFF00D564),
          inset: 0.06,
        );
        break;

      case ServiceBrand.mangaPlus:
        canvas.drawRRect(rrect, Paint()..color = const Color(0xFFDC002C));
        _drawCenteredText(
          canvas,
          text: 'M+',
          rect: rect,
          color: Colors.white,
          fontSize: size.width * 0.44,
          letterSpacing: -0.4,
        );
        break;

      case ServiceBrand.reddit:
        canvas.drawCircle(
          Offset(size.width / 2, size.height / 2),
          size.width * 0.46,
          Paint()..color = Colors.white,
        );
        _drawScaled(
          canvas,
          path: _BrandPaths._get(
            _BrandPaths.reddit,
            fillType: PathFillType.evenOdd,
          ),
          size: size,
          color: const Color(0xFFFF4500),
        );
        break;

      case ServiceBrand.x:
        canvas.drawRRect(
          rrect,
          Paint()..color = isDark ? Colors.white : const Color(0xFF0A0A0A),
        );
        _drawScaled(
          canvas,
          path: _BrandPaths._get(
            _BrandPaths.x,
            fillType: PathFillType.evenOdd,
          ),
          size: size,
          color: isDark ? const Color(0xFF0A0A0A) : Colors.white,
          inset: 0.19,
        );
        break;

      case ServiceBrand.discord:
        canvas.drawRRect(rrect, Paint()..color = const Color(0xFF5865F2));
        _drawScaled(
          canvas,
          path: _BrandPaths._get(
            _BrandPaths.discord,
            fillType: PathFillType.evenOdd,
          ),
          size: size,
          color: Colors.white,
          inset: 0.14,
        );
        break;

      case ServiceBrand.wikipedia:
        canvas.drawRRect(
          rrect,
          Paint()
            ..color = isDark ? const Color(0xFF28282C) : const Color(0xFFF3F3F5),
        );
        _drawScaled(
          canvas,
          path: _BrandPaths._get(_BrandPaths.wikipedia),
          size: size,
          color: isDark ? Colors.white : const Color(0xFF1A1A1A),
          inset: 0.13,
        );
        break;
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

/// Compact pure-Dart SVG path `d` parser supporting `M/m`, `L/l`, `H/h`, `V/v`,
/// `C/c`, `S/s`, `Q/q`, `T/t`, `A/a`, and `Z/z` (including concatenated arc flags
/// and compact decimal sequences).
class _SvgPathParser {
  _SvgPathParser(this._src);

  final String _src;
  int _pos = 0;

  static Path parse(String d) => _SvgPathParser(d)._parseAll();

  bool get _hasMore => _pos < _src.length;

  void _skipWsAndCommas() {
    while (_hasMore) {
      final code = _src.codeUnitAt(_pos);
      if (code == 0x20 ||
          code == 0x09 ||
          code == 0x0A ||
          code == 0x0D ||
          code == 0x2C) {
        _pos++;
      } else {
        break;
      }
    }
  }

  bool _isCommand(int code) =>
      (code >= 0x41 && code <= 0x5A) || (code >= 0x61 && code <= 0x7A);

  double _readNumber() {
    _skipWsAndCommas();
    final start = _pos;
    if (_hasMore) {
      final c = _src.codeUnitAt(_pos);
      if (c == 0x2B || c == 0x2D) _pos++;
    }
    var seenDot = false;
    while (_hasMore) {
      final c = _src.codeUnitAt(_pos);
      if (c >= 0x30 && c <= 0x39) {
        _pos++;
      } else if (c == 0x2E && !seenDot) {
        seenDot = true;
        _pos++;
      } else {
        break;
      }
    }
    if (_hasMore &&
        (_src.codeUnitAt(_pos) == 0x65 || _src.codeUnitAt(_pos) == 0x45)) {
      _pos++;
      if (_hasMore &&
          (_src.codeUnitAt(_pos) == 0x2B || _src.codeUnitAt(_pos) == 0x2D)) {
        _pos++;
      }
      while (_hasMore) {
        final c = _src.codeUnitAt(_pos);
        if (c >= 0x30 && c <= 0x39) {
          _pos++;
        } else {
          break;
        }
      }
    }
    return double.parse(_src.substring(start, _pos));
  }

  bool _readFlag() {
    _skipWsAndCommas();
    final c = _src.codeUnitAt(_pos++);
    return c == 0x31; // '1'
  }

  bool _hasNextNumber() {
    _skipWsAndCommas();
    if (!_hasMore) return false;
    return !_isCommand(_src.codeUnitAt(_pos));
  }

  Path _parseAll() {
    final path = Path();
    var cmd = '';
    var cx = 0.0;
    var cy = 0.0;
    var sx = 0.0;
    var sy = 0.0;
    var lastCtrlX = 0.0;
    var lastCtrlY = 0.0;
    var prevCmd = '';

    while (_hasMore) {
      _skipWsAndCommas();
      if (!_hasMore) break;
      if (_isCommand(_src.codeUnitAt(_pos))) {
        cmd = _src[_pos++];
      }

      switch (cmd) {
        case 'M':
        case 'm':
          var first = true;
          while (_hasNextNumber()) {
            final x = _readNumber();
            final y = _readNumber();
            if (cmd == 'm') {
              cx += x;
              cy += y;
            } else {
              cx = x;
              cy = y;
            }
            if (first) {
              path.moveTo(cx, cy);
              sx = cx;
              sy = cy;
              first = false;
              cmd = cmd == 'm' ? 'l' : 'L';
            } else {
              path.lineTo(cx, cy);
            }
          }
          prevCmd = 'M';
          break;

        case 'L':
        case 'l':
          while (_hasNextNumber()) {
            final x = _readNumber();
            final y = _readNumber();
            cx = cmd == 'l' ? cx + x : x;
            cy = cmd == 'l' ? cy + y : y;
            path.lineTo(cx, cy);
          }
          prevCmd = 'L';
          break;

        case 'H':
        case 'h':
          while (_hasNextNumber()) {
            final x = _readNumber();
            cx = cmd == 'h' ? cx + x : x;
            path.lineTo(cx, cy);
          }
          prevCmd = 'H';
          break;

        case 'V':
        case 'v':
          while (_hasNextNumber()) {
            final y = _readNumber();
            cy = cmd == 'v' ? cy + y : y;
            path.lineTo(cx, cy);
          }
          prevCmd = 'V';
          break;

        case 'C':
        case 'c':
          while (_hasNextNumber()) {
            final x1 = _readNumber();
            final y1 = _readNumber();
            final x2 = _readNumber();
            final y2 = _readNumber();
            final x = _readNumber();
            final y = _readNumber();
            final ax1 = cmd == 'c' ? cx + x1 : x1;
            final ay1 = cmd == 'c' ? cy + y1 : y1;
            final ax2 = cmd == 'c' ? cx + x2 : x2;
            final ay2 = cmd == 'c' ? cy + y2 : y2;
            final ax = cmd == 'c' ? cx + x : x;
            final ay = cmd == 'c' ? cy + y : y;
            path.cubicTo(ax1, ay1, ax2, ay2, ax, ay);
            lastCtrlX = ax2;
            lastCtrlY = ay2;
            cx = ax;
            cy = ay;
            prevCmd = 'C';
          }
          break;

        case 'S':
        case 's':
          while (_hasNextNumber()) {
            final x2 = _readNumber();
            final y2 = _readNumber();
            final x = _readNumber();
            final y = _readNumber();
            final ax1 = (prevCmd == 'C' || prevCmd == 'S')
                ? 2 * cx - lastCtrlX
                : cx;
            final ay1 = (prevCmd == 'C' || prevCmd == 'S')
                ? 2 * cy - lastCtrlY
                : cy;
            final ax2 = cmd == 's' ? cx + x2 : x2;
            final ay2 = cmd == 's' ? cy + y2 : y2;
            final ax = cmd == 's' ? cx + x : x;
            final ay = cmd == 's' ? cy + y : y;
            path.cubicTo(ax1, ay1, ax2, ay2, ax, ay);
            lastCtrlX = ax2;
            lastCtrlY = ay2;
            cx = ax;
            cy = ay;
            prevCmd = 'S';
          }
          break;

        case 'Q':
        case 'q':
          while (_hasNextNumber()) {
            final x1 = _readNumber();
            final y1 = _readNumber();
            final x = _readNumber();
            final y = _readNumber();
            final ax1 = cmd == 'q' ? cx + x1 : x1;
            final ay1 = cmd == 'q' ? cy + y1 : y1;
            final ax = cmd == 'q' ? cx + x : x;
            final ay = cmd == 'q' ? cy + y : y;
            path.quadraticBezierTo(ax1, ay1, ax, ay);
            lastCtrlX = ax1;
            lastCtrlY = ay1;
            cx = ax;
            cy = ay;
            prevCmd = 'Q';
          }
          break;

        case 'T':
        case 't':
          while (_hasNextNumber()) {
            final x = _readNumber();
            final y = _readNumber();
            final ax1 = (prevCmd == 'Q' || prevCmd == 'T')
                ? 2 * cx - lastCtrlX
                : cx;
            final ay1 = (prevCmd == 'Q' || prevCmd == 'T')
                ? 2 * cy - lastCtrlY
                : cy;
            final ax = cmd == 't' ? cx + x : x;
            final ay = cmd == 't' ? cy + y : y;
            path.quadraticBezierTo(ax1, ay1, ax, ay);
            lastCtrlX = ax1;
            lastCtrlY = ay1;
            cx = ax;
            cy = ay;
            prevCmd = 'T';
          }
          break;

        case 'A':
        case 'a':
          while (_hasNextNumber()) {
            final rx = _readNumber();
            final ry = _readNumber();
            final rot = _readNumber();
            final largeArc = _readFlag();
            final sweep = _readFlag();
            final x = _readNumber();
            final y = _readNumber();
            final ax = cmd == 'a' ? cx + x : x;
            final ay = cmd == 'a' ? cy + y : y;
            _arcTo(path, cx, cy, rx, ry, rot, largeArc, sweep, ax, ay);
            cx = ax;
            cy = ay;
            prevCmd = 'A';
          }
          break;

        case 'Z':
        case 'z':
          path.close();
          cx = sx;
          cy = sy;
          prevCmd = 'Z';
          break;

        default:
          _pos++;
          break;
      }
    }
    return path;
  }

  /// SVG endpoint-to-center elliptical arc conversion (W3C SVG 1.1 F.6.5)
  /// approximated with cubic Bezier segments.
  static void _arcTo(
    Path path,
    double x1,
    double y1,
    double rxIn,
    double ryIn,
    double angleDeg,
    bool largeArcFlag,
    bool sweepFlag,
    double x2,
    double y2,
  ) {
    if ((x1 == x2 && y1 == y2) || rxIn == 0 || ryIn == 0) {
      path.lineTo(x2, y2);
      return;
    }
    var rx = rxIn.abs();
    var ry = ryIn.abs();
    final phi = angleDeg * math.pi / 180.0;
    final cosPhi = math.cos(phi);
    final sinPhi = math.sin(phi);

    final dx2 = (x1 - x2) / 2.0;
    final dy2 = (y1 - y2) / 2.0;
    final x1p = cosPhi * dx2 + sinPhi * dy2;
    final y1p = -sinPhi * dx2 + cosPhi * dy2;

    final rxSq = rx * rx;
    final rySq = ry * ry;
    final x1pSq = x1p * x1p;
    final y1pSq = y1p * y1p;
    final lambda = (x1pSq / rxSq) + (y1pSq / rySq);
    if (lambda > 1.0) {
      final scale = math.sqrt(lambda);
      rx *= scale;
      ry *= scale;
    }

    final rxSq2 = rx * rx;
    final rySq2 = ry * ry;
    final num = math.max(
      0.0,
      rxSq2 * rySq2 - rxSq2 * y1pSq - rySq2 * x1pSq,
    );
    final den = rxSq2 * y1pSq + rySq2 * x1pSq;
    final sign = (largeArcFlag == sweepFlag) ? -1.0 : 1.0;
    final coef = den == 0 ? 0.0 : sign * math.sqrt(num / den);
    final cxp = coef * ((rx * y1p) / ry);
    final cyp = coef * (-(ry * x1p) / rx);

    final cx = cosPhi * cxp - sinPhi * cyp + (x1 + x2) / 2.0;
    final cy = sinPhi * cxp + cosPhi * cyp + (y1 + y2) / 2.0;

    double angle(double ux, double uy, double vx, double vy) {
      final n = math.sqrt((ux * ux + uy * uy) * (vx * vx + vy * vy));
      if (n == 0) return 0;
      final c = ((ux * vx + uy * vy) / n).clamp(-1.0, 1.0);
      final s = ux * vy - uy * vx < 0 ? -1.0 : 1.0;
      return s * math.acos(c);
    }

    final ux = (x1p - cxp) / rx;
    final uy = (y1p - cyp) / ry;
    final vx = (-x1p - cxp) / rx;
    final vy = (-y1p - cyp) / ry;

    final startAngle = angle(1, 0, ux, uy);
    var sweepAngle = angle(ux, uy, vx, vy);
    if (!sweepFlag && sweepAngle > 0) {
      sweepAngle -= 2 * math.pi;
    } else if (sweepFlag && sweepAngle < 0) {
      sweepAngle += 2 * math.pi;
    }

    final segments = math.max(1, (sweepAngle.abs() / (math.pi / 2)).ceil());
    final delta = sweepAngle / segments;
    final t = (4.0 / 3.0) * math.tan(delta / 4.0);

    var a1 = startAngle;
    for (var i = 0; i < segments; i++) {
      final a2 = a1 + delta;
      final cos1 = math.cos(a1);
      final sin1 = math.sin(a1);
      final cos2 = math.cos(a2);
      final sin2 = math.sin(a2);

      final p1x = cos1 - t * sin1;
      final p1y = sin1 + t * cos1;
      final p2x = cos2 + t * sin2;
      final p2y = sin2 - t * cos2;

      double tx(double px, double py) =>
          cx + cosPhi * rx * px - sinPhi * ry * py;
      double ty(double px, double py) =>
          cy + sinPhi * rx * px + cosPhi * ry * py;

      path.cubicTo(
        tx(p1x, p1y),
        ty(p1x, p1y),
        tx(p2x, p2y),
        ty(p2x, p2y),
        i == segments - 1 ? x2 : tx(cos2, sin2),
        i == segments - 1 ? y2 : ty(cos2, sin2),
      );
      a1 = a2;
    }
  }
}
