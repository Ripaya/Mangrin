import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/personalization/on_device_personalization_engine.dart';
import '../../core/theme/mangrin_theme.dart';
import '../../core/utils/mangrin_snackbar.dart';
import '../../core/utils/network_error_utils.dart';
import '../../data/models/media_item.dart';
import '../../data/models/reading_status.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/services/anilist_auth_service.dart';
import '../../data/services/history_service.dart';
import '../../data/services/tracking_sync_service.dart';
import '../shell/widgets/mangrin_controls.dart';
import '../shell/widgets/mangrin_glass.dart';

/// Quick curved modal sheet for saving a title straight into Stack with a
/// mandatory single **Status** and optional multi-assign **Shelves**.
///
/// Every tap persists immediately; external trackers mirror silently in the
/// background when signed in and linked (never shown when signed out).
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
  final _newShelfController = TextEditingController();
  bool _creatingShelf = false;
  bool _saving = false;

  @override
  void dispose() {
    _newShelfController.dispose();
    super.dispose();
  }

  Future<void> _saveWithDefaultStatus() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final entry = await widget.library.trackMedia(widget.media);
      unawaited(
        HistoryService.shared.recordTracked(
          widget.media,
          statusLabel: entry.status.label,
          incognito: widget.prefs?.incognitoMode ?? false,
        ),
      );
      if (entry.anilistTrackingEnabled &&
          widget.anilistAuth?.isLoggedIn == true) {
        unawaited(
          TrackingSyncService.saveAndSyncEntry(
            entry: entry,
            library: widget.library,
            prefs: widget.prefs,
            anilistAuth: widget.anilistAuth,
          ),
        );
      }
      if (mounted) Navigator.of(context).pop(entry.status);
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
      final updated = existing.copyWith(status: status);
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
      final personalize = widget.prefs?.personalizationEnabled ?? true;
      final incognito = widget.prefs?.incognitoMode ?? false;
      if (status == ReadingStatus.completed) {
        unawaited(
          OnDevicePersonalizationEngine.shared.recordFavoriteOrComplete(
            widget.media,
            enabled: personalize,
            incognito: incognito,
            library: widget.library,
          ),
        );
      } else if (status == ReadingStatus.dropped) {
        unawaited(
          OnDevicePersonalizationEngine.shared.recordEarlyDrop(
            widget.media,
            chaptersRead: updated.chaptersRead,
            enabled: personalize,
            incognito: incognito,
            library: widget.library,
          ),
        );
      }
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

  Future<void> _toggleShelf(String shelf) async {
    final existing = widget.library.entryFor(widget.media.id);
    await widget.library.addCustomCategory(shelf);
    if (existing == null) {
      await widget.library.trackMedia(
        widget.media,
        customTags: [shelf],
      );
    } else {
      await widget.library.toggleCustomCategoryForEntry(widget.media.id, shelf);
    }
  }

  Future<void> _createAndAssign() async {
    final name = _newShelfController.text.trim();
    if (name.isEmpty) return;
    await _toggleShelf(name);
    _newShelfController.clear();
    if (mounted) {
      setState(() => _creatingShelf = false);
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
            final shelves = widget.library.allCustomTags;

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
                  if (existing == null) ...[
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _saving ? null : _saveWithDefaultStatus,
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.secondary,
                          foregroundColor: colors.onSecondary,
                          shape: const StadiumBorder(),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        icon: const Icon(Icons.layers_rounded, size: 18),
                        label: const Text(
                          'Save to Stack',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Text(
                    'Status',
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
                          if (!_saving) unawaited(_selectStatus(status));
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 16),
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
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ...shelves.map((shelf) {
                        final active =
                            existing?.customTags.contains(shelf) ?? false;
                        return MangrinSelectChip(
                          label: '#$shelf',
                          selected: active,
                          tone: MangrinTone.secondary,
                          dense: true,
                          onTap: () {
                            if (!_saving) unawaited(_toggleShelf(shelf));
                          },
                        );
                      }),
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
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _newShelfController,
                            autofocus: true,
                            onSubmitted: (_) => unawaited(_createAndAssign()),
                            decoration: const InputDecoration(
                              hintText: 'Shelf name',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () => unawaited(_createAndAssign()),
                          style: FilledButton.styleFrom(
                            backgroundColor: colors.primary,
                            foregroundColor: colors.onPrimary,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                          child: const Text('Add'),
                        ),
                      ],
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
