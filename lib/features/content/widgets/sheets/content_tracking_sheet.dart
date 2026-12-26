import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/mangrin_theme.dart';
import '../../../../core/utils/chapter_utils.dart';
import '../../../../core/utils/mangrin_snackbar.dart';
import '../../../../core/utils/network_error_utils.dart';
import '../../../../data/models/reading_status.dart';
import '../../../../data/models/tracked_entry.dart';
import '../../../../data/repositories/app_preferences_repository.dart';
import '../../../../data/services/tracking_sync_service.dart';
import 'content_sheet_shell.dart';

class _TrackingDraft {
  _TrackingDraft({
    required this.status,
    required this.chaptersRead,
    this.rating,
    this.startDate,
    this.endDate,
  });

  ReadingStatus status;
  double chaptersRead;
  double? rating;
  DateTime? startDate;
  DateTime? endDate;

  factory _TrackingDraft.fromEntry(TrackedEntry? entry) {
    if (entry == null) {
      return _TrackingDraft(
        status: ReadingStatus.planToRead,
        chaptersRead: 0,
      );
    }
    return _TrackingDraft(
      status: entry.status,
      chaptersRead: entry.chaptersRead,
      rating: entry.rating,
      startDate: entry.startDate,
      endDate: entry.endDate,
    );
  }

  factory _TrackingDraft.fromTracker(
    TrackedEntry? entry,
    TrackerServiceState? state,
  ) {
    if (state == null) return _TrackingDraft.fromEntry(entry);
    return _TrackingDraft(
      status: state.status,
      chaptersRead: state.chaptersRead,
      rating: state.rating,
      startDate: state.startDate,
      endDate: state.endDate,
    );
  }
}

/// Focused popup sheet for Stack add/remove, Global/Specific tracking, status,
/// chapter count, rating, and auto-fetched / auto-filled start & end dates.
class ContentTrackingSheet extends StatefulWidget {
  const ContentTrackingSheet({super.key, required this.menu});

  final ContentMenuContext menu;

  static Future<void> show(BuildContext context, ContentMenuContext menu) {
    return showContentFrostedSheet<void>(
      context,
      (_) => ContentTrackingSheet(menu: menu),
    );
  }

  @override
  State<ContentTrackingSheet> createState() => _ContentTrackingSheetState();
}

class _ContentTrackingSheetState extends State<ContentTrackingSheet> {
  late final Map<String, _TrackingDraft> _drafts;
  late Map<String, TrackerServiceState> _trackerStates;
  late String _selectedService;
  late final TextEditingController _chapterCtrl;
  bool _anilistDirty = false;
  bool _hydrating = false;
  bool _saving = false;
  bool _startDateCleared = false;
  bool _endDateCleared = false;

  ContentMenuContext get _menu => widget.menu;
  bool get _isSpecific => _menu.prefs?.trackingMode == TrackingMode.specific;
  TrackedEntry? get _state => _menu.library.stateFor(_menu.media.id);
  bool get _inStack => _state?.inStack == true;
  _TrackingDraft get _activeDraft =>
      _drafts[_selectedService] ?? _drafts['Local']!;

  List<String> get _specificPanels {
    final services = [
      'Local',
      if (_menu.anilistAuth?.isLoggedIn == true) 'AniList',
    ];
    final exceptions = _menu.prefs?.specificExceptions ?? const <String>{};
    final isolated = services
        .where((s) => !exceptions.contains(s))
        .toList(growable: false);
    return isolated.isEmpty ? services : isolated;
  }

  @override
  void initState() {
    super.initState();
    final state = _state;
    _trackerStates = Map.of(state?.trackerStates ?? const {});
    _drafts = {
      'Local': _TrackingDraft.fromEntry(state),
      'AniList': _TrackingDraft.fromTracker(state, _trackerStates['AniList']),
    };
    _selectedService = _isSpecific ? _specificPanels.first : 'Local';
    _chapterCtrl = TextEditingController(
      text: formatChapterNumber(_activeDraft.chaptersRead),
    );
    unawaited(_hydrateFromAniList());
  }

  @override
  void dispose() {
    _chapterCtrl.dispose();
    super.dispose();
  }

  void _snack(String msg, {bool isError = false}) {
    if (!mounted) return;
    showMangrinSnackBar(context, msg, isError: isError);
  }

  Future<void> _hydrateFromAniList() async {
    final auth = _menu.anilistAuth;
    final mediaId = TrackingSyncService.parseAniListMediaId(_menu.media.id);
    if (auth == null || !auth.isLoggedIn || mediaId == null) return;
    setState(() => _hydrating = true);
    try {
      final remote = await auth.fetchMediaListEntry(mediaId);
      if (remote == null || !mounted) return;
      setState(() {
        _trackerStates['AniList'] = remote;
        if (!_isSpecific) {
          final local = _drafts['Local']!;
          final prevStart = local.startDate;
          final prevEnd = local.endDate;
          if (!_startDateCleared &&
              remote.startDate != null &&
              (local.startDate == null ||
                  remote.startDate!.isBefore(local.startDate!))) {
            local.startDate = remote.startDate;
          }
          if (!_endDateCleared) {
            local.endDate ??= remote.endDate;
          }
          local.rating ??= remote.rating;
          if (!_inStack) {
            local.status = remote.status;
            if (local.chaptersRead <= 0 && remote.chaptersRead > 0) {
              local.chaptersRead = remote.chaptersRead;
            }
          }
          final current = _state;
          final datesUpdated =
              prevStart != local.startDate || prevEnd != local.endDate;
          if (datesUpdated &&
              current != null &&
              current.inStack &&
              !TrackingSyncService.isInDefaultUntrackedCategory(
                current,
                _menu.prefs,
              )) {
            unawaited(
              _menu.library.upsertControlState(
                current.copyWith(
                  startDate: local.startDate,
                  endDate: local.endDate,
                ),
              ),
            );
          }
        }
        if (!_anilistDirty) {
          _drafts['AniList'] = _TrackingDraft.fromTracker(_state, remote);
        }
        _chapterCtrl.text = formatChapterNumber(_activeDraft.chaptersRead);
      });
    } catch (_) {
    } finally {
      if (mounted) setState(() => _hydrating = false);
    }
  }

  void _syncChapterInput() {
    final parsed = parseChapterValue(_chapterCtrl.text);
    if (parsed == null || parsed < 0) return;
    var v = parsed.clamp(0.0, 99999.0).toDouble();
    final total = _menu.resolveTotalChapters(null);
    if (total != null && total > 0 && v > total) v = total.toDouble();
    _activeDraft.chaptersRead = v;
  }

  Future<void> _addToStack() async {
    _syncChapterInput();
    final local = _drafts['Local']!;
    await _menu.library.trackMedia(
      _menu.media,
      status: local.status,
      chaptersRead: local.chaptersRead,
    );
    _snack('Added to Stack');
    if (mounted) setState(() {});
  }

  Future<void> _removeFromStack() async {
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove from Stack?'),
        content: const Text(
          'Keep saved source, language, notes, and downloads or delete everything?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('cancel'),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('delete'),
            child: const Text('Delete All'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop('keep'),
            child: const Text('Keep Settings'),
          ),
        ],
      ),
    );
    if (choice == null || choice == 'cancel') return;
    await _menu.library.removeFromStack(
      _menu.media.id,
      keepControlState: choice == 'keep',
    );
    _snack('Removed from Stack');
    if (mounted) setState(() {});
  }

  Future<void> _pickDate({required bool isStart}) async {
    final draft = _activeDraft;
    var first = isStart ? DateTime(1990) : (draft.startDate ?? DateTime(1990));
    var last = isStart ? (draft.endDate ?? DateTime(2100)) : DateTime(2100);
    if (last.isBefore(first)) {
      first = DateTime(1990);
      last = DateTime(2100);
    }
    var initial = (isStart ? draft.startDate : draft.endDate) ?? DateTime.now();
    if (initial.isBefore(first)) initial = first;
    if (initial.isAfter(last)) initial = last;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isStart) {
        draft.startDate = picked;
        _startDateCleared = false;
      } else {
        draft.endDate = picked;
        _endDateCleared = false;
      }
      if (_selectedService == 'AniList') _anilistDirty = true;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    _syncChapterInput();
    setState(() => _saving = true);
    try {
      final record = await _menu.library.ensureState(_menu.media);
      final target = _isSpecific ? _selectedService : 'Local';
      TrackedEntry updated;
      if (_isSpecific && target == 'AniList') {
        final ani = _drafts['AniList']!;
        final existingAni = _trackerStates['AniList'];
        updated = record.copyWith(
          trackerStates: {
            ..._trackerStates,
            'AniList': TrackerServiceState(
              service: 'AniList',
              status: ani.status,
              chaptersRead: ani.chaptersRead,
              rating: ani.rating,
              rereads: existingAni?.rereads ?? record.rereads,
              startDate: ani.startDate,
              endDate: ani.endDate,
              notes: existingAni?.notes ?? record.notes,
              isHidden: existingAni?.isHidden ?? record.isHidden,
            ),
          },
        );
      } else {
        final local = _drafts['Local']!;
        final explicitProgressEdited =
            (local.chaptersRead - record.chaptersRead).abs() > 1e-6;
        updated = record.copyWith(
          status: local.status,
          chaptersRead: local.chaptersRead,
          chapterReadWatermark: explicitProgressEdited
              ? local.chaptersRead
              : record.chapterReadWatermark,
          rating: local.rating,
          clearRating: local.rating == null,
          startDate: local.startDate,
          clearStartDate: local.startDate == null,
          endDate: local.endDate,
          clearEndDate: local.endDate == null,
          trackerStates: _trackerStates,
        );
      }

      if (!updated.inStack && target != 'AniList') {
        await _menu.library.upsertControlState(updated);
        _snack('Saved locally');
      } else {
        final res = await TrackingSyncService.saveAndSyncEntry(
          entry: updated,
          library: _menu.library,
          prefs: _menu.prefs,
          anilistAuth: _menu.anilistAuth,
          targetService: target,
        );
        _snack(res.hasError ? res.error! : 'Saved', isError: res.hasError);
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      _snack(
        friendlyErrorMessage(e, fallback: 'Could not save tracking changes.'),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final auth = _menu.anilistAuth;
    final sliderMax = auth?.ratingScaleMax ?? 10.0;
    final sliderDivisions = auth?.ratingScaleDivisions ?? 20;
    final mode = _menu.prefs?.trackingMode ?? TrackingMode.global;
    final strategy =
        _menu.prefs?.globalStrategy ?? GlobalUpdateStrategy.autoHighest;
    final total = _menu.resolveTotalChapters(null);

    return ListenableBuilder(
      listenable: _menu.library,
      builder: (context, _) {
        final draft = _activeDraft;
        final inStack = _inStack;
        final displayRating = draft.rating == null
            ? 0.0
            : (auth?.ratingToDisplay(draft.rating!) ??
                  draft.rating!.clamp(0.0, 10.0));
        final sliderValue = displayRating.clamp(0.0, sliderMax).toDouble();
        final ratingLabel = draft.rating == null
            ? 'Unrated'
            : (auth?.formatRating(draft.rating) ??
                  '★ ${draft.rating!.toStringAsFixed(1)}');
        final panels = _isSpecific ? _specificPanels : const <String>[];

        return ContentSheetShell(
          title: 'Tracking',
          subtitle: mode == TrackingMode.global
              ? 'Global · ${strategy.label}'
              : 'Specific Tracking',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: inStack
                        ? OutlinedButton.icon(
                            onPressed: _removeFromStack,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: colors.primary,
                              side: BorderSide(
                                color: colors.primary.withValues(alpha: 0.4),
                              ),
                              shape: const StadiumBorder(),
                            ),
                            icon: const Icon(
                              Icons.layers_clear_rounded,
                              size: 18,
                            ),
                            label: const Text('Remove from Stack'),
                          )
                        : FilledButton.icon(
                            onPressed: _addToStack,
                            style: FilledButton.styleFrom(
                              backgroundColor: colors.secondary,
                              foregroundColor: colors.onSecondary,
                              shape: const StadiumBorder(),
                            ),
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text(
                              'Add to Stack',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                  ),
                  if (_hydrating) ...[
                    const SizedBox(width: 10),
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ],
                ],
              ),
              if (panels.length > 1) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: panels.map((svc) {
                    return ChoiceChip(
                      label: Text(svc),
                      selected: _selectedService == svc,
                      selectedColor: colors.secondary.withValues(alpha: 0.35),
                      onSelected: (_) {
                        if (_selectedService == svc) return;
                        _syncChapterInput();
                        setState(() {
                          _selectedService = svc;
                          _chapterCtrl.text = formatChapterNumber(
                            _activeDraft.chaptersRead,
                          );
                        });
                      },
                    );
                  }).toList(),
                ),
              ],
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: ReadingStatus.values.map((s) {
                  final selected = draft.status == s;
                  return InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => setState(() {
                      draft.status = s;
                      final now = DateTime.now();
                      final today = DateTime(now.year, now.month, now.day);
                      if (s == ReadingStatus.reading &&
                          draft.startDate == null &&
                          !_startDateCleared) {
                        draft.startDate = today;
                      } else if (s == ReadingStatus.completed &&
                          draft.endDate == null &&
                          !_endDateCleared) {
                        draft.endDate = today;
                      }
                      if (_selectedService == 'AniList') _anilistDirty = true;
                    }),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? colors.primary
                            : colors.surfaceElevated,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        s.label,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: selected ? Colors.white : colors.onBackground,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      total != null ? 'Chapters ($total)' : 'Chapters',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: colors.tertiary,
                      ),
                    ),
                  ),
                  IconButton.filledTonal(
                    onPressed: () {
                      final next = (draft.chaptersRead - 1)
                          .clamp(0.0, 99999.0)
                          .toDouble();
                      setState(() {
                        draft.chaptersRead = next;
                        _chapterCtrl.text = formatChapterNumber(next);
                        if (_selectedService == 'AniList') _anilistDirty = true;
                      });
                    },
                    icon: const Icon(Icons.remove_rounded, size: 18),
                  ),
                  const SizedBox(width: 6),
                  SizedBox(
                    width: 72,
                    child: TextField(
                      controller: _chapterCtrl,
                      textAlign: TextAlign.center,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (v) {
                        final parsed = parseChapterValue(v);
                        if (parsed == null || parsed < 0) return;
                        setState(() {
                          draft.chaptersRead = parsed
                              .clamp(0.0, 99999.0)
                              .toDouble();
                          if (_selectedService == 'AniList') {
                            _anilistDirty = true;
                          }
                        });
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filledTonal(
                    onPressed: () {
                      var next = (draft.chaptersRead + 1)
                          .clamp(0.0, 99999.0)
                          .toDouble();
                      if (total != null && total > 0 && next > total) {
                        next = total.toDouble();
                      }
                      setState(() {
                        draft.chaptersRead = next;
                        _chapterCtrl.text = formatChapterNumber(next);
                        if (_selectedService == 'AniList') _anilistDirty = true;
                      });
                    },
                    icon: const Icon(Icons.add_rounded, size: 18),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Rating',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: colors.tertiary,
                    ),
                  ),
                  Text(
                    ratingLabel,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: colors.onBackground,
                    ),
                  ),
                ],
              ),
              Slider(
                value: sliderValue,
                min: 0,
                max: sliderMax,
                divisions: sliderDivisions,
                activeColor: colors.primary,
                onChanged: (v) => setState(() {
                  draft.rating = v <= 0
                      ? null
                      : (auth?.ratingFromDisplay(v) ?? v)
                            .clamp(0.0, 10.0)
                            .toDouble();
                  if (_selectedService == 'AniList') _anilistDirty = true;
                }),
              ),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => _pickDate(isStart: true),
                      style: OutlinedButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.event_rounded, size: 16),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              draft.startDate == null
                                  ? 'Start Date'
                                  : formatReadingDate(draft.startDate!),
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          if (draft.startDate != null)
                            GestureDetector(
                              onTap: () => setState(() {
                                draft.startDate = null;
                                _startDateCleared = true;
                                if (_selectedService == 'AniList') {
                                  _anilistDirty = true;
                                }
                              }),
                              child: const Icon(Icons.close_rounded, size: 15),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => _pickDate(isStart: false),
                      style: OutlinedButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.event_available_rounded, size: 16),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              draft.endDate == null
                                  ? 'End Date'
                                  : formatReadingDate(draft.endDate!),
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          if (draft.endDate != null)
                            GestureDetector(
                              onTap: () => setState(() {
                                draft.endDate = null;
                                _endDateCleared = true;
                                if (_selectedService == 'AniList') {
                                  _anilistDirty = true;
                                }
                              }),
                              child: const Icon(Icons.close_rounded, size: 15),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.primary,
                    foregroundColor: Colors.white,
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                  child: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          inStack ? 'Save & Sync' : 'Save Locally',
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
