import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../../core/personalization/on_device_personalization_engine.dart';
import '../../../../core/theme/mangrin_theme.dart';
import '../../../../core/utils/chapter_utils.dart';
import '../../../../core/utils/mangrin_snackbar.dart';
import '../../../../core/utils/network_error_utils.dart';
import '../../../../data/models/publishing_status.dart';
import '../../../../data/models/reading_status.dart';
import '../../../../data/models/tracked_entry.dart';
import '../../../../data/services/stack_content_cache.dart';
import '../../../../data/services/tracking_sync_service.dart';
import '../../../shell/widgets/mangrin_controls.dart';
import '../../../shell/widgets/service_brand_icon.dart';
import 'content_sheet_shell.dart';

enum _MirrorSyncState { idle, syncing, synced, failed }

/// Unified Stack & Tracking sheet shared by `ContentDetailScreen` and
/// `ChaptersScreen`.
///
/// Rules enforced:
/// - Single source of truth: saving a title IS tracking it (`StackEntry`).
/// - Instant auto-save: every tap persists immediately (no "Save Locally" button).
/// - Strict separation of mandatory single **Status** vs. optional multi-assign
///   **Shelves** (e.g. `#Pile`).
/// - Progressive disclosure: manual progress stepper, rating, and dates sit in a
///   collapsed-by-default **Details & Progress** section.
/// - Silent background external sync: AniList is hidden completely when signed
///   out, and renders only a minimal status indicator with tap-to-resync when
///   signed in.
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
  final TextEditingController _newShelfCtrl = TextEditingController();
  late final TextEditingController _chapterCtrl;
  final FocusNode _chapterFocus = FocusNode();

  bool _creatingShelf = false;
  bool _detailsExpanded = false;
  bool _removing = false;
  bool _deletingFromAniList = false;
  double? _draggingRating;
  String? _notice;
  bool _noticeIsError = false;
  _MirrorSyncState _mirrorState = _MirrorSyncState.idle;
  String? _mirrorError;
  Timer? _chapterDebounce;

  ContentMenuContext get _menu => widget.menu;
  StackEntry? get _state => _menu.library.stateFor(_menu.media.id);
  bool get _inStack => _state?.inStack == true;
  int? get _anilistMediaId =>
      TrackingSyncService.parseAniListMediaId(_menu.media.id);
  bool get _aniLoggedIn => _menu.anilistAuth?.isLoggedIn == true;
  bool get _showAniListIndicator => _aniLoggedIn && _anilistMediaId != null;

  @override
  void initState() {
    super.initState();
    final initialChapters = _state?.chaptersRead ?? 0;
    _chapterCtrl = TextEditingController(
      text: formatChapterNumber(initialChapters),
    );
    if (_state?.anilistTrackingEnabled == true && _showAniListIndicator) {
      _mirrorState = _MirrorSyncState.synced;
    }
  }

  @override
  void dispose() {
    _chapterDebounce?.cancel();
    _chapterFocus.dispose();
    _chapterCtrl.dispose();
    _newShelfCtrl.dispose();
    super.dispose();
  }

  void _setNotice(String msg, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _notice = msg;
      _noticeIsError = isError;
    });
  }

  Future<StackEntry> _ensureSaved({ReadingStatus? defaultStatus}) async {
    final existing = _menu.library.entryFor(_menu.media.id);
    if (existing != null) return existing;
    return _menu.library.trackMedia(_menu.media, status: defaultStatus);
  }

  void _syncMirrorInBackground(
    StackEntry entry, {
    bool forceEnable = false,
  }) {
    if (!_showAniListIndicator) return;
    if (!forceEnable && !entry.anilistTrackingEnabled) return;
    if (mounted) {
      setState(() {
        _mirrorState = _MirrorSyncState.syncing;
        _mirrorError = null;
      });
    }
    unawaited(() async {
      final target = forceEnable && !entry.anilistTrackingEnabled
          ? entry.copyWith(anilistTrackingEnabled: true)
          : entry;
      final res = await TrackingSyncService.saveAndSyncEntry(
        entry: target,
        library: _menu.library,
        prefs: _menu.prefs,
        anilistAuth: _menu.anilistAuth,
        syncAniList: true,
        customListsOverride: null,
      );
      if (!mounted) return;
      setState(() {
        if (res.synced && !res.hasError) {
          _mirrorState = _MirrorSyncState.synced;
          _mirrorError = null;
        } else {
          _mirrorState = _MirrorSyncState.failed;
          _mirrorError = res.error ?? 'Sync failed';
        }
      });
    }());
  }

  Future<void> _persistEdit(
    StackEntry Function(StackEntry current) transform, {
    ReadingStatus? initialStatus,
  }) async {
    try {
      final base = await _ensureSaved(defaultStatus: initialStatus);
      final updated = transform(base);
      await _menu.library.upsertEntry(updated);
      if (!_chapterFocus.hasFocus && mounted) {
        final formatted = formatChapterNumber(updated.chaptersRead);
        if (_chapterCtrl.text != formatted) {
          _chapterCtrl.text = formatted;
        }
      }
      _syncMirrorInBackground(updated);
    } catch (e) {
      _setNotice(
        friendlyErrorMessage(e, fallback: 'Could not update Stack entry.'),
        isError: true,
      );
    }
  }

  Future<void> _selectStatus(ReadingStatus status) async {
    final prevStatus = _state?.status;
    final prevChapters = _state?.chaptersRead ?? 0.0;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    await _persistEdit(
      initialStatus: status,
      (cur) => cur.copyWith(
        status: status,
        startDate:
            cur.startDate ?? (status == ReadingStatus.reading ? today : null),
        endDate:
            cur.endDate ?? (status == ReadingStatus.completed ? today : null),
      ),
    );
    final personalize = _menu.prefs?.personalizationEnabled ?? true;
    final incognito = _menu.prefs?.incognitoMode ?? false;
    if (status == ReadingStatus.completed &&
        prevStatus != ReadingStatus.completed) {
      unawaited(
        OnDevicePersonalizationEngine.shared.recordFavoriteOrComplete(
          _menu.media,
          enabled: personalize,
          incognito: incognito,
          library: _menu.library,
        ),
      );
    } else if (status == ReadingStatus.dropped &&
        prevStatus != ReadingStatus.dropped) {
      unawaited(
        OnDevicePersonalizationEngine.shared.recordEarlyDrop(
          _menu.media,
          chaptersRead: prevChapters,
          enabled: personalize,
          incognito: incognito,
          library: _menu.library,
        ),
      );
    }
  }

  Future<void> _toggleShelf(String shelf) async {
    final trimmed = shelf.trim();
    if (trimmed.isEmpty) return;
    await _menu.library.addCustomCategory(trimmed);
    await _persistEdit((cur) {
      final next = [...cur.customTags];
      if (!next.remove(trimmed)) {
        next.add(trimmed);
      }
      return cur.copyWith(customTags: next);
    });
  }

  Future<void> _createAndAssignShelf() async {
    final name = _newShelfCtrl.text.trim();
    if (name.isEmpty) return;
    _newShelfCtrl.clear();
    if (mounted) setState(() => _creatingShelf = false);
    await _menu.library.addCustomCategory(name);
    await _persistEdit((cur) {
      if (cur.customTags.contains(name)) return cur;
      return cur.copyWith(customTags: [...cur.customTags, name]);
    });
  }

  Future<void> _commitChapters(double raw) async {
    var next = raw.clamp(0.0, 99999.0).toDouble();
    final total = _menu.resolveTotalChapters(
      StackContentCache.shared.peek(_menu.media.id),
    );
    if (total != null && total > 0 && next > total) {
      next = total.toDouble();
    }
    final formatted = formatChapterNumber(next);
    if (!_chapterFocus.hasFocus && _chapterCtrl.text != formatted) {
      _chapterCtrl.text = formatted;
    }
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    await _persistEdit((cur) {
      var nextStatus = cur.status;
      if (nextStatus == ReadingStatus.planToRead && next > 0) {
        nextStatus = ReadingStatus.reading;
      }
      final autoComplete = _menu.prefs?.autoCompleteOnFinish ?? true;
      if (autoComplete &&
          total != null &&
          total > 0 &&
          next >= total &&
          cur.media.publishingStatus == PublishingStatus.finished) {
        nextStatus = ReadingStatus.completed;
      }
      return cur.copyWith(
        chaptersRead: next,
        chapterReadWatermark: next,
        status: nextStatus,
        startDate: cur.startDate ?? (next > 0 ? today : null),
        endDate:
            cur.endDate ??
            (nextStatus == ReadingStatus.completed ? today : null),
      );
    });
  }

  void _onChapterTextChanged(String raw) {
    final parsed = parseChapterValue(raw);
    if (parsed == null || parsed < 0) return;
    _chapterDebounce?.cancel();
    _chapterDebounce = Timer(const Duration(milliseconds: 350), () {
      unawaited(_commitChapters(parsed));
    });
  }

  Future<void> _commitRating(double? next) async {
    final prevRating = _state?.rating;
    await _persistEdit(
      (cur) => cur.copyWith(
        rating: next,
        clearRating: next == null,
      ),
    );
    if (next != null && next >= 8.5 && (prevRating == null || prevRating < 8.5)) {
      unawaited(
        OnDevicePersonalizationEngine.shared.recordFavoriteOrComplete(
          _menu.media,
          enabled: _menu.prefs?.personalizationEnabled ?? true,
          incognito: _menu.prefs?.incognitoMode ?? false,
          library: _menu.library,
        ),
      );
    }
  }

  Future<void> _pickDate({required bool isStart}) async {
    final current = _state;
    var first = isStart
        ? DateTime(1990)
        : (current?.startDate ?? DateTime(1990));
    var last = isStart ? (current?.endDate ?? DateTime(2100)) : DateTime(2100);
    if (last.isBefore(first)) {
      first = DateTime(1990);
      last = DateTime(2100);
    }
    var initial =
        (isStart ? current?.startDate : current?.endDate) ?? DateTime.now();
    if (initial.isBefore(first)) initial = first;
    if (initial.isAfter(last)) initial = last;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
    );
    if (picked == null || !mounted) return;
    await _persistEdit(
      (cur) => isStart
          ? cur.copyWith(startDate: picked)
          : cur.copyWith(endDate: picked),
    );
  }

  Future<void> _clearDate({required bool isStart}) async {
    await _persistEdit(
      (cur) => isStart
          ? cur.copyWith(clearStartDate: true)
          : cur.copyWith(clearEndDate: true),
    );
  }

  Future<void> _setAniListSyncEnabled(bool enabled) async {
    if (!_showAniListIndicator) return;
    if (!enabled) {
      final existing = _menu.library.entryFor(_menu.media.id);
      if (existing != null && existing.anilistTrackingEnabled) {
        await _menu.library.upsertEntry(
          existing.copyWith(anilistTrackingEnabled: false),
        );
      }
      if (mounted) {
        setState(() {
          _mirrorState = _MirrorSyncState.idle;
          _mirrorError = null;
        });
      }
      return;
    }

    final entry = await _ensureSaved();
    final enabledEntry = entry.anilistTrackingEnabled
        ? entry
        : entry.copyWith(anilistTrackingEnabled: true);
    await _menu.library.upsertEntry(enabledEntry);
    _syncMirrorInBackground(enabledEntry);
  }

  Future<void> _resyncAniList() async {
    if (!_showAniListIndicator ||
        _mirrorState == _MirrorSyncState.syncing ||
        _deletingFromAniList) {
      return;
    }
    final existing = _menu.library.entryFor(_menu.media.id);
    if (existing == null || !existing.anilistTrackingEnabled) {
      return;
    }
    _syncMirrorInBackground(existing);
  }

  Future<void> _deleteFromAniList() async {
    if (!_showAniListIndicator ||
        _deletingFromAniList ||
        _mirrorState == _MirrorSyncState.syncing) {
      return;
    }
    final colors = MangrinColors.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove from AniList?'),
        content: const Text(
          'This removes the title from your AniList account. Your local Stack entry stays intact.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Cancel', style: TextStyle(color: colors.mutedInk)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.primary,
              foregroundColor: colors.onPrimary,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _deletingFromAniList = true;
      _mirrorError = null;
    });
    try {
      final res = await TrackingSyncService.deleteFromAniList(
        mediaId: _menu.media.id,
        library: _menu.library,
        anilistAuth: _menu.anilistAuth,
      );
      if (!mounted) return;
      if (res.synced && !res.hasError) {
        setState(() {
          _mirrorState = _MirrorSyncState.idle;
          _mirrorError = null;
        });
        showMangrinSnackBar(context, 'Removed from AniList');
      } else {
        setState(() {
          _mirrorState = _MirrorSyncState.failed;
          _mirrorError = res.error ?? 'Could not remove from AniList.';
        });
        showMangrinSnackBar(
          context,
          res.error ?? 'Could not remove from AniList.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _deletingFromAniList = false);
    }
  }

  Future<void> _removeFromStack() async {
    if (_removing) return;
    final state = _state;
    final canAlsoDeleteAniList = _showAniListIndicator &&
        (state?.anilistTrackingEnabled == true ||
            state?.trackerStates.containsKey('AniList') == true);
    var alsoRemoveAniList = false;
    final colors = MangrinColors.of(context);

    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Remove from Stack?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Keep saved source, language, notes, and downloads or delete everything?',
              ),
              if (canAlsoDeleteAniList) ...[
                const SizedBox(height: 12),
                Material(
                  color: colors.surfaceControl,
                  borderRadius: BorderRadius.circular(14),
                  clipBehavior: Clip.antiAlias,
                  child: CheckboxListTile(
                    key: const ValueKey('remove_also_anilist_checkbox'),
                    value: alsoRemoveAniList,
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                    controlAffinity: ListTileControlAffinity.trailing,
                    secondary: const ServiceBrandIcon(
                      brand: ServiceBrand.anilist,
                      size: 20,
                    ),
                    title: const Text(
                      'Also remove from AniList',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onChanged: (v) =>
                        setDialogState(() => alsoRemoveAniList = v == true),
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop('cancel'),
              child: Text('Cancel', style: TextStyle(color: colors.mutedInk)),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop('delete'),
              child: Text(
                'Delete All',
                style: TextStyle(color: colors.primaryInk),
              ),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop('keep'),
              child: const Text('Keep Settings'),
            ),
          ],
        ),
      ),
    );
    if (choice == null || choice == 'cancel' || !mounted) return;
    setState(() => _removing = true);
    try {
      String? aniListError;
      var removedAniList = false;
      if (alsoRemoveAniList && canAlsoDeleteAniList) {
        final aniRes = await TrackingSyncService.deleteFromAniList(
          mediaId: _menu.media.id,
          library: _menu.library,
          anilistAuth: _menu.anilistAuth,
          clearLocalTrackingFlag: true,
        );
        if (aniRes.synced && !aniRes.hasError) {
          removedAniList = true;
        } else {
          aniListError = aniRes.error ?? 'AniList delete failed.';
        }
      }
      await _menu.library.removeFromStack(
        _menu.media.id,
        keepControlState: choice == 'keep',
      );
      if (mounted) {
        if (aniListError != null) {
          showMangrinSnackBar(
            context,
            'Removed from Stack · AniList failed: $aniListError',
            isError: true,
          );
        } else if (removedAniList) {
          showMangrinSnackBar(context, 'Removed from Stack & AniList');
        } else {
          showMangrinSnackBar(context, 'Removed from Stack');
        }
        Navigator.of(context).pop();
      }
    } finally {
      if (mounted) setState(() => _removing = false);
    }
  }

  String _detailsSummary(StackEntry? state, int? total) {
    if (state == null) return 'Chapters, rating & dates';
    final parts = <String>[
      if (state.chaptersRead > 0)
        total != null
            ? 'Ch ${formatChapterNumber(state.chaptersRead)} / $total'
            : 'Ch ${formatChapterNumber(state.chaptersRead)}',
      if (state.rating != null) '★ ${state.rating!.toStringAsFixed(1)}',
      if (state.startDate != null || state.endDate != null) 'Dates',
    ];
    return parts.isEmpty ? 'Chapters, rating & dates' : parts.join(' · ');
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
        final activeStatus =
            state?.status ??
            ((state != null && state.chaptersRead > 0)
                ? ReadingStatus.reading
                : ReadingStatus.planToRead);
        final shelves = {
          ..._menu.library.allCustomTags,
          if (state != null) ...state.customTags,
        }.toList()
          ..sort();

        final effectiveChapters = state?.chaptersRead ?? 0;
        final effectiveRating = _draggingRating ?? state?.rating;
        final displayRating = effectiveRating == null
            ? 0.0
            : (auth?.ratingToDisplay(effectiveRating) ??
                  effectiveRating.clamp(0.0, 10.0));
        final sliderValue = displayRating.clamp(0.0, sliderMax).toDouble();
        final ratingLabel = effectiveRating == null
            ? 'Unrated'
            : (auth?.formatRating(effectiveRating) ??
                  '★ ${effectiveRating.toStringAsFixed(1)}');

        return ContentSheetShell(
          title: inStack ? 'In Stack' : 'Add to Stack',
          subtitle: _menu.media.title,
          notice: _notice,
          noticeIsError: _noticeIsError,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. Mandatory single Status
              MangrinSectionCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Status',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: colors.mutedInk,
                      ),
                    ),
                    const SizedBox(height: 9),
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: ReadingStatus.values.map((s) {
                        return MangrinSelectChip(
                          label: s.label,
                          selected: inStack && activeStatus == s,
                          dense: true,
                          onTap: () => unawaited(_selectStatus(s)),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // 2. Optional multi-assign Shelves
              MangrinSectionCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Shelves',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: colors.mutedInk,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Optional',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: colors.mutedInk.withValues(alpha: 0.72),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 9),
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: [
                        for (final shelf in shelves)
                          MangrinSelectChip(
                            label: '#$shelf',
                            selected: state?.customTags.contains(shelf) ?? false,
                            tone: MangrinTone.secondary,
                            dense: true,
                            onTap: () => unawaited(_toggleShelf(shelf)),
                          ),
                        MangrinSelectChip(
                          label: '+ New shelf',
                          selected: _creatingShelf,
                          dense: true,
                          onTap: () => setState(
                            () => _creatingShelf = !_creatingShelf,
                          ),
                        ),
                      ],
                    ),
                    if (_creatingShelf) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _newShelfCtrl,
                              autofocus: true,
                              onSubmitted: (_) =>
                                  unawaited(_createAndAssignShelf()),
                              decoration: const InputDecoration(
                                hintText: 'Shelf name',
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          MangrinPillButton(
                            label: 'Add',
                            size: MangrinButtonSize.compact,
                            tone: MangrinTone.secondary,
                            onPressed: () =>
                                unawaited(_createAndAssignShelf()),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // 3. Progressive disclosure: Details & Progress (collapsed by default)
              MangrinSectionCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(MangrinSpecs.cardRadius),
                      onTap: () => setState(
                        () => _detailsExpanded = !_detailsExpanded,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 13,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.tune_rounded,
                              size: 18,
                              color: colors.onBackground,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Details & Progress',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                      color: colors.onBackground,
                                    ),
                                  ),
                                  Text(
                                    _detailsSummary(state, total),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.2,
                                      fontWeight: FontWeight.w700,
                                      color: colors.mutedInk,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            AnimatedRotation(
                              turns: _detailsExpanded ? 0.5 : 0.0,
                              duration: MangrinSpecs.fastAnim,
                              child: Icon(
                                Icons.keyboard_arrow_down_rounded,
                                color: colors.mutedInk,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    AnimatedCrossFade(
                      firstChild: const SizedBox.shrink(),
                      secondChild: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    total != null
                                        ? 'Chapters ($total)'
                                        : 'Chapters',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: colors.mutedInk,
                                    ),
                                  ),
                                ),
                                IconButton.filledTonal(
                                  onPressed: () {
                                    final next = (effectiveChapters - 1)
                                        .clamp(0.0, 99999.0)
                                        .toDouble();
                                    unawaited(_commitChapters(next));
                                  },
                                  icon: const Icon(
                                    Icons.remove_rounded,
                                    size: 18,
                                  ),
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
                                    onChanged: _onChapterTextChanged,
                                    onSubmitted: (v) {
                                      final parsed = parseChapterValue(v);
                                      if (parsed != null && parsed >= 0) {
                                        unawaited(_commitChapters(parsed));
                                      }
                                    },
                                  ),
                                ),
                                const SizedBox(width: 6),
                                IconButton.filledTonal(
                                  onPressed: () {
                                    unawaited(
                                      _commitChapters(effectiveChapters + 1),
                                    );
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
                                _draggingRating = v <= 0
                                    ? null
                                    : (auth?.ratingFromDisplay(v) ?? v)
                                          .clamp(0.0, 10.0)
                                          .toDouble();
                              }),
                              onChangeEnd: (v) {
                                final committed = v <= 0
                                    ? null
                                    : (auth?.ratingFromDisplay(v) ?? v)
                                          .clamp(0.0, 10.0)
                                          .toDouble();
                                setState(() => _draggingRating = null);
                                unawaited(_commitRating(committed));
                              },
                            ),
                            Row(
                              children: [
                                Expanded(
                                  child: _DateFieldRow(
                                    icon: Icons.event_rounded,
                                    label: state?.startDate == null
                                        ? 'Start'
                                        : formatReadingDate(state!.startDate!),
                                    onPick: () =>
                                        unawaited(_pickDate(isStart: true)),
                                    onClear: state?.startDate == null
                                        ? null
                                        : () => unawaited(
                                            _clearDate(isStart: true),
                                          ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _DateFieldRow(
                                    icon: Icons.event_available_rounded,
                                    label: state?.endDate == null
                                        ? 'Finish'
                                        : formatReadingDate(state!.endDate!),
                                    onPick: () =>
                                        unawaited(_pickDate(isStart: false)),
                                    onClear: state?.endDate == null
                                        ? null
                                        : () => unawaited(
                                            _clearDate(isStart: false),
                                          ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      crossFadeState: _detailsExpanded
                          ? CrossFadeState.showSecond
                          : CrossFadeState.showFirst,
                      duration: MangrinSpecs.fastAnim,
                    ),
                  ],
                ),
              ),

              // 4. AniList sync card (matches Status/Shelves/Details styling,
              // toggle OFF by default; Refresh + Delete visible only when ON).
              if (_showAniListIndicator) ...[
                const SizedBox(height: 12),
                _MinimalAniListSyncRow(
                  state: _mirrorState,
                  enabled: state?.anilistTrackingEnabled == true,
                  deleting: _deletingFromAniList,
                  error: _mirrorError,
                  onToggle: (value) => unawaited(_setAniListSyncEnabled(value)),
                  onRefresh: () => unawaited(_resyncAniList()),
                  onDelete: () => unawaited(_deleteFromAniList()),
                ),
              ],

              // 5. Remove from Stack
              if (inStack) ...[
                const SizedBox(height: 14),
                Center(
                  child: TextButton.icon(
                    onPressed: _removing
                        ? null
                        : () => unawaited(_removeFromStack()),
                    icon: Icon(
                      Icons.layers_clear_rounded,
                      size: 17,
                      color: colors.primaryInk,
                    ),
                    label: Text(
                      'Remove from Stack',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: colors.primaryInk,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _MinimalAniListSyncRow extends StatelessWidget {
  const _MinimalAniListSyncRow({
    required this.state,
    required this.enabled,
    required this.deleting,
    required this.onToggle,
    required this.onRefresh,
    required this.onDelete,
    this.error,
  });

  final _MirrorSyncState state;
  final bool enabled;
  final bool deleting;
  final String? error;
  final ValueChanged<bool> onToggle;
  final VoidCallback onRefresh;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final syncing = state == _MirrorSyncState.syncing;
    final busy = syncing || deleting;
    final (subtitle, accent) = deleting
        ? ('Removing…', colors.mutedInk)
        : !enabled
            ? ('Off', colors.mutedInk)
            : switch (state) {
                _MirrorSyncState.syncing => ('Syncing…', colors.mutedInk),
                _MirrorSyncState.synced => ('Synced', colors.secondaryInk),
                _MirrorSyncState.failed => (
                  error != null && error!.isNotEmpty
                      ? 'Retry ($error)'
                      : 'Sync failed',
                  colors.primaryInk,
                ),
                _MirrorSyncState.idle => ('On', colors.mutedInk),
              };

    return MangrinSectionCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        key: const ValueKey('anilist_resync_row'),
        children: [
          const ServiceBrandIcon(brand: ServiceBrand.anilist, size: 28),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'AniList',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: colors.onBackground,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.2,
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
              ],
            ),
          ),
          if (enabled) ...[
            _CompactActionChipButton(
              buttonKey: const ValueKey('anilist_resync_button'),
              tooltip: 'Sync now',
              busy: syncing,
              icon: Icons.refresh_rounded,
              iconColor: state == _MirrorSyncState.failed
                  ? colors.primaryInk
                  : colors.onBackground,
              onPressed: busy ? null : onRefresh,
            ),
            const SizedBox(width: 6),
            _CompactActionChipButton(
              buttonKey: const ValueKey('anilist_delete_button'),
              tooltip: 'Remove from AniList',
              busy: deleting,
              icon: Icons.delete_outline_rounded,
              iconColor: colors.primaryInk,
              onPressed: busy ? null : onDelete,
            ),
            const SizedBox(width: 6),
          ],
          Switch.adaptive(
            key: const ValueKey('anilist_sync_toggle'),
            value: enabled,
            onChanged: busy ? null : onToggle,
          ),
        ],
      ),
    );
  }
}

class _CompactActionChipButton extends StatelessWidget {
  const _CompactActionChipButton({
    required this.buttonKey,
    required this.tooltip,
    required this.busy,
    required this.icon,
    required this.iconColor,
    required this.onPressed,
  });

  final Key buttonKey;
  final String tooltip;
  final bool busy;
  final IconData icon;
  final Color iconColor;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: colors.surfaceControl,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: buttonKey,
          onTap: onPressed,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 34,
            height: 34,
            child: Center(
              child: busy
                  ? SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: iconColor,
                      ),
                    )
                  : Icon(icon, size: 17, color: iconColor),
            ),
          ),
        ),
      ),
    );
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
