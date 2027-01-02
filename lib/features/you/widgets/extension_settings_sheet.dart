import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart' as deb;
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../core/utils/mangrin_snackbar.dart';
import '../../../data/services/mihon_extension_service.dart';
import '../../shell/widgets/mangrin_controls.dart';

/// Full in-app settings sheet for an installed Mihon / Aniyomi extension.
///
/// Queries real extension preferences via `source.methods.getPreference()` and
/// persists updates immediately via `source.methods.setPreference(pref, value)`.
/// Multi-language extensions show a compact language selector at the top so the
/// user can edit preferences for any specific language variant.
class ExtensionSettingsSheet extends StatefulWidget {
  const ExtensionSettingsSheet({
    super.key,
    required this.group,
    required this.initialSource,
    required this.service,
  });

  final AniyomiExtensionGroup group;
  final deb.Source initialSource;
  final MihonExtensionService service;

  static Future<void> show(
    BuildContext context, {
    required AniyomiExtensionGroup group,
    required deb.Source initialSource,
    required MihonExtensionService service,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ExtensionSettingsSheet(
        group: group,
        initialSource: initialSource,
        service: service,
      ),
    );
  }

  @override
  State<ExtensionSettingsSheet> createState() => _ExtensionSettingsSheetState();
}

class _ExtensionSettingsSheetState extends State<ExtensionSettingsSheet> {
  late deb.Source _activeSource = widget.initialSource;
  bool _loading = true;
  String? _error;
  List<deb.SourcePreference> _prefs = const [];
  final Set<String> _savingKeys = {};

  @override
  void initState() {
    super.initState();
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await widget.service.getSourcePreferences(_activeSource);
      if (!mounted) return;
      setState(() {
        _prefs = list;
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

  Future<void> _savePref(
    deb.SourcePreference pref,
    dynamic newValue,
    VoidCallback applyLocal,
  ) async {
    final key = pref.key ?? '';
    if (key.isEmpty || _savingKeys.contains(key)) return;
    setState(() => _savingKeys.add(key));
    try {
      final ok = await widget.service.setSourcePreference(
        _activeSource,
        pref,
        newValue,
      );
      if (!mounted) return;
      if (ok) {
        setState(applyLocal);
      } else {
        showMangrinSnackBar(
          context,
          'Could not save setting',
          isError: true,
        );
      }
    } catch (e) {
      if (!mounted) return;
      showMangrinSnackBar(
        context,
        MihonExtensionService.describeError(e),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _savingKeys.remove(key));
    }
  }

  Future<void> _openNativeFallback() async {
    final ok = await widget.service.openExtensionSettings(_activeSource);
    if (!mounted) return;
    if (!ok) {
      showMangrinSnackBar(
        context,
        'No native settings screen available for this extension',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final mq = MediaQuery.of(context);
    final maxH = (mq.size.height - mq.padding.top - mq.viewInsets.bottom - 28)
        .clamp(280.0, mq.size.height * 0.84);

    return Container(
      constraints: BoxConstraints(maxHeight: maxH),
      margin: EdgeInsets.fromLTRB(12, 0, 12, 12 + mq.viewInsets.bottom),
      decoration: BoxDecoration(
        color: colors.surfaceElevated,
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.24),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          const MangrinSheetHandle(),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.group.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                          color: colors.onBackground,
                        ),
                      ),
                      Text(
                        [
                          if ((_activeSource.lang ?? '').isNotEmpty)
                            _activeSource.lang!.toUpperCase(),
                          if ((widget.group.version ?? '').isNotEmpty)
                            'v${widget.group.version}',
                          'Extension settings',
                        ].join(' • '),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colors.mutedInk,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh settings',
                  onPressed: _loading ? null : _loadPrefs,
                  icon: Icon(
                    Icons.refresh_rounded,
                    color: colors.tertiary,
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
          ),
          if (widget.group.sources.length > 1)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
              child: SizedBox(
                height: 36,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: widget.group.sources.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (_, idx) {
                    final s = widget.group.sources[idx];
                    final label = (s.lang ?? 'all').toUpperCase();
                    final selected = s.id == _activeSource.id;
                    return MangrinSelectChip(
                      label: label,
                      dense: true,
                      selected: selected,
                      onTap: () {
                        if (selected) return;
                        setState(() => _activeSource = s);
                        _loadPrefs();
                      },
                    );
                  },
                ),
              ),
            ),
          Divider(
            height: 1,
            color: colors.tertiary.withValues(alpha: 0.14),
          ),
          Flexible(
            child: AnimatedSwitcher(
              duration: MangrinSpecs.fastAnim,
              child: _loading
                  ? const Padding(
                      key: ValueKey('ext_prefs_loading'),
                      padding: EdgeInsets.all(40),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  : _error != null
                      ? Padding(
                          key: const ValueKey('ext_prefs_error'),
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.error_outline_rounded,
                                size: 34,
                                color: colors.primaryInk,
                              ),
                              const SizedBox(height: 10),
                              Text(
                                _error!,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: colors.onBackground,
                                ),
                              ),
                              const SizedBox(height: 14),
                              MangrinPillButton(
                                label: 'Retry',
                                size: MangrinButtonSize.compact,
                                onPressed: _loadPrefs,
                              ),
                            ],
                          ),
                        )
                      : _prefs.isEmpty
                          ? Padding(
                              key: const ValueKey('ext_prefs_empty'),
                              padding: const EdgeInsets.all(28),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.tune_rounded,
                                    size: 34,
                                    color: colors.mutedInk,
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    'No configurable settings',
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w800,
                                      color: colors.onBackground,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'This extension did not expose any editable preferences.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: colors.mutedInk,
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  MangrinPillButton(
                                    label: 'Try Native Settings',
                                    outlined: true,
                                    size: MangrinButtonSize.compact,
                                    onPressed: _openNativeFallback,
                                  ),
                                ],
                              ),
                            )
                          : ListView.separated(
                              key: const ValueKey('ext_prefs_list'),
                              shrinkWrap: true,
                              padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
                              itemCount: _prefs.length,
                              separatorBuilder: (_, _) => Divider(
                                height: 14,
                                color: colors.tertiary.withValues(alpha: 0.12),
                              ),
                              itemBuilder: (context, index) => _buildPrefTile(
                                context,
                                colors,
                                _prefs[index],
                              ),
                            ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPrefTile(
    BuildContext context,
    MangrinColors colors,
    deb.SourcePreference pref,
  ) {
    final saving = _savingKeys.contains(pref.key ?? '');

    if (pref.checkBoxPreference != null) {
      final p = pref.checkBoxPreference!;
      final val = p.value ?? false;
      return _SwitchRow(
        title: p.title ?? pref.key ?? 'Option',
        summary: p.summary,
        value: val,
        busy: saving,
        colors: colors,
        onChanged: (next) => _savePref(pref, next, () => p.value = next),
      );
    }

    if (pref.switchPreferenceCompat != null) {
      final p = pref.switchPreferenceCompat!;
      final val = p.value ?? false;
      return _SwitchRow(
        title: p.title ?? pref.key ?? 'Option',
        summary: p.summary,
        value: val,
        busy: saving,
        colors: colors,
        onChanged: (next) => _savePref(pref, next, () => p.value = next),
      );
    }

    if (pref.listPreference != null) {
      final p = pref.listPreference!;
      final entries = p.entries ?? const <String>[];
      final values = p.entryValues ?? entries;
      final selectedVal = p.value ??
          (values.isNotEmpty
              ? values[(p.valueIndex ?? 0).clamp(0, values.length - 1)]
              : null);
      String selectedLabel = selectedVal ?? '';
      if (selectedVal != null) {
        final idx = values.indexOf(selectedVal);
        if (idx >= 0 && idx < entries.length) {
          selectedLabel = entries[idx];
        }
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            p.title ?? pref.key ?? 'Choice',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: colors.onBackground,
            ),
          ),
          if ((p.summary ?? '').trim().isNotEmpty && p.summary != '%s') ...[
            const SizedBox(height: 2),
            Text(
              p.summary!,
              style: TextStyle(fontSize: 11.5, color: colors.mutedInk),
            ),
          ],
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: values.contains(selectedVal) ? selectedVal : null,
            dropdownColor: Theme.of(context).popupMenuTheme.color,
            decoration: InputDecoration(
              isDense: true,
              hintText: selectedLabel.isEmpty ? 'Select option' : selectedLabel,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 10,
              ),
            ),
            items: [
              for (var i = 0; i < values.length; i++)
                DropdownMenuItem(
                  value: values[i],
                  child: Text(
                    i < entries.length ? entries[i] : values[i],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: saving
                ? null
                : (next) {
                    if (next == null) return;
                    _savePref(pref, next, () {
                      p.value = next;
                      p.valueIndex = values.indexOf(next);
                    });
                  },
          ),
        ],
      );
    }

    if (pref.multiSelectListPreference != null) {
      final p = pref.multiSelectListPreference!;
      final entries = p.entries ?? const <String>[];
      final values = p.entryValues ?? entries;
      final selected = Set<String>.from(p.values ?? const []);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  p.title ?? pref.key ?? 'Multiple choice',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: colors.onBackground,
                  ),
                ),
              ),
              MangrinBadge(
                label: '${selected.length} selected',
                tone: MangrinTone.neutral,
              ),
            ],
          ),
          if ((p.summary ?? '').trim().isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              p.summary!,
              style: TextStyle(fontSize: 11.5, color: colors.mutedInk),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var i = 0; i < values.length; i++)
                MangrinSelectChip(
                  label: i < entries.length ? entries[i] : values[i],
                  dense: true,
                  selected: selected.contains(values[i]),
                  onTap: saving
                      ? () {}
                      : () {
                          final next = Set<String>.from(selected);
                          if (!next.remove(values[i])) {
                            next.add(values[i]);
                          }
                          final nextList = next.toList(growable: false);
                          _savePref(pref, nextList, () => p.values = nextList);
                        },
                ),
            ],
          ),
        ],
      );
    }

    if (pref.editTextPreference != null) {
      final p = pref.editTextPreference!;
      final current = p.value ?? p.text ?? '';
      return InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: saving
            ? null
            : () async {
                final next = await _promptEditText(
                  context,
                  title: p.dialogTitle ?? p.title ?? pref.key ?? 'Edit value',
                  message: p.dialogMessage ?? p.summary,
                  initialValue: current,
                );
                if (next == null || next == current) return;
                await _savePref(pref, next, () {
                  p.value = next;
                  p.text = next;
                });
              },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.title ?? pref.key ?? 'Text',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: colors.onBackground,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      current.isNotEmpty
                          ? current
                          : (p.summary?.trim().isNotEmpty == true
                              ? p.summary!
                              : 'Tap to configure'),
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
              Icon(Icons.edit_outlined, size: 18, color: colors.tertiary),
            ],
          ),
        ),
      );
    }

    return const SizedBox.shrink();
  }

  Future<String?> _promptEditText(
    BuildContext context, {
    required String title,
    String? message,
    required String initialValue,
  }) async {
    final ctrl = TextEditingController(text: initialValue);
    try {
      return await showDialog<String>(
        context: context,
        builder: (dialogCtx) => AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if ((message ?? '').trim().isNotEmpty) ...[
                Text(message!, style: const TextStyle(fontSize: 12.5)),
                const SizedBox(height: 10),
              ],
              TextField(
                controller: ctrl,
                autofocus: true,
                onSubmitted: (v) => Navigator.of(dialogCtx).pop(v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogCtx).pop(ctrl.text),
              child: const Text('Save'),
            ),
          ],
        ),
      );
    } finally {
      ctrl.dispose();
    }
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.title,
    required this.value,
    required this.busy,
    required this.colors,
    required this.onChanged,
    this.summary,
  });

  final String title;
  final String? summary;
  final bool value;
  final bool busy;
  final MangrinColors colors;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: colors.onBackground,
                ),
              ),
              if ((summary ?? '').trim().isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  summary!,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: colors.mutedInk,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 8),
        if (busy)
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        else
          Switch.adaptive(value: value, onChanged: onChanged),
      ],
    );
  }
}
