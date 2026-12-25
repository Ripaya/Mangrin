import 'dart:async';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../core/utils/mangrin_snackbar.dart';
import '../../../core/utils/chapter_utils.dart';
import '../../../core/utils/network_error_utils.dart';
import '../../../data/models/media_item.dart';
import '../../../data/models/reading_status.dart';
import '../../../data/models/source_models.dart';
import '../../../data/models/tracked_entry.dart';
import '../../../data/repositories/app_preferences_repository.dart';
import '../../../data/repositories/library_repository.dart';
import '../../../data/services/anilist_auth_service.dart';
import '../../../data/services/chapter_download_service.dart';
import '../../../data/services/mahomi_service.dart';
import '../../../data/services/stack_content_cache.dart';
import '../../../data/services/tracking_sync_service.dart';
import '../../stack/widgets/downloads_queue_sheet.dart';

enum ContentMenuTab {
  source('Source', Icons.public_rounded),
  tracking('Tracking', Icons.sync_rounded),
  downloads('Downloads', Icons.download_rounded),
  extras('Extras', Icons.tune_rounded);

  const ContentMenuTab(this.label, this.icon);
  final String label;
  final IconData icon;
}

class _DraftState {
  _DraftState({
    required this.status,
    required this.chaptersRead,
    this.rating,
    required this.rereads,
    this.startDate,
    this.endDate,
    required this.isHidden,
    required this.notes,
  });

  ReadingStatus status;
  double chaptersRead;
  double? rating;
  int rereads;
  DateTime? startDate;
  DateTime? endDate;
  bool isHidden;
  String notes;

  factory _DraftState.fromEntry(
    TrackedEntry? entry, {
    ReadingStatus defaultStatus = ReadingStatus.planToRead,
  }) {
    if (entry == null) {
      return _DraftState(
        status: defaultStatus,
        chaptersRead: 0,
        rereads: 0,
        isHidden: false,
        notes: '',
      );
    }
    return _DraftState(
      status: entry.status,
      chaptersRead: entry.chaptersRead,
      rating: entry.rating,
      rereads: entry.rereads,
      startDate: entry.startDate,
      endDate: entry.endDate,
      isHidden: entry.isHidden,
      notes: entry.notes,
    );
  }

  factory _DraftState.fromTracker(
    TrackedEntry? entry,
    TrackerServiceState? state,
  ) {
    if (state == null) return _DraftState.fromEntry(entry);
    return _DraftState(
      status: state.status,
      chaptersRead: state.chaptersRead,
      rating: state.rating,
      rereads: state.rereads,
      startDate: state.startDate,
      endDate: state.endDate,
      isHidden: state.isHidden,
      notes: state.notes,
    );
  }
}

/// Callback invoked when the user changes source/language/scanlator/match in
/// the Source tab so the hosting view can reload immediately.
typedef SourceSettingsChanged = Future<void> Function({
  String? sourceId,
  String? language,
  String? scanlator,
  bool? stickToScanlator,
  MahomiSearchCandidate? manualMatch,
  bool clearManualMatch,
});

/// Unified frosted menu sheet replacing the button beside `Read` in both
/// `ContentDetailScreen` and `ChaptersScreen`. Works seamlessly whether the
/// content is in the user's Stack or NOT.
///
/// Manages 4 dedicated areas:
/// 1. **Source** — source, language, scanlator, stick-to-scanlator, manual search override.
/// 2. **Tracking** — Global/Specific/Exceptions-aware tracking, Status, dates, rating, Stack add/remove.
/// 3. **Downloads** — chapter download management + Next 5 / 15 / 20 / All Unread presets.
/// 4. **Extras** — notes, re-read counts, custom categories, hide toggle, reader override, external link.
class ContentMenuSheet extends StatefulWidget {
  const ContentMenuSheet({
    super.key,
    required this.media,
    required this.library,
    this.prefs,
    this.anilistAuth,
    this.initialTab = ContentMenuTab.source,
    this.chapters = const [],
    this.activeLanguage,
    this.availableLanguages = const [],
    this.scanlators = const [],
    this.scanlatorChapterCounts = const {},
    this.primaryScanlator,
    this.activeScanlator,
    this.matchedSourceId,
    this.matchedTitle,
    this.confirmedChapterCount,
    this.chapterCountFromSource = false,
    this.onSourceChanged,
    this.ensureChaptersLoaded,
  });

  final MediaItem media;
  final LibraryRepository library;
  final AppPreferencesRepository? prefs;
  final AniListAuthService? anilistAuth;
  final ContentMenuTab initialTab;
  final List<DEpisode> chapters;
  final String? activeLanguage;
  final List<String> availableLanguages;
  final List<String> scanlators;
  final Map<String, int> scanlatorChapterCounts;
  final String? primaryScanlator;
  final String? activeScanlator;
  final String? matchedSourceId;
  final String? matchedTitle;
  final int? confirmedChapterCount;
  final bool chapterCountFromSource;
  final SourceSettingsChanged? onSourceChanged;
  final Future<List<DEpisode>> Function()? ensureChaptersLoaded;

  static Future<void> show(
    BuildContext context, {
    required MediaItem media,
    required LibraryRepository library,
    AppPreferencesRepository? prefs,
    AniListAuthService? anilistAuth,
    ContentMenuTab initialTab = ContentMenuTab.source,
    List<DEpisode> chapters = const [],
    String? activeLanguage,
    List<String> availableLanguages = const [],
    List<String> scanlators = const [],
    Map<String, int> scanlatorChapterCounts = const {},
    String? primaryScanlator,
    String? activeScanlator,
    String? matchedSourceId,
    String? matchedTitle,
    int? confirmedChapterCount,
    bool chapterCountFromSource = false,
    SourceSettingsChanged? onSourceChanged,
    Future<List<DEpisode>> Function()? ensureChaptersLoaded,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ContentMenuSheet(
        media: media,
        library: library,
        prefs: prefs,
        anilistAuth: anilistAuth,
        initialTab: initialTab,
        chapters: chapters,
        activeLanguage: activeLanguage,
        availableLanguages: availableLanguages,
        scanlators: scanlators,
        scanlatorChapterCounts: scanlatorChapterCounts,
        primaryScanlator: primaryScanlator,
        activeScanlator: activeScanlator,
        matchedSourceId: matchedSourceId,
        matchedTitle: matchedTitle,
        confirmedChapterCount: confirmedChapterCount,
        chapterCountFromSource: chapterCountFromSource,
        onSourceChanged: onSourceChanged,
        ensureChaptersLoaded: ensureChaptersLoaded,
      ),
    );
  }

  @override
  State<ContentMenuSheet> createState() => _ContentMenuSheetState();
}

class _ContentMenuSheetState extends State<ContentMenuSheet> {
  late ContentMenuTab _tab;
  final ChapterDownloadService _downloads = ChapterDownloadService.shared;

  // Source state
  String? _selectedSourceId;
  String? _selectedLanguage;
  String? _selectedScanlator;
  bool _stickToScanlator = false;
  String? _matchedTitle;
  String? _matchedSourceId;
  final _sourceSearchCtrl = TextEditingController();
  bool _searchingSource = false;
  String? _searchError;
  List<MahomiSearchCandidate> _candidates = const [];
  bool _applyingSource = false;

  // Tracking & Extras state
  late final Map<String, _DraftState> _drafts;
  late Map<String, TrackerServiceState> _trackerStates;
  late String _selectedService;
  bool _anilistDraftDirty = false;
  bool _hydratingTracker = false;
  bool _savingTracking = false;
  late List<String> _customTags;
  late final TextEditingController _chapterCtrl;
  late final TextEditingController _notesCtrl;
  final _newCategoryCtrl = TextEditingController();
  bool _loadingPreset = false;

  // Cached chapters fallback
  CachedStackChapters? _cached;

  bool get _isSpecific => widget.prefs?.trackingMode == TrackingMode.specific;

  List<String> get _availableServices => [
    'Local',
    if (widget.anilistAuth?.isLoggedIn == true) 'AniList',
  ];

  List<String> get _specificPanels {
    final exceptions = widget.prefs?.specificExceptions ?? const <String>{};
    final isolated = _availableServices
        .where((s) => !exceptions.contains(s))
        .toList(growable: false);
    return isolated.isEmpty ? _availableServices : isolated;
  }

  TrackedEntry? get _state => widget.library.stateFor(widget.media.id);
  bool get _inStack => _state?.inStack == true;
  _DraftState get _activeDraft =>
      _drafts[_selectedService] ?? _drafts['Local']!;

  List<DEpisode> get _effectiveChapters {
    if (widget.chapters.isNotEmpty) return widget.chapters;
    return _cached?.chapters ?? const [];
  }

  List<String> get _effectiveAvailableLangs {
    if (widget.availableLanguages.isNotEmpty) return widget.availableLanguages;
    return _cached?.availableLanguages ?? const [];
  }

  List<String> get _effectiveScanlators {
    if (widget.scanlators.isNotEmpty) return widget.scanlators;
    return _cached?.scanlators ?? const [];
  }

  Map<String, int> get _effectiveScanlatorCounts {
    if (widget.scanlatorChapterCounts.isNotEmpty) {
      return widget.scanlatorChapterCounts;
    }
    return _cached?.scanlatorChapterCounts ?? const {};
  }

  String? get _effectivePrimaryScanlator =>
      widget.primaryScanlator ?? _cached?.primaryScanlator;

  int? get _displayChapterCount {
    if (widget.confirmedChapterCount != null &&
        widget.confirmedChapterCount! > 0) {
      return widget.confirmedChapterCount;
    }
    if (_cached?.confirmedChapterCount != null &&
        _cached!.confirmedChapterCount! > 0) {
      return _cached!.confirmedChapterCount;
    }
    return widget.media.totalChapters;
  }

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
    final state = widget.library.stateFor(widget.media.id);
    _trackerStates = Map.of(state?.trackerStates ?? const {});
    _drafts = {
      'Local': _DraftState.fromEntry(state),
      'AniList': _DraftState.fromTracker(state, _trackerStates['AniList']),
    };
    _selectedService = _isSpecific ? _specificPanels.first : 'Local';
    _customTags = [...(state?.customTags ?? const [])];
    _chapterCtrl = TextEditingController(
      text: formatChapterNumber(_activeDraft.chaptersRead),
    );
    _notesCtrl = TextEditingController(text: _activeDraft.notes);

    _selectedSourceId = _extractRawSourceId(state?.sourceExtensionId);
    _selectedLanguage = state?.preferredLanguage ?? widget.activeLanguage;
    _selectedScanlator = state?.preferredScanlator ?? widget.activeScanlator;
    _stickToScanlator = state?.stickToScanlator ?? false;
    _matchedSourceId = state?.matchedSourceId ?? widget.matchedSourceId;
    _matchedTitle = state?.matchedTitle ?? widget.matchedTitle;
    _sourceSearchCtrl.text = widget.media.title;

    unawaited(
      StackContentCache.shared.get(widget.media.id).then((cached) {
        if (!mounted || cached == null) return;
        setState(() {
          _cached = cached;
          _selectedLanguage ??= cached.language;
          _matchedSourceId ??= cached.matchedId;
          _matchedTitle ??= cached.matchedTitle;
        });
      }),
    );
    unawaited(_hydrateFromAniList());
  }

  String? _extractRawSourceId(String? extId) {
    if (extId == null || extId.isEmpty) return null;
    if (extId.startsWith('mahomi:')) {
      final raw = extId.substring('mahomi:'.length);
      return raw.isNotEmpty ? raw : null;
    }
    return extId;
  }

  @override
  void dispose() {
    _sourceSearchCtrl.dispose();
    _chapterCtrl.dispose();
    _notesCtrl.dispose();
    _newCategoryCtrl.dispose();
    super.dispose();
  }

  void _snack(String msg) {
    if (!mounted) return;
    showMangrinSnackBar(context, msg);
  }

  Future<void> _hydrateFromAniList() async {
    final auth = widget.anilistAuth;
    final mediaId = TrackingSyncService.parseAniListMediaId(widget.media.id);
    if (auth == null || !auth.isLoggedIn || mediaId == null) return;
    setState(() => _hydratingTracker = true);
    try {
      final remote = await auth.fetchMediaListEntry(mediaId);
      if (remote == null || !mounted) return;
      setState(() {
        _trackerStates['AniList'] = remote;
        if (!_isSpecific) {
          final local = _drafts['Local']!;
          local.startDate ??= remote.startDate;
          local.endDate ??= remote.endDate;
          local.rating ??= remote.rating;
          if (!_inStack) {
            local.status = remote.status;
            if (local.chaptersRead <= 0 && remote.chaptersRead > 0) {
              local.chaptersRead = remote.chaptersRead;
            }
          }
          if (local.rereads == 0 && remote.rereads > 0) {
            local.rereads = remote.rereads;
          }
          if (local.notes.trim().isEmpty && remote.notes.trim().isNotEmpty) {
            local.notes = remote.notes;
          }
        }
        if (!_anilistDraftDirty) {
          _drafts['AniList'] = _DraftState.fromTracker(_state, remote);
        }
        _chapterCtrl.text = formatChapterNumber(_activeDraft.chaptersRead);
        if (_notesCtrl.text.trim().isEmpty &&
            _activeDraft.notes.trim().isNotEmpty) {
          _notesCtrl.text = _activeDraft.notes;
        }
      });
    } catch (_) {
      // Best-effort hydration; local values remain editable offline.
    } finally {
      if (mounted) setState(() => _hydratingTracker = false);
    }
  }

  void _syncControllersToDraft() {
    final draft = _activeDraft;
    final parsed = parseChapterValue(_chapterCtrl.text);
    if (parsed != null && parsed >= 0) {
      var v = parsed.clamp(0.0, 99999.0).toDouble();
      final total = _displayChapterCount;
      if (total != null && total > 0 && v > total) v = total.toDouble();
      draft.chaptersRead = v;
    }
    draft.notes = _notesCtrl.text;
  }

  void _switchServiceTab(String svc) {
    if (_selectedService == svc) return;
    _syncControllersToDraft();
    setState(() {
      _selectedService = svc;
      _chapterCtrl.text = formatChapterNumber(_activeDraft.chaptersRead);
      _notesCtrl.text = _activeDraft.notes;
    });
  }

  Future<TrackedEntry> _ensureControlRecord() async {
    return widget.library.ensureState(widget.media);
  }

  Future<void> _searchSource() async {
    final q = _sourceSearchCtrl.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _searchingSource = true;
      _searchError = null;
    });
    try {
      final results = await MahomiService.shared.searchCandidatesForMedia(
        widget.media,
        customQuery: q,
        forcedSourceId: _selectedSourceId,
        expectedChapterCount: _displayChapterCount,
        prefs: widget.prefs,
      );
      if (!mounted) return;
      setState(() {
        _candidates = results;
        _searchingSource = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _searchError = mahomiErrorMessage(e);
        _searchingSource = false;
      });
    }
  }

  Future<void> _applySourceChanges({
    MahomiSearchCandidate? manualMatch,
    bool clearManualMatch = false,
  }) async {
    if (_applyingSource) return;
    setState(() => _applyingSource = true);
    try {
      final record = await _ensureControlRecord();
      final prevSourceId = _extractRawSourceId(record.sourceExtensionId);
      final effectiveSourceId = manualMatch?.sourceId ?? _selectedSourceId;
      final sourceExtId = effectiveSourceId != null
          ? 'mahomi:$effectiveSourceId'
          : null;
      final sourceChanged =
          effectiveSourceId != prevSourceId && manualMatch == null;
      final shouldClearMatch = clearManualMatch || sourceChanged;
      final updated = record.copyWith(
        sourceExtensionId: sourceExtId,
        clearSourceExtensionId: effectiveSourceId == null,
        preferredLanguage: _selectedLanguage,
        clearPreferredLanguage: _selectedLanguage == null,
        preferredScanlator: _selectedScanlator,
        clearPreferredScanlator: _selectedScanlator == null,
        stickToScanlator: _stickToScanlator,
        matchedSourceId: shouldClearMatch
            ? null
            : (manualMatch?.id ?? record.matchedSourceId),
        matchedTitle: shouldClearMatch
            ? null
            : (manualMatch?.title ?? record.matchedTitle),
        matchedUrl: shouldClearMatch
            ? null
            : (manualMatch?.url ?? record.matchedUrl),
        matchedSlug: shouldClearMatch
            ? null
            : (manualMatch?.slug ?? record.matchedSlug),
        clearMatchedSource: shouldClearMatch,
      );
      await widget.library.upsertControlState(updated);
      if (mounted) {
        setState(() {
          _selectedSourceId = effectiveSourceId;
          if (shouldClearMatch) {
            _matchedSourceId = null;
            _matchedTitle = null;
          } else if (manualMatch != null) {
            _matchedSourceId = manualMatch.id;
            _matchedTitle = manualMatch.title;
          }
        });
      }
      if (widget.onSourceChanged != null) {
        await widget.onSourceChanged!(
          sourceId: effectiveSourceId,
          language: _selectedLanguage,
          scanlator: _selectedScanlator,
          stickToScanlator: _stickToScanlator,
          manualMatch: manualMatch,
          clearManualMatch: clearManualMatch,
        );
      }
      _snack(
        manualMatch != null
            ? 'Matched "${manualMatch.title}"'
            : 'Source settings saved',
      );
    } catch (e) {
      _snack(mahomiErrorMessage(e));
    } finally {
      if (mounted) setState(() => _applyingSource = false);
    }
  }

  Future<void> _addToStack() async {
    _syncControllersToDraft();
    final draft = _drafts['Local']!;
    await widget.library.trackMedia(
      widget.media,
      status: draft.status,
      chaptersRead: draft.chaptersRead,
      customTags: _customTags,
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
          'Keep your saved source, language, notes, and downloads or delete everything for this title?',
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
    await widget.library.removeFromStack(
      widget.media.id,
      keepControlState: choice == 'keep',
    );
    _snack('Removed from Stack');
    if (mounted) setState(() {});
  }

  Future<void> _saveTrackingAndExtras({bool closeAfter = true}) async {
    if (_savingTracking) return;
    _syncControllersToDraft();
    setState(() => _savingTracking = true);
    try {
      final record = await _ensureControlRecord();
      final isSpecific = _isSpecific;
      final target = isSpecific ? _selectedService : 'Local';

      TrackedEntry updated;
      if (isSpecific && target == 'AniList') {
        final aniDraft = _drafts['AniList']!;
        final aniState = TrackerServiceState(
          service: 'AniList',
          status: aniDraft.status,
          chaptersRead: aniDraft.chaptersRead,
          rating: aniDraft.rating,
          rereads: aniDraft.rereads,
          startDate: aniDraft.startDate,
          endDate: aniDraft.endDate,
          notes: aniDraft.notes.trim(),
          isHidden: aniDraft.isHidden,
        );
        updated = record.copyWith(
          customTags: _customTags,
          trackerStates: {..._trackerStates, 'AniList': aniState},
        );
      } else {
        final local = _drafts['Local']!;
        final explicitProgressEdited =
            (local.chaptersRead - record.chaptersRead).abs() > 1e-6;
        updated = record.copyWith(
          status: local.status,
          chaptersRead: local.chaptersRead,
          // Only shift watermark when the user manually sets chapters read here.
          chapterReadWatermark: explicitProgressEdited
              ? local.chaptersRead
              : record.chapterReadWatermark,
          rating: local.rating,
          clearRating: local.rating == null,
          rereads: local.rereads,
          startDate: local.startDate,
          clearStartDate: local.startDate == null,
          endDate: local.endDate,
          clearEndDate: local.endDate == null,
          isHidden: local.isHidden,
          notes: local.notes.trim(),
          customTags: _customTags,
          trackerStates: _trackerStates,
        );
      }

      if (!updated.inStack && target != 'AniList') {
        await widget.library.upsertControlState(updated);
        _snack('Saved locally');
      } else {
        final res = await TrackingSyncService.saveAndSyncEntry(
          entry: updated,
          library: widget.library,
          prefs: widget.prefs,
          anilistAuth: widget.anilistAuth,
          targetService: target,
        );
        if (res.hasError) {
          _snack(res.error!);
        } else {
          _snack('Saved');
        }
      }
      if (closeAfter && mounted) Navigator.of(context).pop();
    } catch (e) {
      _snack(
        friendlyErrorMessage(
          e,
          fallback: 'Could not save changes. Please try again.',
        ),
      );
    } finally {
      if (mounted) setState(() => _savingTracking = false);
    }
  }

  Future<void> _downloadPreset(int? nextCount) async {
    if (_loadingPreset) return;
    setState(() => _loadingPreset = true);
    try {
      var list = _effectiveChapters;
      if (list.isEmpty && widget.ensureChaptersLoaded != null) {
        list = await widget.ensureChaptersLoaded!();
      }
      if (list.isEmpty) {
        _snack('Load chapters first to download');
        return;
      }

      final ordered = [...list]
        ..sort((a, b) {
          final na = parseEpisodeNumber(a, title: widget.media.title) ?? 0;
          final nb = parseEpisodeNumber(b, title: widget.media.title) ?? 0;
          return na.compareTo(nb);
        });

      final record = await _ensureControlRecord();
      final unread = ordered.where((ep) {
        final key = chapterKey(ep);
        if (record.downloadedChapterKeys.contains(key)) return false;
        return !isChapterMarkedRead(
          ep,
          chaptersRead: record.chaptersRead,
          chapterReadWatermark: record.chapterReadWatermark,
          readKeys: record.readChapterKeys,
          unreadKeys: record.unreadChapterKeys,
          title: widget.media.title,
        );
      }).toList();

      if (unread.isEmpty) {
        _snack('All unread chapters are already downloaded');
        return;
      }

      final targets = nextCount == null
          ? unread
          : unread.take(nextCount).toList();
      await _downloads.enqueueMultiple(
        entry: record,
        episodes: targets,
        library: widget.library,
        prefs: widget.prefs,
      );
      _snack('Queued ${targets.length} chapter(s) for download');
    } catch (e) {
      _snack(
        friendlyErrorMessage(
          e,
          fallback: 'Could not start download. Please try again.',
        ),
      );
    } finally {
      if (mounted) setState(() => _loadingPreset = false);
    }
  }

  Future<void> _deleteAllDownloads() async {
    final record = _state;
    if (record == null || record.downloadedChapterKeys.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete all downloads?'),
        content: Text(
          'Remove ${record.downloadedChapterKeys.length} downloaded chapter(s) for "${widget.media.title}"?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    for (final key in [...record.downloadedChapterKeys]) {
      await _downloads.deleteDownloadedChapter(
        mediaId: widget.media.id,
        key: key,
        library: widget.library,
      );
    }
    _snack('Deleted all downloads');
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
      } else {
        draft.endDate = picked;
      }
      if (_selectedService == 'AniList') _anilistDraftDirty = true;
    });
  }

  Future<void> _addCustomCategory(String raw) async {
    final name = raw.trim();
    if (name.isEmpty) return;
    await widget.library.addCustomCategory(name);
    if (!mounted) return;
    setState(() {
      if (!_customTags.contains(name)) _customTags.add(name);
    });
    _newCategoryCtrl.clear();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.86;

    return Padding(
      padding: EdgeInsets.fromLTRB(12, 24, 12, 12 + bottomInset),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Material(
            color: colors.background.withValues(alpha: 0.94),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(28),
              side: BorderSide(color: colors.tertiary.withValues(alpha: 0.28)),
            ),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxHeight),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
                child: ListenableBuilder(
                  listenable: Listenable.merge([widget.library, _downloads]),
                  builder: (context, _) {
                    final record = widget.library.stateFor(widget.media.id);
                    final inStack = record?.inStack == true;
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 36,
                          height: 4,
                          decoration: BoxDecoration(
                            color: colors.tertiary.withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    widget.media.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 16.5,
                                      fontWeight: FontWeight.w800,
                                      color: colors.onBackground,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    inStack
                                        ? 'In Stack · ${record!.status.label}'
                                        : 'Not in Stack · Local Controls Active',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: inStack
                                          ? colors.primary
                                          : colors.tertiary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Close',
                              onPressed: () => Navigator.of(context).pop(),
                              icon: Icon(
                                Icons.close_rounded,
                                color: colors.tertiary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        // 4-tab capsule bar: Source | Tracking | Downloads | Extras
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: colors.surfaceElevated,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            children: ContentMenuTab.values.map((t) {
                              final active = _tab == t;
                              return Expanded(
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: () {
                                    if (_tab == ContentMenuTab.tracking ||
                                        _tab == ContentMenuTab.extras) {
                                      _syncControllersToDraft();
                                    }
                                    setState(() => _tab = t);
                                  },
                                  child: AnimatedContainer(
                                    duration: MangrinSpecs.fastAnim,
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: active
                                          ? colors.primary
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          t.icon,
                                          size: 16,
                                          color: active
                                              ? Colors.white
                                              : colors.onBackground,
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          t.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w800,
                                            color: active
                                                ? Colors.white
                                                : colors.onBackground,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Flexible(
                          child: SingleChildScrollView(
                            physics: const BouncingScrollPhysics(),
                            child: switch (_tab) {
                              ContentMenuTab.source => _buildSourceTab(colors),
                              ContentMenuTab.tracking => _buildTrackingTab(
                                colors,
                                record,
                              ),
                              ContentMenuTab.downloads => _buildDownloadsTab(
                                colors,
                                record,
                              ),
                              ContentMenuTab.extras => _buildExtrasTab(
                                colors,
                                record,
                              ),
                            },
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSourceTab(MangrinColors colors) {
    final sources = MahomiService.shared.sourcesSupporting('chapters');
    final langs = <String>{
      ..._effectiveAvailableLangs,
      if (_selectedLanguage != null && _selectedLanguage!.isNotEmpty)
        _selectedLanguage!,
      ...MahomiService.knownLanguages.keys.where((k) => k != 'system'),
    }.toList();
    final counts = _effectiveScanlatorCounts;
    final scanlators = <String>{
      ..._effectiveScanlators,
      ...counts.keys,
      if (_selectedScanlator != null && _selectedScanlator!.isNotEmpty)
        _selectedScanlator!,
    }.toList()..sort((a, b) => (counts[b] ?? 0).compareTo(counts[a] ?? 0));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Source Provider',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: colors.tertiary,
          ),
        ),
        const SizedBox(height: 6),
        DropdownButtonFormField<String?>(
          isExpanded: true,
          initialValue:
              (_selectedSourceId == null ||
                  sources.any((s) => s.id == _selectedSourceId))
              ? _selectedSourceId
              : null,
          decoration: const InputDecoration(isDense: true),
          items: [
            const DropdownMenuItem<String?>(
              value: null,
              child: Text('Auto (Best available)'),
            ),
            for (final s in sources)
              DropdownMenuItem<String?>(value: s.id, child: Text(s.name)),
          ],
          onChanged: (v) => setState(() => _selectedSourceId = v),
        ),
        const SizedBox(height: 14),
        Text(
          'Language',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: colors.tertiary,
          ),
        ),
        const SizedBox(height: 6),
        DropdownButtonFormField<String?>(
          isExpanded: true,
          initialValue:
              (_selectedLanguage == null || langs.contains(_selectedLanguage))
              ? _selectedLanguage
              : null,
          decoration: const InputDecoration(isDense: true),
          items: [
            const DropdownMenuItem<String?>(
              value: null,
              child: Text('App Default'),
            ),
            for (final code in langs)
              DropdownMenuItem<String?>(
                value: code,
                child: Text(
                  MahomiService.knownLanguages[code] ?? code.toUpperCase(),
                ),
              ),
          ],
          onChanged: (v) => setState(() => _selectedLanguage = v),
        ),
        const SizedBox(height: 14),
        Text(
          'Scanlator Group',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: colors.tertiary,
          ),
        ),
        const SizedBox(height: 6),
        DropdownButtonFormField<String?>(
          isExpanded: true,
          initialValue:
              (_selectedScanlator == null ||
                  scanlators.contains(_selectedScanlator))
              ? _selectedScanlator
              : null,
          decoration: const InputDecoration(isDense: true),
          items: [
            DropdownMenuItem<String?>(
              value: null,
              child: Text(
                _effectivePrimaryScanlator != null
                    ? 'Auto (Most chapters: $_effectivePrimaryScanlator)'
                    : 'Auto (Most chapters)',
                overflow: TextOverflow.ellipsis,
              ),
            ),
            for (final s in scanlators)
              DropdownMenuItem<String?>(
                value: s,
                child: Text(
                  counts.containsKey(s) ? '$s (${counts[s]} ch)' : s,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (v) => setState(() => _selectedScanlator = v),
        ),
        const SizedBox(height: 4),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          dense: true,
          activeThumbColor: colors.primary,
          title: const Text(
            'Stick to this scanlator',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
          subtitle: Text(
            'Do not automatically switch when other groups post further ahead.',
            style: TextStyle(fontSize: 11.5, color: colors.tertiary),
          ),
          value: _stickToScanlator,
          onChanged: (v) => setState(() => _stickToScanlator = v),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _applyingSource ? null : () => _applySourceChanges(),
            style: FilledButton.styleFrom(
              backgroundColor: colors.primary,
              foregroundColor: Colors.white,
              shape: const StadiumBorder(),
            ),
            icon: _applyingSource
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.check_rounded, size: 18),
            label: const Text('Apply Source Settings'),
          ),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: Text(
                'Manual Source Search',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: colors.onBackground,
                ),
              ),
            ),
            if (_matchedSourceId != null)
              TextButton(
                onPressed: _applyingSource
                    ? null
                    : () => _applySourceChanges(clearManualMatch: true),
                child: const Text('Reset Match'),
              ),
          ],
        ),
        if (_matchedTitle != null && _matchedTitle!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Current match: $_matchedTitle',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: colors.secondary.computeLuminance() > 0.5
                    ? colors.onBackground.withValues(alpha: 0.72)
                    : colors.secondary,
              ),
            ),
          ),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _sourceSearchCtrl,
                decoration: const InputDecoration(
                  hintText: 'Search source manually...',
                  isDense: true,
                ),
                onSubmitted: (_) => _searchSource(),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              style: IconButton.styleFrom(backgroundColor: colors.primary),
              onPressed: _searchingSource ? null : _searchSource,
              icon: _searchingSource
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.search_rounded, color: Colors.white),
            ),
          ],
        ),
        if (_searchError != null) ...[
          const SizedBox(height: 8),
          Text(
            _searchError!,
            style: TextStyle(fontSize: 12, color: colors.primary),
          ),
        ],
        if (_candidates.isNotEmpty) ...[
          const SizedBox(height: 10),
          Material(
            color: colors.surfaceElevated,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < _candidates.length; i++) ...[
                  Builder(
                    builder: (_) {
                      final c = _candidates[i];
                      final isMatched = c.id == _matchedSourceId;
                      return ListTile(
                        dense: true,
                        title: Text(
                          c.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        subtitle: Text(
                          [
                            'Match ${c.score}%',
                            if (c.year != null) '${c.year}',
                            if (c.latestChapter != null)
                              'Ch. ${c.latestChapter}',
                          ].join(' • '),
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        trailing: isMatched
                            ? Icon(
                                Icons.check_circle_rounded,
                                color: colors.secondary,
                              )
                            : const Icon(Icons.chevron_right_rounded),
                        onTap: _applyingSource
                            ? null
                            : () => _applySourceChanges(manualMatch: c),
                      );
                    },
                  ),
                  if (i < _candidates.length - 1)
                    Divider(
                      height: 1,
                      color: colors.tertiary.withValues(alpha: 0.14),
                    ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildTrackingTab(MangrinColors colors, TrackedEntry? record) {
    final draft = _activeDraft;
    final auth = widget.anilistAuth;
    final sliderMax = auth?.ratingScaleMax ?? 10.0;
    final sliderDivisions = auth?.ratingScaleDivisions ?? 20;
    final displayRating = draft.rating == null
        ? 0.0
        : (auth?.ratingToDisplay(draft.rating!) ??
              draft.rating!.clamp(0.0, 10.0));
    final sliderValue = displayRating.clamp(0.0, sliderMax).toDouble();
    final ratingLabel = draft.rating == null
        ? 'Unrated'
        : (auth?.formatRating(draft.rating) ??
              '★ ${draft.rating!.toStringAsFixed(1)}');
    final mode = widget.prefs?.trackingMode ?? TrackingMode.global;
    final strategy =
        widget.prefs?.globalStrategy ?? GlobalUpdateStrategy.autoHighest;
    final exceptions = widget.prefs?.specificExceptions ?? const <String>{};
    final panels = _isSpecific ? _specificPanels : const <String>[];
    final total = _displayChapterCount;
    final inStack = record?.inStack == true;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Active mode summary from Accounts settings
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colors.surfaceElevated,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Icon(Icons.sync_rounded, size: 18, color: colors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      mode == TrackingMode.global
                          ? 'Global · ${strategy.label}'
                          : 'Specific Tracking${exceptions.isNotEmpty ? ' (Exceptions: ${exceptions.join(', ')})' : ''}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: colors.onBackground,
                      ),
                    ),
                    Text(
                      auth?.isLoggedIn == true
                          ? 'Connected: AniList (${auth!.viewerName ?? 'User'})'
                          : 'Local tracking only',
                      style: TextStyle(fontSize: 11, color: colors.tertiary),
                    ),
                  ],
                ),
              ),
              if (_hydratingTracker)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        // Add / Remove from Stack action
        SizedBox(
          width: double.infinity,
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
                  icon: const Icon(Icons.layers_clear_rounded, size: 18),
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
        if (panels.length > 1) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: panels.map((svc) {
              return ChoiceChip(
                label: Text(svc),
                selected: _selectedService == svc,
                selectedColor: colors.secondary.withValues(alpha: 0.35),
                onSelected: (_) => _switchServiceTab(svc),
              );
            }).toList(),
          ),
        ],
        const SizedBox(height: 14),
        Text(
          'Status',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: colors.tertiary,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: ReadingStatus.values.map((s) {
            final selected = draft.status == s;
            return InkWell(
              onTap: () => setState(() {
                draft.status = s;
                if (_selectedService == 'AniList') _anilistDraftDirty = true;
              }),
              borderRadius: BorderRadius.circular(999),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: selected ? colors.primary : colors.surfaceElevated,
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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    total != null ? 'Chapters ($total)' : 'Chapters',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: colors.tertiary,
                    ),
                  ),
                  if (total != null)
                    Text(
                      widget.chapterCountFromSource
                          ? 'Count from source'
                          : 'Confirmed via AniList',
                      style: TextStyle(fontSize: 10.5, color: colors.tertiary),
                    ),
                ],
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
                  if (_selectedService == 'AniList') _anilistDraftDirty = true;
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
                    draft.chaptersRead = parsed.clamp(0.0, 99999.0).toDouble();
                    if (_selectedService == 'AniList') {
                      _anilistDraftDirty = true;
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
                  if (_selectedService == 'AniList') _anilistDraftDirty = true;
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
                : (auth?.ratingFromDisplay(v) ?? v).clamp(0.0, 10.0).toDouble();
            if (_selectedService == 'AniList') _anilistDraftDirty = true;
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
                            : draft.startDate!
                                  .toIso8601String()
                                  .split('T')
                                  .first,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    if (draft.startDate != null)
                      GestureDetector(
                        onTap: () => setState(() {
                          draft.startDate = null;
                          if (_selectedService == 'AniList') {
                            _anilistDraftDirty = true;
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
                            : draft.endDate!.toIso8601String().split('T').first,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    if (draft.endDate != null)
                      GestureDetector(
                        onTap: () => setState(() {
                          draft.endDate = null;
                          if (_selectedService == 'AniList') {
                            _anilistDraftDirty = true;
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
            onPressed: _savingTracking ? null : _saveTrackingAndExtras,
            style: FilledButton.styleFrom(
              backgroundColor: colors.primary,
              foregroundColor: Colors.white,
              shape: const StadiumBorder(),
              padding: const EdgeInsets.symmetric(vertical: 13),
            ),
            child: _savingTracking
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
    );
  }

  Widget _buildDownloadsTab(MangrinColors colors, TrackedEntry? record) {
    final downloadedKeys = record?.downloadedChapterKeys ?? const <String>{};
    final activeForTitle = _downloads.queue
        .where(
          (t) =>
              t.mediaId == widget.media.id &&
              (t.status == DownloadTaskStatus.queued ||
                  t.status == DownloadTaskStatus.downloading ||
                  t.status == DownloadTaskStatus.paused),
        )
        .toList();
    final total = _effectiveChapters.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: colors.surfaceElevated,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            children: [
              Icon(Icons.download_done_rounded, color: colors.secondaryInk),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      total > 0
                          ? '${downloadedKeys.length} / $total chapters downloaded'
                          : '${downloadedKeys.length} chapters downloaded',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: colors.onBackground,
                      ),
                    ),
                    if (activeForTitle.isNotEmpty)
                      Text(
                        '${activeForTitle.length} active in queue',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: colors.tertiary,
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Open Queue',
                onPressed: () {
                  Navigator.of(context).pop();
                  DownloadsQueueSheet.show(
                    context,
                    library: widget.library,
                    prefs: widget.prefs,
                  );
                },
                icon: Icon(Icons.queue_rounded, color: colors.primary),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'Download Presets',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: colors.tertiary,
          ),
        ),
        const SizedBox(height: 8),
        if (_loadingPreset)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: LinearProgressIndicator(),
          ),
        GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: 2,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 3.1,
          children: [
            _PresetButton(
              label: 'Next 5',
              icon: Icons.filter_5_rounded,
              onTap: _loadingPreset ? null : () => _downloadPreset(5),
            ),
            _PresetButton(
              label: 'Next 15',
              icon: Icons.download_rounded,
              onTap: _loadingPreset ? null : () => _downloadPreset(15),
            ),
            _PresetButton(
              label: 'Next 20',
              icon: Icons.downloading_rounded,
              onTap: _loadingPreset ? null : () => _downloadPreset(20),
            ),
            _PresetButton(
              label: 'All Unread',
              icon: Icons.library_add_check_rounded,
              highlight: true,
              onTap: _loadingPreset ? null : () => _downloadPreset(null),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed:
                    activeForTitle.isEmpty &&
                        !_downloads.queue.any(
                          (t) =>
                              t.status == DownloadTaskStatus.queued ||
                              t.status == DownloadTaskStatus.downloading ||
                              t.status == DownloadTaskStatus.paused,
                        )
                    ? null
                    : () {
                        if (_downloads.isPaused) {
                          _downloads.resumeAll(
                            library: widget.library,
                            prefs: widget.prefs,
                          );
                        } else {
                          _downloads.pauseAll();
                        }
                      },
                style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
                icon: Icon(
                  _downloads.isPaused
                      ? Icons.play_arrow_rounded
                      : Icons.pause_rounded,
                  size: 18,
                ),
                label: Text(_downloads.isPaused ? 'Resume' : 'Pause All'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: downloadedKeys.isEmpty ? null : _deleteAllDownloads,
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.primary,
                  shape: const StadiumBorder(),
                ),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const Text('Delete All'),
              ),
            ),
          ],
        ),
        if (activeForTitle.isNotEmpty) ...[
          const SizedBox(height: 14),
          for (final task in activeForTitle.take(4)) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: colors.surfaceElevated,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          task.episode.name ??
                              'Chapter ${task.episode.episodeNumber}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text(
                        task.totalPages > 0
                            ? '${task.downloadedPages}/${task.totalPages}'
                            : task.status.name,
                        style: TextStyle(fontSize: 11, color: colors.tertiary),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  LinearProgressIndicator(
                    value: task.totalPages > 0 ? task.progress : null,
                    color: colors.secondary,
                    minHeight: 3,
                  ),
                ],
              ),
            ),
          ],
        ],
      ],
    );
  }

  Widget _buildExtrasTab(MangrinColors colors, TrackedEntry? record) {
    final draft = _activeDraft;
    final allCategories = {
      ...widget.library.allCustomTags,
      ..._customTags,
    }.toList()..sort();
    final hasReaderOverride = record?.perSeriesReaderSettings != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Re-read Count',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: colors.tertiary,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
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
                onPressed: draft.rereads <= 0
                    ? null
                    : () => setState(() {
                        draft.rereads--;
                        if (_selectedService == 'AniList') {
                          _anilistDraftDirty = true;
                        }
                      }),
                icon: const Icon(Icons.remove_rounded, size: 18),
              ),
              SizedBox(
                width: 36,
                child: Text(
                  '${draft.rereads}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton.filledTonal(
                onPressed: () => setState(() {
                  draft.rereads++;
                  if (_selectedService == 'AniList') {
                    _anilistDraftDirty = true;
                  }
                }),
                icon: const Icon(Icons.add_rounded, size: 18),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'Notes',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: colors.tertiary,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _notesCtrl,
          minLines: 2,
          maxLines: 5,
          decoration: const InputDecoration(
            hintText: 'Personal notes, thoughts, reminders...',
          ),
          onChanged: (v) {
            draft.notes = v;
            if (_selectedService == 'AniList') _anilistDraftDirty = true;
          },
        ),
        const SizedBox(height: 14),
        Text(
          'Categories (Custom Lists)',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: colors.tertiary,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: allCategories.map((cat) {
            final active = _customTags.contains(cat);
            return InkWell(
              onTap: () => setState(() {
                if (active) {
                  _customTags.remove(cat);
                } else {
                  _customTags.add(cat);
                }
              }),
              borderRadius: BorderRadius.circular(999),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: active ? colors.secondary : colors.surfaceElevated,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '#$cat',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: active ? colors.onSecondary : colors.onBackground,
                  ),
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _newCategoryCtrl,
                onSubmitted: _addCustomCategory,
                decoration: const InputDecoration(
                  hintText: 'New category',
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: () => _addCustomCategory(_newCategoryCtrl.text),
              style: OutlinedButton.styleFrom(shape: const StadiumBorder()),
              child: const Text('Add'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          dense: true,
          activeThumbColor: colors.primary,
          title: const Text(
            'Hide from Stack',
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
          ),
          value: draft.isHidden,
          onChanged: (v) => setState(() {
            draft.isHidden = v;
            if (_selectedService == 'AniList') _anilistDraftDirty = true;
          }),
        ),
        if (hasReaderOverride)
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: Icon(Icons.menu_book_rounded, color: colors.secondary),
            title: const Text(
              'Per-series reader override active',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            trailing: TextButton(
              onPressed: () async {
                if (record == null) return;
                await widget.library.upsertControlState(
                  record.copyWith(clearPerSeriesReaderSettings: true),
                );
                _snack('Reset reader settings to global default');
              },
              child: const Text('Reset'),
            ),
          ),
        if (widget.media.siteUrl != null && widget.media.siteUrl!.isNotEmpty)
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: Icon(Icons.open_in_new_rounded, color: colors.primary),
            title: const Text(
              'Open on AniList',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            onTap: () {
              final uri = Uri.tryParse(widget.media.siteUrl!);
              if (uri != null) {
                unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));
              }
            },
          ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: _savingTracking ? null : _saveTrackingAndExtras,
            style: FilledButton.styleFrom(
              backgroundColor: colors.primary,
              foregroundColor: Colors.white,
              shape: const StadiumBorder(),
              padding: const EdgeInsets.symmetric(vertical: 13),
            ),
            child: Text(
              record?.inStack == true ? 'Save & Sync' : 'Save Extras',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ],
    );
  }
}

/// Asks the user whether to stick to their current scanlator or continue
/// reading knowing that subsequent chapters switch to [nextScanlator].
Future<bool> showScanlatorLimitDialog(
  BuildContext context, {
  required String currentScanlator,
  required String nextScanlator,
  required double limitChapter,
}) async {
  final colors = MangrinColors.of(context);
  final chLabel = formatChapterNumber(limitChapter);
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Scanlator Limit Reached'),
      content: Text(
        '$currentScanlator only posted up to Chapter $chLabel.\n\n'
        'Other scanlators (e.g. $nextScanlator) have posted more chapters. '
        'Do you want to stick to $currentScanlator or continue with $nextScanlator?',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text('Stick to $currentScanlator'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: colors.primary,
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Continue (switch)'),
        ),
      ],
    ),
  );
  return result ?? false;
}

class _PresetButton extends StatelessWidget {
  const _PresetButton({
    required this.label,
    required this.icon,
    this.highlight = false,
    this.onTap,
  });

  final String label;
  final IconData icon;
  final bool highlight;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final bg = highlight ? colors.secondary : colors.surfaceElevated;
    final fg = highlight ? colors.onSecondary : colors.onBackground;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 17, color: fg),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: fg,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
