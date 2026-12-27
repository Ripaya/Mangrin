import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/mangrin_theme.dart';
import '../../../../core/utils/chapter_utils.dart';
import '../../../../core/utils/mangrin_snackbar.dart';
import '../../../../core/utils/network_error_utils.dart';
import '../../../../data/models/reading_status.dart';
import '../../../../data/models/tracked_entry.dart';
import '../../../../data/services/anilist_auth_service.dart';
import '../../../../data/services/stack_content_cache.dart';
import '../../../../data/services/tracking_sync_service.dart';
import '../../../shell/widgets/mangrin_controls.dart';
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
}

/// Focused tracking popup shared by both `ContentDetailScreen` and
/// `ChaptersScreen`. Clearly separates Stack membership, on-device Local
/// tracking, and opt-in AniList service tracking (with custom lists and an
/// expandable exact-payload preview).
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
  late final _TrackingDraft _draft;
  late final TextEditingController _chapterCtrl;
  final FocusNode _chapterFocus = FocusNode();

  late bool _anilistEnabled;
  late Set<String> _selectedCustomLists;
  bool _customListsDirty = false;
  bool _payloadExpanded = false;
  TrackerServiceState? _remoteAniList;
  bool _hydrating = false;
  String? _hydrateError;
  bool _saving = false;
  bool _startDateCleared = false;
  bool _endDateCleared = false;
  String? _notice;
  bool _noticeIsError = false;

  ContentMenuContext get _menu => widget.menu;
  TrackedEntry? get _state => _menu.library.stateFor(_menu.media.id);
  bool get _inStack => _state?.inStack == true;
  int? get _anilistMediaId => TrackingSyncService.parseAniListMediaId(_menu.media.id);
  bool get _aniLoggedIn => _menu.anilistAuth?.isLoggedIn == true;
  bool get _canSyncAniList => _aniLoggedIn && _anilistMediaId != null;

  @override
  void initState() {
    super.initState();
    final state = _state;
    _draft = _TrackingDraft.fromEntry(state);
    _anilistEnabled = state?.anilistTrackingEnabled ?? false;
    final storedRemote = state?.trackerStates['AniList'];
    _remoteAniList = storedRemote;
    _selectedCustomLists = {...(storedRemote?.customLists ?? const <String>[])};
    _chapterCtrl = TextEditingController(
      text: formatChapterNumber(_draft.chaptersRead),
    );
    unawaited(_hydrateFromAniList());
  }

  @override
  void dispose() {
    _chapterFocus.dispose();
    _chapterCtrl.dispose();
    super.dispose();
  }

  void _noticeMsg(String msg, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _notice = msg;
      _noticeIsError = isError;
    });
  }

  void _hostSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    showMangrinSnackBar(context, msg, isError: isError);
  }

  Future<void> _hydrateFromAniList() async {
    final auth = _menu.anilistAuth;
    final mediaId = _anilistMediaId;
    if (auth == null || !auth.isLoggedIn || mediaId == null) return;
    setState(() {
      _hydrating = true;
      _hydrateError = null;
    });
    try {
      // Refresh custom list names once when none are cached yet.
      if (auth.mangaCustomLists.isEmpty) {
        try {
          await auth.fetchViewer();
        } catch (_) {}
      }
      final remote = await auth.fetchMediaListEntry(mediaId);
      if (!mounted) return;
      setState(() {
        _remoteAniList = remote;
        if (remote != null) {
          if (!_customListsDirty) {
            _selectedCustomLists = {...remote.customLists};
          }
          if (_anilistEnabled) {
            if (!_startDateCleared &&
                remote.startDate != null &&
                (_draft.startDate == null ||
                    remote.startDate!.isBefore(_draft.startDate!))) {
              _draft.startDate = remote.startDate;
            }
            if (!_endDateCleared) {
              _draft.endDate ??= remote.endDate;
            }
            _draft.rating ??= remote.rating;
          }
        }
        if (!_chapterFocus.hasFocus) {
          _chapterCtrl.text = formatChapterNumber(_draft.chaptersRead);
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _hydrateError = friendlyErrorMessage(
            e,
            fallback: 'Could not reach AniList.',
          );
        });
      }
    } finally {
      if (mounted) setState(() => _hydrating = false);
    }
  }

  void _syncChapterInput() {
    final parsed = parseChapterValue(_chapterCtrl.text);
    if (parsed == null || parsed < 0) return;
    var v = parsed.clamp(0.0, 99999.0).toDouble();
    final total = _menu.resolveTotalChapters(
      StackContentCache.shared.peek(_menu.media.id),
    );
    if (total != null && total > 0 && v > total) v = total.toDouble();
    _draft.chaptersRead = v;
  }

  void _applyRemoteToDraft() {
    final remote = _remoteAniList;
    if (remote == null) return;
    setState(() {
      _draft.status = remote.status;
      _draft.chaptersRead = remote.chaptersRead;
      _draft.rating = remote.rating;
      _draft.startDate = remote.startDate;
      _draft.endDate = remote.endDate;
      _startDateCleared = false;
      _endDateCleared = false;
      _selectedCustomLists = {...remote.customLists};
      _customListsDirty = true;
      _chapterCtrl.text = formatChapterNumber(remote.chaptersRead);
    });
    _noticeMsg('Pulled current state from AniList');
  }

  Future<void> _addToStack() async {
    if (_saving) return;
    _syncChapterInput();
    setState(() => _saving = true);
    try {
      await _menu.library.trackMedia(
        _menu.media,
        status: _draft.status,
        chaptersRead: _draft.chaptersRead,
      );
      _noticeMsg('Added to Stack');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _removeFromStack() async {
    if (_saving) return;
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
    setState(() => _saving = true);
    try {
      await _menu.library.removeFromStack(
        _menu.media.id,
        keepControlState: choice == 'keep',
      );
      _noticeMsg('Removed from Stack');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickDate({required bool isStart}) async {
    var first = isStart ? DateTime(1990) : (_draft.startDate ?? DateTime(1990));
    var last = isStart ? (_draft.endDate ?? DateTime(2100)) : DateTime(2100);
    if (last.isBefore(first)) {
      first = DateTime(1990);
      last = DateTime(2100);
    }
    var initial = (isStart ? _draft.startDate : _draft.endDate) ?? DateTime.now();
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
        _draft.startDate = picked;
        _startDateCleared = false;
      } else {
        _draft.endDate = picked;
        _endDateCleared = false;
      }
    });
  }

  List<String> _allKnownCustomLists() {
    final auth = _menu.anilistAuth;
    return <String>{
      if (auth != null) ...auth.mangaCustomLists,
      if (_remoteAniList != null) ..._remoteAniList!.customLists,
      ..._selectedCustomLists,
    }.toList()
      ..sort();
  }

  bool get _shouldSendCustomLists =>
      _customListsDirty || _remoteAniList != null || _selectedCustomLists.isNotEmpty;

  Map<String, dynamic>? _buildPreviewPayload(TrackedEntry? record) {
    final auth = _menu.anilistAuth;
    final mediaId = _anilistMediaId;
    if (auth == null || mediaId == null) return null;
    final sortedLists = _shouldSendCustomLists
        ? (_selectedCustomLists.toList()..sort())
        : null;
    return auth.buildSaveMediaListPayload(
      anilistMediaId: mediaId,
      status: _draft.status,
      progress: _draft.chaptersRead,
      score: _draft.rating,
      repeat: record?.rereads ?? 0,
      startedAt: _draft.startDate,
      completedAt: _draft.endDate,
      notes: record?.notes ?? '',
      hiddenFromStatusLists: record?.isHidden ?? false,
      customLists: sortedLists,
    );
  }

  bool _hasRemoteDiff(Map<String, dynamic>? payload) {
    final remote = _remoteAniList;
    final auth = _menu.anilistAuth;
    if (remote == null || auth == null || payload == null) return false;
    final remotePayload = auth.buildSaveMediaListPayload(
      anilistMediaId: _anilistMediaId ?? 0,
      status: remote.status,
      progress: remote.chaptersRead,
      score: remote.rating,
      repeat: remote.rereads,
      startedAt: remote.startDate,
      completedAt: remote.endDate,
      notes: remote.notes,
      hiddenFromStatusLists: remote.isHidden,
      customLists: _shouldSendCustomLists ? remote.customLists : null,
    );
    return jsonEncode(payload) != jsonEncode(remotePayload);
  }

  Future<void> _save() async {
    if (_saving) return;
    _syncChapterInput();
    setState(() => _saving = true);
    try {
      final record = await _menu.library.ensureState(_menu.media);
      final explicitProgressEdited =
          (_draft.chaptersRead - record.chaptersRead).abs() > 1e-6;
      final enableAniList = _canSyncAniList ? _anilistEnabled : record.anilistTrackingEnabled;
      final updated = record.copyWith(
        status: _draft.status,
        chaptersRead: _draft.chaptersRead,
        chapterReadWatermark: explicitProgressEdited
            ? _draft.chaptersRead
            : record.chapterReadWatermark,
        rating: _draft.rating,
        clearRating: _draft.rating == null,
        startDate: _draft.startDate,
        clearStartDate: _draft.startDate == null,
        endDate: _draft.endDate,
        clearEndDate: _draft.endDate == null,
        anilistTrackingEnabled: enableAniList,
      );

      final customListsToSend =
          (enableAniList && _canSyncAniList && _shouldSendCustomLists)
          ? (_selectedCustomLists.toList()..sort())
          : null;

      final res = await TrackingSyncService.saveAndSyncEntry(
        entry: updated,
        library: _menu.library,
        prefs: _menu.prefs,
        anilistAuth: _menu.anilistAuth,
        syncAniList: enableAniList && _canSyncAniList,
        customListsOverride: customListsToSend,
      );

      if (res.hasError) {
        _hostSnack(res.error!, isError: true);
      } else {
        _hostSnack(
          enableAniList && _canSyncAniList
              ? 'Saved & synced to AniList'
              : 'Saved locally',
        );
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      _noticeMsg(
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
    final total = _menu.resolveTotalChapters(
      StackContentCache.shared.peek(_menu.media.id),
    );

    return ListenableBuilder(
      listenable: Listenable.merge([
        _menu.library,
        ?auth,
      ]),
      builder: (context, _) {
        final state = _state;
        final inStack = _inStack;
        final canSync = _canSyncAniList;
        final syncingAni = canSync && _anilistEnabled;
        final displayRating = _draft.rating == null
            ? 0.0
            : (auth?.ratingToDisplay(_draft.rating!) ??
                  _draft.rating!.clamp(0.0, 10.0));
        final sliderValue = displayRating.clamp(0.0, sliderMax).toDouble();
        final ratingLabel = _draft.rating == null
            ? 'Unrated'
            : (auth?.formatRating(_draft.rating) ??
                  '★ ${_draft.rating!.toStringAsFixed(1)}');
        final payload = _buildPreviewPayload(state);
        final hasDiff = _hasRemoteDiff(payload);
        final allCustomLists = _allKnownCustomLists();

        final headerSubtitle = syncingAni
            ? 'Local + AniList'
            : (_anilistEnabled && !_aniLoggedIn
                  ? 'Local · AniList signed out'
                  : 'Local only');

        final aniStatusLine = _resolveAniStatusLine(
          canSync: canSync,
          hasDiff: hasDiff,
        );
        final aniStatusColor = _hydrateError != null && syncingAni
            ? colors.primaryInk
            : (syncingAni ? colors.secondaryInk : colors.mutedInk);

        return ContentSheetShell(
          title: 'Tracking',
          subtitle: headerSubtitle,
          subtitleAccent: syncingAni,
          notice: _notice,
          noticeIsError: _noticeIsError,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. Stack membership & title summary
              MangrinSectionCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: inStack
                                ? colors.secondaryTint
                                : colors.surfaceControl,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            inStack
                                ? Icons.layers_rounded
                                : Icons.layers_outlined,
                            size: 18,
                            color: inStack
                                ? colors.secondaryInk
                                : colors.mutedInk,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                inStack ? 'In Stack' : 'Not in Stack',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: colors.onBackground,
                                ),
                              ),
                              Text(
                                _menu.media.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: colors.mutedInk,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        inStack
                            ? MangrinPillButton(
                                label: 'Remove',
                                icon: Icons.layers_clear_rounded,
                                size: MangrinButtonSize.compact,
                                tone: MangrinTone.destructive,
                                outlined: true,
                                onPressed: _saving ? null : _removeFromStack,
                              )
                            : MangrinPillButton(
                                label: 'Add',
                                icon: Icons.add_rounded,
                                size: MangrinButtonSize.compact,
                                tone: MangrinTone.secondary,
                                onPressed: _saving ? null : _addToStack,
                              ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        MangrinBadge(label: _menu.media.format.label),
                        MangrinBadge(label: _menu.media.publishingStatus.label),
                        MangrinBadge(
                          label: total != null ? '$total ch' : 'Ongoing',
                        ),
                        if (inStack && state != null)
                          for (final tag in state.customTags.take(4))
                            MangrinBadge(
                              label: '#$tag',
                              tone: MangrinTone.secondary,
                            ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // 2. Local on-device tracking
              MangrinSectionCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.phone_android_rounded,
                          size: 18,
                          color: colors.onBackground,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Local Tracking',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: colors.onBackground,
                            ),
                          ),
                        ),
                        const MangrinBadge(
                          label: 'On device',
                          tone: MangrinTone.secondary,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Reading Status',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: colors.mutedInk,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: ReadingStatus.values.map((s) {
                        return MangrinSelectChip(
                          label: s.label,
                          selected: _draft.status == s,
                          dense: true,
                          onTap: () => setState(() {
                            _draft.status = s;
                            final now = DateTime.now();
                            final today = DateTime(now.year, now.month, now.day);
                            if (s == ReadingStatus.reading &&
                                _draft.startDate == null &&
                                !_startDateCleared) {
                              _draft.startDate = today;
                            } else if (s == ReadingStatus.completed &&
                                _draft.endDate == null &&
                                !_endDateCleared) {
                              _draft.endDate = today;
                            }
                          }),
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
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: colors.mutedInk,
                            ),
                          ),
                        ),
                        IconButton.filledTonal(
                          onPressed: () {
                            final next = (_draft.chaptersRead - 1)
                                .clamp(0.0, 99999.0)
                                .toDouble();
                            setState(() {
                              _draft.chaptersRead = next;
                              _chapterCtrl.text = formatChapterNumber(next);
                            });
                          },
                          icon: const Icon(Icons.remove_rounded, size: 18),
                        ),
                        const SizedBox(width: 6),
                        SizedBox(
                          width: 78,
                          child: TextField(
                            controller: _chapterCtrl,
                            focusNode: _chapterFocus,
                            textAlign: TextAlign.center,
                            decoration: const InputDecoration(
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 9,
                              ),
                            ),
                            keyboardType:
                                const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            onChanged: (v) {
                              final parsed = parseChapterValue(v);
                              if (parsed == null || parsed < 0) return;
                              setState(() {
                                _draft.chaptersRead = parsed
                                    .clamp(0.0, 99999.0)
                                    .toDouble();
                              });
                            },
                          ),
                        ),
                        const SizedBox(width: 6),
                        IconButton.filledTonal(
                          onPressed: () {
                            var next = (_draft.chaptersRead + 1)
                                .clamp(0.0, 99999.0)
                                .toDouble();
                            if (total != null && total > 0 && next > total) {
                              next = total.toDouble();
                            }
                            setState(() {
                              _draft.chaptersRead = next;
                              _chapterCtrl.text = formatChapterNumber(next);
                            });
                          },
                          icon: const Icon(Icons.add_rounded, size: 18),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Rating',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: colors.mutedInk,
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
                        _draft.rating = v <= 0
                            ? null
                            : (auth?.ratingFromDisplay(v) ?? v)
                                  .clamp(0.0, 10.0)
                                  .toDouble();
                      }),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: _DateFieldRow(
                            icon: Icons.event_rounded,
                            label: _draft.startDate == null
                                ? 'Start'
                                : formatReadingDate(_draft.startDate!),
                            onPick: () => _pickDate(isStart: true),
                            onClear: _draft.startDate == null
                                ? null
                                : () => setState(() {
                                    _draft.startDate = null;
                                    _startDateCleared = true;
                                  }),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _DateFieldRow(
                            icon: Icons.event_available_rounded,
                            label: _draft.endDate == null
                                ? 'Finish'
                                : formatReadingDate(_draft.endDate!),
                            onPick: () => _pickDate(isStart: false),
                            onClear: _draft.endDate == null
                                ? null
                                : () => setState(() {
                                    _draft.endDate = null;
                                    _endDateCleared = true;
                                  }),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // 3. AniList external tracking service
              MangrinSectionCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: syncingAni
                                ? colors.primaryTint
                                : colors.surfaceControl,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.auto_awesome_rounded,
                            size: 18,
                            color: syncingAni
                                ? colors.primaryInk
                                : colors.mutedInk,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    'AniList',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w800,
                                      color: colors.onBackground,
                                    ),
                                  ),
                                  if (_hydrating) ...[
                                    const SizedBox(width: 8),
                                    const SizedBox(
                                      width: 12,
                                      height: 12,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 1.8,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              Text(
                                aniStatusLine,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: aniStatusColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Switch.adaptive(
                          value: syncingAni,
                          onChanged: canSync
                              ? (v) => setState(() => _anilistEnabled = v)
                              : null,
                        ),
                      ],
                    ),
                    if (!_aniLoggedIn) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surfaceControl,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          'Sign in from You → Accounts → AniList to sync.',
                          style: TextStyle(
                            fontSize: 11.8,
                            fontWeight: FontWeight.w700,
                            color: colors.mutedInk,
                          ),
                        ),
                      ),
                    ] else if (_anilistMediaId == null) ...[
                      const SizedBox(height: 8),
                      Text(
                        'No AniList entry is linked to this title.',
                        style: TextStyle(
                          fontSize: 11.8,
                          fontWeight: FontWeight.w700,
                          color: colors.mutedInk,
                        ),
                      ),
                    ] else ...[
                      if (syncingAni) ...[
                        const SizedBox(height: 12),
                        Text(
                          'Custom Lists',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: colors.mutedInk,
                          ),
                        ),
                        const SizedBox(height: 7),
                        if (allCustomLists.isEmpty)
                          Text(
                            'No custom lists on AniList',
                            style: TextStyle(
                              fontSize: 11.8,
                              fontWeight: FontWeight.w700,
                              color: colors.mutedInk,
                            ),
                          )
                        else
                          Wrap(
                            spacing: 7,
                            runSpacing: 7,
                            children: allCustomLists.map((listName) {
                              final selected = _selectedCustomLists.contains(
                                listName,
                              );
                              return MangrinSelectChip(
                                label: listName,
                                selected: selected,
                                tone: MangrinTone.secondary,
                                dense: true,
                                onTap: () => setState(() {
                                  if (!_selectedCustomLists.add(listName)) {
                                    _selectedCustomLists.remove(listName);
                                  }
                                  _customListsDirty = true;
                                }),
                              );
                            }).toList(),
                          ),
                      ],
                      const SizedBox(height: 10),
                      // Expandable "What is sent to AniList" preview
                      Material(
                        color: colors.surfaceControl,
                        borderRadius: BorderRadius.circular(14),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => setState(
                            () => _payloadExpanded = !_payloadExpanded,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.data_object_rounded,
                                  size: 16,
                                  color: syncingAni
                                      ? colors.primaryInk
                                      : colors.mutedInk,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    syncingAni
                                        ? 'What gets sent to AniList'
                                        : 'AniList sync details',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                      color: colors.onBackground,
                                    ),
                                  ),
                                ),
                                AnimatedRotation(
                                  turns: _payloadExpanded ? 0.5 : 0.0,
                                  duration: MangrinSpecs.fastAnim,
                                  child: Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 19,
                                    color: colors.mutedInk,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      AnimatedCrossFade(
                        firstChild: const SizedBox.shrink(),
                        secondChild: payload == null
                            ? const SizedBox.shrink()
                            : Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: _AniListPayloadPanel(
                                  payload: payload,
                                  localChapters: _draft.chaptersRead,
                                  remote: _remoteAniList,
                                  auth: auth!,
                                  syncEnabled: syncingAni,
                                  hasDiff: hasDiff,
                                  onPullRemote: _remoteAniList != null && hasDiff
                                      ? _applyRemoteToDraft
                                      : null,
                                  onCopyJson: () async {
                                    await Clipboard.setData(
                                      ClipboardData(
                                        text: const JsonEncoder.withIndent('  ')
                                            .convert(payload),
                                      ),
                                    );
                                    _noticeMsg('Copied AniList payload JSON');
                                  },
                                ),
                              ),
                        crossFadeState: _payloadExpanded
                            ? CrossFadeState.showSecond
                            : CrossFadeState.showFirst,
                        duration: const Duration(milliseconds: 220),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 4. Primary Save Button
              MangrinPillButton(
                label: syncingAni ? 'Save & Sync to AniList' : 'Save Locally',
                icon: syncingAni
                    ? Icons.cloud_upload_rounded
                    : Icons.check_rounded,
                expand: true,
                loading: _saving,
                onPressed: _saving ? null : _save,
              ),
            ],
          ),
        );
      },
    );
  }

  String _resolveAniStatusLine({
    required bool canSync,
    required bool hasDiff,
  }) {
    if (!_aniLoggedIn) return 'Not signed in';
    if (_anilistMediaId == null) return 'Unavailable for this title';
    if (_hydrating) return 'Checking AniList…';
    if (_hydrateError != null) {
      return _anilistEnabled ? 'Could not reach AniList' : 'Off · Local only';
    }
    final remote = _remoteAniList;
    if (!_anilistEnabled) {
      if (remote != null) {
        return 'Off · On AniList: Ch ${formatChapterNumber(remote.chaptersRead)}';
      }
      return 'Off · Local only';
    }
    if (remote == null) return 'On · Creates entry on save';
    if (hasDiff) return 'On · Updates on save';
    return 'On · Synced · Ch ${formatChapterNumber(remote.chaptersRead)}';
  }
}

class _DateFieldRow extends StatelessWidget {
  const _DateFieldRow({
    required this.icon,
    required this.label,
    required this.onPick,
    this.onClear,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPick;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: onPick,
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              side: BorderSide(
                color: colors.borderSubtle.withValues(alpha: 0.7),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: Icon(icon, size: 15),
            label: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ),
        if (onClear != null)
          IconButton(
            tooltip: 'Clear date',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close_rounded, size: 16),
            onPressed: onClear,
          ),
      ],
    );
  }
}

class _AniListPayloadPanel extends StatelessWidget {
  const _AniListPayloadPanel({
    required this.payload,
    required this.localChapters,
    required this.remote,
    required this.auth,
    required this.syncEnabled,
    required this.hasDiff,
    this.onPullRemote,
    required this.onCopyJson,
  });

  final Map<String, dynamic> payload;
  final double localChapters;
  final TrackerServiceState? remote;
  final AniListAuthService auth;
  final bool syncEnabled;
  final bool hasDiff;
  final VoidCallback? onPullRemote;
  final VoidCallback onCopyJson;

  String _formatFuzzy(dynamic value) {
    if (value is! Map) return 'Not sent';
    final y = value['year'];
    final m = value['month']?.toString().padLeft(2, '0');
    final d = value['day']?.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final progressInt = payload['progress'];
    final hasDecimalFloor = (localChapters - localChapters.floorToDouble()).abs() > 1e-6;
    final remotePayload = remote != null
        ? auth.buildSaveMediaListPayload(
            anilistMediaId: payload['mediaId'] as int,
            status: remote!.status,
            progress: remote!.chaptersRead,
            score: remote!.rating,
            repeat: remote!.rereads,
            startedAt: remote!.startDate,
            completedAt: remote!.endDate,
            notes: remote!.notes,
            hiddenFromStatusLists: remote!.isHidden,
            customLists: payload.containsKey('customLists')
                ? remote!.customLists
                : null,
          )
        : null;

    Widget fieldRow(
      String key,
      String value, {
      String? note,
      bool changed = false,
    }) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 112,
              child: Text(
                key,
                style: TextStyle(
                  fontSize: 11.2,
                  fontWeight: FontWeight.w800,
                  color: colors.mutedInk,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 11.6,
                      fontWeight: FontWeight.w800,
                      color: changed
                          ? colors.secondaryInk
                          : colors.onBackground,
                    ),
                  ),
                  if (note != null && note.isNotEmpty)
                    Text(
                      note,
                      style: TextStyle(
                        fontSize: 10.6,
                        fontWeight: FontWeight.w700,
                        color: colors.mutedInk,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    String? diffNote(String key, String Function(dynamic) fmt) {
      if (remotePayload == null) return null;
      final cur = jsonEncode(payload[key]);
      final old = jsonEncode(remotePayload[key]);
      if (cur == old) return null;
      return 'on AniList: ${fmt(remotePayload[key])}';
    }

    bool isChanged(String key) {
      if (remotePayload == null) return false;
      return jsonEncode(payload[key]) != jsonEncode(remotePayload[key]);
    }

    final customLists = payload['customLists'] as List<dynamic>?;
    final customListsText = customLists == null
        ? 'Unchanged'
        : (customLists.isEmpty ? '[] (none)' : customLists.join(', '));
    final notesText = (payload['notes'] as String? ?? '').trim();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.background.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              MangrinBadge(
                label: 'SaveMediaListEntry',
                tone: syncEnabled ? MangrinTone.primary : MangrinTone.neutral,
              ),
              const Spacer(),
              if (!syncEnabled)
                Text(
                  'Preview only',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: colors.mutedInk,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          fieldRow('mediaId', '${payload['mediaId']}'),
          fieldRow(
            'status',
            '${payload['status']}',
            changed: isChanged('status'),
            note: diffNote('status', (v) => '${v ?? 'None'}'),
          ),
          fieldRow(
            'progress',
            '$progressInt',
            changed: isChanged('progress'),
            note: [
              if (hasDecimalFloor)
                'floored from ${formatChapterNumber(localChapters)}',
              ?diffNote('progress', (v) => '${v ?? 0}'),
            ].join(' · '),
          ),
          fieldRow(
            'scoreRaw',
            payload.containsKey('scoreRaw')
                ? '${payload['scoreRaw']}'
                : 'Not sent',
            changed: isChanged('scoreRaw'),
            note: diffNote('scoreRaw', (v) => v == null ? 'Not set' : '$v'),
          ),
          fieldRow(
            'repeat',
            '${payload['repeat']}',
            changed: isChanged('repeat'),
            note: diffNote('repeat', (v) => '${v ?? 0}'),
          ),
          fieldRow(
            'startedAt',
            payload.containsKey('startedAt')
                ? _formatFuzzy(payload['startedAt'])
                : 'Not sent',
            changed: isChanged('startedAt'),
            note: diffNote('startedAt', _formatFuzzy),
          ),
          fieldRow(
            'completedAt',
            payload.containsKey('completedAt')
                ? _formatFuzzy(payload['completedAt'])
                : 'Not sent',
            changed: isChanged('completedAt'),
            note: diffNote('completedAt', _formatFuzzy),
          ),
          fieldRow(
            'customLists',
            customListsText,
            changed: payload.containsKey('customLists') &&
                isChanged('customLists'),
            note: payload.containsKey('customLists')
                ? diffNote(
                    'customLists',
                    (v) => v is List && v.isNotEmpty ? v.join(', ') : 'None',
                  )
                : null,
          ),
          fieldRow(
            'hidden',
            '${payload['hiddenFromStatusLists']}',
            changed: isChanged('hiddenFromStatusLists'),
            note: diffNote('hiddenFromStatusLists', (v) => '${v ?? false}'),
          ),
          fieldRow(
            'notes',
            notesText.isEmpty ? 'Empty' : notesText,
            changed: isChanged('notes'),
            note: diffNote(
              'notes',
              (v) => (v as String? ?? '').trim().isEmpty ? 'Empty' : '$v',
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              if (onPullRemote != null)
                TextButton.icon(
                  onPressed: onPullRemote,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.cloud_download_rounded, size: 16),
                  label: const Text('Pull remote'),
                ),
              const Spacer(),
              TextButton.icon(
                onPressed: onCopyJson,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.copy_rounded, size: 15),
                label: const Text('Copy JSON'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
