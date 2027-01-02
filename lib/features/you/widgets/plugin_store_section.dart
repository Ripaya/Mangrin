import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../core/utils/mangrin_snackbar.dart';
import '../../../data/plugins/runtime/extendable_slot.dart';
import '../../../data/plugins/runtime/plugin_manifest.dart';
import '../../../data/plugins/security/native_addon_warning_dialog.dart';
import '../../../data/plugins/security/plugin_trust_models.dart';
import '../../../data/plugins/store/plugin_permission_dialog.dart';
import '../../../data/plugins/store/plugin_store_models.dart';
import '../../../data/plugins/store/plugin_store_service.dart';
import '../../../data/repositories/app_preferences_repository.dart';
import 'mihon_store_plugin_screen.dart';

/// Protected Safe mode control + Official Plugin Store section rendered inside
/// the native Plugins screen (`MahomiScreen`).
///
/// Leaves the preloaded legacy `Aniyomi / Mihon` (`DartotsuExtensionBridge`)
/// and `Mahomi` cards untouched so old and new support coexist cleanly.
class PluginStoreSection extends StatefulWidget {
  const PluginStoreSection({
    super.key,
    required this.prefs,
    this._store,
  });

  final AppPreferencesRepository prefs;
  final PluginStoreService? _store;

  @override
  State<PluginStoreSection> createState() => _PluginStoreSectionState();
}

class _PluginStoreSectionState extends State<PluginStoreSection> {
  late final PluginStoreService _store =
      widget._store ?? PluginStoreService.shared;
  bool _showBrowse = false;

  @override
  void initState() {
    super.initState();
    if (widget._store == null) {
      _store.bindSafeModeProvider(() => widget.prefs.pluginsSafeMode);
    }
    _store.load();
  }

  Future<void> _refreshIndex() async {
    try {
      await _store.fetchOfficialIndex();
      if (!mounted) return;
      showMangrinSnackBar(
        context,
        'Official store refreshed',
        tone: MangrinToastTone.success,
      );
    } catch (e) {
      if (!mounted) return;
      showMangrinSnackBar(
        context,
        e is PluginTrustException
            ? e.message
            : 'Could not reach the official plugin store yet.',
        isError: true,
      );
    }
  }

  Future<void> _installOrUpdate(PluginIndexEntry entry) async {
    if (widget.prefs.pluginsSafeMode) {
      showMangrinSnackBar(
        context,
        'Turn off Safe mode to install or run plugins.',
        isError: true,
      );
      return;
    }

    final existing = _store.installedById(entry.id);
    final added = newlyRequestedPermissions(
      previous: existing?.grantedPermissions ?? const {},
      next: entry.permissions,
    );

    final approved = await PluginPermissionDialog.requestApproval(
      context,
      name: entry.name,
      version: entry.version,
      license: entry.license,
      sourceLabel: entry.sourceUrl,
      isOfficial: true,
      permissions: entry.permissions,
      newlyAdded: added,
      networkDomains: entry.networkDomains,
    );
    if (!approved || !mounted) return;

    NativeAddonConsentRecord? addonConsent;
    final addon = entry.nativeAddon;
    if (addon != null) {
      final platformKey = Platform.isAndroid ? 'android' : 'desktop';
      final artifact = addon.artifacts[platformKey];
      final sha = artifact?.sha256Hex ?? '';
      if (sha.isEmpty) {
        showMangrinSnackBar(
          context,
          'Add-on checksum is missing for $platformKey.',
          isError: true,
        );
        return;
      }
      addonConsent = await NativeAddonWarningDialog.requestConsent(
        context,
        addonId: addon.addonId,
        addonName: '${entry.name} Runtime',
        version: addon.version,
        sha256Hex: sha,
        sourceLabel: addon.sourceUrl,
      );
      if (addonConsent == null || !mounted) return;
    }

    try {
      await _store.installOfficialPlugin(
        entry: entry,
        approvedPermissions: entry.permissions.toSet(),
        addonConsent: addonConsent,
      );
      if (!mounted) return;
      showMangrinSnackBar(
        context,
        '${entry.name} v${entry.version} installed',
        tone: MangrinToastTone.success,
      );
    } on PluginTrustException catch (e) {
      if (!mounted) return;
      showMangrinSnackBar(context, e.message, isError: true);
    } catch (_) {
      if (!mounted) return;
      showMangrinSnackBar(
        context,
        'Could not install ${entry.name}.',
        isError: true,
      );
    }
  }

  Future<void> _openDetails(PluginIndexEntry entry) async {
    String? readme;
    String? changelog;
    try {
      readme = await _store.fetchReadme(entry);
    } catch (_) {}
    try {
      changelog = await _store.fetchChangelog(entry);
    } catch (_) {}
    if (!mounted) return;
    final colors = MangrinColors.of(context);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      entry.name,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: colors.onBackground,
                      ),
                    ),
                  ),
                  Chip(
                    label: const Text('Official'),
                    backgroundColor: colors.secondaryTint,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'v${entry.version} • ${entry.license}',
                style: TextStyle(fontSize: 12.5, color: colors.mutedInk),
              ),
              const SizedBox(height: 10),
              Text(entry.description),
              const SizedBox(height: 12),
              Text(
                'Permissions',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: colors.onBackground,
                ),
              ),
              const SizedBox(height: 6),
              for (final p in entry.permissions)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    '• ${p.description}',
                    style: TextStyle(fontSize: 12.5, color: colors.mutedInk),
                  ),
                ),
              const SizedBox(height: 12),
              if (readme != null && readme.trim().isNotEmpty) ...[
                Text(
                  'README',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: colors.onBackground,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  readme.trim(),
                  maxLines: 14,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: colors.mutedInk),
                ),
                const SizedBox(height: 12),
              ],
              if (changelog != null && changelog.trim().isNotEmpty) ...[
                Text(
                  'Changelog',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: colors.onBackground,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  changelog.trim(),
                  maxLines: 10,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: colors.mutedInk),
                ),
                const SizedBox(height: 12),
              ],
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () {
                      final uri = Uri.tryParse(entry.sourceUrl);
                      if (uri != null) {
                        launchUrl(uri, mode: LaunchMode.externalApplication);
                      }
                    },
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: const Text('Source'),
                  ),
                  FilledButton(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _installOrUpdate(entry);
                    },
                    child: Text(
                      _store.installedById(entry.id) == null
                          ? 'Install'
                          : 'Update',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([widget.prefs, _store]),
      builder: (context, _) {
        final safeMode = widget.prefs.pluginsSafeMode;
        final installed = _store.installedPlugins;
        final catalog = _store.officialIndex?.plugins ?? const [];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Protected area: Safe mode (no Extendable slot wraps or alters this).
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: colors.surfaceElevated,
                borderRadius: BorderRadius.circular(MangrinSpecs.cardRadius),
                border: Border.all(
                  color: safeMode
                      ? colors.primary.withValues(alpha: 0.45)
                      : colors.borderSubtle.withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.health_and_safety_outlined,
                    color: safeMode ? colors.primaryInk : colors.mutedInk,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Safe mode',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: colors.onBackground,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          safeMode
                              ? 'All JS plugins and native add-ons are stopped.'
                              : 'Turn on to start with all plugins disabled.',
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.mutedInk,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch.adaptive(
                    key: const ValueKey('plugins_safe_mode_toggle'),
                    value: safeMode,
                    onChanged: (v) async {
                      await widget.prefs.setPluginsSafeMode(v);
                      if (v) {
                        await _store.stopAll();
                      }
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            // Official Store card (nested under Plugins screen).
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: colors.surfaceElevated,
                borderRadius: BorderRadius.circular(MangrinSpecs.cardRadius),
                border: Border.all(
                  color: colors.borderSubtle.withValues(alpha: 0.45),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Official Plugin Store',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: colors.onBackground,
                          ),
                        ),
                      ),
                      Chip(
                        label: const Text('Official'),
                        backgroundColor: colors.secondaryTint,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _store.hasConfiguredSigningKey
                        ? 'Signed official plugins verified before install.'
                        : 'Signing public key not configured yet — installs stay blocked.',
                    style: TextStyle(fontSize: 12, color: colors.mutedInk),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: Text('Installed (${installed.length})'),
                        selected: !_showBrowse,
                        onSelected: (_) => setState(() => _showBrowse = false),
                      ),
                      ChoiceChip(
                        label: Text('Browse (${catalog.length})'),
                        selected: _showBrowse,
                        onSelected: (_) => setState(() => _showBrowse = true),
                      ),
                      OutlinedButton.icon(
                        onPressed: _store.isLoadingIndex ? null : _refreshIndex,
                        icon: _store.isLoadingIndex
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.refresh_rounded, size: 16),
                        label: const Text('Refresh'),
                      ),
                    ],
                  ),
                  const Extendable(id: 'plugins.store.header'),
                  const SizedBox(height: 10),
                  if (!_showBrowse) ...[
                    if (installed.isEmpty)
                      Text(
                        'No store plugins installed yet.',
                        style: TextStyle(fontSize: 12.5, color: colors.mutedInk),
                      )
                    else
                      for (final rec in installed)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          onTap: safeMode ||
                                  !rec.enabled ||
                                  rec.manifest.id !=
                                      NativeAddonPolicy.officialMihonPluginId
                              ? null
                              : () => MihonStorePluginScreen.open(
                                    context,
                                    store: _store,
                                  ),
                          title: Text(rec.manifest.name),
                          subtitle: Text(
                            '${rec.isCommunity ? 'Community' : 'Official'} • v${rec.manifest.version} • ${rec.manifest.license}',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Remove plugin',
                                icon: const Icon(Icons.delete_outline_rounded),
                                onPressed: () =>
                                    _store.removePlugin(rec.manifest.id),
                              ),
                              Switch.adaptive(
                                value: rec.enabled && !safeMode,
                                onChanged: safeMode
                                    ? null
                                    : (v) => _store.setPluginEnabled(
                                          rec.manifest.id,
                                          v,
                                        ),
                              ),
                            ],
                          ),
                        ),
                  ] else ...[
                    if (catalog.isEmpty)
                      Text(
                        'Refresh to fetch the official plugin catalog.',
                        style: TextStyle(fontSize: 12.5, color: colors.mutedInk),
                      )
                    else
                      for (final entry in catalog)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          onTap: () => _openDetails(entry),
                          title: Text(entry.name),
                          subtitle: Text(
                            'v${entry.version} • ${entry.license} • ${entry.description}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: FilledButton(
                            onPressed: safeMode || entry.disabled
                                ? null
                                : () => _installOrUpdate(entry),
                            child: Text(
                              entry.disabled
                                  ? 'Disabled'
                                  : _store.installedById(entry.id) == null
                                      ? 'Get'
                                      : 'Update',
                            ),
                          ),
                        ),
                  ],
                  const Extendable(id: 'plugins.store.items'),
                  if (_store.isCommunityStoreInstalled) ...[
                    const SizedBox(height: 10),
                    Divider(color: colors.borderSubtle.withValues(alpha: 0.45)),
                    const SizedBox(height: 6),
                    Text(
                      'Community Plugin Store',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: colors.onBackground,
                      ),
                    ),
                    const Extendable(id: 'plugins.community.items'),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
