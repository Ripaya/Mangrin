import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../core/utils/chapter_utils.dart';
import '../../../data/services/chapter_download_service.dart';
import '../../../data/services/mahomi_service.dart';
import 'sheets/content_downloads_sheet.dart';
import 'sheets/content_extras_sheet.dart';
import 'sheets/content_sheet_shell.dart';
import 'sheets/content_source_sheet.dart';
import 'sheets/content_tracking_sheet.dart';

export 'sheets/content_downloads_sheet.dart';
export 'sheets/content_extras_sheet.dart';
export 'sheets/content_sheet_shell.dart'
    show ContentMenuContext, SourceSettingsChanged;
export 'sheets/content_source_sheet.dart';
export 'sheets/content_tracking_sheet.dart';

/// Compact pull-up pill menu shown when tapping the Menu button beside `Read`
/// on both `ContentDetailScreen` and `ChaptersScreen`.
///
/// Each pill opens its own dedicated frosted popup sheet so the UI stays clean
/// and uncluttered instead of cramming 4 dense tabs into one dialog.
class ContentMenuLauncher {
  const ContentMenuLauncher._();

  static Future<void> showMenu(
    BuildContext context, {
    required ContentMenuContext menu,
  }) {
    return showContentFrostedSheet<void>(
      context,
      (_) => _ContentPillMenuSheet(menu: menu),
    );
  }

  static Future<void> showSource(
    BuildContext context, {
    required ContentMenuContext menu,
  }) => ContentSourceSheet.show(context, menu);

  static Future<void> showTracking(
    BuildContext context, {
    required ContentMenuContext menu,
  }) => ContentTrackingSheet.show(context, menu);

  static Future<void> showDownloads(
    BuildContext context, {
    required ContentMenuContext menu,
  }) => ContentDownloadsSheet.show(context, menu);

  static Future<void> showExtras(
    BuildContext context, {
    required ContentMenuContext menu,
  }) => ContentExtrasSheet.show(context, menu);
}

class _ContentPillMenuSheet extends StatelessWidget {
  const _ContentPillMenuSheet({required this.menu});

  final ContentMenuContext menu;

  void _openSection(
    BuildContext context,
    Future<void> Function(BuildContext hostContext, ContentMenuContext menu)
    opener,
  ) {
    final hostContext = Navigator.of(context).context;
    Navigator.of(context).pop();
    opener(hostContext, menu);
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final downloads = ChapterDownloadService.shared;

    return ListenableBuilder(
      listenable: Listenable.merge([menu.library, downloads]),
      builder: (context, _) {
        final record = menu.library.stateFor(menu.media.id);
        final inStack = record?.inStack == true;
        final rawSourceId = MahomiService.sourceIdFromExtension(
          record?.sourceExtensionId,
        );
        final sourceSubtitle = rawSourceId != null
            ? (record?.sourcePinned == true
                  ? MahomiService.shared.sourceDisplayName(rawSourceId)
                  : 'Auto · ${MahomiService.shared.sourceDisplayName(rawSourceId)}')
            : 'Auto';
        final trackingSubtitle = inStack
            ? (record!.chaptersRead > 0
                  ? '${record.status.label} · Ch ${formatChapterNumber(record.chaptersRead)}'
                  : record.status.label)
            : 'Not in Stack';
        final offlineCount = countOfflineChapters(
          record?.downloadedChapterKeys ?? const {},
        );
        final activeQueue = downloads.queue
            .where(
              (t) =>
                  t.mediaId == menu.media.id &&
                  t.status != DownloadTaskStatus.completed,
            )
            .length;
        final downloadsSubtitle = [
          if (offlineCount > 0) '$offlineCount offline',
          if (activeQueue > 0) '$activeQueue queued',
          if (offlineCount == 0 && activeQueue == 0) 'Offline & presets',
        ].join(' · ');

        final extrasCount = record?.customTags.length ?? 0;
        final extrasSubtitle = [
          if (record != null && record.rereads > 0)
            '${record.rereads} re-reads',
          if (extrasCount > 0) '$extrasCount lists',
          if (record?.notes.trim().isNotEmpty == true) 'Has notes',
        ].join(' · ');

        return ContentSheetShell(
          title: menu.media.title,
          subtitle: inStack ? 'In Stack · ${record!.status.label}' : 'Local Controls',
          subtitleAccent: inStack,
          maxHeightFactor: 0.62,
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: _MenuSectionPill(
                      icon: Icons.public_rounded,
                      label: 'Source',
                      subtitle: sourceSubtitle,
                      accent: colors.primary,
                      onTap: () => _openSection(context, ContentSourceSheet.show),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _MenuSectionPill(
                      icon: Icons.sync_rounded,
                      label: 'Tracking',
                      subtitle: trackingSubtitle,
                      accent: colors.secondaryInk,
                      onTap: () => _openSection(context, ContentTrackingSheet.show),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _MenuSectionPill(
                      icon: Icons.download_rounded,
                      label: 'Downloads',
                      subtitle: downloadsSubtitle,
                      accent: activeQueue > 0
                          ? colors.primary
                          : colors.secondaryInk,
                      badgeCount: activeQueue,
                      onTap: () =>
                          _openSection(context, ContentDownloadsSheet.show),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _MenuSectionPill(
                      icon: Icons.tune_rounded,
                      label: 'Extras',
                      subtitle: extrasSubtitle.isNotEmpty
                          ? extrasSubtitle
                          : 'Notes · Lists',
                      accent: colors.tertiary,
                      onTap: () => _openSection(context, ContentExtrasSheet.show),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MenuSectionPill extends StatelessWidget {
  const _MenuSectionPill({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.accent,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String label;
  final String subtitle;
  final Color accent;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return Material(
      color: colors.surfaceElevated,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, size: 18, color: accent),
                  ),
                  const Spacer(),
                  if (badgeCount > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: colors.primary,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '$badgeCount',
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    )
                  else
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: colors.tertiary.withValues(alpha: 0.7),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                label,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: colors.onBackground,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: colors.tertiary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks the user whether to stick to their current scanlator or continue
/// reading knowing that subsequent chapters switch to [nextScanlator].
Future<bool> showScanlatorLimitDialog(
  BuildContext context, {
  required String currentScanlator,
  required String nextScanlator,
  required double limitChapter,
}) async {
  final colors = MangrinColors.of(context);
  final chLabel = formatChapterNumber(limitChapter);
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Scanlator Limit Reached'),
      content: Text(
        '$currentScanlator only posted up to Chapter $chLabel.\n\n'
        'Other scanlators (e.g. $nextScanlator) have posted more chapters. '
        'Do you want to stick to $currentScanlator or continue with $nextScanlator?',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text('Stick to $currentScanlator'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: colors.primary,
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Continue (switch)'),
        ),
      ],
    ),
  );
  return result ?? false;
}
