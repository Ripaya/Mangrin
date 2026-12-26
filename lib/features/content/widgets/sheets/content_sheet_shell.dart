import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/mangrin_theme.dart';
import '../../../../data/models/media_item.dart';
import '../../../../data/models/source_models.dart';
import '../../../../data/models/tracked_entry.dart';
import '../../../../data/repositories/app_preferences_repository.dart';
import '../../../../data/repositories/library_repository.dart';
import '../../../../data/services/anilist_auth_service.dart';
import '../../../../data/services/mahomi_service.dart';
import '../../../../data/services/stack_content_cache.dart';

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
    final wantedSource = MahomiService.sourceIdFromExtension(
      state?.sourceExtensionId,
    );
    final cachedSource = MahomiService.sourceIdFromExtension(cache.sourceId);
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
    this.maxHeightFactor = 0.84,
    required this.child,
  });

  final String title;
  final String? subtitle;
  final bool subtitleAccent;
  final double maxHeightFactor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * maxHeightFactor;

    return Padding(
      padding: EdgeInsets.fromLTRB(12, 24, 12, 12 + bottomInset),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(MangrinSpecs.sheetRadius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: Material(
            color: colors.background.withValues(alpha: 0.94),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(MangrinSpecs.sheetRadius),
              side: BorderSide(color: colors.tertiary.withValues(alpha: 0.28)),
            ),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxHeight),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: colors.tertiary.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 12),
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
                    const SizedBox(height: 12),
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
