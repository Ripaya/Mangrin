import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/mangrin_theme.dart';
import '../../../../data/models/media_item.dart';
import '../../../../data/models/source_models.dart';
import '../../../../data/models/tracked_entry.dart';
import '../../../../data/repositories/app_preferences_repository.dart';
import '../../../../data/repositories/library_repository.dart';
import '../../../../data/services/anilist_auth_service.dart';
import '../../../../data/services/mahomi/mahomi_models.dart';
import '../../../../data/services/source_router.dart';
import '../../../../data/services/stack_content_cache.dart';
import '../../../shell/widgets/mangrin_controls.dart';
import '../../../shell/widgets/mangrin_glass.dart';

/// Callback invoked when the user changes source/language/scanlator/match so
/// the hosting screen (`ContentDetailScreen` or `ChaptersScreen`) reloads.
typedef SourceSettingsChanged = Future<void> Function({
  String? sourceId,
  bool clearSource,
  String? language,
  bool clearLanguage,
  String? scanlator,
  bool clearScanlator,
  bool? stickToScanlator,
  MahomiSearchCandidate? manualMatch,
  bool clearManualMatch,
});

/// Shared parameters passed identically from both `ContentDetailScreen` and
/// `ChaptersScreen` into the pill menu launcher and every section popup.
class ContentMenuContext {
  const ContentMenuContext({
    required this.media,
    required this.library,
    this.prefs,
    this.anilistAuth,
    this.chapters = const [],
    this.activeLanguage,
    this.availableLanguages = const [],
    this.scanlators = const [],
    this.scanlatorChapterCounts = const {},
    this.primaryScanlator,
    this.activeScanlator,
    this.matchedSourceId,
    this.matchedTitle,
    this.confirmedChapterCount,
    this.chapterCountFromSource = false,
    this.onSourceChanged,
    this.ensureChaptersLoaded,
  });

  final MediaItem media;
  final LibraryRepository library;
  final AppPreferencesRepository? prefs;
  final AniListAuthService? anilistAuth;
  final List<DEpisode> chapters;
  final String? activeLanguage;
  final List<String> availableLanguages;
  final List<String> scanlators;
  final Map<String, int> scanlatorChapterCounts;
  final String? primaryScanlator;
  final String? activeScanlator;
  final String? matchedSourceId;
  final String? matchedTitle;
  final int? confirmedChapterCount;
  final bool chapterCountFromSource;
  final SourceSettingsChanged? onSourceChanged;
  final Future<List<DEpisode>> Function()? ensureChaptersLoaded;

  bool cacheMatchesBinding(CachedStackChapters? cache, TrackedEntry? state) {
    if (cache == null) return false;
    final wantedSource = SourceRouter.rawSourceIdFromExtension(
      state?.sourceExtensionId,
    );
    final cachedSource = SourceRouter.rawSourceIdFromExtension(cache.sourceId);
    if (wantedSource != null && wantedSource != cachedSource) return false;
    final wantedMatch = state?.matchedSourceId;
    if (wantedMatch != null &&
        wantedMatch.isNotEmpty &&
        cache.matchedId != wantedMatch) {
      return false;
    }
    return true;
  }

  CachedStackChapters? resolveCache(CachedStackChapters? cache) {
    final state = library.stateFor(media.id);
    return cacheMatchesBinding(cache, state) ? cache : null;
  }

  int? resolveTotalChapters(CachedStackChapters? matching) {
    if (matching?.confirmedChapterCount != null &&
        matching!.confirmedChapterCount! > 0) {
      return matching.confirmedChapterCount;
    }
    if (confirmedChapterCount != null && confirmedChapterCount! > 0) {
      return confirmedChapterCount;
    }
    return media.totalChapters;
  }
}

/// Shared frosted modal shell giving every focused section popup and the pill
/// menu picker consistent geometry, drag handle, header, and close button.
class ContentSheetShell extends StatelessWidget {
  const ContentSheetShell({
    super.key,
    required this.title,
    this.subtitle,
    this.subtitleAccent = false,
    this.notice,
    this.noticeIsError = false,
    this.maxHeightFactor = 0.84,
    required this.child,
  });

  final String title;
  final String? subtitle;
  final bool subtitleAccent;
  final String? notice;
  final bool noticeIsError;
  final double maxHeightFactor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final mq = MediaQuery.of(context);
    final bottomInset = mq.viewInsets.bottom;
    final available =
        (mq.size.height - mq.padding.top - bottomInset - 36.0).clamp(
          140.0,
          mq.size.height * maxHeightFactor,
        );
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceBg = isDark ? colors.surfaceElevated : colors.background;

    return Padding(
      padding: EdgeInsets.fromLTRB(12, 16, 12, 12 + bottomInset),
      child: MangrinGlassSurface(
        borderRadius: BorderRadius.circular(MangrinSpecs.sheetRadius),
        blurSigma: 12,
        tintColor: surfaceBg,
        tintOpacity: isDark ? 0.84 : 0.88,
        rimWidth: 0.0,
        shadows: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.26 : 0.08),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
        child: Material(
          type: MaterialType.transparency,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: available),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const MangrinSheetHandle(),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: colors.onBackground,
                                ),
                              ),
                              if (subtitle != null && subtitle!.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  subtitle!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: subtitleAccent
                                        ? colors.primaryInk
                                        : colors.mutedInk,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close',
                          onPressed: () => Navigator.of(context).pop(),
                          icon: Icon(
                            Icons.close_rounded,
                            color: colors.mutedInk,
                          ),
                        ),
                      ],
                    ),
                    if (notice != null && notice!.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: noticeIsError
                              ? colors.primaryTint
                              : colors.surfaceControl,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          notice!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: noticeIsError
                                ? colors.primaryInk
                                : colors.onBackground,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Flexible(
                      child: SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        child: child,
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

/// Shared modal launcher helper matching Mangrin's transparent frosted sheets.
Future<T?> showContentFrostedSheet<T>(
  BuildContext context,
  WidgetBuilder builder,
) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: builder,
  );
}
