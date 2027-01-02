import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/navigation/mangrin_page_route.dart';
import '../../core/personalization/on_device_personalization_engine.dart';
import '../../core/services/native_platform_service.dart';
import '../../core/theme/mangrin_theme.dart';
import '../../core/utils/mangrin_snackbar.dart';
import '../../core/utils/chapter_utils.dart';
import '../../core/utils/text_utils.dart';
import '../../data/models/media_item.dart';
import '../../data/models/reading_status.dart';
import '../../data/models/tracked_entry.dart';
import '../../data/models/source_models.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/repositories/metadata_repository.dart';
import '../../data/services/chapter_download_service.dart';
import '../../data/services/history_service.dart';
import '../../data/services/mahomi_service.dart';
import '../../data/services/source_router.dart';
import '../../data/services/personalization_service.dart';
import '../../data/services/stack_content_cache.dart';
import '../../data/services/tracking_sync_service.dart';
import '../reader/chapters_screen.dart';
import '../reader/reader_screen.dart';
import '../reader/services/reading_session_launcher.dart';
import '../shell/mangrin_shell_scope.dart';
import '../shell/widgets/brand_primitives.dart';
import '../shell/widgets/mangrin_controls.dart';
import '../shell/widgets/service_brand_icon.dart';
import 'widgets/content_action_buttons_pill.dart';
import 'widgets/content_action_pill.dart';
import 'widgets/content_detail_components.dart';
import 'widgets/content_menu_launcher.dart';
import 'widgets/sheets/content_source_dialogs.dart';

part 'widgets/content_detail_actions.dart';
part 'widgets/content_detail_picker.dart';


/// Redesigned Content View with morphing marquee header, dominant-color
/// fallback poster, mesh-blurred poster-to-cover transition, staff dropdown,
/// and snapped-in-two `[ + | Read ]` floating/inline capsule.
class ContentDetailScreen extends StatefulWidget {
  const ContentDetailScreen({
    super.key,
    required this.media,
    required this.library,
    this.openChaptersOnStart = false,
    this.personalization,
    this.metadata,
  });

  final MediaItem media;
  final LibraryRepository library;
  final bool openChaptersOnStart;
  final PersonalizationService? personalization;
  final MetadataRepository? metadata;

  static Future<void> open(
    BuildContext context, {
    required MediaItem media,
    required LibraryRepository library,
    bool openChaptersOnStart = false,
  }) {
    return Navigator.of(context).push<void>(
      MangrinPageRoute<void>(
        builder: (_) => ContentDetailScreen(
          media: media,
          library: library,
          openChaptersOnStart: openChaptersOnStart,
        ),
      ),
    );
  }

  @override
  State<ContentDetailScreen> createState() => _ContentDetailScreenState();
}

class _ContentDetailScreenState extends State<ContentDetailScreen> {
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _titleKey = GlobalKey();
  final GlobalKey _inlinePillKey = GlobalKey();

  double _headerProgress = 0.0;
  bool _showFloatingPill = true;
  bool _staffExpanded = false;
  bool _descExpanded = false;
  bool _sourcesExpanded = false;
  MediaItem? _refreshedMedia;
  final ValueNotifier<double> _scrollOffset = ValueNotifier<double>(0.0);

  final ValueNotifier<double> _pullUpProgress = ValueNotifier<double>(0.0);
  bool _fetchingChapters = false;
  bool _navigatingToChapters = false;
  bool _chaptersError = false;
  CachedStackChapters? _cachedChapters;

  bool _cachedMatchesBinding(
    CachedStackChapters? cached,
    TrackedEntry? state,
  ) {
    if (cached == null) return false;
    final stateSource = SourceRouter.rawSourceIdFromExtension(
      state?.sourceExtensionId,
    );
    final cachedSource = SourceRouter.rawSourceIdFromExtension(cached.sourceId);
    if (stateSource != null && stateSource != cachedSource) return false;
    final stateMatch = state?.matchedSourceId;
    if (stateMatch != null &&
        stateMatch.isNotEmpty &&
        cached.matchedId != stateMatch) {
      return false;
    }
    return true;
  }

  CachedStackChapters? _matchingCached(TrackedEntry? state) =>
      _cachedMatchesBinding(_cachedChapters, state) ? _cachedChapters : null;

  void _syncCachedFromShared() {
    final latest = StackContentCache.shared.peek(widget.media.id);
    if (latest != null && mounted && !identical(latest, _cachedChapters)) {
      setState(() => _cachedChapters = latest);
    }
  }


  bool _isFavourite = false;
  bool _favouriteBusy = false;

  PersonalizationService get _personalization =>
      widget.personalization ?? PersonalizationService.shared;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    StackContentCache.shared.addListener(_syncCachedFromShared);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _updateScrollDerived();
      final prefs = MangrinShellScope.maybeOf(context)?.prefs;
      final incognito = prefs?.incognitoMode ?? false;
      final personalize = prefs?.personalizationEnabled ?? true;
      unawaited(
        HistoryService.shared.recordVisited(widget.media, incognito: incognito),
      );
      unawaited(
        _personalization.recordView(
          widget.media,
          enabled: personalize,
          incognito: incognito,
        ),
      );
      unawaited(
        OnDevicePersonalizationEngine.shared.recordDetailTap(
          widget.media,
          enabled: personalize,
          incognito: incognito,
          library: widget.library,
        ),
      );
      unawaited(_hydrateFavouriteStatus());
      unawaited(_hydrateReadingDatesFromAniList());
      if (widget.openChaptersOnStart) {
        unawaited(_triggerLoadChapters());
      }
    });
    unawaited(
      StackContentCache.shared.get(widget.media.id).then((cached) {
        if (mounted && cached != null) {
          setState(() => _cachedChapters = cached);
        }
      }),
    );
  }

  @override
  void dispose() {
    StackContentCache.shared.removeListener(_syncCachedFromShared);
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _scrollOffset.dispose();
    _pullUpProgress.dispose();
    super.dispose();
  }



  void _rebuild(VoidCallback fn) => setState(fn);

  void _onScroll() {
    if (_scrollController.hasClients) {
      _scrollOffset.value = _scrollController.offset;
    }
    _updateScrollDerived();
  }

  void _updateScrollDerived() {
    if (!mounted) return;
    final topPad = MediaQuery.paddingOf(context).top;
    final headerHeight = topPad + 64;

    // 1. Header appears smoothly as title approaches/passes header bottom.
    double nextHeader = 0.0;
    final titleCtx = _titleKey.currentContext;
    if (titleCtx != null) {
      final box = titleCtx.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize) {
        final topY = box.localToGlobal(Offset.zero).dy;
        final bottomY = topY + box.size.height;
        // Start appearing just before title gets clipped; 1.0 when title is past header.
        final startY = headerHeight + 36;
        final endY = headerHeight - 8;
        if (bottomY <= endY) {
          nextHeader = 1.0;
        } else if (topY < startY) {
          nextHeader = ((startY - topY) / (startY - endY + box.size.height))
              .clamp(0.0, 1.0);
        }
      }
    } else if (_scrollController.hasClients) {
      nextHeader = (_scrollController.offset / 220.0).clamp(0.0, 1.0);
    }

    // 2. Floating pill collapses as soon as inline bottom pill enters viewport.
    bool nextFloating = true;
    final inlineCtx = _inlinePillKey.currentContext;
    if (inlineCtx != null) {
      final box = inlineCtx.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize) {
        final screenH = MediaQuery.sizeOf(context).height;
        final topY = box.localToGlobal(Offset.zero).dy;
        if (topY < screenH - 12) {
          nextFloating = false;
        }
      }
    }

    if ((nextHeader - _headerProgress).abs() > 0.02 ||
        nextFloating != _showFloatingPill) {
      setState(() {
        _headerProgress = nextHeader;
        _showFloatingPill = nextFloating;
      });
    }
  }

  Color _resolveDominantColor(MangrinColors colors, MediaItem media) {
    final hex = media.coverColorHex?.replaceAll('#', '').trim();
    if (hex != null && (hex.length == 6 || hex.length == 8)) {
      final parsed = int.tryParse(hex.length == 6 ? 'FF$hex' : hex, radix: 16);
      if (parsed != null) return Color(parsed);
    }
    return Color.lerp(colors.primary, colors.tertiary, 0.55) ?? colors.tertiary;
  }

  /// Refreshes content metadata, AniList favourite state, and reading dates
  /// without touching chapter lists or chapter caches.
  Future<void> _refreshContentDetails() async {
    final state = widget.library.stateFor(widget.media.id);
    final currentMedia = state?.media ?? _refreshedMedia ?? widget.media;
    final metadataRepo =
        widget.metadata ?? MangrinShellScope.maybeOf(context)?.metadata;
    String? metadataError;

    await Future.wait<void>([
      () async {
        if (metadataRepo == null) return;
        try {
          final latest = await metadataRepo.refreshMedia(currentMedia);
          if (latest == null || !mounted) return;
          if (widget.library.stateFor(latest.id) != null) {
            await widget.library.updateMediaMetadata(latest);
          } else {
            setState(() => _refreshedMedia = latest);
          }
        } catch (_) {
          metadataError = 'Could not refresh details';
        }
      }(),
      _hydrateFavouriteStatus(),
      _hydrateReadingDatesFromAniList(),
    ]);

    if (mounted && metadataError != null) {
      showMangrinSnackBar(context, metadataError!, isError: true);
    }
  }

  String _anilistShareUrl(MediaItem media) {
    final site = media.siteUrl?.trim();
    if (site != null && site.isNotEmpty) return site;
    final anilistId = TrackingSyncService.parseAniListMediaId(media.id);
    if (anilistId != null) return 'https://anilist.co/manga/$anilistId';
    return '';
  }

  Future<void> _hydrateFavouriteStatus() async {
    if (!mounted) return;
    final auth = MangrinShellScope.maybeOf(context)?.anilistAuth;
    if (auth == null || !auth.isLoggedIn) return;
    final mediaId = TrackingSyncService.parseAniListMediaId(widget.media.id);
    if (mediaId == null) return;
    try {
      final fav = await auth.fetchIsFavourite(mediaId);
      if (fav != null && mounted && fav != _isFavourite) {
        setState(() => _isFavourite = fav);
      }
    } catch (_) {}
  }

  Future<void> _handleShareAniListCard(MediaItem media) async {
    final url = _anilistShareUrl(media);
    final text = url.isNotEmpty ? '${media.title}\n$url' : media.title;
    final ok = await NativePlatformService.instance.shareText(
      text,
      subject: media.title,
    );
    if (!ok && mounted) {
      showMangrinSnackBar(
        context,
        'Could not open share sheet',
        isError: true,
      );
    }
  }

  Future<void> _handleToggleFavourite(MediaItem media) async {
    if (_favouriteBusy) return;
    final auth = MangrinShellScope.maybeOf(context)?.anilistAuth;
    if (auth == null || !auth.isLoggedIn) {
      showMangrinSnackBar(
        context,
        'Sign in to AniList in You → Accounts to add favourites',
        tone: MangrinToastTone.info,
      );
      return;
    }
    final mediaId = TrackingSyncService.parseAniListMediaId(media.id);
    if (mediaId == null) {
      showMangrinSnackBar(
        context,
        'This title is not linked to AniList',
        tone: MangrinToastTone.warning,
      );
      return;
    }

    final prev = _isFavourite;
    setState(() {
      _isFavourite = !prev;
      _favouriteBusy = true;
    });
    try {
      final next = await auth.toggleFavourite(mediaId);
      if (!mounted) return;
      setState(() {
        _isFavourite = next;
        _favouriteBusy = false;
      });
      showMangrinSnackBar(
        context,
        next
            ? 'Added to AniList favourites'
            : 'Removed from AniList favourites',
        tone: next ? MangrinToastTone.success : MangrinToastTone.info,
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isFavourite = prev;
        _favouriteBusy = false;
      });
      showMangrinSnackBar(
        context,
        'Could not update AniList favourites',
        isError: true,
      );
    }
  }

  Future<void> _launchUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) {
        showMangrinSnackBar(context, 'Could not open link', isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final topPad = MediaQuery.paddingOf(context).top;

    return Scaffold(
      backgroundColor: colors.background,
      body: ListenableBuilder(
        listenable: Listenable.merge([
          widget.library,
          ChapterDownloadService.shared,
        ]),
        builder: (context, _) {
          final state = widget.library.stateFor(widget.media.id);
          final media = state?.media ?? _refreshedMedia ?? widget.media;
          final dominant = _resolveDominantColor(colors, media);
          final tracked = state?.inStack == true ? state : null;
          final matchingCached = _matchingCached(state);
          final authoritativeAniListTotal =
              !media.totalChaptersFromSource &&
                  media.totalChapters != null &&
                  media.totalChapters! > 0
              ? media.totalChapters
              : null;
          final effectiveTotalChapters =
              (matchingCached?.chapterCountFromSource == true &&
                  authoritativeAniListTotal != null)
              ? authoritativeAniListTotal
              : (matchingCached?.confirmedChapterCount ?? media.totalChapters);
          final activeTitleDownloads = ChapterDownloadService.shared.queue
              .where(
                (t) =>
                    t.mediaId == media.id &&
                    (t.status == DownloadTaskStatus.queued ||
                        t.status == DownloadTaskStatus.downloading),
              )
              .length;
          final showReadingDates =
              tracked != null ||
              state?.startDate != null ||
              state?.endDate != null;
          final startDateLabel = state?.startDate != null
              ? formatReadingDate(state!.startDate!)
              : 'Not set';
          final endDateLabel = state?.endDate != null
              ? formatReadingDate(state!.endDate!)
              : (tracked?.status == ReadingStatus.completed
                    ? 'Not set'
                    : '—');
          final hasBanner = media.bannerUrl != null && media.bannerUrl!.isNotEmpty;
          final synopsisText = TextUtils.cleanHtmlText(media.synopsis ?? '');
          final isLongDesc = synopsisText.length > 170;

          final primaryCredit = _primaryCredit(media);
          final hasExtraStaff = media.staff.length > 1 ||
              (primaryCredit != null && primaryCredit.length > 26);

          final allLinks = <MediaExternalLink>[
            ...media.externalLinks,
            if (media.siteUrl != null &&
                media.siteUrl!.isNotEmpty &&
                !media.externalLinks.any((l) => l.url == media.siteUrl))
              MediaExternalLink(site: 'AniList', url: media.siteUrl!),
          ];

          return Stack(
            children: [
              // Pinned banner backdrop: stays completely stationary on
              // pull-down refresh (`offset <= 0`) and moves up with the body
              // on normal downward scrolling (`offset > 0`) so shader fades
              // and embedded trailers never stretch or detach.
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: ValueListenableBuilder<double>(
                  valueListenable: _scrollOffset,
                  child: ContentPinnedBanner(
                    media: media,
                    hasBanner: hasBanner,
                    dominantColor: dominant,
                    topPad: topPad,
                    trailerEnabled: !widget.library.isTracked(media.id),
                    externalScrollListenable: _scrollOffset,
                  ),
                  builder: (_, offset, child) => Transform.translate(
                    key: const ValueKey('content_pinned_banner_transform'),
                    offset: Offset(0, -math.max(0.0, offset)),
                    child: child,
                  ),
                ),
              ),
              NotificationListener<ScrollNotification>(
                onNotification: (notification) {
                  if (notification.metrics.axis == Axis.vertical &&
                      notification.metrics.maxScrollExtent > 0) {
                    final over = notification.metrics.pixels -
                        notification.metrics.maxScrollExtent;
                    if (over > 0) {
                      final next = (over / 88.0).clamp(0.0, 1.0);
                      if ((next - _pullUpProgress.value).abs() > 0.025) {
                        _pullUpProgress.value = next;
                      }
                      if (next >= 0.96 &&
                          !_fetchingChapters &&
                          !_navigatingToChapters &&
                          !_chaptersError) {
                        _pullUpProgress.value = 0.0;
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted &&
                              !_fetchingChapters &&
                              !_navigatingToChapters &&
                              !_chaptersError) {
                            _triggerLoadChapters();
                          }
                        });
                      }
                    } else if (_pullUpProgress.value > 0) {
                      _pullUpProgress.value = 0.0;
                    }
                  }
                  return false;
                },
                child: RefreshIndicator(
                  color: colors.primary,
                  backgroundColor: colors.surfaceElevated,
                  edgeOffset: topPad + 56,
                  onRefresh: _refreshContentDetails,
                  child: CustomScrollView(
                    controller: _scrollController,
                    physics: const AlwaysScrollableScrollPhysics(
                      parent: BouncingScrollPhysics(),
                    ),
                    slivers: [
                      SliverToBoxAdapter(
                        child: ContentHeroCover(
                          media: media,
                          customCoverPath: state?.customCoverPath,
                          dominantColor: dominant,
                          topPad: topPad,
                        ),
                      ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      20,
                      14,
                      20,
                      28 + MediaQuery.paddingOf(context).bottom,
                    ),
                    sliver: SliverList(
                      delegate: SliverChildListDelegate([
                        // Title under cover
                        Center(
                          child: Text(
                            media.title,
                            key: _titleKey,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 23,
                              fontWeight: FontWeight.w800,
                              color: colors.onBackground,
                              height: 1.18,
                            ),
                          ),
                        ),
                        if (media.subtitle != null &&
                            media.subtitle!.trim().isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Center(
                            child: Text(
                              media.subtitle!,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: colors.mutedInk,
                              ),
                            ),
                          ),
                        ],
                        // Author / Staff with optional dropdown
                        if (primaryCredit != null) ...[
                          const SizedBox(height: 10),
                          Center(
                            child: GestureDetector(
                              onTap: hasExtraStaff
                                  ? () => setState(
                                        () => _staffExpanded = !_staffExpanded,
                                      )
                                  : null,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: Text(
                                      primaryCredit,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: colors.mutedInk,
                                      ),
                                    ),
                                  ),
                                  if (hasExtraStaff) ...[
                                    const SizedBox(width: 4),
                                    AnimatedRotation(
                                      turns: _staffExpanded ? 0.5 : 0.0,
                                      duration:
                                          const Duration(milliseconds: 220),
                                      child: Icon(
                                        Icons.keyboard_arrow_down_rounded,
                                        size: 18,
                                        color: colors.mutedInk,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                          AnimatedCrossFade(
                            firstChild: const SizedBox.shrink(),
                            secondChild: Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: colors.surfaceElevated,
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: media.staff
                                      .map(
                                        (s) => Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 3,
                                          ),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  s.name,
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w700,
                                                    color: colors.onBackground,
                                                  ),
                                                ),
                                              ),
                                              Text(
                                                s.role,
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: colors.mutedInk,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      )
                                      .toList(),
                                ),
                              ),
                            ),
                            crossFadeState: _staffExpanded
                                ? CrossFadeState.showSecond
                                : CrossFadeState.showFirst,
                            duration: const Duration(milliseconds: 240),
                          ),
                        ],
                        const SizedBox(height: 12),
                        // Format (+ reading status badge when tracked, separate from categories)
                        Center(
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            alignment: WrapAlignment.center,
                            children: [
                              BadgeChip(
                                label: media.format.label,
                                bg: colors.surfaceElevated,
                                fg: colors.onBackground,
                              ),
                              if (tracked != null)
                                BadgeChip(
                                  label: tracked.status.label,
                                  bg: colors.secondaryTint,
                                  fg: colors.secondaryInk,
                                  icon: switch (tracked.status) {
                                    ReadingStatus.reading =>
                                      Icons.menu_book_rounded,
                                    ReadingStatus.planToRead =>
                                      Icons.schedule_rounded,
                                    ReadingStatus.completed =>
                                      Icons.check_circle_rounded,
                                    ReadingStatus.onHold =>
                                      Icons.pause_circle_rounded,
                                    ReadingStatus.dropped =>
                                      Icons.cancel_rounded,
                                  },
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (tracked != null &&
                            effectiveTotalChapters != null &&
                            effectiveTotalChapters > 0) ...[
                          MangrinSquiggleProgressBar(
                            value:
                                (tracked.chaptersRead / effectiveTotalChapters)
                                    .clamp(0.0, 1.0),
                            activeColor: colors.primary,
                            trackColor: colors.surfaceControl,
                          ),
                          const SizedBox(height: 2),
                          Align(
                            alignment: Alignment.centerRight,
                            child: Text(
                              '${formatChapterNumber(tracked.chaptersRead)} / $effectiveTotalChapters read',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: colors.mutedInk,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                        // Rating, Status & Chapter Count side by side
                        Row(
                          children: [
                            Expanded(
                              child: StatBox(
                                label: 'Rating',
                                value: media.averageScore != null
                                    ? '${media.averageScore!.toStringAsFixed(1)}/10'
                                    : 'N/A',
                                accent: colors.primaryInk,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: StatBox(
                                label: 'Status',
                                value: media.publishingStatus.label,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: StatBox(
                                label: 'Chapters',
                                value: effectiveTotalChapters != null
                                    ? '$effectiveTotalChapters'
                                    : 'Ongoing',
                              ),
                            ),
                          ],
                        ),
                        if (showReadingDates) ...[
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: Material(
                                  color: colors.surfaceElevated,
                                  borderRadius: BorderRadius.circular(18),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(18),
                                    onTap: () =>
                                        ContentMenuLauncher.showTracking(
                                      context,
                                      menu: _buildMenuContext(),
                                    ),
                                    child: StatBox(
                                      label: 'Started',
                                      value: startDateLabel,
                                      accent: state?.startDate != null
                                          ? colors.onBackground
                                          : colors.mutedInk,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Material(
                                  color: colors.surfaceElevated,
                                  borderRadius: BorderRadius.circular(18),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(18),
                                    onTap: () =>
                                        ContentMenuLauncher.showTracking(
                                      context,
                                      menu: _buildMenuContext(),
                                    ),
                                    child: StatBox(
                                      label: 'Finished',
                                      value: endDateLabel,
                                      accent: state?.endDate != null
                                          ? colors.onBackground
                                          : colors.mutedInk,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                        // Tags & Genres (tapping redirects to Home Search with filter applied)
                        if (media.genres.isNotEmpty ||
                            media.tags.isNotEmpty) ...[
                          const SizedBox(height: 20),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              ...media.genres.map(
                                (g) => BadgeChip(
                                  label: g,
                                  bg: colors.surfaceElevated,
                                  fg: colors.onBackground,
                                  onTap: () {
                                    final scope =
                                        MangrinShellScope.maybeOf(context);
                                    if (scope != null) {
                                      scope.onOpenHomeFilter(genre: g);
                                      Navigator.of(context)
                                          .popUntil((r) => r.isFirst);
                                    }
                                  },
                                ),
                              ),
                              ...media.tags.take(8).map(
                                    (t) => BadgeChip(
                                      label: '#$t',
                                      bg: colors.surfaceControl,
                                      fg: colors.mutedInk,
                                      onTap: () {
                                        final scope =
                                            MangrinShellScope.maybeOf(context);
                                        if (scope != null) {
                                          scope.onOpenHomeFilter(tag: t);
                                          Navigator.of(context)
                                              .popUntil((r) => r.isFirst);
                                        }
                                      },
                                    ),
                                  ),
                            ],
                          ),
                        ],
                        // Description with Show more
                        if (synopsisText.isNotEmpty) ...[
                          const SizedBox(height: 20),
                          AnimatedCrossFade(
                            alignment: Alignment.topLeft,
                            duration: const Duration(milliseconds: 240),
                            sizeCurve: Curves.easeOutCubic,
                            crossFadeState: _descExpanded
                                ? CrossFadeState.showSecond
                                : CrossFadeState.showFirst,
                            firstChild: Text(
                              synopsisText,
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.5,
                                color:
                                    colors.onBackground.withValues(alpha: 0.86),
                              ),
                            ),
                            secondChild: Text(
                              synopsisText,
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.5,
                                color:
                                    colors.onBackground.withValues(alpha: 0.86),
                              ),
                            ),
                          ),
                          if (isLongDesc)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton(
                                onPressed: () => setState(
                                  () => _descExpanded = !_descExpanded,
                                ),
                                style: TextButton.styleFrom(
                                  padding: EdgeInsets.zero,
                                  foregroundColor: colors.primaryInk,
                                ),
                                child: Text(
                                  _descExpanded ? 'Show less' : 'Show more',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                        ],
                        // Sources & Official Links (collapsed by default)
                        if (allLinks.isNotEmpty) ...[
                          const SizedBox(height: 18),
                          Material(
                            color: Colors.transparent,
                            borderRadius: BorderRadius.circular(14),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              key: const ValueKey('content_sources_toggle'),
                              onTap: () => setState(
                                () => _sourcesExpanded = !_sourcesExpanded,
                              ),
                              borderRadius: BorderRadius.circular(14),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 6,
                                ),
                                child: Row(
                                  children: [
                                    Text(
                                      'Sources',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        color: colors.onBackground,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: colors.surfaceControl,
                                        borderRadius:
                                            BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        '${allLinks.length}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: colors.mutedInk,
                                        ),
                                      ),
                                    ),
                                    const Spacer(),
                                    AnimatedRotation(
                                      turns: _sourcesExpanded ? 0.5 : 0.0,
                                      duration:
                                          const Duration(milliseconds: 220),
                                      curve: Curves.easeOutCubic,
                                      child: Icon(
                                        Icons.keyboard_arrow_down_rounded,
                                        size: 20,
                                        color: colors.mutedInk,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          AnimatedCrossFade(
                            alignment: Alignment.topLeft,
                            duration: const Duration(milliseconds: 240),
                            sizeCurve: Curves.easeOutCubic,
                            crossFadeState: _sourcesExpanded
                                ? CrossFadeState.showSecond
                                : CrossFadeState.showFirst,
                            firstChild: const SizedBox(width: double.infinity),
                            secondChild: Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: allLinks
                                    .map(
                                      (link) => ActionChip(
                                        avatar:
                                            ServiceBrandIcon.forLinkOrFallback(
                                          site: link.site,
                                          url: link.url,
                                          size: 18,
                                          fallbackColor: colors.primaryInk,
                                        ),
                                        label: Text(
                                          link.site,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            color: colors.onBackground,
                                          ),
                                        ),
                                        backgroundColor: colors.surfaceElevated,
                                        side: BorderSide.none,
                                        shape: const StadiumBorder(),
                                        onPressed: () => _launchUrl(link.url),
                                      ),
                                    )
                                    .toList(),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 26),
                        // Inline Snapped-in-Two [ Menu | Read ] Pill at bottom
                        KeyedSubtree(
                          key: _inlinePillKey,
                          child: ContentActionPill(
                            tracked: state,
                            loading: _fetchingChapters,
                            activeDownloadCount: activeTitleDownloads,
                            menu: _buildMenuContext(),
                            onReadTap: () =>
                                _triggerLoadChapters(openReaderDirectly: true),
                          ),
                        ),
                        const SizedBox(height: 22),
                        // Pull-up circle-arrow trigger for Chapters View (becomes Retry on error)
                        Center(
                          child: GestureDetector(
                            onTap: _triggerLoadChapters,
                            child: Column(
                              children: [
                                SizedBox(
                                  width: 48,
                                  height: 48,
                                  child: Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      if (_fetchingChapters)
                                        CircularProgressIndicator(
                                          strokeWidth: 2.8,
                                          color: colors.primary,
                                        )
                                      else
                                        ValueListenableBuilder<double>(
                                          valueListenable: _pullUpProgress,
                                          builder: (_, value, _) =>
                                              CircularProgressIndicator(
                                            value: _chaptersError ? 1.0 : value,
                                            strokeWidth: 2.8,
                                            backgroundColor: colors.tertiary
                                                .withValues(alpha: 0.2),
                                            color: _chaptersError
                                                ? colors.primary
                                                : colors.secondary,
                                          ),
                                        ),
                                      Icon(
                                        _chaptersError
                                            ? Icons.refresh_rounded
                                            : Icons.arrow_upward_rounded,
                                        size: 20,
                                        color: _chaptersError
                                            ? colors.primaryInk
                                            : colors.onBackground,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  _fetchingChapters
                                      ? 'Loading chapters...'
                                      : _chaptersError
                                          ? 'Retry chapters'
                                          : 'Pull up for chapters',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: _chaptersError
                                        ? colors.primaryInk
                                        : colors.mutedInk,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 28),
                      ]),
                    ),
                  ),
                ],
                  ),
                ),
              ),

              // Morphing Content View Header (appears when title scrolls out)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  ignoring: _headerProgress < 0.45,
                  child: Opacity(
                    opacity: _headerProgress,
                    child: ContentMorphHeader(
                      title: media.title,
                      topPad: topPad,
                      active: _headerProgress >= 0.45,
                      rightInset: 144,
                      onBack: () => Navigator.of(context).pop(),
                    ),
                  ),
                ),
              ),

              // Single persistent opaque back button (no double-button ghosting)
              Positioned(
                top: topPad + 10,
                left: 16,
                child: OpaqueBackButton(
                  onTap: () => Navigator.of(context).pop(),
                ),
              ),

              // Top-right broken-pill Share & AniList Favourite control
              Positioned(
                top: topPad + 10,
                right: 16,
                child: ContentShareFavouritePill(
                  isFavourite: _isFavourite,
                  busy: _favouriteBusy,
                  onShare: () => unawaited(_handleShareAniListCard(media)),
                  onToggleFavourite: () =>
                      unawaited(_handleToggleFavourite(media)),
                ),
              ),

              // Floating Snapped-in-Two Pill (collapses when inline pill appears)
              Positioned(
                left: 20,
                right: 20,
                bottom: MediaQuery.paddingOf(context).bottom + 16,
                child: IgnorePointer(
                  ignoring: !_showFloatingPill,
                  child: AnimatedSlide(
                    offset:
                        _showFloatingPill ? Offset.zero : const Offset(0, 1.4),
                    duration: const Duration(milliseconds: 280),
                    curve: Curves.easeOutCubic,
                    child: AnimatedOpacity(
                      opacity: _showFloatingPill ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 220),
                      child: ContentActionPill(
                        tracked: state,
                        loading: _fetchingChapters,
                        activeDownloadCount: activeTitleDownloads,
                        menu: _buildMenuContext(),
                        onReadTap: () =>
                            _triggerLoadChapters(openReaderDirectly: true),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  String? _primaryCredit(MediaItem media) {
    if (media.staff.isEmpty) return null;
    final preferred = media.staff.where(
      (s) =>
          s.role.toLowerCase().contains('story') ||
          s.role.toLowerCase().contains('art') ||
          s.role.toLowerCase().contains('author'),
    );
    final chosen = preferred.isNotEmpty ? preferred.first : media.staff.first;
    return '${chosen.name} (${chosen.role})';
  }
}
