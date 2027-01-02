import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../core/utils/mangrin_snackbar.dart';
import '../../../data/plugins/plugin_registry.dart';
import '../../../data/repositories/app_preferences_repository.dart';
import '../../../data/services/app_update_service.dart';
import '../../shell/widgets/brand_primitives.dart';
import '../../shell/widgets/mangrin_controls.dart';
import '../../shell/widgets/mangrin_glass.dart';

/// Opens a casual frosted-glass bottom sheet showing pending Mangrin and
/// Mahomi updates (plus the required-app-update warning when applicable).
Future<void> showMangrinUpdateSheet(
  BuildContext context, {
  required AppPreferencesRepository prefs,
  AppUpdateService? updates,
}) {
  final service = updates ?? AppUpdateService.shared;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) => _UpdatePromptSheet(
      prefs: prefs,
      updates: service,
    ),
  );
}

class _UpdatePromptSheet extends StatelessWidget {
  const _UpdatePromptSheet({
    required this.prefs,
    required this.updates,
  });

  final AppPreferencesRepository prefs;
  final AppUpdateService updates;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        14,
        16,
        14,
        14 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: ListenableBuilder(
        listenable: Listenable.merge([updates, prefs]),
        builder: (context, _) {
          final hasWarning = updates.mahomiBlockedByAppVersion;
          final title = hasWarning ? 'Heads up' : 'Updates ready';

          return MangrinGlassSurface(
            borderRadius: BorderRadius.circular(MangrinSpecs.sheetRadius),
            blurSigma: 12,
            tintColor: isDark ? colors.surfaceElevated : colors.background,
            tintOpacity: isDark ? 0.84 : 0.88,
            rimWidth: 0.0,
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
            shadows: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.48 : 0.16),
                blurRadius: 30,
                offset: const Offset(0, 12),
              ),
            ],
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const MangrinSheetHandle(),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.close_rounded, color: colors.mutedInk),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                MangrinUpdateCards(
                  prefs: prefs,
                  updates: updates,
                  showIgnored: false,
                  onActionDone: () {
                    if (!updates.hasAnyActionableUpdate &&
                        !updates.isDownloadingApp &&
                        !updates.isUpdatingMahomi &&
                        Navigator.of(context).canPop()) {
                      Navigator.of(context).pop();
                    }
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Reusable cards for Mangrin APK updates, Mahomi updates, and the mandatory
/// "update Mangrin first" warning when Mahomi needs a newer app version.
class MangrinUpdateCards extends StatelessWidget {
  const MangrinUpdateCards({
    super.key,
    required this.prefs,
    required this.updates,
    this.showIgnored = true,
    this.onActionDone,
  });

  final AppPreferencesRepository prefs;
  final AppUpdateService updates;
  final bool showIgnored;
  final VoidCallback? onActionDone;

  static String _formatBytes(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).round()} KB';
    }
    return '$bytes B';
  }

  static String _formatDateShort(DateTime dt) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final local = dt.toLocal();
    return '${months[local.month - 1]} ${local.day}';
  }

  Future<void> _handleAppUpdate(BuildContext context) async {
    final res = await updates.downloadAndInstallAppUpdate(prefs: prefs);
    if (!context.mounted) return;
    showMangrinSnackBar(
      context,
      res.message,
      isError: !res.ok && res.status != 'cancelled',
    );
    if (res.ok) onActionDone?.call();
  }

  Future<void> _handleMahomiAppWarningTap(BuildContext context) async {
    if (updates.appUpdate != null) {
      await _handleAppUpdate(context);
      return;
    }
    await updates.checkAll(prefs: prefs, force: true);
    if (!context.mounted) return;
    if (updates.appUpdate != null) {
      await _handleAppUpdate(context);
    } else {
      showMangrinSnackBar(
        context,
        updates.appCheckError ?? 'No newer Mangrin build is on Drive yet.',
      );
    }
  }

  Future<void> _handleMahomiUpdate(BuildContext context) async {
    final res = await updates.applyMahomiUpdate(prefs: prefs);
    if (!context.mounted) return;
    showMangrinSnackBar(context, res.message, isError: !res.ok);
    if (res.ok) onActionDone?.call();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final appUpd = updates.appUpdate;
    final mahomiUpd = updates.mahomiUpdate;
    final showApp = appUpd != null && (showIgnored || !appUpd.isIgnored);
    final showMahomiWarning = mahomiUpd != null && mahomiUpd.requiresAppUpdate;
    final showMahomi = mahomiUpd != null &&
        !mahomiUpd.requiresAppUpdate &&
        (showIgnored || !mahomiUpd.isIgnored);

    if (!showMahomiWarning && !showApp && !showMahomi) {
      return const SizedBox.shrink();
    }

    final cards = <Widget>[];

    if (showMahomiWarning) {
      cards.add(
        MangrinGlassSurface(
          borderRadius: BorderRadius.circular(MangrinSpecs.cardRadius),
          blurSigma: 0,
          tintColor: colors.primaryTint,
          tintOpacity: isDark ? 0.90 : 0.94,
          rimWidth: 0.0,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 20,
                    color: colors.primaryInk,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'App update needed',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: colors.primaryInk,
                      ),
                    ),
                  ),
                  MangrinBadge(
                    label: mahomiUpd.versionLabel,
                    tone: MangrinTone.primary,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '${PluginRegistry.shared.bundlePluginName} ${mahomiUpd.versionLabel} requires Mangrin v${mahomiUpd.minAppVersion} or newer. Update the app to keep using it.',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  height: 1.4,
                  color: colors.onBackground,
                ),
              ),
              const SizedBox(height: 12),
              MangrinPillButton(
                label: 'Update Mangrin',
                icon: Icons.system_update_rounded,
                size: MangrinButtonSize.compact,
                loading: updates.isDownloadingApp || updates.isChecking,
                expand: true,
                onPressed: () => _handleMahomiAppWarningTap(context),
              ),
            ],
          ),
        ),
      );
    }

    if (showApp) {
      final metaParts = <String>[
        if (appUpd.modifiedAt != null) _formatDateShort(appUpd.modifiedAt!),
        if (appUpd.sizeBytes != null && appUpd.sizeBytes! > 0)
          _formatBytes(appUpd.sizeBytes!),
        if (metaEmpty(appUpd)) 'Newer version ready',
      ];

      cards.add(
        MangrinGlassSurface(
          borderRadius: BorderRadius.circular(MangrinSpecs.cardRadius),
          blurSigma: 0,
          tintColor: colors.surfaceElevated,
          tintOpacity: isDark ? 0.90 : 0.92,
          rimWidth: 0.0,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.system_update_alt_rounded,
                    size: 19,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Mangrin update',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: colors.onBackground,
                      ),
                    ),
                  ),
                  MangrinBadge(
                    label: appUpd.displayLabel,
                    tone: MangrinTone.primary,
                  ),
                  if (appUpd.isIgnored) ...[
                    const SizedBox(width: 6),
                    const MangrinBadge(label: 'Ignored'),
                  ],
                ],
              ),
              const SizedBox(height: 6),
              Text(
                metaParts.join(' · '),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: colors.mutedInk,
                ),
              ),
              if (updates.isDownloadingApp) ...[
                const SizedBox(height: 12),
                MangrinSquiggleProgressBar(
                  value: updates.appDownloadProgress ?? 0.0,
                  height: 14,
                  activeColor: colors.primary,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text(
                      updates.appDownloadProgress != null
                          ? 'Downloading ${(updates.appDownloadProgress! * 100).round()}%'
                          : 'Downloading…',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: colors.mutedInk,
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: updates.cancelAppDownload,
                      child: const Text('Cancel'),
                    ),
                  ],
                ),
              ] else ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: MangrinPillButton(
                        label: 'Update',
                        icon: Icons.download_rounded,
                        size: MangrinButtonSize.compact,
                        onPressed: () => _handleAppUpdate(context),
                      ),
                    ),
                    if (!appUpd.isIgnored) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: MangrinPillButton(
                          label: 'Ignore',
                          tone: MangrinTone.neutral,
                          outlined: true,
                          size: MangrinButtonSize.compact,
                          onPressed: () async {
                            await updates.ignoreAppUpdate(prefs);
                            if (context.mounted) {
                              showMangrinSnackBar(
                                context,
                                'Ignoring ${appUpd.displayLabel}',
                              );
                              onActionDone?.call();
                            }
                          },
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ],
          ),
        ),
      );
    }

    if (showMahomi) {
      cards.add(
        MangrinGlassSurface(
          borderRadius: BorderRadius.circular(MangrinSpecs.cardRadius),
          blurSigma: 0,
          tintColor: colors.surfaceElevated,
          tintOpacity: isDark ? 0.90 : 0.92,
          rimWidth: 0.0,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.auto_awesome_mosaic_outlined,
                    size: 19,
                    color: colors.secondaryInk,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${PluginRegistry.shared.bundlePluginName} update',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: colors.onBackground,
                      ),
                    ),
                  ),
                  MangrinBadge(
                    label: mahomiUpd.versionLabel,
                    tone: MangrinTone.secondary,
                  ),
                  if (mahomiUpd.isIgnored) ...[
                    const SizedBox(width: 6),
                    const MangrinBadge(label: 'Ignored'),
                  ],
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'New source bundle is ready.',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: colors.mutedInk,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: MangrinPillButton(
                      label: 'Update',
                      tone: MangrinTone.secondary,
                      icon: Icons.refresh_rounded,
                      size: MangrinButtonSize.compact,
                      loading: updates.isUpdatingMahomi,
                      onPressed: () => _handleMahomiUpdate(context),
                    ),
                  ),
                  if (!mahomiUpd.isIgnored) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: MangrinPillButton(
                        label: 'Ignore',
                        tone: MangrinTone.neutral,
                        outlined: true,
                        size: MangrinButtonSize.compact,
                        onPressed: () async {
                          await updates.ignoreMahomiUpdate(prefs);
                          if (context.mounted) {
                            showMangrinSnackBar(
                              context,
                              'Ignoring ${PluginRegistry.shared.bundlePluginName} ${mahomiUpd.versionLabel}',
                            );
                            onActionDone?.call();
                          }
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < cards.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          cards[i],
        ],
      ],
    );
  }

  bool metaEmpty(AppUpdateCandidate c) =>
      c.modifiedAt == null && (c.sizeBytes == null || c.sizeBytes! <= 0);
}
