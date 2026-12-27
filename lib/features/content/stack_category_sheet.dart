import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/theme/mangrin_theme.dart';
import '../../core/utils/mangrin_snackbar.dart';
import '../../core/utils/network_error_utils.dart';
import '../../data/models/media_item.dart';
import '../../data/models/reading_status.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../../data/services/history_service.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/services/anilist_auth_service.dart';
import '../../data/services/tracking_sync_service.dart';
import '../shell/widgets/mangrin_controls.dart';
import '../shell/widgets/mangrin_glass.dart';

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
  late bool _syncToAniList;

  bool get _canSyncAniList =>
      widget.anilistAuth?.isLoggedIn == true &&
      TrackingSyncService.parseAniListMediaId(widget.media.id) != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.library.stateFor(widget.media.id);
    _syncToAniList = existing?.anilistTrackingEnabled ?? false;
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
    setState(() => _saving = true);
    try {
      var existing = widget.library.entryFor(widget.media.id);
      existing ??= await widget.library.trackMedia(
        widget.media,
        status: status,
      );
      final updated = existing.copyWith(
        status: status,
        anilistTrackingEnabled:
            _canSyncAniList ? _syncToAniList : existing.anilistTrackingEnabled,
      );
      final result = await TrackingSyncService.saveAndSyncEntry(
        entry: updated,
        library: widget.library,
        prefs: widget.prefs,
        anilistAuth: widget.anilistAuth,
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

    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + bottomInset),
      child: MangrinGlassSurface(
        borderRadius: BorderRadius.circular(MangrinSpecs.sheetRadius),
        blurSigma: 12,
        tintColor: isDark ? colors.surfaceElevated : colors.background,
        tintOpacity: isDark ? 0.84 : 0.88,
        rimWidth: 0.0,
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        shadows: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.44 : 0.16),
            blurRadius: 28,
            offset: const Offset(0, 10),
          ),
        ],
        child: ListenableBuilder(
              listenable: widget.library,
              builder: (context, _) {
                final existing = widget.library.entryFor(widget.media.id);
                final customTags = widget.library.allCustomTags;

                return SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const MangrinSheetHandle(),
                      const SizedBox(height: 14),
                      Text(
                        existing != null ? 'In Stack' : 'Add to Stack',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: colors.primaryInk,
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
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Reading Status',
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
                        children: ReadingStatus.values.map((status) {
                          final selected = existing?.status == status;
                          return MangrinSelectChip(
                            label: status.label,
                            selected: selected,
                            onTap: () {
                              if (!_saving) _selectStatus(status);
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 16),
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
                        children: [
                          ...customTags.map((tag) {
                            final active =
                                existing?.customTags.contains(tag) ?? false;
                            return MangrinSelectChip(
                              label: '#$tag',
                              selected: active,
                              tone: MangrinTone.secondary,
                              dense: true,
                              onTap: () {
                                if (!_saving) _toggleCustomCategory(tag);
                              },
                            );
                          }),
                          MangrinSelectChip(
                            label: '+ New Category',
                            selected: _creatingCategory,
                            dense: true,
                            onTap: () => setState(
                              () => _creatingCategory = !_creatingCategory,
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
                      if (_canSyncAniList) ...[
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: colors.surfaceControl,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            title: const Text(
                              'Track on AniList',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            subtitle: Text(
                              _syncToAniList
                                  ? 'Local + AniList'
                                  : 'Local only',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: _syncToAniList
                                    ? colors.secondaryInk
                                    : colors.mutedInk,
                              ),
                            ),
                            value: _syncToAniList,
                            onChanged: _saving
                                ? null
                                : (v) => setState(() => _syncToAniList = v),
                          ),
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
    );
  }
}
