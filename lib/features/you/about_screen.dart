import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_constants.dart';
import '../../core/navigation/mangrin_page_route.dart';
import '../../core/theme/mangrin_theme.dart';
import '../../core/utils/mangrin_snackbar.dart';
import '../../core/utils/text_utils.dart';
import '../../data/plugins/plugin_registry.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../../data/services/app_update_service.dart';
import '../../data/services/mahomi_service.dart';
import '../shell/mangrin_shell_scope.dart';
import '../shell/widgets/header_search_controller.dart';
import '../shell/widgets/mangrin_controls.dart';
import '../shell/widgets/mangrin_glass.dart';
import '../shell/widgets/mangrin_header.dart';
import 'widgets/update_prompt_sheet.dart';

/// Minimal frosted-glass About screen displaying strictly the app ID, version
/// name, and active Mahomi module, plus auto-update & manual update controls
/// for both Mangrin and Mahomi.
class AboutScreen extends StatefulWidget {
  const AboutScreen({
    super.key,
    this.prefs,
    this.updateService,
    this.mahomiService,
  });

  final AppPreferencesRepository? prefs;
  final AppUpdateService? updateService;
  final MahomiService? mahomiService;

  static Future<void> open(
    BuildContext context, {
    AppPreferencesRepository? prefs,
    AppUpdateService? updateService,
    MahomiService? mahomiService,
  }) {
    return Navigator.of(context).push<void>(
      MangrinPageRoute<void>(
        builder: (_) => AboutScreen(
          prefs: prefs,
          updateService: updateService,
          mahomiService: mahomiService,
        ),
      ),
    );
  }

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  final HeaderSearchController _headerController = HeaderSearchController(
    filterOptions: const [],
    sortOptions: const [],
  );

  AppUpdateService get _updates =>
      widget.updateService ?? AppUpdateService.shared;
  MahomiService get _mahomi => widget.mahomiService ?? MahomiService.shared;

  @override
  void dispose() {
    _headerController.dispose();
    super.dispose();
  }

  Future<void> _copyText(String value) async {
    await HapticFeedback.selectionClick();
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    showMangrinSnackBar(
      context,
      'Copied "$value"',
      duration: const Duration(milliseconds: 1400),
    );
  }

  Future<void> _checkForUpdates(AppPreferencesRepository prefs) async {
    await _updates.checkAll(prefs: prefs, force: true);
    if (!mounted) return;
    if (_updates.mahomiBlockedByAppVersion) {
      showMangrinSnackBar(
        context,
        'Update Mangrin to keep using Mahomi.',
        isError: true,
      );
      return;
    }
    if (_updates.hasAnyActionableUpdate) {
      showMangrinSnackBar(context, 'Update found!');
      return;
    }
    final err = _updates.combinedErrorSummary;
    if (err != null && err.isNotEmpty) {
      showMangrinSnackBar(context, err, isError: true);
      return;
    }
    showMangrinSnackBar(context, 'Everything’s up to date.');
  }

  ({String label, MangrinTone tone}) _statusBadge() {
    if (_updates.isChecking) {
      return (label: 'Checking', tone: MangrinTone.neutral);
    }
    if (_updates.mahomiBlockedByAppVersion) {
      return (label: 'Update needed', tone: MangrinTone.primary);
    }
    if (_updates.hasAnyActionableUpdate) {
      return (label: 'Available', tone: MangrinTone.secondary);
    }
    return (label: 'Up to date', tone: MangrinTone.neutral);
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final prefs = widget.prefs ?? MangrinShellScope.maybeOf(context)?.prefs;
    final iconAsset = isDark
        ? 'assets/branding/mangrin_icon_dark.png'
        : 'assets/branding/mangrin_icon_light.png';

    return Scaffold(
      backgroundColor: colors.background,
      body: ListenableBuilder(
        listenable: Listenable.merge([
          _mahomi,
          _updates,
          ?prefs,
        ]),
        builder: (context, _) {
          final mahomiEnabled = prefs?.mahomiEnabled ?? false;
          final mahomiVersion = _mahomi.activeMahomiVersion;
          final mahomiLabel = !mahomiEnabled
              ? 'Off'
              : (mahomiVersion != null && mahomiVersion.trim().isNotEmpty)
                  ? (mahomiVersion.startsWith('v')
                      ? mahomiVersion
                      : 'v$mahomiVersion')
                  : 'Not synced';
          final badge = _statusBadge();
          final lastCheck = prefs?.lastUpdateCheckAt;
          final lastCheckText = lastCheck != null
              ? 'Checked ${TextUtils.formatRelativeTime(lastCheck)}'
              : 'Not checked yet';

          return CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              MangrinSliverHeader(
                searchController: _headerController,
                primaryPrefix: 'Abo',
                contrastSuffix: 'ut',
                underlineFromPrefix: 'Ab',
                showSearchButton: false,
                wordmarkKey: const ValueKey('about_wordmark'),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  20,
                  20,
                  44 + MediaQuery.paddingOf(context).bottom,
                ),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    // Minimal Identity Card: strictly App ID, Version Name & Mahomi
                    MangrinGlassSurface(
                      borderRadius:
                          BorderRadius.circular(MangrinSpecs.cardRadius),
                      blurSigma: 0,
                      tintColor: colors.surfaceElevated,
                      tintOpacity: isDark ? 0.90 : 0.92,
                      rimWidth: 0.0,
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 14),
                      shadows: [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: isDark ? 0.28 : 0.05,
                          ),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                      child: Column(
                        children: [
                          Container(
                            width: 82,
                            height: 82,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(22),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(
                                    alpha: isDark ? 0.20 : 0.06,
                                  ),
                                  blurRadius: 12,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Image.asset(iconAsset, fit: BoxFit.cover),
                          ),
                          const SizedBox(height: 18),
                          _InfoRow(
                            label: 'App ID',
                            value: AppConstants.appId,
                            onTap: () => _copyText(AppConstants.appId),
                          ),
                          Divider(
                            height: 1,
                            color: colors.borderSubtle.withValues(alpha: 0.55),
                          ),
                          _InfoRow(
                            label: 'Version',
                            value: AppConstants.appVersion,
                            onTap: () => _copyText(AppConstants.appVersion),
                          ),
                          Divider(
                            height: 1,
                            color: colors.borderSubtle.withValues(alpha: 0.55),
                          ),
                          _InfoRow(
                            label: PluginRegistry.shared.bundlePluginName,
                            value: mahomiLabel,
                            valueAccent: mahomiVersion != null
                                ? colors.secondaryInk
                                : colors.mutedInk,
                            onTap: mahomiVersion != null
                                ? () => _copyText(mahomiLabel)
                                : null,
                          ),
                        ],
                      ),
                    ),
                    if (prefs != null) ...[
                      const SizedBox(height: 16),
                      // Updates control card
                      MangrinGlassSurface(
                        borderRadius:
                            BorderRadius.circular(MangrinSpecs.cardRadius),
                        blurSigma: 0,
                        tintColor: colors.surfaceElevated,
                        tintOpacity: isDark ? 0.90 : 0.92,
                        rimWidth: 0.0,
                        padding: const EdgeInsets.all(18),
                        shadows: [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: isDark ? 0.16 : 0.025,
                            ),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Updates',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                      color: colors.onBackground,
                                    ),
                                  ),
                                ),
                                MangrinBadge(
                                  label: badge.label,
                                  tone: badge.tone,
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              lastCheckText,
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
                                  child: Text(
                                    'Auto-updates',
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                      color: colors.onBackground,
                                    ),
                                  ),
                                ),
                                Switch.adaptive(
                                  value: prefs.autoUpdatesEnabled,
                                  onChanged: prefs.setAutoUpdatesEnabled,
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            MangrinPillButton(
                              label: _updates.isChecking
                                  ? 'Checking…'
                                  : 'Check for updates',
                              icon: Icons.refresh_rounded,
                              loading: _updates.isChecking,
                              expand: true,
                              onPressed: () => _checkForUpdates(prefs),
                            ),
                            if (_updates.combinedErrorSummary != null) ...[
                              const SizedBox(height: 10),
                              Text(
                                _updates.combinedErrorSummary!,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: colors.primaryInk,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      MangrinUpdateCards(
                        prefs: prefs,
                        updates: _updates,
                        showIgnored: true,
                      ),
                    ],
                  ]),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    this.valueAccent,
    this.onTap,
  });

  final String label;
  final String value;
  final Color? valueAccent;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return InkWell(
      onTap: onTap,
      onLongPress: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 14),
        child: Row(
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: colors.mutedInk,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: valueAccent ?? colors.onBackground,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
