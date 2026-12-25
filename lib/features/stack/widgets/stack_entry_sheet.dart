import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../core/utils/mangrin_snackbar.dart';
import '../../../core/utils/chapter_utils.dart';
import '../../../core/utils/network_error_utils.dart';
import '../../../data/models/reading_status.dart';
import '../../../data/models/tracked_entry.dart';
import '../../../data/repositories/app_preferences_repository.dart';
import '../../../data/repositories/library_repository.dart';
import '../../../data/services/anilist_auth_service.dart';
import '../../../data/services/mahomi_service.dart';
import '../../../data/services/tracking_sync_service.dart';
import '../../content/content_detail_screen.dart';

class _EntryDraft {
  _EntryDraft({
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

  factory _EntryDraft.fromEntry(TrackedEntry entry) {
    return _EntryDraft(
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

  factory _EntryDraft.fromState(
    TrackedEntry entry,
    TrackerServiceState? state,
  ) {
    if (state == null) return _EntryDraft.fromEntry(entry);
    return _EntryDraft(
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

/// Frosted curved bottom sheet to manage a tracked Stack entry's status,
/// chapters, rating, dates, re-reads, hide flag, source extension, and
/// Global vs Specific tracker panels.
class StackEntrySheet extends StatefulWidget {
  const StackEntrySheet({
    super.key,
    required this.entry,
    required this.library,
    this.showOpenDetailButton = true,
    this.prefs,
    this.anilistAuth,
    this.activeLanguage,
    this.availableLanguages = const [],
    this.scanlators = const [],
    this.activeScanlator,
    this.onLanguageChanged,
    this.onScanlatorChanged,
  });

  final TrackedEntry entry;
  final LibraryRepository library;
  final bool showOpenDetailButton;
  final AppPreferencesRepository? prefs;
  final AniListAuthService? anilistAuth;
  final String? activeLanguage;
  final List<String> availableLanguages;
  final List<String> scanlators;
  final String? activeScanlator;
  final ValueChanged<String>? onLanguageChanged;
  final ValueChanged<String?>? onScanlatorChanged;

  static Future<void> show(
    BuildContext context, {
    required TrackedEntry entry,
    required LibraryRepository library,
    bool showOpenDetailButton = true,
    AppPreferencesRepository? prefs,
    AniListAuthService? anilistAuth,
    String? activeLanguage,
    List<String> availableLanguages = const [],
    List<String> scanlators = const [],
    String? activeScanlator,
    ValueChanged<String>? onLanguageChanged,
    ValueChanged<String?>? onScanlatorChanged,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => StackEntrySheet(
        entry: entry,
        library: library,
        showOpenDetailButton: showOpenDetailButton,
        prefs: prefs,
        anilistAuth: anilistAuth,
        activeLanguage: activeLanguage,
        availableLanguages: availableLanguages,
        scanlators: scanlators,
        activeScanlator: activeScanlator,
        onLanguageChanged: onLanguageChanged,
        onScanlatorChanged: onScanlatorChanged,
      ),
    );
  }

  @override
  State<StackEntrySheet> createState() => _StackEntrySheetState();
}

class _StackEntrySheetState extends State<StackEntrySheet> {
  late final Map<String, _EntryDraft> _drafts;
  late Map<String, TrackerServiceState> _trackerStates;
  late String _selectedTab;
  late List<String> _tags;
  late String? _sourceExtId;
  late String? _preferredLanguage;
  late String? _preferredScanlator;
  late final TextEditingController _chapterController;
  late final TextEditingController _notesController;
  final _newCatController = TextEditingController();
  bool _anilistDraftDirty = false;
  bool _saving = false;

  bool get _isSpecific =>
      widget.prefs?.trackingMode == TrackingMode.specific;

  List<String> get _specificPanels {
    final exceptions = widget.prefs?.specificExceptions ?? const <String>{};
    final services = <String>[
      'Local',
      if (widget.anilistAuth?.isLoggedIn == true) 'AniList',
    ];
    final isolated =
        services.where((s) => !exceptions.contains(s)).toList(growable: false);
    return isolated.isEmpty ? services : isolated;
  }

  _EntryDraft get _activeDraft => _drafts[_selectedTab] ?? _drafts['Local']!;

  @override
  void initState() {
    super.initState();
    _trackerStates = Map.of(widget.entry.trackerStates);
    _drafts = {
      'Local': _EntryDraft.fromEntry(widget.entry),
      'AniList': _EntryDraft.fromState(
        widget.entry,
        _trackerStates['AniList'],
      ),
    };
    _tags = [...widget.entry.customTags];
    _sourceExtId = widget.entry.sourceExtensionId;
    _preferredLanguage =
        widget.entry.preferredLanguage ?? widget.activeLanguage;
    _preferredScanlator =
        widget.entry.preferredScanlator ?? widget.activeScanlator;
    _selectedTab =
        _isSpecific ? _specificPanels.first : 'Local';
    _chapterController = TextEditingController(
      text: formatChapterNumber(_activeDraft.chaptersRead),
    );
    _notesController = TextEditingController(text: _activeDraft.notes);
    _hydrateFromAniList();
  }

  Future<void> _hydrateFromAniList() async {
    final auth = widget.anilistAuth;
    final mediaId = TrackingSyncService.parseAniListMediaId(widget.entry.id);
    if (auth == null || !auth.isLoggedIn || mediaId == null) return;
    try {
      final remote = await auth.fetchMediaListEntry(mediaId);
      if (remote == null || !mounted) return;
      setState(() {
        _trackerStates['AniList'] = remote;
        if (!_isSpecific) {
          final local = _drafts['Local'];
          if (local != null) {
            local.startDate ??= remote.startDate;
            local.endDate ??= remote.endDate;
            local.rating ??= remote.rating;
            if (local.rereads == 0 && remote.rereads > 0) {
              local.rereads = remote.rereads;
            }
            if (local.notes.trim().isEmpty && remote.notes.trim().isNotEmpty) {
              local.notes = remote.notes;
            }
          }
        }
        if (!_anilistDraftDirty) {
          _drafts['AniList'] = _EntryDraft.fromState(widget.entry, remote);
          if (_selectedTab == 'AniList') {
            _chapterController.text =
                formatChapterNumber(_activeDraft.chaptersRead);
            _notesController.text = _activeDraft.notes;
          }
        }
        if (_notesController.text.trim().isEmpty &&
            _activeDraft.notes.trim().isNotEmpty) {
          _notesController.text = _activeDraft.notes;
        }
      });
    } catch (_) {
      // Remote hydration is best-effort; local edits still work offline.
    }
  }

  @override
  void dispose() {
    _chapterController.dispose();
    _notesController.dispose();
    _newCatController.dispose();
    super.dispose();
  }

  void _syncControllersToDraft() {
    final draft = _activeDraft;
    final parsed = parseChapterValue(_chapterController.text);
    if (parsed != null) {
      var value = parsed.clamp(0.0, 99999.0).toDouble();
      final total = widget.entry.media.totalChapters;
      if (total != null && total > 0 && value > total) {
        value = total.toDouble();
      }
      draft.chaptersRead = value;
    }
    draft.notes = _notesController.text;
  }

  void _switchTab(String service) {
    if (_selectedTab == service) return;
    _syncControllersToDraft();
    setState(() {
      _selectedTab = service;
      final draft = _activeDraft;
      _chapterController.text = formatChapterNumber(draft.chaptersRead);
      _notesController.text = draft.notes;
    });
  }

  void _setChapters(double next) {
    final draft = _activeDraft;
    final total = widget.entry.media.totalChapters;
    var clamped = next.clamp(0.0, 99999.0).toDouble();
    if (total != null && total > 0 && clamped > total) {
      clamped = total.toDouble();
    }
    setState(() {
      draft.chaptersRead = clamped;
      _chapterController.text = formatChapterNumber(clamped);
      if (_selectedTab == 'AniList') _anilistDraftDirty = true;
    });
  }

  Future<void> _addCustomCategory(String raw) async {
    final name = raw.trim();
    if (name.isEmpty) return;
    await widget.library.addCustomCategory(name);
    if (!mounted) return;
    if (!_tags.contains(name)) {
      setState(() => _tags.add(name));
    }
    _newCatController.clear();
  }

  Future<void> _pickDate({required bool isStart}) async {
    final draft = _activeDraft;
    var firstDate = isStart ? DateTime(1990) : (draft.startDate ?? DateTime(1990));
    var lastDate = isStart ? (draft.endDate ?? DateTime(2100)) : DateTime(2100);
    if (lastDate.isBefore(firstDate)) {
      firstDate = DateTime(1990);
      lastDate = DateTime(2100);
    }
    var initial = (isStart ? draft.startDate : draft.endDate) ?? DateTime.now();
    if (initial.isBefore(firstDate)) initial = firstDate;
    if (initial.isAfter(lastDate)) initial = lastDate;

    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: firstDate,
      lastDate: lastDate,
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isStart) {
        draft.startDate = picked;
      } else {
        draft.endDate = picked;
      }
      if (_selectedTab == 'AniList') _anilistDraftDirty = true;
    });
  }

  String? _resolvedSourceId() {
    final raw = _sourceExtId;
    if (raw == null || raw.isEmpty) return null;
    return raw;
  }

  Future<void> _save() async {
    if (_saving) return;
    _syncControllersToDraft();
    final isSpecific = _isSpecific;
    final target = isSpecific ? _selectedTab : 'Local';
    final metadata = <String, Object?>{
      'sourceExtensionId': _sourceExtId,
      'clearSourceExtensionId': _sourceExtId == null,
      'customTags': _tags,
    };

    final base = widget.library.entryFor(widget.entry.id) ?? widget.entry;
    final langChanged = _preferredLanguage != base.preferredLanguage &&
        _preferredLanguage != null &&
        _preferredLanguage!.isNotEmpty;
    final scanChanged = _preferredScanlator != base.preferredScanlator;
    late TrackedEntry updated;
    if (isSpecific && target == 'AniList') {
      final draft = _drafts['AniList']!;
      final aniState = TrackerServiceState(
        service: 'AniList',
        status: draft.status,
        chaptersRead: draft.chaptersRead,
        rating: draft.rating,
        rereads: draft.rereads,
        startDate: draft.startDate,
        endDate: draft.endDate,
        notes: draft.notes.trim(),
        isHidden: draft.isHidden,
      );
      updated = base.copyWith(
        sourceExtensionId: _sourceExtId,
        clearSourceExtensionId: _sourceExtId == null,
        preferredLanguage: _preferredLanguage,
        clearPreferredLanguage: _preferredLanguage == null,
        preferredScanlator: _preferredScanlator,
        clearPreferredScanlator: _preferredScanlator == null,
        customTags: _tags,
        trackerStates: {
          ..._trackerStates,
          'AniList': aniState,
        },
      );
    } else {
      final draft = _drafts['Local']!;
      final explicitProgressEdited =
          (draft.chaptersRead - base.chaptersRead).abs() > 1e-6;
      updated = base.copyWith(
        status: draft.status,
        chaptersRead: draft.chaptersRead,
        chapterReadWatermark: explicitProgressEdited
            ? draft.chaptersRead
            : base.chapterReadWatermark,
        rating: draft.rating,
        clearRating: draft.rating == null,
        rereads: draft.rereads,
        startDate: draft.startDate,
        clearStartDate: draft.startDate == null,
        endDate: draft.endDate,
        clearEndDate: draft.endDate == null,
        isHidden: draft.isHidden,
        notes: draft.notes.trim(),
        customTags: metadata['customTags'] as List<String>,
        sourceExtensionId: _sourceExtId,
        clearSourceExtensionId: _sourceExtId == null,
        preferredLanguage: _preferredLanguage,
        clearPreferredLanguage: _preferredLanguage == null,
        preferredScanlator: _preferredScanlator,
        clearPreferredScanlator: _preferredScanlator == null,
        trackerStates: _trackerStates,
      );
    }

    setState(() => _saving = true);
    try {
      final result = await TrackingSyncService.saveAndSyncEntry(
        entry: updated,
        library: widget.library,
        prefs: widget.prefs,
        anilistAuth: widget.anilistAuth,
        targetService: target,
      );
      if (langChanged) {
        widget.onLanguageChanged?.call(_preferredLanguage!);
      }
      if (scanChanged) {
        widget.onScanlatorChanged?.call(_preferredScanlator);
      }
      if (!mounted) return;
      setState(() => _saving = false);
      if (result.hasError) {
        showMangrinSnackBar(context, result.error!, isError: true);
      }
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMangrinSnackBar(
        context,
        friendlyErrorMessage(
          e,
          fallback: 'Could not save changes. Please try again.',
        ),
        isError: true,
      );
    }
  }

  Future<void> _remove() async {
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
      widget.entry.id,
      keepControlState: choice == 'keep',
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final media = widget.entry.media;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final draft = _activeDraft;
    final allCategories = {
      ...widget.library.allCustomTags,
      ..._tags,
    }.toList()
      ..sort();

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

    final mahomiSources = MahomiService.shared.statuses.values
        .where((s) => s.id != MahomiService.anilistMetadataId)
        .toList(growable: false);
    final dropdownValue = _resolvedSourceId();
    final sourceKeys = <String>{
      for (final s in mahomiSources) 'mahomi:${s.id}',
    };
    final panels = _isSpecific ? _specificPanels : const <String>[];

    return Padding(
      padding: EdgeInsets.fromLTRB(12, 24, 12, 12 + bottomInset),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Material(
            color: colors.background.withValues(alpha: 0.92),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(28),
              side: BorderSide(
                color: colors.tertiary.withValues(alpha: 0.28),
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
              child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: colors.tertiary.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          media.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: colors.onBackground,
                          ),
                        ),
                      ),
                      if (widget.showOpenDetailButton)
                        IconButton(
                          onPressed: () {
                            Navigator.of(context).pop();
                            ContentDetailScreen.open(
                              context,
                              media: media,
                              library: widget.library,
                            );
                          },
                          icon: Icon(
                            Icons.open_in_new_rounded,
                            color: colors.primary,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (panels.length > 1) ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: panels.map((svc) {
                        final active = _selectedTab == svc;
                        return ChoiceChip(
                          label: Text(svc),
                          selected: active,
                          selectedColor:
                              colors.secondary.withValues(alpha: 0.35),
                          onSelected: (_) => _switchTab(svc),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),
                  ],
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: ReadingStatus.values.map((s) {
                      final selected = draft.status == s;
                      return InkWell(
                        onTap: () => setState(() {
                          draft.status = s;
                          if (_selectedTab == 'AniList') {
                            _anilistDraftDirty = true;
                          }
                        }),
                        borderRadius: BorderRadius.circular(999),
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
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color:
                                  selected ? Colors.white : colors.onBackground,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Text(
                        media.totalChapters != null
                            ? 'Chapters (${media.totalChapters})'
                            : 'Chapters',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: colors.tertiary,
                        ),
                      ),
                      const Spacer(),
                      IconButton.filledTonal(
                        onPressed: () => _setChapters(draft.chaptersRead - 1),
                        icon: const Icon(Icons.remove_rounded, size: 18),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 76,
                        child: TextField(
                          controller: _chapterController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          textAlign: TextAlign.center,
                          onChanged: (v) {
                            final parsed = parseChapterValue(v);
                            if (parsed == null || parsed < 0) return;
                            setState(() {
                              draft.chaptersRead =
                                  parsed.clamp(0.0, 99999.0).toDouble();
                              if (_selectedTab == 'AniList') {
                                _anilistDraftDirty = true;
                              }
                            });
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filledTonal(
                        onPressed: () => _setChapters(draft.chaptersRead + 1),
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
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: colors.tertiary,
                        ),
                      ),
                      Text(
                        ratingLabel,
                        style: TextStyle(
                          fontSize: 13,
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
                      if (_selectedTab == 'AniList') {
                        _anilistDraftDirty = true;
                      }
                    }),
                  ),
                  const SizedBox(height: 8),
                  if (allCategories.isNotEmpty) ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: allCategories.map((cat) {
                        final active = _tags.contains(cat);
                        return InkWell(
                          onTap: () => setState(() {
                            if (active) {
                              _tags.remove(cat);
                            } else {
                              _tags.add(cat);
                            }
                          }),
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: active
                                  ? colors.secondary
                                  : colors.surfaceElevated,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '#$cat',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: active
                                    ? colors.onSecondary
                                    : colors.onBackground,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _newCatController,
                          onSubmitted: _addCustomCategory,
                          decoration: const InputDecoration(
                            hintText: 'New category',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () =>
                            _addCustomCategory(_newCatController.text),
                        style: OutlinedButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        child: const Text('Add'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // Start & End dates, Re-reads, Hide toggle
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => _pickDate(isStart: true),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 10,
                            ),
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
                                    if (_selectedTab == 'AniList') {
                                      _anilistDraftDirty = true;
                                    }
                                  }),
                                  child: const Icon(Icons.close_rounded,
                                      size: 15),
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
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.event_available_rounded,
                                  size: 16),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  draft.endDate == null
                                      ? 'End Date'
                                      : draft.endDate!
                                          .toIso8601String()
                                          .split('T')
                                          .first,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                              if (draft.endDate != null)
                                GestureDetector(
                                  onTap: () => setState(() {
                                    draft.endDate = null;
                                    if (_selectedTab == 'AniList') {
                                      _anilistDraftDirty = true;
                                    }
                                  }),
                                  child: const Icon(Icons.close_rounded,
                                      size: 15),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Text(
                        'Re-reads',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: colors.tertiary,
                        ),
                      ),
                      const Spacer(),
                      IconButton.filledTonal(
                        onPressed: draft.rereads > 0
                            ? () => setState(() {
                                  draft.rereads--;
                                  if (_selectedTab == 'AniList') {
                                    _anilistDraftDirty = true;
                                  }
                                })
                            : null,
                        icon: const Icon(Icons.remove_rounded, size: 18),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Text(
                          '${draft.rereads}',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: colors.onBackground,
                          ),
                        ),
                      ),
                      IconButton.filledTonal(
                        onPressed: () => setState(() {
                          draft.rereads++;
                          if (_selectedTab == 'AniList') {
                            _anilistDraftDirty = true;
                          }
                        }),
                        icon: const Icon(Icons.add_rounded, size: 18),
                      ),
                    ],
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: draft.isHidden,
                    activeThumbColor: colors.primary,
                    title: const Text(
                      'Hide in Stack & Services',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                    onChanged: (v) => setState(() {
                      draft.isHidden = v;
                      if (_selectedTab == 'AniList') {
                        _anilistDraftDirty = true;
                      }
                    }),
                  ),
                  if (mahomiSources.isNotEmpty || dropdownValue != null) ...[
                    const SizedBox(height: 6),
                    DropdownButtonFormField<String?>(
                      initialValue: dropdownValue,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Mahomi Source',
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('Auto (Best Ranked)'),
                        ),
                        ...mahomiSources.map((s) {
                          return DropdownMenuItem<String?>(
                            value: 'mahomi:${s.id}',
                            child: Text(
                              s.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          );
                        }),
                        if (dropdownValue != null &&
                            !sourceKeys.contains(dropdownValue))
                          DropdownMenuItem<String?>(
                            value: dropdownValue,
                            child: Text(
                              dropdownValue,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (val) => setState(() => _sourceExtId = val),
                    ),
                  ],
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String?>(
                    initialValue: _preferredLanguage != null &&
                            (widget.availableLanguages.contains(_preferredLanguage) ||
                                MahomiService.knownLanguages.containsKey(_preferredLanguage))
                        ? _preferredLanguage
                        : null,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Chapter Language',
                      prefixIcon: Icon(Icons.translate_rounded, size: 19),
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('App Default'),
                      ),
                      for (final code in (widget.availableLanguages.isNotEmpty
                          ? widget.availableLanguages
                          : MahomiService.knownLanguages.keys
                              .where((k) => k != 'system')
                              .toList()))
                        DropdownMenuItem<String?>(
                          value: code,
                          child: Text(
                            MahomiService.knownLanguages[code] ??
                                code.toUpperCase(),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (val) =>
                        setState(() => _preferredLanguage = val),
                  ),
                  if (widget.scanlators.isNotEmpty ||
                      _preferredScanlator != null) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String?>(
                      initialValue: _preferredScanlator != null &&
                              widget.scanlators.contains(_preferredScanlator)
                          ? _preferredScanlator
                          : null,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Scanlator Group',
                        prefixIcon: Icon(Icons.groups_rounded, size: 19),
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('All Groups'),
                        ),
                        for (final group in widget.scanlators)
                          DropdownMenuItem<String?>(
                            value: group,
                            child: Text(
                              group,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        if (_preferredScanlator != null &&
                            !widget.scanlators.contains(_preferredScanlator))
                          DropdownMenuItem<String?>(
                            value: _preferredScanlator,
                            child: Text(
                              _preferredScanlator!,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (val) =>
                          setState(() => _preferredScanlator = val),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: _notesController,
                    maxLines: 2,
                    onChanged: (v) {
                      draft.notes = v;
                      if (_selectedTab == 'AniList') {
                        _anilistDraftDirty = true;
                      }
                    },
                    decoration: const InputDecoration(hintText: 'Notes'),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      TextButton(
                        onPressed: _saving ? null : _remove,
                        child: Text(
                          'Remove',
                          style: TextStyle(
                            color: colors.primary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const Spacer(),
                      FilledButton(
                        onPressed: _saving ? null : _save,
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.primary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        child: _saving
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text('Save'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            ),
          ),
        ),
      ),
    );
  }
}
