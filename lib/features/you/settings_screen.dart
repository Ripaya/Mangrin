import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/navigation/mangrin_page_route.dart';
import '../../core/theme/mangrin_theme.dart';
import '../../core/utils/chapter_utils.dart';
import '../../data/models/media_format.dart';
import '../../data/models/reading_status.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/services/chapter_release_service.dart';
import '../../data/services/permission_control_service.dart';
import '../reader/models/reader_settings.dart';
import '../shell/mangrin_shell_scope.dart';
import '../shell/widgets/header_search_controller.dart';
import '../shell/widgets/mangrin_header.dart';

/// Settings screen with morphed "Settings" header, expandable header search,
/// and categorised controls without extra descriptive text.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.prefs,
    this.library,
    this.releaseService,
  });

  final AppPreferencesRepository prefs;
  final LibraryRepository? library;
  final ChapterReleaseService? releaseService;

  static Future<void> open(
    BuildContext context, {
    required AppPreferencesRepository prefs,
    LibraryRepository? library,
    ChapterReleaseService? releaseService,
  }) {
    return Navigator.of(context).push<void>(
      MangrinPageRoute<void>(
        builder: (_) => SettingsScreen(
          prefs: prefs,
          library: library,
          releaseService: releaseService,
        ),
      ),
    );
  }

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with WidgetsBindingObserver {
  late final HeaderSearchController _searchController;
  final PermissionControlService _permissions = PermissionControlService();

  ChapterReleaseService get _releaseService =>
      widget.releaseService ?? ChapterReleaseService.shared;

  @override
  void initState() {
    super.initState();
    _searchController = HeaderSearchController(
      filterOptions: const [
        'All',
        'Appearance',
        'Reading',
        'Feed',
        'Notifications',
      ],
      sortOptions: const ['Default', 'A–Z'],
    );
    WidgetsBinding.instance.addObserver(this);
    unawaited(_permissions.refreshStatuses());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchController.dispose();
    _permissions.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The user may grant notifications in system settings and come back.
    if (state == AppLifecycleState.resumed) {
      unawaited(_permissions.refreshStatuses());
    }
  }

  Future<void> _toggleChapterNotifications(
    bool enabled,
    LibraryRepository? library,
  ) async {
    await widget.prefs.setChapterNotificationsEnabled(enabled);
    if (!enabled) return;
    if (!_permissions.isGranted(MangrinPermissionType.notifications)) {
      await _permissions.request(MangrinPermissionType.notifications);
    }
    if (library != null) {
      unawaited(
        _releaseService.maybeRunDueCheck(
          library: library,
          prefs: widget.prefs,
        ),
      );
    }
  }

  Future<void> _runManualChapterCheck(LibraryRepository? library) async {
    if (library == null) return;
    await _releaseService.checkNow(
      library: library,
      prefs: widget.prefs,
    );
  }

  ({String text, Color color})? _chapterCheckStatus(MangrinColors colors) {
    if (_releaseService.isChecking) {
      final total = _releaseService.totalCount;
      final checked = _releaseService.checkedCount.clamp(0, total == 0 ? 0 : total);
      return (
        text: total > 0 ? 'Checking $checked of $total…' : 'Checking…',
        color: colors.tertiary,
      );
    }
    final lastResult = _releaseService.lastResult;
    if (lastResult != null && lastResult.skipped) {
      final staleWifiSkip = lastResult.skipReason == 'wifiRequired' &&
          !widget.prefs.chapterCheckWifiOnly;
      final staleMahomiSkip = lastResult.skipReason == 'mahomiDisabled' &&
          widget.prefs.mahomiEnabled;
      final message = lastResult.skipMessage;
      if (!staleWifiSkip &&
          !staleMahomiSkip &&
          message != null &&
          message.isNotEmpty) {
        return (text: message, color: colors.tertiary);
      }
    }
    final error = widget.prefs.lastChapterCheckError;
    final lastAt = widget.prefs.lastChapterCheckAt;
    final relative = lastAt == null
        ? null
        : formatChapterUploadDate(lastAt.toIso8601String());
    if (error != null && error.isNotEmpty) {
      return (
        text: relative == null
            ? error
            : 'Last check: $error · $relative',
        color: colors.primary,
      );
    }
    if (lastAt == null) {
      return (text: 'Not checked yet', color: colors.tertiary);
    }
    final newCount = widget.prefs.lastChapterCheckNewChapters;
    final summary = newCount > 0
        ? '$newCount new chapter${newCount == 1 ? '' : 's'}'
        : 'Up to date';
    return (
      text: relative == null ? summary : '$summary · $relative',
      color: colors.tertiary,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final library =
        widget.library ?? MangrinShellScope.maybeOf(context)?.library;

    return Scaffold(
      backgroundColor: colors.background,
      body: ListenableBuilder(
        listenable: Listenable.merge([
          widget.prefs,
          _searchController,
          _releaseService,
          _permissions,
        ]),
        builder: (context, _) {
          final q = _searchController.query.trim().toLowerCase();
          final filter = _searchController.activeFilter;
          final sortAlpha = _searchController.activeSort == 'A–Z';
          final checkStatus = _chapterCheckStatus(colors);
          final canManualCheck = library != null &&
              !_releaseService.isChecking &&
              widget.prefs.chapterNotificationsEnabled &&
              widget.prefs.mahomiEnabled;

          final items = <({String category, String title, Widget card})>[
            (
              category: 'Appearance',
              title: 'Theme',
              card: _SettingCard(
                colors: colors,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Theme',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: colors.onBackground,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _SegmentChip(
                            label: 'System',
                            selected: widget.prefs.themeMode == ThemeMode.system,
                            onTap: () =>
                                widget.prefs.setThemeMode(ThemeMode.system),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _SegmentChip(
                            label: 'Dark',
                            selected: widget.prefs.themeMode == ThemeMode.dark,
                            onTap: () =>
                                widget.prefs.setThemeMode(ThemeMode.dark),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _SegmentChip(
                            label: 'Light',
                            selected: widget.prefs.themeMode == ThemeMode.light,
                            onTap: () =>
                                widget.prefs.setThemeMode(ThemeMode.light),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            (
              category: 'Appearance',
              title: 'Preferred format',
              card: _SettingCard(
                colors: colors,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Preferred format',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: colors.onBackground,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: ContentViewLayout.values.map((layout) {
                        final selected = widget.prefs.preferredLayout == layout;
                        return InkWell(
                          onTap: () => widget.prefs.setPreferredLayout(layout),
                          borderRadius: BorderRadius.circular(999),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? colors.primary
                                  : colors.background,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              layout.label,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: selected
                                    ? Colors.white
                                    : colors.onBackground,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    if (widget.prefs.preferredLayout.isGrid) ...[
                      const SizedBox(height: 14),
                      Text(
                        'Grid size',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: colors.tertiary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [2, 3, 4].map((cols) {
                          final isLast = cols == 4;
                          return Expanded(
                            child: Padding(
                              padding: EdgeInsets.only(right: isLast ? 0 : 8),
                              child: _SegmentChip(
                                label: '$cols cols',
                                selected: widget.prefs.gridColumns == cols,
                                onTap: () => widget.prefs.setGridColumns(cols),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Text(
                      'App background',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: colors.mutedInk,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: AppBackgroundMode.values.map((mode) {
                        final isLast = mode == AppBackgroundMode.values.last;
                        return Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(right: isLast ? 0 : 8),
                            child: _SegmentChip(
                              label: mode == AppBackgroundMode.staticColor
                                  ? 'Solid'
                                  : (mode == AppBackgroundMode.vibrantGlow
                                      ? 'Glow'
                                      : 'Banner'),
                              selected: widget.prefs.backgroundMode == mode,
                              onTap: () => widget.prefs.setBackgroundMode(mode),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    if (widget.prefs.backgroundMode !=
                        AppBackgroundMode.banner) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: const [
                          '#98938B',
                          '#E00001',
                          '#2D3A3A',
                          '#28385E',
                          '#5E3040',
                          '#4D5D38',
                        ].map((hex) {
                          final swatch =
                              tryParseHexColor(hex) ?? colors.tertiary;
                          final active =
                              widget.prefs.backgroundHexColor.toUpperCase() ==
                                  hex;
                          return _BackgroundSwatchButton(
                            color: swatch,
                            active: active,
                            onTap: () =>
                                widget.prefs.setBackgroundHexColor(hex),
                          );
                        }).toList(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            (
              category: 'Appearance',
              title: 'Trailers',
              card: _SettingCard(
                colors: colors,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Show trailers',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                    ),
                    Switch(
                      value: widget.prefs.showTrailers,
                      activeThumbColor: colors.primary,
                      onChanged: widget.prefs.setShowTrailers,
                    ),
                  ],
                ),
              ),
            ),
            (
              category: 'Reading',
              title: 'Default category',
              card: _SettingCard(
                colors: colors,
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () async {
                    final controller = TextEditingController(
                      text: widget.prefs.defaultCategory,
                    );
                    final next = await showDialog<String>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        backgroundColor: colors.background,
                        title: Text(
                          'Default category',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: colors.onBackground,
                          ),
                        ),
                        content: TextField(
                          controller: controller,
                          autofocus: true,
                          onSubmitted: (v) => Navigator.of(ctx).pop(v),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            child: const Text('Cancel'),
                          ),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: colors.primary,
                            ),
                            onPressed: () =>
                                Navigator.of(ctx).pop(controller.text),
                            child: const Text('Save'),
                          ),
                        ],
                      ),
                    );
                    controller.dispose();
                    if (next != null && next.trim().isNotEmpty) {
                      await widget.prefs.setDefaultCategory(next.trim());
                    }
                  },
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Default category',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: colors.onBackground,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Flexible(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 150),
                          child: Text(
                            widget.prefs.defaultCategory,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.end,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: colors.primary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: colors.tertiary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            (
              category: 'Reading',
              title: 'Auto-complete on finish',
              card: _SettingCard(
                colors: colors,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Auto-complete on finish',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                    ),
                    Switch(
                      value: widget.prefs.autoCompleteOnFinish,
                      activeThumbColor: colors.primary,
                      onChanged: widget.prefs.setAutoCompleteOnFinish,
                    ),
                  ],
                ),
              ),
            ),
            (
              category: 'Reading',
              title: 'Default format',
              card: _SettingCard(
                colors: colors,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Default format',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: colors.onBackground,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: MediaFormat.values.map((f) {
                        final selected = widget.prefs.defaultFormat == f;
                        return InkWell(
                          onTap: () => widget.prefs.setDefaultFormat(f),
                          borderRadius: BorderRadius.circular(999),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? colors.secondary
                                  : colors.background,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              f.label,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: selected
                                    ? colors.onSecondary
                                    : colors.onBackground,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
            ),
            (
              category: 'Reading',
              title: 'Reader mode',
              card: _SettingCard(
                colors: colors,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Reader mode',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: colors.onBackground,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: const [
                        ('webtoonVertical', 'Webtoon'),
                        ('pagedLeftToRight', 'LTR'),
                        ('pagedRightToLeft', 'RTL'),
                      ].map((mode) {
                        final isLast = mode.$1 == 'pagedRightToLeft';
                        return Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(right: isLast ? 0 : 8),
                            child: _SegmentChip(
                              label: mode.$2,
                              selected:
                                  widget.prefs.readerDefaultMode == mode.$1,
                              onTap: () =>
                                  widget.prefs.setReaderDefaultMode(mode.$1),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
            ),
            (
              category: 'Reading',
              title: 'Keep screen on',
              card: _SettingCard(
                colors: colors,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Keep screen on',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                    ),
                    Switch(
                      value: widget.prefs.readerKeepScreenOn,
                      activeThumbColor: colors.primary,
                      onChanged: widget.prefs.setReaderKeepScreenOn,
                    ),
                  ],
                ),
              ),
            ),
            (
              category: 'Reading',
              title: 'Chapter swipe left',
              card: _SettingCard(
                colors: colors,
                child: _SettingDropdownRow<ChapterSwipeAction>(
                  colors: colors,
                  label: 'Chapter swipe left',
                  value: widget.prefs.chapterSwipeLeftAction,
                  options: ChapterSwipeAction.values,
                  labelOf: (a) => a.label,
                  onChanged: (v) {
                    if (v != null) widget.prefs.setChapterSwipeLeftAction(v);
                  },
                ),
              ),
            ),
            (
              category: 'Reading',
              title: 'Chapter swipe right',
              card: _SettingCard(
                colors: colors,
                child: _SettingDropdownRow<ChapterSwipeAction>(
                  colors: colors,
                  label: 'Chapter swipe right',
                  value: widget.prefs.chapterSwipeRightAction,
                  options: ChapterSwipeAction.values,
                  labelOf: (a) => a.label,
                  onChanged: (v) {
                    if (v != null) {
                      widget.prefs.setChapterSwipeRightAction(v);
                    }
                  },
                ),
              ),
            ),
            (
              category: 'Reading',
              title: 'Auto-mark duplicate chapters read',
              card: _SettingCard(
                colors: colors,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Auto-mark duplicate chapters read',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                    ),
                    Switch(
                      value: widget.prefs.autoMarkDuplicateChapters,
                      activeThumbColor: colors.primary,
                      onChanged: widget.prefs.setAutoMarkDuplicateChapters,
                    ),
                  ],
                ),
              ),
            ),
            (
              category: 'Reading',
              title: 'Hide missing chapter gaps',
              card: _SettingCard(
                colors: colors,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Hide missing chapter gaps',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                    ),
                    Switch(
                      value: widget.prefs.hideMissingChapterGaps,
                      activeThumbColor: colors.primary,
                      onChanged: widget.prefs.setHideMissingChapterGaps,
                    ),
                  ],
                ),
              ),
            ),
            (
              category: 'Reading',
              title: 'Save downloads as CBZ',
              card: _SettingCard(
                colors: colors,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Save downloads as CBZ',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                    ),
                    Switch(
                      value: widget.prefs.saveAsCbz,
                      activeThumbColor: colors.primary,
                      onChanged: widget.prefs.setSaveAsCbz,
                    ),
                  ],
                ),
              ),
            ),
            (
              category: 'Reading',
              title: 'Download on Wi-Fi only',
              card: _SettingCard(
                colors: colors,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Download on Wi-Fi only',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                    ),
                    Switch(
                      value: widget.prefs.downloadWifiOnly,
                      activeThumbColor: colors.primary,
                      onChanged: widget.prefs.setDownloadWifiOnly,
                    ),
                  ],
                ),
              ),
            ),
            (
              category: 'Reading',
              title: 'Download ahead',
              card: _SettingCard(
                colors: colors,
                child: _SettingDropdownRow<int>(
                  colors: colors,
                  label: 'Download ahead',
                  value: widget.prefs.downloadAheadCount,
                  options: const [0, 1, 2, 3, 5],
                  labelOf: (c) => c == 0 ? 'Off' : 'Next $c ch',
                  onChanged: (v) {
                    if (v != null) widget.prefs.setDownloadAheadCount(v);
                  },
                ),
              ),
            ),
            (
              category: 'Reading',
              title: 'Auto-delete read downloads',
              card: _SettingCard(
                colors: colors,
                child: _SettingDropdownRow<AutoDeleteReadMode>(
                  colors: colors,
                  label: 'Auto-delete read downloads',
                  value: widget.prefs.autoDeleteReadMode,
                  options: AutoDeleteReadMode.values,
                  labelOf: (m) => m.label,
                  onChanged: (v) {
                    if (v != null) widget.prefs.setAutoDeleteReadMode(v);
                  },
                ),
              ),
            ),
            (
              category: 'Reading',
              title: 'Incognito mode',
              card: _SettingCard(
                colors: colors,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Incognito mode',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                    ),
                    Switch(
                      value: widget.prefs.incognitoMode,
                      activeThumbColor: colors.primary,
                      onChanged: widget.prefs.setIncognitoMode,
                    ),
                  ],
                ),
              ),
            ),
            (
              category: 'Feed',
              title: 'Auto-expire updates',
              card: _SettingCard(
                colors: colors,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Auto-expire updates',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                    ),
                    Switch(
                      value: widget.prefs.autoExpireUpdates,
                      activeThumbColor: colors.primary,
                      onChanged: widget.prefs.setAutoExpireUpdates,
                    ),
                  ],
                ),
              ),
            ),
            (
              category: 'Feed',
              title: 'MAL RSS news',
              card: _SettingCard(
                colors: colors,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'MAL RSS news',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                    ),
                    Switch(
                      value: widget.prefs.enableMalNews,
                      activeThumbColor: colors.primary,
                      onChanged: widget.prefs.setEnableMalNews,
                    ),
                  ],
                ),
              ),
            ),
            (
              category: 'Notifications',
              title: 'Chapter notifications',
              card: _SettingCard(
                colors: colors,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Chapter notifications',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: colors.onBackground,
                            ),
                          ),
                        ),
                        Switch(
                          value: widget.prefs.chapterNotificationsEnabled,
                          activeThumbColor: colors.primary,
                          onChanged: (value) =>
                              _toggleChapterNotifications(value, library),
                        ),
                      ],
                    ),
                    if (widget.prefs.chapterNotificationsEnabled &&
                        !_permissions.isGranted(
                          MangrinPermissionType.notifications,
                        )) ...[
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () => _permissions.request(
                            MangrinPermissionType.notifications,
                          ),
                          icon: const Icon(
                            Icons.notifications_active_outlined,
                            size: 18,
                          ),
                          label: const Text('Allow notifications'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            (
              category: 'Notifications',
              title: 'Notify for',
              card: _SettingCard(
                colors: colors,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Notify for',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: colors.onBackground,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: const [
                        ReadingStatus.reading,
                        ReadingStatus.planToRead,
                        ReadingStatus.onHold,
                      ].map((status) {
                        final selected = widget
                            .prefs
                            .chapterNotificationStatuses
                            .contains(status);
                        return InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () => widget.prefs
                              .toggleChapterNotificationStatus(status),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? colors.primary
                                  : colors.background,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              status.label,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: selected
                                    ? Colors.white
                                    : colors.onBackground,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
            ),
            (
              category: 'Notifications',
              title: 'Check frequency',
              card: _SettingCard(
                colors: colors,
                child: _SettingDropdownRow<ChapterCheckFrequency>(
                  colors: colors,
                  label: 'Check frequency',
                  value: widget.prefs.chapterCheckFrequency,
                  options: ChapterCheckFrequency.values,
                  labelOf: (frequency) => frequency.label,
                  onChanged: (value) {
                    if (value != null) {
                      widget.prefs.setChapterCheckFrequency(value);
                    }
                  },
                ),
              ),
            ),
            (
              category: 'Notifications',
              title: 'Check on Wi-Fi only',
              card: _SettingCard(
                colors: colors,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Check on Wi-Fi only',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                    ),
                    Switch(
                      value: widget.prefs.chapterCheckWifiOnly,
                      activeThumbColor: colors.primary,
                      onChanged: widget.prefs.setChapterCheckWifiOnly,
                    ),
                  ],
                ),
              ),
            ),
            (
              category: 'Notifications',
              title: 'Release check',
              card: _SettingCard(
                colors: colors,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Release check',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: colors.onBackground,
                            ),
                          ),
                          if (checkStatus != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              checkStatus.text,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: checkStatus.color,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    TextButton.icon(
                      onPressed: canManualCheck
                          ? () => _runManualChapterCheck(library)
                          : null,
                      icon: _releaseService.isChecking
                          ? SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: colors.primary,
                              ),
                            )
                          : const Icon(Icons.refresh_rounded, size: 18),
                      label: Text(
                        _releaseService.isChecking ? 'Checking' : 'Check now',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ].where((item) {
            if (filter != null && filter != 'All' && item.category != filter) {
              return false;
            }
            if (q.isEmpty) return true;
            return item.category.toLowerCase().contains(q) ||
                item.title.toLowerCase().contains(q);
          }).toList();

          if (sortAlpha) {
            items.sort((a, b) => a.title.compareTo(b.title));
          }

          final children = <Widget>[];
          String? lastCategory;
          for (final item in items) {
            if (!sortAlpha && item.category != lastCategory) {
              if (children.isNotEmpty) {
                children.add(const SizedBox(height: 12));
              }
              children.add(_CategoryHeader(title: item.category, colors: colors));
              children.add(const SizedBox(height: 10));
              lastCategory = item.category;
            }
            children.add(item.card);
            children.add(const SizedBox(height: 10));
          }

          return CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              MangrinSliverHeader(
                searchController: _searchController,
                primaryPrefix: 'Sett',
                contrastSuffix: 'ings',
                underlineFromPrefix: 'Set',
                wordmarkKey: const ValueKey('settings_wordmark'),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
                sliver: SliverList(
                  delegate: SliverChildListDelegate(children),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _CategoryHeader extends StatelessWidget {
  const _CategoryHeader({required this.title, required this.colors});
  final String title;
  final MangrinColors colors;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.4,
        color: colors.tertiary,
      ),
    );
  }
}

class _SettingCard extends StatelessWidget {
  const _SettingCard({required this.colors, required this.child});
  final MangrinColors colors;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: colors.surfaceElevated,
        borderRadius: BorderRadius.circular(22),
      ),
      child: child,
    );
  }
}

class _SettingDropdownRow<T> extends StatelessWidget {
  const _SettingDropdownRow({
    required this.colors,
    required this.label,
    required this.value,
    required this.options,
    required this.labelOf,
    required this.onChanged,
  });

  final MangrinColors colors;
  final String label;
  final T value;
  final List<T> options;
  final String Function(T option) labelOf;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    final effectiveValue = options.contains(value) ? value : options.first;
    return Row(
      children: [
        Expanded(
          flex: 5,
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: colors.onBackground,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 4,
          child: DropdownButtonHideUnderline(
            child: DropdownButton<T>(
              value: effectiveValue,
              isExpanded: true,
              isDense: true,
              dropdownColor: colors.surfaceElevated,
              borderRadius: BorderRadius.circular(14),
              icon: Icon(
                Icons.expand_more_rounded,
                size: 20,
                color: colors.tertiary,
              ),
              selectedItemBuilder: (context) => options
                  .map(
                    (option) => Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        labelOf(option),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: colors.primary,
                        ),
                      ),
                    ),
                  )
                  .toList(),
              items: options
                  .map(
                    (option) => DropdownMenuItem<T>(
                      value: option,
                      child: Text(
                        labelOf(option),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: colors.onBackground,
                        ),
                      ),
                    ),
                  )
                  .toList(),
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }
}

class _SegmentChip extends StatelessWidget {
  const _SegmentChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? colors.primary : colors.background,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
            color: selected ? Colors.white : colors.onBackground,
          ),
        ),
      ),
    );
  }
}

class _BackgroundSwatchButton extends StatelessWidget {
  const _BackgroundSwatchButton({
    required this.color,
    required this.active,
    required this.onTap,
  });

  final Color color;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return InkWell(
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: active ? colors.onBackground : Colors.transparent,
            width: 2.5,
          ),
        ),
        child: active
            ? Icon(
                Icons.check_rounded,
                size: 16,
                color: color.computeLuminance() > 0.45
                    ? Colors.black
                    : Colors.white,
              )
            : null,
      ),
    );
  }
}
