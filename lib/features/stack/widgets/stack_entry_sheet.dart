import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../../data/models/reading_status.dart';
import '../../../data/models/tracked_entry.dart';
import '../../../data/repositories/app_preferences_repository.dart';
import '../../../data/repositories/library_repository.dart';
import '../../../data/services/anilist_auth_service.dart';
import '../../../data/services/mihon_extension_service.dart';
import '../../../data/services/tracking_sync_service.dart';
import '../../content/content_detail_screen.dart';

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
    this.extensions,
  });

  final TrackedEntry entry;
  final LibraryRepository library;
  final bool showOpenDetailButton;
  final AppPreferencesRepository? prefs;
  final AniListAuthService? anilistAuth;
  final MihonExtensionService? extensions;

  static Future<void> show(
    BuildContext context, {
    required TrackedEntry entry,
    required LibraryRepository library,
    bool showOpenDetailButton = true,
    AppPreferencesRepository? prefs,
    AniListAuthService? anilistAuth,
    MihonExtensionService? extensions,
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
        extensions: extensions,
      ),
    );
  }

  @override
  State<StackEntrySheet> createState() => _StackEntrySheetState();
}

class _StackEntrySheetState extends State<StackEntrySheet> {
  late ReadingStatus _status;
  late int _chaptersRead;
  late double? _rating;
  late int _rereads;
  late DateTime? _startDate;
  late DateTime? _endDate;
  late bool _isHidden;
  late String? _sourceExtId;
  late Map<String, TrackerServiceState> _trackerStates;
  String _selectedTrackerTab = 'Local';
  late List<String> _tags;
  late final TextEditingController _chapterController;
  late final TextEditingController _notesController;
  final _newCatController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _status = widget.entry.status;
    _chaptersRead = widget.entry.chaptersRead;
    _rating = widget.entry.rating;
    _rereads = widget.entry.rereads;
    _startDate = widget.entry.startDate;
    _endDate = widget.entry.endDate;
    _isHidden = widget.entry.isHidden;
    _sourceExtId = widget.entry.sourceExtensionId;
    _trackerStates = Map.of(widget.entry.trackerStates);
    _tags = [...widget.entry.customTags];
    _chapterController = TextEditingController(text: '$_chaptersRead');
    _notesController = TextEditingController(text: widget.entry.notes);
    _hydrateFromAniList();
  }

  Future<void> _hydrateFromAniList() async {
    final auth = widget.anilistAuth;
    final mediaId = TrackingSyncService.parseAniListMediaId(widget.entry.id);
    if (auth == null || !auth.isLoggedIn || mediaId == null) return;
    final remote = await auth.fetchMediaListEntry(mediaId);
    if (remote == null || !mounted) return;
    setState(() {
      _trackerStates['AniList'] = remote;
      _startDate ??= remote.startDate;
      _endDate ??= remote.endDate;
      _rating ??= remote.rating;
      if (_rereads == 0 && remote.rereads > 0) {
        _rereads = remote.rereads;
      }
      if (_notesController.text.trim().isEmpty &&
          remote.notes.trim().isNotEmpty) {
        _notesController.text = remote.notes;
      }
    });
  }

  @override
  void dispose() {
    _chapterController.dispose();
    _notesController.dispose();
    _newCatController.dispose();
    super.dispose();
  }

  void _setChapters(int next) {
    final total = widget.entry.media.totalChapters;
    var clamped = next.clamp(0, 99999);
    if (total != null && total > 0 && clamped > total) {
      clamped = total;
    }
    setState(() {
      _chaptersRead = clamped;
      _chapterController.text = '$clamped';
    });
  }

  Future<void> _addCustomCategory(String raw) async {
    final name = raw.trim();
    if (name.isEmpty) return;
    await widget.library.addCustomCategory(name);
    if (!_tags.contains(name)) {
      setState(() => _tags.add(name));
    }
    _newCatController.clear();
  }

  Future<void> _pickDate({required bool isStart}) async {
    final initial =
        (isStart ? _startDate : _endDate) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1990),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isStart) {
        _startDate = picked;
      } else {
        _endDate = picked;
      }
    });
  }

  Future<void> _save() async {
    final parsed =
        int.tryParse(_chapterController.text.trim()) ?? _chaptersRead;
    final clampedChapters = parsed.clamp(0, 99999);

    final isSpecific =
        widget.prefs?.trackingMode == TrackingMode.specific;
    if (isSpecific && _selectedTrackerTab != 'Local') {
      _trackerStates[_selectedTrackerTab] = TrackerServiceState(
        service: _selectedTrackerTab,
        status: _status,
        chaptersRead: clampedChapters,
        rating: _rating,
        rereads: _rereads,
        startDate: _startDate,
        endDate: _endDate,
        notes: _notesController.text.trim(),
        isHidden: _isHidden,
      );
      final updated = widget.entry.copyWith(
        sourceExtensionId: _sourceExtId,
        clearSourceExtensionId: _sourceExtId == null,
        trackerStates: _trackerStates,
      );
      await TrackingSyncService.saveAndSyncEntry(
        entry: updated,
        library: widget.library,
        prefs: widget.prefs,
        anilistAuth: widget.anilistAuth,
        targetService: _selectedTrackerTab,
      );
    } else {
      final updated = widget.entry.copyWith(
        status: _status,
        chaptersRead: clampedChapters,
        rating: _rating,
        clearRating: _rating == null,
        rereads: _rereads,
        startDate: _startDate,
        clearStartDate: _startDate == null,
        endDate: _endDate,
        clearEndDate: _endDate == null,
        isHidden: _isHidden,
        sourceExtensionId: _sourceExtId,
        clearSourceExtensionId: _sourceExtId == null,
        notes: _notesController.text.trim(),
        customTags: _tags,
        trackerStates: _trackerStates,
      );
      await TrackingSyncService.saveAndSyncEntry(
        entry: updated,
        library: widget.library,
        prefs: widget.prefs,
        anilistAuth: widget.anilistAuth,
        targetService: 'Local',
      );
    }
    if (!mounted) return;
    final syncErr = widget.anilistAuth?.lastError;
    if (syncErr != null && syncErr.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(syncErr)),
      );
    }
    Navigator.of(context).pop();
  }

  Future<void> _remove() async {
    await widget.library.removeEntry(widget.entry.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final media = widget.entry.media;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final allCategories = {
      ...widget.library.allCustomTags,
      ..._tags,
    }.toList()
      ..sort();

    return Padding(
      padding: EdgeInsets.fromLTRB(12, 24, 12, 12 + bottomInset),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: Container(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            decoration: BoxDecoration(
              color: colors.background.withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: colors.tertiary.withValues(alpha: 0.28),
              ),
            ),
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
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: ReadingStatus.values.map((s) {
                      final selected = _status == s;
                      return InkWell(
                        onTap: () => setState(() => _status = s),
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
                        onPressed: () => _setChapters(_chaptersRead - 1),
                        icon: const Icon(Icons.remove_rounded, size: 18),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 76,
                        child: TextField(
                          controller: _chapterController,
                          keyboardType: TextInputType.number,
                          textAlign: TextAlign.center,
                          onChanged: (v) {
                            final p = int.tryParse(v);
                            if (p != null) _chaptersRead = p;
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filledTonal(
                        onPressed: () => _setChapters(_chaptersRead + 1),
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
                        _rating != null
                            ? '★ ${_rating!.toStringAsFixed(1)}'
                            : 'Unrated',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: _rating ?? 0,
                    min: 0,
                    max: 10,
                    divisions: 20,
                    activeColor: colors.primary,
                    onChanged: (v) =>
                        setState(() => _rating = v == 0 ? null : v),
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
                                color: colors.onBackground,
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
                  // Specific Tracking: isolated panels for non-exception services
                  if (widget.prefs?.trackingMode == TrackingMode.specific) ...[
                    Builder(
                      builder: (context) {
                        final exceptions =
                            widget.prefs?.specificExceptions ?? const {};
                        final panels = <String>[
                          if (!exceptions.contains('Local')) 'Local',
                          if (widget.anilistAuth?.isLoggedIn == true &&
                              !exceptions.contains('AniList'))
                            'AniList',
                        ];
                        if (panels.length > 1) {
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Wrap(
                              spacing: 8,
                              children: panels.map((svc) {
                                final active = _selectedTrackerTab == svc;
                                return ChoiceChip(
                                  label: Text(svc),
                                  selected: active,
                                  selectedColor:
                                      colors.secondary.withValues(alpha: 0.35),
                                  onSelected: (_) {
                                    setState(() {
                                      _selectedTrackerTab = svc;
                                      final st = _trackerStates[svc];
                                      if (st != null) {
                                        _status = st.status;
                                        _chaptersRead = st.chaptersRead;
                                        _chapterController.text =
                                            '${st.chaptersRead}';
                                        _rating = st.rating;
                                        _rereads = st.rereads;
                                        _startDate = st.startDate;
                                        _endDate = st.endDate;
                                        _isHidden = st.isHidden;
                                      }
                                    });
                                  },
                                );
                              }).toList(),
                            ),
                          );
                        }
                        return const SizedBox.shrink();
                      },
                    ),
                  ],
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
                                  _startDate == null
                                      ? 'Start Date'
                                      : _startDate!
                                          .toIso8601String()
                                          .split('T')
                                          .first,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                              if (_startDate != null)
                                GestureDetector(
                                  onTap: () =>
                                      setState(() => _startDate = null),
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
                                  _endDate == null
                                      ? 'End Date'
                                      : _endDate!
                                          .toIso8601String()
                                          .split('T')
                                          .first,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                              if (_endDate != null)
                                GestureDetector(
                                  onTap: () => setState(() => _endDate = null),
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
                        onPressed: _rereads > 0
                            ? () => setState(() => _rereads--)
                            : null,
                        icon: const Icon(Icons.remove_rounded, size: 18),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Text(
                          '$_rereads',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: colors.onBackground,
                          ),
                        ),
                      ),
                      IconButton.filledTonal(
                        onPressed: () => setState(() => _rereads++),
                        icon: const Icon(Icons.add_rounded, size: 18),
                      ),
                    ],
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: _isHidden,
                    activeThumbColor: colors.primary,
                    title: const Text(
                      'Hide in Stack & Services',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                    onChanged: (v) => setState(() => _isHidden = v),
                  ),
                  if ((widget.extensions?.installedExtensions.isNotEmpty ??
                      false)) ...[
                    const SizedBox(height: 6),
                    DropdownButtonFormField<String?>(
                      initialValue: _sourceExtId,
                      decoration: const InputDecoration(
                        labelText: 'Source Extension',
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('Default Extension'),
                        ),
                        ...widget.extensions!.installedExtensions.map(
                          (s) => DropdownMenuItem<String?>(
                            value: s.id ?? s.name,
                            child: Text(s.name ?? s.id ?? 'Extension'),
                          ),
                        ),
                      ],
                      onChanged: (val) => setState(() => _sourceExtId = val),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: _notesController,
                    maxLines: 2,
                    decoration: const InputDecoration(hintText: 'Notes'),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      TextButton(
                        onPressed: _remove,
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
                        onPressed: _save,
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.primary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        child: const Text('Save'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
