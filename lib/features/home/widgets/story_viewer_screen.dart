import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../core/utils/text_utils.dart';
import '../../shell/widgets/mangrin_image.dart';
import '../../shell/widgets/service_brand_icon.dart';
import '../../../data/models/media_item.dart';
import '../../../data/models/media_update_event.dart';
import '../../../data/models/news_item.dart';
import '../../../data/models/tracked_entry.dart';
import '../../../data/repositories/app_preferences_repository.dart';
import '../../../data/services/news_identity_verifier.dart';
import '../../../data/services/permission_control_service.dart';
import '../../shell/widgets/brand_primitives.dart';
import '../../../data/models/media_format.dart';
import '../../../data/models/publishing_status.dart';
import '../../../data/models/reading_status.dart';

/// A single story slide (either an AniList metadata update or a MAL RSS news item).
class StoryPanel {
  const StoryPanel.update({
    required this.updateText,
  })  : isNews = false,
        news = null;

  const StoryPanel.news({
    required NewsItem this.news,
  })  : isNews = true,
        updateText = null;

  final bool isNews;
  final String? updateText;
  final NewsItem? news;

  String get signature =>
      isNews ? 'news:${news?.id ?? news?.title ?? ''}' : 'upd:${updateText ?? ''}';
}

/// Story bundle for one tracked Stack item, ranked by total updates + news count.
class StoryBundle {
  const StoryBundle({
    required this.entry,
    required this.panels,
  });

  final TrackedEntry entry;
  final List<StoryPanel> panels;

  int get activityCount => panels.length;

  static const Duration updateExpiry = Duration(hours: 36);
  static const Duration newsExpiry = Duration(days: 5);

  /// Builds ranked bundles: AniList metadata diff updates (<=36h) first, then MAL RSS news (<=50h).
  /// Never emits obvious local app actions; entries with zero unexpired panels are omitted.
  static List<StoryBundle> buildFrom({
    required List<TrackedEntry> stackEntries,
    required List<NewsItem> newsFeed,
    List<MediaUpdateEvent> updateEvents = const [],
    Map<String, bool> verifiedMatches = const {},
    bool expireUpdates = true,
    DateTime? now,
  }) {
    final reference = now ?? DateTime.now();
    final bundles = <StoryBundle>[];

    for (final entry in stackEntries) {
      final panels = <StoryPanel>[];
      final media = entry.media;

      // 1. Real AniList metadata diffs & chapter releases (expire after 36 hours).
      // Allow small negative clock skew so just-arrived events aren't hidden.
      final matchingEvents = updateEvents.where((e) {
        if (e.mediaId != media.id) return false;
        final age = reference.difference(e.detectedAt);
        return !expireUpdates ||
            (age <= updateExpiry && age >= -const Duration(hours: 1));
      });
      for (final event in matchingEvents) {
        panels.add(StoryPanel.update(updateText: event.message));
      }

      // 2. MAL RSS news items strictly matching this title / MAL ID / verified
      // AniList ID (expire after 5 days).
      // Items without a valid publish timestamp are excluded so stale/undated
      // entries never masquerade as fresh news.
      final matchedNews = newsFeed.where((n) {
        final pub = n.publishedAt;
        if (pub == null) return false;
        final newsAge = reference.difference(pub);
        if (newsAge > newsExpiry || newsAge < -const Duration(hours: 12)) {
          return false;
        }
        final vKey = NewsIdentityVerifier.matchKey(media.id, n);
        if (verifiedMatches.containsKey(vKey)) {
          return verifiedMatches[vKey]!;
        }
        return matchesNewsItem(media, n);
      }).toList()
        ..sort((a, b) {
          final da = a.publishedAt ?? DateTime(1970);
          final db = b.publishedAt ?? DateTime(1970);
          return db.compareTo(da);
        });

      for (final news in matchedNews.take(4)) {
        panels.add(StoryPanel.news(news: news));
      }

      if (panels.isNotEmpty) {
        bundles.add(StoryBundle(entry: entry, panels: panels));
      }
    }

    bundles.sort((a, b) {
      final countCmp = b.activityCount.compareTo(a.activityCount);
      if (countCmp != 0) return countCmp;
      return b.entry.updatedAt.compareTo(a.entry.updatedAt);
    });
    return bundles;
  }

  static const Set<String> _stopWords = {
    'the',
    'and',
    'for',
    'with',
    'from',
    'into',
    'that',
    'this',
    'part',
    'story',
    'manga',
    'manhwa',
    'webtoon',
    'novel',
    'volume',
    'chapter',
    'season',
    'world',
    'life',
    'love',
    'time',
    'blue',
    'black',
    'white',
    'girl',
    'boy',
    'series',
  };

  /// Strictly matches a MAL RSS news item to [media] using:
  /// 1. Explicit AniList ID (`anilist.co/manga/<id>`) when present — conflicts
  ///    are immediately rejected so wrong titles never leak across.
  /// 2. Explicit MAL manga ID (`myanimelist.net/manga/<id>`) — conflicts are
  ///    immediately rejected against headline matches.
  /// 3. Full normalized title/synonym phrase in the **headline** (never loose
  ///    word-bag matching against the summary body).
  static bool matchesNewsItem(MediaItem media, NewsItem news) {
    final mediaAniId = NewsIdentityVerifier.extractAniListId(media);
    final newsAniIds = NewsIdentityVerifier.extractAniListIdsFromNews(news);
    if (newsAniIds.isNotEmpty) {
      if (mediaAniId != null) {
        return newsAniIds.contains(mediaAniId);
      }
      return false;
    }

    final newsMalIds = NewsIdentityVerifier.extractMalIdsFromNews(news);
    if (media.idMal != null && newsMalIds.isNotEmpty) {
      return newsMalIds.contains(media.idMal);
    }

    final headline = _normalizeText(news.title);
    if (headline.isEmpty) return false;

    final candidates = <String>{
      media.title,
      if (media.subtitle != null) media.subtitle!,
      ...media.synonyms,
    };
    // Also match main franchise prefix before ":" / " - " when long enough.
    for (final raw in candidates.toList()) {
      for (final sep in const [':', ' - ']) {
        if (raw.contains(sep)) {
          final prefix = raw.split(sep).first.trim();
          if (prefix.length >= 6) candidates.add(prefix);
        }
      }
    }

    for (final raw in candidates) {
      final phrase = _normalizeText(raw);
      if (phrase.length < 4) continue;
      final words = phrase.split(' ').where((w) => w.isNotEmpty).toList();
      if (words.isEmpty) continue;
      // Ignore phrases that consist solely of generic stop words.
      if (words.every((w) => _stopWords.contains(w))) continue;
      final esc = RegExp.escape(phrase);
      if (words.length == 1 && phrase.length < 6) {
        // Short single-word titles (e.g. "Hero", "Solo") must appear as an
        // explicit headline subject rather than inside another series' title.
        final explicitSubject = RegExp(
          '(?:^|["\'])$esc(?:["\']|\\s*(?::|manga|anime|light novel|webtoon|manhwa|novel))\\b',
          caseSensitive: false,
        );
        if (explicitSubject.hasMatch(news.title)) return true;
        continue;
      }
      if (RegExp(r'\b' + esc + r'\b').hasMatch(headline)) {
        return true;
      }
    }
    return false;
  }

  static String _normalizeText(String input) {
    return input
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .trim();
  }
}

/// Full-screen Instagram-style story viewer for Stack updates & MAL RSS news.
class StoryViewerScreen extends StatefulWidget {
  const StoryViewerScreen({
    super.key,
    required this.bundles,
    required this.initialBundleIndex,
    this.prefs,
  });

  final List<StoryBundle> bundles;
  final int initialBundleIndex;
  final AppPreferencesRepository? prefs;

  static Future<void> open(
    BuildContext context, {
    required List<StoryBundle> bundles,
    required int initialIndex,
    AppPreferencesRepository? prefs,
  }) {
    return Navigator.of(context).push<void>(
      PageRouteBuilder<void>(
        opaque: false,
        pageBuilder: (_, _, _) => StoryViewerScreen(
          bundles: bundles,
          initialBundleIndex: initialIndex,
          prefs: prefs,
        ),
        transitionsBuilder: (_, anim, _, child) =>
            FadeTransition(opacity: anim, child: child),
      ),
    );
  }

  /// Opens a standalone news item inside the story viewer (used when tapping
  /// a news notification whose story isn't currently inside a Stack bundle).
  static Future<void> openStandaloneNews(
    BuildContext context, {
    required NewsItem news,
    AppPreferencesRepository? prefs,
  }) {
    final pseudoEntry = TrackedEntry(
      media: MediaItem(
        id: 'news:${news.id}',
        source: news.sourceName.toLowerCase(),
        title: news.category.isNotEmpty ? news.category : 'News',
        format: MediaFormat.manga,
        publishingStatus: PublishingStatus.releasing,
        coverUrl: news.imageUrl,
        bannerUrl: news.imageUrl,
      ),
      status: ReadingStatus.reading,
      chaptersRead: 0,
      updatedAt: news.publishedAt ?? DateTime.now(),
    );
    return open(
      context,
      bundles: [
        StoryBundle(
          entry: pseudoEntry,
          panels: [StoryPanel.news(news: news)],
        ),
      ],
      initialIndex: 0,
      prefs: prefs,
    );
  }

  @override
  State<StoryViewerScreen> createState() => _StoryViewerScreenState();
}

class _StoryViewerScreenState extends State<StoryViewerScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late int _bundleIndex;
  int _panelIndex = 0;
  late final AnimationController _progressController;
  late final AnimationController _squiggleController;
  bool _paused = false;
  bool _appPaused = false;

  StoryBundle get _currentBundle => widget.bundles[_bundleIndex];
  StoryPanel get _currentPanel => _currentBundle.panels[_panelIndex];

  bool get _hasValidCurrentPanel =>
      widget.bundles.isNotEmpty &&
      _bundleIndex >= 0 &&
      _bundleIndex < widget.bundles.length &&
      _currentBundle.panels.isNotEmpty &&
      _panelIndex >= 0 &&
      _panelIndex < _currentBundle.panels.length;

  void _safePop() {
    if (!mounted) return;
    if (ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bundleIndex = widget.bundles.isEmpty
        ? 0
        : widget.initialBundleIndex.clamp(0, widget.bundles.length - 1);
    _progressController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 5),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _nextPanel();
        }
      });

    _squiggleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    );

    if (!_hasValidCurrentPanel) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _safePop());
      return;
    }
    _progressController.forward(from: 0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _markCurrentPanelSeen();
      _maybeAskNotifications();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _appPaused = true;
      _progressController.stop();
    } else if (state == AppLifecycleState.resumed) {
      _appPaused = false;
      if (!_paused && _hasValidCurrentPanel) {
        _progressController.forward();
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnim = MediaQuery.disableAnimationsOf(context);
    if (disableAnim && _squiggleController.isAnimating) {
      _squiggleController.stop();
    } else if (!disableAnim && !_squiggleController.isAnimating) {
      _squiggleController.repeat();
    }
  }

  Future<void> _maybeAskNotifications() async {
    final prefs = widget.prefs;
    if (!mounted || prefs == null || prefs.notificationPrompted) return;
    await prefs.markNotificationPrompted();
    if (!mounted) return;
    _setPaused(true);
    final colors = MangrinColors.of(context);
    final allow = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Updates & News Notifications',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: colors.onBackground,
          ),
        ),
        content: const Text(
          'Allow notifications to receive alerts when tracked series get new chapters or news.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Not Now'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Allow'),
          ),
        ],
      ),
    );
    if (allow == true) {
      await PermissionControlService()
          .request(MangrinPermissionType.notifications);
    }
    if (mounted) _setPaused(false);
  }

  void _markCurrentPanelSeen() {
    final prefs = widget.prefs;
    if (prefs == null || widget.bundles.isEmpty) return;
    prefs.markStoryBundleSeen(
      _currentBundle.entry.media.id,
      [_currentPanel.signature],
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _progressController.dispose();
    _squiggleController.dispose();
    super.dispose();
  }

  void _nextPanel() {
    if (!mounted) return;
    if (!_hasValidCurrentPanel) {
      _safePop();
      return;
    }
    if (_panelIndex + 1 < _currentBundle.panels.length) {
      setState(() => _panelIndex++);
      _progressController.forward(from: 0);
      _markCurrentPanelSeen();
    } else if (_bundleIndex + 1 < widget.bundles.length) {
      setState(() {
        _bundleIndex++;
        _panelIndex = 0;
      });
      if (!_hasValidCurrentPanel) {
        _safePop();
        return;
      }
      _progressController.forward(from: 0);
      _markCurrentPanelSeen();
    } else {
      _safePop();
    }
  }

  void _prevPanel() {
    if (!mounted) return;
    if (_panelIndex > 0) {
      setState(() => _panelIndex--);
      _progressController.forward(from: 0);
      _markCurrentPanelSeen();
    } else if (_bundleIndex > 0) {
      setState(() {
        _bundleIndex--;
        _panelIndex = widget.bundles[_bundleIndex].panels.length - 1;
      });
      _progressController.forward(from: 0);
      _markCurrentPanelSeen();
    } else {
      _progressController.forward(from: 0);
    }
  }

  void _setPaused(bool pause) {
    if (_paused == pause) return;
    setState(() => _paused = pause);
    if (pause) {
      _progressController.stop();
    } else if (!_appPaused) {
      _progressController.forward();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    if (!_hasValidCurrentPanel) {
      return Scaffold(backgroundColor: colors.background);
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isDefaultTertiary = colors.isDefaultTertiary;
    final headerBg = colors.headerSurface;
    final headerFg = colors.headerForeground;
    final squiggleColor = isDefaultTertiary && !isDark
        ? colors.secondaryInk
        : colors.secondary;
    final media = _currentBundle.entry.media;
    final bgImage = (media.bannerUrl != null && media.bannerUrl!.isNotEmpty)
        ? media.bannerUrl!
        : media.coverUrl;
    final topInset = MediaQuery.paddingOf(context).top;
    const curveRadius = 26.0;

    return Scaffold(
      backgroundColor: colors.background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Very blurred banner/cover background (clamped & overscaled so edges don't vignette)
          if (bgImage != null && bgImage.isNotEmpty)
            ClipRect(
              child: Transform.scale(
                scale: 1.14,
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(
                    sigmaX: 26,
                    sigmaY: 26,
                    tileMode: TileMode.clamp,
                  ),
                  child: MangrinNetworkImage(
                    url: bgImage,
                    fit: BoxFit.cover,
                    cacheWidth: 420,
                    fallbackColor: colors.surfaceElevated,
                  ),
                ),
              ),
            )
          else
            Container(color: colors.surfaceElevated),
          Container(
            color: Colors.black.withValues(alpha: 0.56),
          ),

          // Lay out header & body in a Column so scaled header text never overlaps story content
          Column(
            children: [
              CustomPaint(
                painter: InvertedCapsulePainter(
                  color: headerBg,
                  curveRadius: curveRadius,
                ),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    topInset + 10,
                    16,
                    curveRadius + 10,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Progress bars row
                      Row(
                        children: List.generate(
                          _currentBundle.panels.length,
                          (i) {
                            final panel = _currentBundle.panels[i];
                            return Expanded(
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 2.5),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(999),
                                      child: AnimatedBuilder(
                                        animation: _progressController,
                                        builder: (context, _) {
                                          final value = i < _panelIndex
                                              ? 1.0
                                              : i == _panelIndex
                                                  ? _progressController.value
                                                  : 0.0;
                                          return LinearProgressIndicator(
                                            value: value,
                                            minHeight: 3.5,
                                            backgroundColor: headerFg
                                                .withValues(alpha: 0.25),
                                            color: colors.primary,
                                          );
                                        },
                                      ),
                                    ),
                                    if (panel.isNews) ...[
                                      const SizedBox(height: 2),
                                      LayoutBuilder(
                                        builder: (context, constraints) {
                                          return AnimatedBuilder(
                                            animation: _squiggleController,
                                            builder: (context, _) {
                                              return CustomPaint(
                                                size: Size(
                                                  constraints.maxWidth,
                                                  6,
                                                ),
                                                painter: SquiggleWavePainter(
                                                  startX: 0,
                                                  endX: constraints.maxWidth,
                                                  phase: _squiggleController
                                                          .value *
                                                      2 *
                                                      math.pi,
                                                  color: squiggleColor,
                                                  strokeWidth: 1.6,
                                                  amplitude: 1.5,
                                                  cycles: 4,
                                                ),
                                              );
                                            },
                                          );
                                        },
                                      ),
                                    ] else
                                      const SizedBox(height: 8),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  media.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                    color: headerFg,
                                  ),
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  _currentBundle.entry.status.label,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: headerFg.withValues(alpha: 0.72),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: _safePop,
                            icon: Icon(
                              Icons.close_rounded,
                              color: headerFg,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onLongPressStart: (_) => _setPaused(true),
                  onLongPressEnd: (_) => _setPaused(false),
                  onVerticalDragEnd: (details) {
                    if ((details.primaryVelocity ?? 0) > 280) {
                      _safePop();
                    }
                  },
                  onTapUp: (details) {
                    final width = MediaQuery.sizeOf(context).width;
                    if (details.globalPosition.dx < width * 0.35) {
                      _prevPanel();
                    } else {
                      _nextPanel();
                    }
                  },
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 240),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        transitionBuilder: (child, anim) => FadeTransition(
                          opacity: anim,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0.04, 0),
                              end: Offset.zero,
                            ).animate(anim),
                            child: child,
                          ),
                        ),
                        child: _currentPanel.isNews
                            ? _NewsPanelBody(
                                key: ValueKey(
                                  'news_${_bundleIndex}_$_panelIndex',
                                ),
                                news: _currentPanel.news!,
                              )
                            : _UpdatePanelBody(
                                key: ValueKey(
                                  'upd_${_bundleIndex}_$_panelIndex',
                                ),
                                text: _currentPanel.updateText ?? '',
                              ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _UpdatePanelBody extends StatelessWidget {
  const _UpdatePanelBody({super.key, required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 26,
            fontWeight: FontWeight.w800,
            height: 1.25,
          ),
        ),
      ),
    );
  }
}

class _NewsPanelBody extends StatelessWidget {
  const _NewsPanelBody({super.key, required this.news});
  final NewsItem news;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (news.imageUrl != null && news.imageUrl!.isNotEmpty) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: MangrinNetworkImage(
                  url: news.imageUrl!,
                  height: 190,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  cacheWidth: 960,
                  fallbackColor: Colors.black26,
                ),
              ),
              const SizedBox(height: 18),
            ],
            Text(
              news.title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w800,
                height: 1.22,
              ),
            ),
            if (news.summary.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                news.summary,
                maxLines: 5,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.85),
                  fontSize: 14.5,
                  height: 1.5,
                ),
              ),
            ],
            const SizedBox(height: 18),
            Row(
              children: [
                if (ServiceBrand.tryParse(
                      site: news.sourceName,
                      url: news.url,
                    ) !=
                    null) ...[
                  ServiceBrandIcon.forLinkOrFallback(
                    site: news.sourceName,
                    url: news.url,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                ],
                Text(
                  TextUtils.formatRelativeTime(news.publishedAt),
                  style: TextStyle(
                    color: colors.secondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                Material(
                  color: colors.primary,
                  shape: const CircleBorder(),
                  child: InkWell(
                    onTap: () async {
                      final uri = Uri.tryParse(news.url.trim());
                      if (uri == null ||
                          (uri.scheme != 'https' && uri.scheme != 'http')) {
                        return;
                      }
                      try {
                        await launchUrl(
                          uri,
                          mode: LaunchMode.externalApplication,
                        );
                      } catch (_) {}
                    },
                    customBorder: const CircleBorder(),
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: Icon(
                        Icons.open_in_new_rounded,
                        color: colors.onPrimary,
                        size: 20,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
