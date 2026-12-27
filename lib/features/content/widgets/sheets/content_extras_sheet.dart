import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/theme/mangrin_theme.dart';
import '../../../../core/utils/mangrin_snackbar.dart';
import '../../../../core/utils/network_error_utils.dart';
import '../../../../data/services/tracking_sync_service.dart';
import '../../../shell/widgets/mangrin_controls.dart';
import 'content_sheet_shell.dart';

/// Focused popup sheet for re-reads, notes, custom categories, hide toggle,
/// per-series reader override reset, and external AniList link.
class ContentExtrasSheet extends StatefulWidget {
  const ContentExtrasSheet({super.key, required this.menu});

  final ContentMenuContext menu;

  static Future<void> show(BuildContext context, ContentMenuContext menu) {
    return showContentFrostedSheet<void>(
      context,
      (_) => ContentExtrasSheet(menu: menu),
    );
  }

  @override
  State<ContentExtrasSheet> createState() => _ContentExtrasSheetState();
}

class _ContentExtrasSheetState extends State<ContentExtrasSheet> {
  late int _rereads;
  late bool _isHidden;
  late List<String> _customTags;
  late final TextEditingController _notesCtrl;
  final _newCategoryCtrl = TextEditingController();
  bool _saving = false;
  String? _notice;
  bool _noticeIsError = false;

  ContentMenuContext get _menu => widget.menu;

  @override
  void initState() {
    super.initState();
    final record = _menu.library.stateFor(_menu.media.id);
    _rereads = record?.rereads ?? 0;
    _isHidden = record?.isHidden ?? false;
    _customTags = [...(record?.customTags ?? const [])];
    _notesCtrl = TextEditingController(text: record?.notes ?? '');
  }

  @override
  void dispose() {
    _notesCtrl.dispose();
    _newCategoryCtrl.dispose();
    super.dispose();
  }

  void _snack(String msg, {bool isError = false}) {
    if (!mounted) return;
    showMangrinSnackBar(context, msg, isError: isError);
  }

  Future<void> _addCategory(String raw) async {
    final name = raw.trim();
    if (name.isEmpty) return;
    await _menu.library.addCustomCategory(name);
    if (!mounted) return;
    setState(() {
      if (!_customTags.contains(name)) _customTags.add(name);
    });
    _newCategoryCtrl.clear();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final record = await _menu.library.ensureState(_menu.media);
      final updated = record.copyWith(
        rereads: _rereads,
        notes: _notesCtrl.text.trim(),
        isHidden: _isHidden,
        customTags: _customTags,
      );
      if (!updated.inStack) {
        await _menu.library.upsertControlState(updated);
        _snack('Saved extras');
      } else {
        final res = await TrackingSyncService.saveAndSyncEntry(
          entry: updated,
          library: _menu.library,
          prefs: _menu.prefs,
          anilistAuth: _menu.anilistAuth,
        );
        _snack(res.hasError ? res.error! : 'Saved', isError: res.hasError);
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      _snack(
        friendlyErrorMessage(e, fallback: 'Could not save extras.'),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return ListenableBuilder(
      listenable: _menu.library,
      builder: (context, _) {
        final record = _menu.library.stateFor(_menu.media.id);
        final allCategories = {
          ..._menu.library.allCustomTags,
          ..._customTags,
        }.toList()..sort();
        final hasReaderOverride = record?.perSeriesReaderSettings != null;

        return ContentSheetShell(
          title: 'Extras',
          subtitle: _menu.media.title,
          notice: _notice,
          noticeIsError: _noticeIsError,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: colors.surfaceElevated,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.replay_rounded, size: 18),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Re-reads',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    IconButton.filledTonal(
                      onPressed: _rereads <= 0
                          ? null
                          : () => setState(() => _rereads--),
                      icon: const Icon(Icons.remove_rounded, size: 18),
                    ),
                    SizedBox(
                      width: 36,
                      child: Text(
                        '$_rereads',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton.filledTonal(
                      onPressed: () => setState(() => _rereads++),
                      icon: const Icon(Icons.add_rounded, size: 18),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _notesCtrl,
                minLines: 2,
                maxLines: 5,
                decoration: const InputDecoration(
                  hintText: 'Personal notes, thoughts, reminders...',
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Categories',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: colors.mutedInk,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: allCategories.map((cat) {
                  final active = _customTags.contains(cat);
                  return MangrinSelectChip(
                    label: '#$cat',
                    selected: active,
                    tone: MangrinTone.secondary,
                    dense: true,
                    onTap: () => setState(() {
                      if (active) {
                        _customTags.remove(cat);
                      } else {
                        _customTags.add(cat);
                      }
                    }),
                  );
                }).toList(),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _newCategoryCtrl,
                      onSubmitted: _addCategory,
                      decoration: const InputDecoration(
                        hintText: 'New category',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () => _addCategory(_newCategoryCtrl.text),
                    style: OutlinedButton.styleFrom(
                      shape: const StadiumBorder(),
                    ),
                    child: const Text('Add'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text(
                  'Hide from Stack',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
                value: _isHidden,
                onChanged: (v) => setState(() => _isHidden = v),
              ),
              if (hasReaderOverride)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: Icon(
                    Icons.menu_book_rounded,
                    color: colors.secondaryInk,
                  ),
                  title: const Text(
                    'Per-series reader override active',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  trailing: TextButton(
                    onPressed: () async {
                      if (record == null) return;
                      await _menu.library.upsertControlState(
                        record.copyWith(clearPerSeriesReaderSettings: true),
                      );
                      if (mounted) {
                        setState(() {
                          _notice = 'Reset reader settings to global default';
                          _noticeIsError = false;
                        });
                      }
                    },
                    child: const Text('Reset'),
                  ),
                ),
              if (_menu.media.siteUrl != null &&
                  _menu.media.siteUrl!.isNotEmpty)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: Icon(
                    Icons.open_in_new_rounded,
                    color: colors.primaryInk,
                  ),
                  title: const Text(
                    'Open on AniList',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  onTap: () async {
                    final uri = Uri.tryParse(_menu.media.siteUrl!);
                    if (uri == null) return;
                    try {
                      await launchUrl(
                        uri,
                        mode: LaunchMode.externalApplication,
                      );
                    } catch (_) {
                      if (mounted) {
                        setState(() {
                          _notice = 'Could not open AniList link';
                          _noticeIsError = true;
                        });
                      }
                    }
                  },
                ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.primary,
                    foregroundColor: colors.onPrimary,
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                  child: _saving
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: colors.mutedInk,
                          ),
                        )
                      : Text(
                          (record?.anilistTrackingEnabled == true &&
                                  _menu.anilistAuth?.isLoggedIn == true)
                              ? 'Save & Sync'
                              : 'Save Extras',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
