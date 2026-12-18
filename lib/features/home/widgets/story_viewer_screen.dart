import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../core/utils/text_utils.dart';
import '../../../data/models/media_update_event.dart';
import '../../../data/models/news_item.dart';
import '../../../data/models/tracked_entry.dart';
import '../../../data/repositories/app_preferences_repository.dart';
import '../../../data/services/permission_control_service.dart';
import '../../shell/widgets/brand_primitives.dart';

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
  static const Duration newsExpiry = Duration(hours: 50);

  /// Builds ranked bundles: AniList metadata diff updates (<=36h) first, then MAL RSS news (<=50h).
  /// Never emits obvious local app actions; entries with zero unexpired panels are omitted.
  static List<StoryBundle> buildFrom({
    required List<TrackedEntry> stackEntries,
    required List<NewsItem> newsFeed,
    List<MediaUpdateEvent> updateEvents = const [],
    bool expireUpdates = true,
    DateTime? now,
  }) {
    final reference = now ?? DateTime.now();
    final bundles = <StoryBundle>[];

    for (final entry in stackEntries) {
      final panels = <StoryPanel>[];
      final media = entry.media;

      // 1. Real AniList metadata-change updates first (expire after 36 hours).
      final matchingEvents = updateEvents.where((e) {
        if (e.mediaId != media.id) return false;
        final age = reference.difference(e.detectedAt);
        return !expireUpdates || (age <= updateExpiry && !age.isNegative);
      });
      for (final event in matchingEvents) {
        panels.add(StoryPanel.update(updateText: event.message));
      }

      // 2. MAL RSS news items strictly matching this title / MAL ID (expire after 50 hours).
      final matchedNews = newsFeed.where((n) {
        final pub = n.publishedAt;
        if (pub == null) return false;
        final newsAge = reference.difference(pub);
        if (newsAge > newsExpiry || newsAge.isNegative) return false;
        final hay = '${n.title} ${n.summary} ${n.url}'.toLowerCase();
        if (media.idMal != null &&
            RegExp('(?:/manga/|id=)${media.idMal}\\b').hasMatch(hay)) {
          return true;
        }
        return _matchesTitle(
          hay,
          media.title,
          media.subtitle,
          media.synonyms,
        );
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

  static bool _matchesTitle(
    String hay,
    String title,
    String? subtitle,
    List<String> synonyms,
  ) {
    final candidates = [
      title.trim().toLowerCase(),
      if (subtitle != null && subtitle.trim().isNotEmpty)
        subtitle.trim().toLowerCase(),
      ...synonyms.map((s) => s.trim().toLowerCase()).where((s) => s.isNotEmpty),
    ];
    for (final phrase in candidates) {
      if (phrase.length >= 4 &&
          RegExp(r'\b' + RegExp.escape(phrase) + r'\b').hasMatch(hay)) {
        return true;
      }
    }
    final tokens = candidates
        .expand((c) => c.split(RegExp(r'[^a-z0-9]+')))
        .where((w) => w.length >= 4 && !_stopWords.contains(w))
        .toSet()
        .toList();
    if (tokens.isEmpty) return false;
    var hits = 0;
    for (final t in tokens) {
      if (RegExp(r'\b' + RegExp.escape(t) + r'\b').hasMatch(hay)) {
        hits++;
      }
    }
    if (tokens.length == 1) {
      return tokens.first.length >= 5 && hits == 1;
    }
    return hits >= 2;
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

  @override
  State<StoryViewerScreen> createState() => _StoryViewerScreenState();
}

class _StoryViewerScreenState extends State<StoryViewerScreen>
    with TickerProviderStateMixin {
  late int _bundleIndex;
  int _panelIndex = 0;
  late final AnimationController _progressController;
  late final AnimationController _squiggleController;
  bool _paused = false;

  StoryBundle get _currentBundle => widget.bundles[_bundleIndex];
  StoryPanel get _currentPanel => _currentBundle.panels[_panelIndex];

  @override
  void initState() {
    super.initState();
    _bundleIndex = widget.initialBundleIndex.clamp(0, widget.bundles.length - 1);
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
    )..repeat();

    _progressController.forward(from: 0);
    _markCurrentPanelSeen();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeAskNotifications());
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
        backgroundColor: colors.background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MangrinSpecs.sheetRadius),
        ),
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
            style: FilledButton.styleFrom(backgroundColor: colors.primary),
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
    _progressController.dispose();
    _squiggleController.dispose();
    super.dispose();
  }

  void _nextPanel() {
    if (!mounted) return;
    if (_panelIndex + 1 < _currentBundle.panels.length) {
      setState(() => _panelIndex++);
      _progressController.forward(from: 0);
      _markCurrentPanelSeen();
    } else if (_bundleIndex + 1 < widget.bundles.length) {
      setState(() {
        _bundleIndex++;
        _panelIndex = 0;
      });
      _progressController.forward(from: 0);
      _markCurrentPanelSeen();
    } else {
      Navigator.of(context).pop();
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
    } else {
      _progressController.forward();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final media = _currentBundle.entry.media;
    final bgImage = (media.bannerUrl != null && media.bannerUrl!.isNotEmpty)
        ? media.bannerUrl!
        : media.coverUrl;
    final topInset = MediaQuery.paddingOf(context).top;
    const curveRadius = 26.0;

    return Scaffold(
      backgroundColor: colors.background,
      body: GestureDetector(
        onLongPressStart: (_) => _setPaused(true),
        onLongPressEnd: (_) => _setPaused(false),
        onVerticalDragEnd: (details) {
          if ((details.primaryVelocity ?? 0) > 280) {
            Navigator.of(context).pop();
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
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Very blurred banner/cover background
            if (bgImage != null && bgImage.isNotEmpty)
              ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
                child: Image.network(
                  bgImage,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      Container(color: colors.surfaceElevated),
                ),
              )
            else
              Container(color: colors.surfaceElevated),
            Container(
              color: Colors.black.withValues(alpha: 0.56),
            ),

            // Story Body (Updates first, then News)
            Positioned.fill(
              top: topInset + 110,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
                  child: _currentPanel.isNews
                      ? _NewsPanelBody(news: _currentPanel.news!)
                      : _UpdatePanelBody(text: _currentPanel.updateText ?? ''),
                ),
              ),
            ),

            // Top tertiary inverted-curve area (progress bars + name + Stack category)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: CustomPaint(
                painter: InvertedCapsulePainter(
                  color: colors.tertiary,
                  curveRadius: curveRadius,
                ),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    topInset + 10,
                    16,
                    curveRadius + 14,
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
                                            backgroundColor: colors.onBackground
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
                                                    constraints.maxWidth, 6),
                                                painter: SquiggleWavePainter(
                                                  startX: 0,
                                                  endX: constraints.maxWidth,
                                                  phase: _squiggleController
                                                          .value *
                                                      2 *
                                                      math.pi,
                                                  color: colors.secondary,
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
                                    color: colors.onBackground,
                                  ),
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  _currentBundle.entry.status.label,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: colors.onBackground
                                        .withValues(alpha: 0.62),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.of(context).pop(),
                            icon: Icon(
                              Icons.close_rounded,
                              color: colors.onBackground,
                            ),
                          ),
                        ],
                      ),
                    ],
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

class _UpdatePanelBody extends StatelessWidget {
  const _UpdatePanelBody({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Center(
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
    );
  }
}

class _NewsPanelBody extends StatelessWidget {
  const _NewsPanelBody({required this.news});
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
                child: Image.network(
                  news.imageUrl!,
                  height: 190,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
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
                    onTap: () => launchUrl(
                      Uri.parse(news.url),
                      mode: LaunchMode.externalApplication,
                    ),
                    customBorder: const CircleBorder(),
                    child: const SizedBox(
                      width: 44,
                      height: 44,
                      child: Icon(
                        Icons.open_in_new_rounded,
                        color: Colors.white,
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
