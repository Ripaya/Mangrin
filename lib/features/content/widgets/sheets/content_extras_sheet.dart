import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/theme/mangrin_theme.dart';
import '../../../../core/utils/mangrin_snackbar.dart';
import '../../../../core/utils/network_error_utils.dart';
import '../../../../data/services/tracking_sync_service.dart';
import '../../../shell/widgets/service_brand_icon.dart';
import 'content_sheet_shell.dart';

/// Focused popup sheet for secondary tools: personal notes, re-reads, hide
/// toggle, per-series reader override reset, and external metadata link.
///
/// Shelf/category assignment lives inside `ContentTrackingSheet` so all Stack
/// organization stays in one place.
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
  late final TextEditingController _notesCtrl;
  bool _savingNotes = false;
  String? _notice;
  bool _noticeIsError = false;

  ContentMenuContext get _menu => widget.menu;

  @override
  void initState() {
    super.initState();
    final record = _menu.library.stateFor(_menu.media.id);
    _rereads = record?.rereads ?? 0;
    _isHidden = record?.isHidden ?? false;
    _notesCtrl = TextEditingController(text: record?.notes ?? '');
  }

  @override
  void dispose() {
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _persistExtras({
    int? rereads,
    bool? isHidden,
    String? notes,
    bool showFeedback = false,
  }) async {
    try {
      final record = await _menu.library.ensureState(_menu.media);
      final updated = record.copyWith(
        rereads: rereads ?? _rereads,
        notes: notes ?? _notesCtrl.text.trim(),
        isHidden: isHidden ?? _isHidden,
      );
      if (!updated.inStack) {
        await _menu.library.upsertControlState(updated);
      } else {
        await TrackingSyncService.saveAndSyncEntry(
          entry: updated,
          library: _menu.library,
          prefs: _menu.prefs,
          anilistAuth: _menu.anilistAuth,
        );
      }
      if (showFeedback && mounted) {
        showMangrinSnackBar(context, 'Notes saved');
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _notice = friendlyErrorMessage(e, fallback: 'Could not save extras.');
          _noticeIsError = true;
        });
      }
    }
  }

  Future<void> _saveNotes() async {
    if (_savingNotes) return;
    setState(() => _savingNotes = true);
    try {
      await _persistExtras(notes: _notesCtrl.text.trim(), showFeedback: true);
    } finally {
      if (mounted) setState(() => _savingNotes = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return ListenableBuilder(
      listenable: _menu.library,
      builder: (context, _) {
        final record = _menu.library.stateFor(_menu.media.id);
        final hasReaderOverride = record?.perSeriesReaderSettings != null;

        return ContentSheetShell(
          title: 'Notes & Extras',
          subtitle: _menu.media.title,
          notice: _notice,
          noticeIsError: _noticeIsError,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _notesCtrl,
                minLines: 3,
                maxLines: 6,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => unawaited(_saveNotes()),
                decoration: const InputDecoration(
                  hintText: 'Personal notes, thoughts, reminders...',
                ),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: _savingNotes ? null : () => unawaited(_saveNotes()),
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.primary,
                    foregroundColor: colors.onPrimary,
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                  ),
                  child: _savingNotes
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colors.onPrimary,
                          ),
                        )
                      : const Text(
                          'Save Notes',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                ),
              ),
              const SizedBox(height: 14),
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
                          : () {
                              final next = _rereads - 1;
                              setState(() => _rereads = next);
                              unawaited(_persistExtras(rereads: next));
                            },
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
                      onPressed: () {
                        final next = _rereads + 1;
                        setState(() => _rereads = next);
                        unawaited(_persistExtras(rereads: next));
                      },
                      icon: const Icon(Icons.add_rounded, size: 18),
                    ),
                  ],
                ),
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
                onChanged: (v) {
                  setState(() => _isHidden = v);
                  unawaited(_persistExtras(isHidden: v));
                },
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
                  leading: ServiceBrandIcon.forLinkOrFallback(
                    site: 'AniList',
                    url: _menu.media.siteUrl,
                    size: 20,
                    fallbackColor: colors.primaryInk,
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
            ],
          ),
        );
      },
    );
  }
}
