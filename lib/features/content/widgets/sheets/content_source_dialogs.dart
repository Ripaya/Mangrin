import 'package:material_ui/material_ui.dart';

import '../../../../data/models/media_item.dart';
import '../../../../data/repositories/library_repository.dart';
import '../../../../data/services/mahomi_service.dart';
import '../../../../data/services/stack_content_cache.dart';

/// Prompts the user to complete a Cloudflare / bot check in an in-app WebView.
///
/// Returns `true` if verification succeeded, `false` if the WebView flow was
/// opened but did not complete, or `null` if the user cancelled the dialog.
Future<bool?> showMahomiChallengeDialog(
  BuildContext context,
  MahomiChallengeException error, {
  String title = 'Cloudflare / Bot Check',
}) async {
  final openWv = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(error.message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Open WebView'),
        ),
      ],
    ),
  );
  if (openWv != true) return null;
  return MahomiService.shared.solveChallengeForSource(error.sourceId);
}

/// Prompts the user for explicit consent before switching sources, stating
/// the exact reason and explaining that saved page offsets may reset.
Future<bool> showSourceSwitchConsentDialog(
  BuildContext context, {
  required String currentSourceName,
  String? nextSourceName,
  required String reason,
}) async {
  final target = nextSourceName != null && nextSourceName.isNotEmpty
      ? nextSourceName
      : 'another available source';
  final confirmLabel = nextSourceName != null && nextSourceName.isNotEmpty
      ? 'Switch to $nextSourceName'
      : 'Try another source';
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Switch Source?'),
      content: Text(
        '$currentSourceName could not continue: $reason\n\n'
        'Switching to $target may change chapter numbering, scanlators, '
        'and will reset saved page position (chapter progress stays safe).',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Keep current'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// Shows a bottom sheet letting the user pick a chapter language.
Future<String?> showMahomiLanguagePickerSheet(
  BuildContext context, {
  required List<String> availableLanguages,
  required String title,
  String? reason,
  String? selectedLanguage,
}) {
  return showModalBottomSheet<String>(
    context: context,
    builder: (ctx) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            title: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            subtitle: reason != null && reason.isNotEmpty
                ? Text(reason)
                : null,
          ),
          for (final code in availableLanguages)
            ListTile(
              title: Text(
                MahomiService.knownLanguages[code] ?? code.toUpperCase(),
              ),
              trailing: code == selectedLanguage
                  ? const Icon(Icons.check_rounded)
                  : null,
              onTap: () => Navigator.of(ctx).pop(code),
            ),
          ListTile(
            leading: const Icon(Icons.close_rounded),
            title: const Text('Keep current'),
            onTap: () => Navigator.of(ctx).pop(null),
          ),
        ],
      ),
    ),
  );
}

/// Caches a loaded chapter list in [StackContentCache] and persists the
/// matching source/language/scanlator binding in [LibraryRepository].
Future<CachedStackChapters> persistMahomiLoadResult({
  required MediaItem media,
  required MahomiLoadResult result,
  required LibraryRepository library,
  required bool? sourcePinned,
  String? fallbackSourceId,
  String? preferredLanguage,
  String? preferredScanlator,
  bool stickToScanlator = false,
}) async {
  final cached = CachedStackChapters(
    chapters: result.chapters,
    language: result.language,
    availableLanguages: result.availableLanguages,
    scanlators: result.scanlators,
    cachedAt: DateTime.now(),
    matchedId: result.matchedId,
    matchedTitle: result.matchedTitle,
    matchedUrl: result.matchedUrl,
    matchedSlug: result.matchedSlug,
    sourceId: result.source.id,
    sourceName: result.source.name,
    sourceBaseUrl: result.source.baseUrl,
    primaryScanlator: result.primaryScanlator,
    primaryScanlatorMaxChapter: result.primaryScanlatorMaxChapter,
    continuationScanlators: result.continuationScanlators,
    scanlatorChapterCounts: result.scanlatorChapterCounts,
    confirmedChapterCount: result.confirmedChapterCount,
    chapterCountFromSource: result.chapterCountFromSource,
  );
  await StackContentCache.shared.put(media.id, cached);
  await library.saveChapterBinding(
    media: media,
    sourceExtensionId:
        result.source.id ??
        (fallbackSourceId == null ? 'mahomi' : 'mahomi:$fallbackSourceId'),
    sourcePinned: sourcePinned,
    preferredLanguage: preferredLanguage,
    preferredScanlator: preferredScanlator,
    stickToScanlator: stickToScanlator,
    matchedSourceId: result.matchedId,
    matchedTitle: result.matchedTitle,
    matchedUrl: result.matchedUrl,
    matchedSlug: result.matchedSlug,
    confirmedChapterCount: result.confirmedChapterCount,
    chapterCountFromSource: result.chapterCountFromSource,
    confirmedByAniList: result.confirmedByAniList,
    anilistConfirmedNoCount: result.anilistConfirmedNoCount,
    latestChapterNumber: result.sourceChapterCount?.toDouble(),
  );
  return cached;
}
