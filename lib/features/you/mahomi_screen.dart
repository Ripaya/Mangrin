import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/navigation/mangrin_page_route.dart';
import '../../core/theme/mangrin_theme.dart';
import '../../core/utils/mangrin_snackbar.dart';
import '../../core/utils/network_error_utils.dart';
import '../../core/utils/text_utils.dart';
import '../../data/plugins/plugin_registry.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../../data/services/app_update_service.dart';
import '../../data/services/mahomi_service.dart';
import '../../data/services/mihon_extension_service.dart';
import '../shell/widgets/header_search_controller.dart';
import '../shell/widgets/mangrin_controls.dart';
import '../shell/widgets/mangrin_header.dart';
import '../shell/widgets/mangrin_motion.dart';
import '../shell/widgets/service_brand_icon.dart';
import 'widgets/aniyomi_sources_section.dart';
import 'widgets/plugin_store_section.dart';
import 'widgets/update_prompt_sheet.dart';

/// Plugins control screen: morphed "Plugins" header (`Plug` in primary, `ins`
/// with secondary curly underline), Aniyomi / Mihon and Mahomi toggles (both
/// OFF by default), Plugin Priority picker (default Mihon / Aniyomi), Auto vs
/// Manual selection, WebView bot-check solver, and Default Chapter Language.
typedef SourcesScreen = MahomiScreen;
typedef PluginsScreen = MahomiScreen;

class MahomiScreen extends StatefulWidget {
  const MahomiScreen({
    super.key,
    required this.prefs,
  });

  final AppPreferencesRepository prefs;

  static Future<void> open(
    BuildContext context, {
    required AppPreferencesRepository prefs,
  }) {
    return Navigator.of(context).push<void>(
      MangrinPageRoute<void>(
        builder: (_) => MahomiScreen(prefs: prefs),
      ),
    );
  }

  @override
  State<MahomiScreen> createState() => _MahomiScreenState();
}

class _MahomiScreenState extends State<MahomiScreen> {
  late final HeaderSearchController _searchController;
  final MahomiService _mahomi = MahomiService.shared;
  final MihonExtensionService _mihon = MihonExtensionService.shared;
  final AppUpdateService _updates = AppUpdateService.shared;
  bool _refreshingBundle = false;
  final Set<String> _generatingKeySources = {};

  @override
  void initState() {
    super.initState();
    _searchController = HeaderSearchController(
      filterOptions: const ['All', 'Plugins', 'Extensions', 'Language'],
      sortOptions: const [],
    );
    if (widget.prefs.aniyomiEnabled) {
      _mihon.ensureReady(allowDownload: false);
    }
    if (widget.prefs.mahomiEnabled) {
      _mahomi.ensureBundleLoaded().then((_) {
        if (mounted &&
            widget.prefs.mahomiEnabled &&
            _mahomi.statuses.isEmpty &&
            _mahomi.isBundleConfigured) {
          _mahomi.refreshBundle(force: false);
        }
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openWebView(String sourceId) async {
    final solved = await _mahomi.solveChallengeForSource(sourceId);
    if (!mounted) return;
    showMangrinSnackBar(
      context,
      solved ? 'Session cookies saved' : 'Verification cancelled',
    );
  }

  Future<void> _generateKeys(String sourceId, String sourceName) async {
    if (_generatingKeySources.contains(sourceId)) return;
    setState(() => _generatingKeySources.add(sourceId));
    try {
      final record = await _mahomi.regenerateKeysForSource(sourceId);
      if (!mounted) return;
      final shortId = record.keys.keyId.length > 8
          ? record.keys.keyId.substring(0, 8)
          : record.keys.keyId;
      showMangrinSnackBar(
        context,
        shortId.isNotEmpty
            ? '$sourceName signing keys generated ($shortId)'
            : '$sourceName signing keys generated',
      );
    } catch (e) {
      if (!mounted) return;
      showMangrinSnackBar(
        context,
        mahomiErrorMessage(e),
        isError: true,
      );
    } finally {
      if (mounted) {
        setState(() => _generatingKeySources.remove(sourceId));
      }
    }
  }

  Future<void> _refreshBundle() async {
    if (_refreshingBundle) return;
    setState(() => _refreshingBundle = true);
    final res = await _mahomi.refreshBundle(force: true);
    if (!mounted) return;
    setState(() => _refreshingBundle = false);
    final versionLabel = res.bundle?.displayVersion;
    final bundlePluginName = PluginRegistry.shared.bundlePluginName;
    final msg = res.updated
        ? 'Updated to $bundlePluginName ${versionLabel != null && versionLabel.isNotEmpty ? 'v$versionLabel' : 'latest'}'
        : res.skippedUnchanged
            ? '$bundlePluginName is already up to date${versionLabel != null && versionLabel.isNotEmpty ? ' (v$versionLabel)' : ''}'
            : res.usedFallbackCache
                ? 'Using cached bundle (refresh failed)'
                : res.error != null
                    ? friendlyErrorMessage(
                        res.error!,
                        fallback: 'Could not refresh bundle. Please try again.',
                      )
                    : 'Bundle not configured';
    showMangrinSnackBar(context, msg);
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      body: ListenableBuilder(
        listenable: Listenable.merge([
          widget.prefs,
          _mahomi,
          _mihon,
          _updates,
          _searchController,
        ]),
        builder: (context, _) {
          final q = _searchController.query.trim().toLowerCase();
          final filter = _searchController.activeFilter ?? 'All';
          final showSources = filter == 'All' || filter == 'Plugins';
          final showExtensions = filter == 'All' || filter == 'Extensions';
          final showLanguage = filter == 'All' || filter == 'Language';
          final mahomiEnabled = widget.prefs.mahomiEnabled;
          final aniyomiEnabled = widget.prefs.aniyomiEnabled;
          final anySourceEnabled = mahomiEnabled || aniyomiEnabled;
          final isManual =
              widget.prefs.mahomiSourceMode == MahomiSourceMode.manual;
          // Only surface blocked-source warnings when no healthy source is
          // available; a blocked source must stay silent while another source
          // is serving content normally.
          final activeSources = _mahomi.statuses.values
              .where((s) => !s.disabled)
              .toList();
          final hasUsableSource =
              activeSources.any((s) => !s.blocked);
          final blockedSources = hasUsableSource
              ? const <MahomiSourceStatus>[]
              : activeSources.where((s) => s.blocked).toList();

          bool matches(String text) => q.isEmpty || text.toLowerCase().contains(q);

          final showEnableCard =
              (filter == 'All' || filter == 'Plugins') &&
              matches('mahomi enable toggle plugin');
          final showPriorityCard =
              (filter == 'All' || filter == 'Plugins') &&
              matches('priority plugin default mihon aniyomi mahomi source order');
          final showAniyomiToggle =
              showExtensions &&
              matches('aniyomi mihon tachiyomi extension repo plugin');
          final showModeCard =
              mahomiEnabled &&
              showSources &&
              matches('source selection mode auto manual');
          final showBlockedCards =
              mahomiEnabled &&
              showSources &&
              !isManual &&
              blockedSources.isNotEmpty;
          final showManualCard =
              mahomiEnabled &&
              showSources &&
              isManual &&
              matches('manual sources search metadata chapters pages webview');
          final showLangCard =
              anySourceEnabled &&
              showLanguage &&
              matches('default chapter language system');
          final showHealthAndBundle =
              mahomiEnabled &&
              showSources &&
              matches(
                'bundle sync refresh version cache sources health cookies keys signing generate',
              );
          final showStoreSection =
              (filter == 'All' || filter == 'Plugins') &&
              matches('safe mode official plugin store browse installed community');
          final hasAnyCard =
              showEnableCard ||
              showPriorityCard ||
              showAniyomiToggle ||
              showModeCard ||
              showBlockedCards ||
              showManualCard ||
              showLangCard ||
              showHealthAndBundle ||
              showStoreSection;

          return CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              MangrinSliverHeader(
                searchController: _searchController,
                primaryPrefix: 'Plug',
                contrastSuffix: 'ins',
                underlineFromPrefix: 'Plug',
                wordmarkKey: const ValueKey('plugins_wordmark'),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  18,
                  20,
                  44 + MediaQuery.paddingOf(context).bottom,
                ),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    if (mahomiEnabled && _updates.mahomiBlockedByAppVersion) ...[
                      MangrinUpdateCards(
                        prefs: widget.prefs,
                        updates: _updates,
                        showIgnored: false,
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (!hasAnyCard)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 48),
                        child: Column(
                          children: [
                            Icon(
                              Icons.search_off_rounded,
                              size: 40,
                              color: colors.mutedInk,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'No matching items',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: colors.onBackground,
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (showExtensions)
                      MangrinEntrance(
                        delayIndex: 0,
                        child: AniyomiSourcesSection(
                          prefs: widget.prefs,
                          service: _mihon,
                          searchQuery: q,
                          showExtensionCards: showExtensions,
                        ),
                      ),
                    if (showEnableCard) ...[
                      MangrinEntrance(
                        delayIndex: 1,
                        child: _Card(
                          colors: colors,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            PluginRegistry
                                                .shared.bundlePluginName,
                                            style: TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.w800,
                                              color: colors.onBackground,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        const MangrinBadge(
                                          label: 'BETA',
                                          tone: MangrinTone.secondary,
                                        ),
                                      ],
                                    ),
                                  ),
                                  Switch.adaptive(
                                    key: const ValueKey('mahomi_toggle'),
                                    value: mahomiEnabled,
                                    onChanged: (v) async {
                                      await widget.prefs.setMahomiEnabled(v);
                                      if (v) {
                                        final cached =
                                            await _mahomi.ensureBundleLoaded();
                                        if (cached == null &&
                                            _mahomi.isBundleConfigured) {
                                          unawaited(
                                            _mahomi.refreshBundle(force: false),
                                          );
                                        }
                                      }
                                      if (!context.mounted) return;
                                      final pName = PluginRegistry
                                          .shared.bundlePluginName;
                                      showMangrinSnackBar(
                                        context,
                                        v
                                            ? '$pName enabled'
                                            : '$pName disabled',
                                        tone: v
                                            ? MangrinToastTone.success
                                            : MangrinToastTone.info,
                                      );
                                    },
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (showPriorityCard) ...[
                      MangrinEntrance(
                        delayIndex: 2,
                        child: _Card(
                          colors: colors,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Plugin Priority',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: colors.onBackground,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Used first when both plugins are enabled.',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: colors.mutedInk,
                                ),
                              ),
                              const SizedBox(height: 12),
                              MangrinSegmentGroup<PluginPriority>(
                                key: const ValueKey('plugin_priority_segment'),
                                options: PluginPriority.values,
                                value: widget.prefs.pluginPriority,
                                labelOf: (p) =>
                                    PluginRegistry.shared
                                        .byPriority(p)
                                        ?.displayName ??
                                    p.label,
                                onChanged: (p) =>
                                    widget.prefs.setPluginPriority(p),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    AnimatedSize(
                      duration: MangrinSpecs.normalAnim,
                      curve: MangrinCurves.expressive,
                      alignment: Alignment.topCenter,
                      child: AnimatedSwitcher(
                        duration: MangrinSpecs.fastAnim,
                        switchInCurve: MangrinCurves.expressive,
                        switchOutCurve: MangrinCurves.exit,
                        child: !(showModeCard ||
                                showBlockedCards ||
                                showManualCard ||
                                showHealthAndBundle)
                            ? const SizedBox.shrink(
                                key: ValueKey('mahomi_settings_hidden'),
                              )
                            : Column(
                                key: const ValueKey('mahomi_settings_body'),
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (showModeCard) ...[
                      _Card(
                        colors: colors,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Source Selection',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: colors.onBackground,
                              ),
                            ),
                            const SizedBox(height: 12),
                            MangrinSegmentGroup<MahomiSourceMode>(
                              options: MahomiSourceMode.values,
                              value: widget.prefs.mahomiSourceMode,
                              labelOf: (mode) => mode.label,
                              onChanged: (mode) =>
                                  widget.prefs.setMahomiSourceMode(mode),
                            ),
                            if (!isManual &&
                                _mahomi.metadataFallbackToAniList) ...[
                              const SizedBox(height: 12),
                              const MangrinBadge(
                                label: 'Using AniList metadata fallback',
                                tone: MangrinTone.secondary,
                                icon: Icons.info_outline_rounded,
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    // Auto mode: show WebView ONLY when a source hit an error / WAF
                    if (showBlockedCards) ...[
                      for (final src in blockedSources) ...[
                        _Card(
                          colors: colors,
                          child: Row(
                            children: [
                              Icon(
                                Icons.shield_outlined,
                                color: colors.primaryInk,
                                size: 22,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${src.name} blocked',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                        color: colors.onBackground,
                                      ),
                                    ),
                                    if (src.lastError != null)
                                      Text(
                                        src.lastError!,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: colors.mutedInk,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: colors.primary,
                                ),
                                onPressed: () => _openWebView(src.id),
                                child: const Text('WebView'),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                    ],
                    // Manual mode: per-data-type source pickers + WebView button
                    if (showManualCard) ...[
                      _Card(
                        colors: colors,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Sources by Data Type',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: colors.onBackground,
                              ),
                            ),
                            const SizedBox(height: 10),
                            for (final dt in MahomiService.dataTypes) ...[
                              _DataTypeRow(
                                dataType: dt,
                                selectedSourceId:
                                    widget.prefs.mahomiManualSources[dt] ??
                                        _mahomi.sourceIdForCapability(dt) ??
                                        '',
                                options: _mahomi.sourcesSupporting(dt),
                                colors: colors,
                                onSelect: (srcId) => widget.prefs
                                    .setMahomiManualSource(dt, srcId),
                                onWebView: _openWebView,
                              ),
                              if (dt != MahomiService.dataTypes.last)
                                Divider(
                                  height: 14,
                                  color: colors.tertiary.withValues(alpha: 0.16),
                                ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (showHealthAndBundle) ...[
                      _Card(
                        colors: colors,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Sources & Health',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: colors.onBackground,
                              ),
                            ),
                            const SizedBox(height: 10),
                            if (_mahomi.statuses.isEmpty)
                              Text(
                                'No sources loaded yet — refresh bundle',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: colors.mutedInk,
                                ),
                              )
                            else
                              for (final src in _mahomi.statuses.values) ...[
                                Builder(
                                  builder: (context) {
                                    final requiresKeys =
                                        _mahomi.sourceRequiresKeys(src.id);
                                    final keyStatus = requiresKeys
                                        ? _mahomi.keyStatusForSource(src.id)
                                        : null;
                                    final generating = _generatingKeySources
                                        .contains(src.id);
                                    final keyLabel = keyStatus == null
                                        ? null
                                        : !keyStatus.hasKeys
                                            ? 'Key missing'
                                            : [
                                                keyStatus.activeOriginType ==
                                                        'local'
                                                    ? 'Local key'
                                                    : 'Bundle key',
                                                if (keyStatus.keyId != null &&
                                                    keyStatus.keyId!.isNotEmpty)
                                                  keyStatus.keyId!.length > 8
                                                      ? keyStatus.keyId!
                                                          .substring(0, 8)
                                                      : keyStatus.keyId!,
                                                if (keyStatus.generatedAt !=
                                                    null)
                                                  TextUtils.formatRelativeTime(
                                                    keyStatus.generatedAt,
                                                  ),
                                              ].join(' • ');
                                    return Row(
                                      children: [
                                        if (ServiceBrand.tryParse(
                                              site: src.name,
                                              url: src.origin,
                                            ) !=
                                            null) ...[
                                          ServiceBrandIcon.forLinkOrFallback(
                                            site: src.name,
                                            url: src.origin,
                                            size: 24,
                                          ),
                                          const SizedBox(width: 10),
                                        ],
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                src.name,
                                                style: TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w800,
                                                  color: colors.onBackground,
                                                ),
                                              ),
                                              Text(
                                                [
                                                  src.disabled
                                                      ? 'DISABLED'
                                                      : (src.blocked
                                                          ? 'BLOCKED'
                                                          : src.healthStatus
                                                              .toUpperCase()),
                                                  if (src.overallScore != null)
                                                    '${src.overallScore!.toStringAsFixed(1)}/100',
                                                ].join(' • '),
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  color: src.blocked ||
                                                          src.disabled
                                                      ? colors.primaryInk
                                                      : colors.mutedInk,
                                                ),
                                              ),
                                              if (keyLabel != null)
                                                Text(
                                                  keyLabel,
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w700,
                                                    color: !keyStatus!.hasKeys
                                                        ? colors.primaryInk
                                                        : keyStatus.activeOriginType ==
                                                                'local'
                                                            ? colors
                                                                .secondaryInk
                                                            : colors.mutedInk,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                        if (requiresKeys)
                                          IconButton(
                                            tooltip:
                                                'Generate ${src.name} signing keys',
                                            onPressed: generating
                                                ? null
                                                : () => _generateKeys(
                                                      src.id,
                                                      src.name,
                                                    ),
                                            icon: generating
                                                ? SizedBox(
                                                    width: 18,
                                                    height: 18,
                                                    child:
                                                        CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                      color: colors.primary,
                                                    ),
                                                  )
                                                : Icon(
                                                    Icons.key_rounded,
                                                    size: 20,
                                                    color: !keyStatus!.hasKeys
                                                        ? colors.primary
                                                        : colors.tertiary,
                                                  ),
                                          ),
                                        if (isManual || src.blocked)
                                          IconButton(
                                            tooltip: 'Open ${src.name} WebView',
                                            icon: Icon(
                                              Icons.public_rounded,
                                              size: 20,
                                              color: colors.primary,
                                            ),
                                            onPressed: () =>
                                                _openWebView(src.id),
                                          ),
                                      ],
                                    );
                                  },
                                ),
                              ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      _Card(
                        colors: colors,
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Bundle',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      color: colors.onBackground,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    _mahomi.activeMahomiVersion != null
                                        ? [
                                            'v${_mahomi.activeMahomiVersion!}',
                                            if (_mahomi.activeSchemaVersion !=
                                                    null &&
                                                _mahomi.activeSchemaVersion!
                                                    .isNotEmpty)
                                              'Schema ${_mahomi.activeSchemaVersion}',
                                            if (_mahomi.activeMinAppVersion !=
                                                    null &&
                                                _mahomi.activeMinAppVersion!
                                                    .isNotEmpty)
                                              'Min ${_mahomi.activeMinAppVersion}',
                                            if (_mahomi.lastBundleCheckAt !=
                                                null)
                                              'Checked ${TextUtils.formatRelativeTime(_mahomi.lastBundleCheckAt)}',
                                          ].join(' • ')
                                        : (_mahomi.isBundleConfigured
                                            ? 'Not synced yet'
                                            : 'Drive link not configured'),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: colors.mutedInk,
                                    ),
                                  ),
                                  if (_mahomi.lastBundleError != null &&
                                      _mahomi.lastBundleError!.isNotEmpty) ...[
                                    const SizedBox(height: 3),
                                    Text(
                                      friendlyErrorMessage(
                                        _mahomi.lastBundleError!,
                                        fallback: 'Last bundle refresh failed',
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: colors.primaryInk,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Clear cookies',
                              onPressed: () async {
                                await _mahomi.clearAllCookies();
                                if (!context.mounted) return;
                                showMangrinSnackBar(
                                  context,
                                  'Session cookies cleared',
                                );
                              },
                              icon: Icon(
                                Icons.cleaning_services_outlined,
                                color: colors.tertiary,
                                size: 20,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Refresh bundle',
                              onPressed:
                                  _refreshingBundle ? null : _refreshBundle,
                              icon: _refreshingBundle
                                  ? SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: colors.primary,
                                      ),
                                    )
                                  : Icon(
                                      Icons.refresh_rounded,
                                      color: colors.primary,
                                    ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                                ],
                              ),
                      ),
                    ),
                    AnimatedSize(
                      duration: MangrinSpecs.normalAnim,
                      curve: MangrinCurves.expressive,
                      alignment: Alignment.topCenter,
                      child: AnimatedSwitcher(
                        duration: MangrinSpecs.fastAnim,
                        switchInCurve: MangrinCurves.expressive,
                        switchOutCurve: MangrinCurves.exit,
                        child: !showLangCard
                            ? const SizedBox.shrink(
                                key: ValueKey('lang_card_hidden'),
                              )
                            : _Card(
                                key: const ValueKey('lang_card_visible'),
                                colors: colors,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Default Chapter Language',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        color: colors.onBackground,
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    DropdownButtonFormField<String>(
                                      isExpanded: true,
                                      dropdownColor: Theme.of(context)
                                          .popupMenuTheme
                                          .color,
                                      initialValue: MahomiService.knownLanguages
                                              .containsKey(
                                                widget.prefs
                                                    .defaultChapterLanguage,
                                              )
                                          ? widget.prefs.defaultChapterLanguage
                                          : 'system',
                                      decoration: const InputDecoration(
                                        contentPadding: EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 10,
                                        ),
                                      ),
                                      items: MahomiService
                                          .knownLanguages.entries
                                          .map(
                                            (e) => DropdownMenuItem(
                                              value: e.key,
                                              child: Text(e.value),
                                            ),
                                          )
                                          .toList(),
                                      onChanged: (v) {
                                        if (v != null) {
                                          widget.prefs
                                              .setDefaultChapterLanguage(v);
                                        }
                                      },
                                    ),
                                  ],
                                ),
                              ),
                      ),
                    ),
                    if (showStoreSection) ...[
                      const SizedBox(height: 12),
                      PluginStoreSection(prefs: widget.prefs),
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

class _Card extends StatelessWidget {
  const _Card({super.key, required this.colors, required this.child});
  final MangrinColors colors;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MangrinSectionCard(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      child: child,
    );
  }
}

class _DataTypeRow extends StatelessWidget {
  const _DataTypeRow({
    required this.dataType,
    required this.selectedSourceId,
    required this.options,
    required this.colors,
    required this.onSelect,
    required this.onWebView,
  });

  final String dataType;
  final String selectedSourceId;
  final List<MahomiSourceStatus> options;
  final MangrinColors colors;
  final ValueChanged<String> onSelect;
  final ValueChanged<String> onWebView;

  @override
  Widget build(BuildContext context) {
    final label = '${dataType[0].toUpperCase()}${dataType.substring(1)}';
    if (options.isEmpty) {
      return Row(
        children: [
          SizedBox(
            width: 78,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: colors.mutedInk,
              ),
            ),
          ),
          Expanded(
            child: Text(
              'No sources available',
              style: TextStyle(fontSize: 12.5, color: colors.mutedInk),
            ),
          ),
        ],
      );
    }
    final effective = options.any((o) => o.id == selectedSourceId)
        ? selectedSourceId
        : options.first.id;
    return Row(
      children: [
        SizedBox(
          width: 78,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: colors.mutedInk,
            ),
          ),
        ),
        Expanded(
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: effective,
              isExpanded: true,
              dropdownColor: Theme.of(context).popupMenuTheme.color,
              items: options
                  .map(
                    (o) => DropdownMenuItem(
                      value: o.id,
                      child: Text(
                        o.blocked ? '${o.name} (Blocked)' : o.name,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) onSelect(v);
              },
            ),
          ),
        ),
        IconButton(
          tooltip: 'Open WebView',
          icon: Icon(
            Icons.public_rounded,
            size: 20,
            color: colors.primary,
          ),
          onPressed: () => onWebView(effective),
        ),
      ],
    );
  }
}
