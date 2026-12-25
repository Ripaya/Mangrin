import 'dart:async';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../core/theme/mangrin_theme.dart';
import '../../core/utils/mangrin_snackbar.dart';
import '../../core/utils/network_error_utils.dart';
import '../../data/models/media_item.dart';
import '../../data/models/reading_status.dart';
import '../../data/models/tracked_entry.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../../data/services/history_service.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/services/anilist_auth_service.dart';
import '../../data/services/tracking_sync_service.dart';

/// Curved modal sheet asking which Stack status and/or custom category a title belongs to,
/// along with only the tracking methods currently available.
class StackCategorySheet extends StatefulWidget {
  const StackCategorySheet({
    super.key,
    required this.media,
    required this.library,
    this.prefs,
    this.anilistAuth,
  });

  final MediaItem media;
  final LibraryRepository library;
  final AppPreferencesRepository? prefs;
  final AniListAuthService? anilistAuth;

  static Future<ReadingStatus?> show(
    BuildContext context, {
    required MediaItem media,
    required LibraryRepository library,
    AppPreferencesRepository? prefs,
    AniListAuthService? anilistAuth,
  }) {
    return showModalBottomSheet<ReadingStatus>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      useSafeArea: true,
      builder: (_) => StackCategorySheet(
        media: media,
        library: library,
        prefs: prefs,
        anilistAuth: anilistAuth,
      ),
    );
  }

  @override
  State<StackCategorySheet> createState() => _StackCategorySheetState();
}

class _StackCategorySheetState extends State<StackCategorySheet> {
  final _newCatController = TextEditingController();
  bool _creatingCategory = false;
  bool _saving = false;
  String _selectedTracker = 'Local';

  bool get _isSpecific =>
      widget.prefs?.trackingMode == TrackingMode.specific;

  List<String> get _specificTrackers {
    final exceptions = widget.prefs?.specificExceptions ?? const <String>{};
    final all = <String>[
      'Local',
      if (widget.anilistAuth?.isLoggedIn == true) 'AniList',
    ];
    final isolated =
        all.where((s) => !exceptions.contains(s)).toList(growable: false);
    return isolated.isEmpty ? all : isolated;
  }

  @override
  void initState() {
    super.initState();
    if (_isSpecific) {
      final trackers = _specificTrackers;
      if (trackers.isNotEmpty) {
        _selectedTracker = trackers.first;
      }
    }
  }

  @override
  void dispose() {
    _newCatController.dispose();
    super.dispose();
  }

  Future<void> _addToDefaultCategory() async {
    if (_saving) return;
    final defaultCat =
        widget.prefs?.defaultCategory ?? AppPreferencesRepository.initialDefaultCategory;
    setState(() => _saving = true);
    try {
      await widget.library.addCustomCategory(defaultCat);
      final existing = widget.library.entryFor(widget.media.id);
      if (existing == null) {
        await widget.library.trackMedia(
          widget.media,
          status: ReadingStatus.planToRead,
          customTags: [defaultCat],
        );
      } else {
        final nextTags = existing.customTags.contains(defaultCat)
            ? existing.customTags
            : [...existing.customTags, defaultCat];
        await widget.library.upsertEntry(
          existing.copyWith(customTags: nextTags),
        );
      }
      unawaited(
        HistoryService.shared.recordTracked(
          widget.media,
          statusLabel: (existing?.status ?? ReadingStatus.planToRead).label,
          incognito: widget.prefs?.incognitoMode ?? false,
        ),
      );
      if (mounted) Navigator.of(context).pop(ReadingStatus.planToRead);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _selectStatus(ReadingStatus status) async {
    if (_saving) return;
    final specific = _isSpecific;
    final trackers = _specificTrackers;
    final selectedTracker = trackers.contains(_selectedTracker)
        ? _selectedTracker
        : (trackers.isEmpty ? 'Local' : trackers.first);
    final target =
        specific && selectedTracker == 'AniList' ? 'AniList' : 'Local';

    setState(() => _saving = true);
    try {
      var existing = widget.library.entryFor(widget.media.id);
      existing ??= await widget.library.trackMedia(
        widget.media,
        status: target == 'AniList' ? ReadingStatus.planToRead : status,
      );

      late TrackedEntry updated;
      if (target == 'AniList') {
        final aniState = TrackerServiceState(
          service: 'AniList',
          status: status,
          chaptersRead: existing.chaptersRead,
          rating: existing.rating,
          rereads: existing.rereads,
          startDate: existing.startDate,
          endDate: existing.endDate,
          notes: existing.notes,
          isHidden: existing.isHidden,
        );
        updated = existing.copyWith(
          trackerStates: {
            ...existing.trackerStates,
            'AniList': aniState,
          },
        );
      } else {
        updated = existing.copyWith(status: status);
      }

      final result = await TrackingSyncService.saveAndSyncEntry(
        entry: updated,
        library: widget.library,
        prefs: widget.prefs,
        anilistAuth: widget.anilistAuth,
        targetService: target,
      );
      unawaited(
        HistoryService.shared.recordTracked(
          widget.media,
          statusLabel: status.label,
          incognito: widget.prefs?.incognitoMode ?? false,
        ),
      );
      if (!mounted) return;
      setState(() => _saving = false);
      if (result.hasError && result.error != null) {
        showMangrinSnackBar(context, result.error!, isError: true);
      }
      Navigator.of(context).pop(status);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMangrinSnackBar(
        context,
        friendlyErrorMessage(
          e,
          fallback: 'Could not update status. Please try again.',
        ),
        isError: true,
      );
    }
  }

  Future<void> _toggleCustomCategory(String category) async {
    final existing = widget.library.entryFor(widget.media.id);
    if (existing == null) {
      await widget.library.trackMedia(
        widget.media,
        status: ReadingStatus.planToRead,
        customTags: [category],
      );
      await widget.library.addCustomCategory(category);
    } else {
      await widget.library
          .toggleCustomCategoryForEntry(widget.media.id, category);
    }
  }

  Future<void> _createAndAssign() async {
    final name = _newCatController.text.trim();
    if (name.isEmpty) return;
    await widget.library.addCustomCategory(name);
    await _toggleCustomCategory(name);
    _newCatController.clear();
    if (mounted) {
      setState(() => _creatingCategory = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + bottomInset),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Container(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            decoration: BoxDecoration(
              color: colors.background.withValues(alpha: 0.90),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: colors.tertiary.withValues(alpha: 0.28),
                width: 1,
              ),
            ),
            child: ListenableBuilder(
              listenable: widget.library,
              builder: (context, _) {
                final existing = widget.library.entryFor(widget.media.id);
                final customTags = widget.library.allCustomTags;
                final specific = _isSpecific;
                final trackers = _specificTrackers;
                final activeTracker = trackers.contains(_selectedTracker)
                    ? _selectedTracker
                    : (trackers.isEmpty ? 'Local' : trackers.first);

                return SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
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
                      Text(
                        'Add to Stack',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: colors.primary,
                          letterSpacing: 0.4,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.media.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          color: colors.onBackground,
                        ),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _saving ? null : _addToDefaultCategory,
                          style: FilledButton.styleFrom(
                            backgroundColor: colors.secondary,
                            foregroundColor: colors.onSecondary,
                            shape: const StadiumBorder(),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          icon: const Icon(Icons.layers_rounded, size: 18),
                          label: Text(
                            'Quick Add to ${widget.prefs?.defaultCategory ?? AppPreferencesRepository.initialDefaultCategory}',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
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
                        children: ReadingStatus.values.map((status) {
                          final selected = existing?.status == status;
                          return InkWell(
                            onTap: _saving ? null : () => _selectStatus(status),
                            borderRadius: BorderRadius.circular(999),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: selected
                                    ? colors.primary
                                    : colors.surfaceElevated,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: selected
                                      ? colors.primary
                                      : colors.tertiary.withValues(alpha: 0.25),
                                ),
                              ),
                              child: Text(
                                status.label,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: selected
                                      ? Colors.white
                                      : colors.onBackground,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ...customTags.map((tag) {
                            final active =
                                existing?.customTags.contains(tag) ?? false;
                            return InkWell(
                              onTap: () => _toggleCustomCategory(tag),
                              borderRadius: BorderRadius.circular(999),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: active
                                      ? colors.secondary
                                      : colors.surfaceElevated,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: active
                                        ? colors.secondary
                                        : colors.tertiary
                                            .withValues(alpha: 0.25),
                                  ),
                                ),
                                child: Text(
                                  '#$tag',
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
                          }),
                          InkWell(
                            onTap: () => setState(
                              () => _creatingCategory = !_creatingCategory,
                            ),
                            borderRadius: BorderRadius.circular(999),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: colors.surfaceElevated,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: colors.primary.withValues(alpha: 0.4),
                                ),
                              ),
                              child: Text(
                                '+ New Category',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: colors.primary,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (_creatingCategory) ...[
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _newCatController,
                                autofocus: true,
                                onSubmitted: (_) => _createAndAssign(),
                                decoration: const InputDecoration(
                                  hintText: 'Category name',
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilledButton(
                              onPressed: _createAndAssign,
                              style: FilledButton.styleFrom(
                                backgroundColor: colors.primary,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                              child: const Text('Add'),
                            ),
                          ],
                        ),
                      ],
                      if (specific && trackers.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        Text(
                          'Tracker',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: colors.tertiary,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: trackers.map((tracker) {
                            final active = activeTracker == tracker;
                            return ChoiceChip(
                              label: Text(tracker),
                              selected: active,
                              selectedColor:
                                  colors.secondary.withValues(alpha: 0.35),
                              onSelected: _saving
                                  ? null
                                  : (_) => setState(
                                        () => _selectedTracker = tracker,
                                      ),
                            );
                          }).toList(),
                        ),
                      ],
                      if (_saving) ...[
                        const SizedBox(height: 14),
                        LinearProgressIndicator(
                          color: colors.primary,
                          backgroundColor:
                              colors.tertiary.withValues(alpha: 0.18),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
