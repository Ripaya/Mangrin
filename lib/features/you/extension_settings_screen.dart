import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/navigation/mangrin_page_route.dart';
import '../../core/theme/mangrin_theme.dart';
import '../../data/services/mihon_extension_service.dart';

/// Displays and saves per-extension settings exposed via
/// `DartotsuExtensionBridge`'s `SourcePreference` API.
class ExtensionSettingsScreen extends StatefulWidget {
  const ExtensionSettingsScreen({
    super.key,
    required this.source,
    required this.service,
  });

  final Source source;
  final MihonExtensionService service;

  static Future<void> open(
    BuildContext context, {
    required Source source,
    required MihonExtensionService service,
  }) {
    return Navigator.of(context).push<void>(
      MangrinPageRoute<void>(
        builder: (_) => ExtensionSettingsScreen(
          source: source,
          service: service,
        ),
      ),
    );
  }

  @override
  State<ExtensionSettingsScreen> createState() =>
      _ExtensionSettingsScreenState();
}

class _ExtensionSettingsScreenState extends State<ExtensionSettingsScreen> {
  List<SourcePreference> _prefs = const [];
  bool _loading = true;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final loaded = await widget.service.getSourcePreferences(widget.source);
      if (!mounted) return;
      setState(() {
        _prefs = loaded;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = MihonExtensionService.describeError(e);
        _loading = false;
      });
    }
  }

  Future<void> _savePreference(
    SourcePreference pref,
    dynamic value,
    VoidCallback applyLocal,
    VoidCallback revertLocal,
  ) async {
    setState(() {
      _saving = true;
      applyLocal();
    });
    try {
      final ok = await widget.service.setSourcePreference(
        widget.source,
        pref,
        value,
      );
      if (!mounted) return;
      if (!ok) {
        revertLocal();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to save extension setting')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      revertLocal();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Save failed: ${MihonExtensionService.describeError(e)}',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _openNative() async {
    try {
      final opened = await widget.service.openSourceNativeSettings(widget.source);
      if (!mounted || opened) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Native settings unavailable')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(MihonExtensionService.describeError(e)),
        ),
      );
    }
  }

  String _formatSummary(String? raw, String? currentLabel) {
    if (raw == null || raw.trim().isEmpty) return currentLabel ?? '';
    return raw.replaceAll('%s', currentLabel ?? '');
  }

  Widget _buildPreferenceTile(
    SourcePreference pref,
    MangrinColors colors,
  ) {
    final cb = pref.checkBoxPreference;
    if (cb != null) {
      final prev = cb.value ?? false;
      return CheckboxListTile(
        value: prev,
        activeColor: colors.primary,
        title: Text(
          cb.title ?? pref.key ?? 'Option',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: colors.onBackground,
          ),
        ),
        subtitle: (cb.summary != null && cb.summary!.trim().isNotEmpty)
            ? Text(
                cb.summary!,
                style: TextStyle(fontSize: 12, color: colors.tertiary),
              )
            : null,
        onChanged: _saving
            ? null
            : (next) {
                final val = next ?? false;
                _savePreference(
                  pref,
                  val,
                  () => cb.value = val,
                  () => cb.value = prev,
                );
              },
      );
    }

    final sw = pref.switchPreferenceCompat;
    if (sw != null) {
      final prev = sw.value ?? false;
      return SwitchListTile.adaptive(
        value: prev,
        activeThumbColor: colors.primary,
        title: Text(
          sw.title ?? pref.key ?? 'Toggle',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: colors.onBackground,
          ),
        ),
        subtitle: (sw.summary != null && sw.summary!.trim().isNotEmpty)
            ? Text(
                sw.summary!,
                style: TextStyle(fontSize: 12, color: colors.tertiary),
              )
            : null,
        onChanged: _saving
            ? null
            : (val) {
                _savePreference(
                  pref,
                  val,
                  () => sw.value = val,
                  () => sw.value = prev,
                );
              },
      );
    }

    final list = pref.listPreference;
    if (list != null) {
      final entries = list.entries ?? const <String>[];
      final values = list.entryValues ?? const <String>[];
      final idx = (list.valueIndex ?? 0).clamp(
        0,
        entries.isEmpty ? 0 : entries.length - 1,
      );
      final currentLabel = entries.isNotEmpty ? entries[idx] : '';
      final summary = _formatSummary(list.summary, currentLabel);
      return ListTile(
        title: Text(
          list.title ?? pref.key ?? 'Select',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: colors.onBackground,
          ),
        ),
        subtitle: summary.isEmpty
            ? null
            : Text(
                summary,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: colors.tertiary),
              ),
        trailing: Icon(Icons.chevron_right_rounded, color: colors.tertiary),
        onTap: _saving || entries.isEmpty
            ? null
            : () async {
                final picked = await showDialog<int>(
                  context: context,
                  builder: (ctx) => SimpleDialog(
                    backgroundColor: colors.background,
                    title: Text(
                      list.title ?? 'Select Option',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: colors.onBackground,
                      ),
                    ),
                    children: [
                      for (var i = 0; i < entries.length; i++)
                        SimpleDialogOption(
                          onPressed: () => Navigator.of(ctx).pop(i),
                          child: Row(
                            children: [
                              Icon(
                                i == idx
                                    ? Icons.radio_button_checked_rounded
                                    : Icons.radio_button_off_rounded,
                                size: 20,
                                color: i == idx
                                    ? colors.primary
                                    : colors.tertiary,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  entries[i],
                                  style: TextStyle(
                                    fontWeight: i == idx
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                    color: colors.onBackground,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                );
                if (picked == null || picked == idx) return;
                final prevIdx = list.valueIndex;
                final sendValue =
                    picked < values.length ? values[picked] : entries[picked];
                await _savePreference(
                  pref,
                  sendValue,
                  () => list.valueIndex = picked,
                  () => list.valueIndex = prevIdx,
                );
              },
      );
    }

    final multi = pref.multiSelectListPreference;
    if (multi != null) {
      final entries = multi.entries ?? const <String>[];
      final values = multi.entryValues ?? const <String>[];
      final selected = Set<String>.from(multi.values ?? const <String>[]);
      final summary = multi.summary?.trim().isNotEmpty == true
          ? multi.summary!
          : '${selected.length} selected';
      return ListTile(
        title: Text(
          multi.title ?? pref.key ?? 'Select Multiple',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: colors.onBackground,
          ),
        ),
        subtitle: Text(
          summary,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12, color: colors.tertiary),
        ),
        trailing: Icon(Icons.chevron_right_rounded, color: colors.tertiary),
        onTap: _saving || values.isEmpty
            ? null
            : () async {
                final draft = Set<String>.from(selected);
                final saved = await showDialog<List<String>>(
                  context: context,
                  builder: (ctx) => StatefulBuilder(
                    builder: (ctx, setDialogState) => AlertDialog(
                      backgroundColor: colors.background,
                      title: Text(
                        multi.title ?? 'Select Options',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                      content: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var i = 0; i < values.length; i++)
                              CheckboxListTile(
                                value: draft.contains(values[i]),
                                activeColor: colors.primary,
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  i < entries.length ? entries[i] : values[i],
                                ),
                                onChanged: (v) {
                                  setDialogState(() {
                                    if (v == true) {
                                      draft.add(values[i]);
                                    } else {
                                      draft.remove(values[i]);
                                    }
                                  });
                                },
                              ),
                          ],
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: colors.primary,
                          ),
                          onPressed: () =>
                              Navigator.of(ctx).pop(draft.toList()),
                          child: const Text('Save'),
                        ),
                      ],
                    ),
                  ),
                );
                if (saved == null) return;
                final prevValues = List<String>.from(multi.values ?? const []);
                await _savePreference(
                  pref,
                  saved,
                  () => multi.values = saved,
                  () => multi.values = prevValues,
                );
              },
      );
    }

    final edit = pref.editTextPreference;
    if (edit != null) {
      final current = edit.value ?? edit.text ?? '';
      final summary = _formatSummary(edit.summary, current);
      return ListTile(
        title: Text(
          edit.title ?? pref.key ?? 'Text',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: colors.onBackground,
          ),
        ),
        subtitle: summary.isEmpty
            ? null
            : Text(
                summary,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: colors.tertiary),
              ),
        trailing: Icon(Icons.edit_rounded, size: 18, color: colors.tertiary),
        onTap: _saving
            ? null
            : () async {
                final controller = TextEditingController(text: current);
                final saved = await showDialog<String>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    backgroundColor: colors.background,
                    title: Text(
                      edit.dialogTitle ?? edit.title ?? 'Edit',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: colors.onBackground,
                      ),
                    ),
                    content: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (edit.dialogMessage != null &&
                            edit.dialogMessage!.trim().isNotEmpty) ...[
                          Text(
                            edit.dialogMessage!,
                            style: TextStyle(
                              fontSize: 13,
                              color: colors.tertiary,
                            ),
                          ),
                          const SizedBox(height: 10),
                        ],
                        TextField(
                          controller: controller,
                          autofocus: true,
                          onSubmitted: (v) => Navigator.of(ctx).pop(v),
                        ),
                      ],
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.primary,
                        ),
                        onPressed: () =>
                            Navigator.of(ctx).pop(controller.text),
                        child: const Text('Save'),
                      ),
                    ],
                  ),
                );
                controller.dispose();
                if (saved == null) return;
                final prevVal = edit.value;
                await _savePreference(
                  pref,
                  saved,
                  () => edit.value = saved,
                  () => edit.value = prevVal,
                );
              },
      );
    }

    return const SizedBox.shrink();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final meta = <String>[
      if (widget.source.lang != null && widget.source.lang!.trim().isNotEmpty)
        widget.source.lang!.trim().toUpperCase(),
      if (widget.source.version != null &&
          widget.source.version!.trim().isNotEmpty)
        'v${widget.source.version!.trim()}',
    ].join(' · ');

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        foregroundColor: colors.onBackground,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.source.name ?? 'Extension Settings',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            if (meta.isNotEmpty)
              Text(
                meta,
                style: TextStyle(fontSize: 11.5, color: colors.tertiary),
              ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Native Settings',
            icon: const Icon(Icons.open_in_new_rounded, size: 20),
            onPressed: _openNative,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          size: 36,
                          color: colors.primary,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: colors.onBackground,
                          ),
                        ),
                        const SizedBox(height: 14),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: colors.primary,
                          ),
                          onPressed: _load,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                )
              : _prefs.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.tune_rounded,
                              size: 36,
                              color: colors.tertiary,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'No configurable settings for this extension.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: colors.tertiary,
                              ),
                            ),
                            const SizedBox(height: 14),
                            OutlinedButton.icon(
                              onPressed: _openNative,
                              icon: const Icon(Icons.open_in_new_rounded),
                              label: const Text('Open Native Settings'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
                      children: [
                        Container(
                          decoration: BoxDecoration(
                            color: colors.surfaceElevated,
                            borderRadius:
                                BorderRadius.circular(MangrinSpecs.cardRadius),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            children: [
                              for (var i = 0; i < _prefs.length; i++) ...[
                                if (i > 0)
                                  Divider(
                                    height: 1,
                                    color:
                                        colors.tertiary.withValues(alpha: 0.14),
                                  ),
                                _buildPreferenceTile(_prefs[i], colors),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
    );
  }
}
