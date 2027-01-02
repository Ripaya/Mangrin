import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/navigation/mangrin_page_route.dart';
import '../../core/personalization/on_device_personalization_engine.dart';
import '../../core/theme/mangrin_theme.dart';
import '../../core/utils/chapter_utils.dart';
import '../../core/utils/mangrin_snackbar.dart';
import '../../data/models/reading_status.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/services/chapter_release_service.dart';
import '../../data/services/permission_control_service.dart';
import '../../data/services/personalization_service.dart';
import '../reader/models/reader_settings.dart';
import '../shell/mangrin_shell_scope.dart';
import '../shell/widgets/header_search_controller.dart';
import '../shell/widgets/mangrin_controls.dart';
import '../shell/widgets/mangrin_header.dart';
import '../shell/widgets/mangrin_motion.dart';
import '../shell/widgets/service_brand_icon.dart';

part 'widgets/settings_sections.dart';
part 'widgets/settings_sections_reading.dart';

part 'widgets/settings_components.dart';


/// Settings screen with morphed "Settings" header, expandable header search,
/// and categorised controls without extra descriptive text.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.prefs,
    this.library,
    this.releaseService,
    this.personalizationEngine,
  });

  final AppPreferencesRepository prefs;
  final LibraryRepository? library;
  final ChapterReleaseService? releaseService;
  final OnDevicePersonalizationEngine? personalizationEngine;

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
  final TextEditingController _mutedTagController = TextEditingController();

  ChapterReleaseService get _releaseService =>
      widget.releaseService ?? ChapterReleaseService.shared;
  OnDevicePersonalizationEngine get _personalizationEngine =>
      widget.personalizationEngine ?? OnDevicePersonalizationEngine.shared;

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
    unawaited(_personalizationEngine.load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchController.dispose();
    _mutedTagController.dispose();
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

  Future<void> _addMutedTag(LibraryRepository? library) async {
    final raw = _mutedTagController.text.trim();
    if (raw.isEmpty) return;
    _mutedTagController.clear();
    await _personalizationEngine.addMutedTag(raw, library: library);
  }

  Future<void> _resetPersonalization(LibraryRepository? library) async {
    await Future.wait([
      PersonalizationService.shared.clearAll(),
      _personalizationEngine.resetTasteProfile(library: library),
    ]);
    if (!mounted) return;
    showMangrinSnackBar(
      context,
      'Taste profile reset',
      duration: const Duration(seconds: 2),
    );
  }

  Future<void> _runManualChapterCheck(LibraryRepository? library) async {
    if (library == null) return;
    final res = await _releaseService.checkNow(
      library: library,
      prefs: widget.prefs,
    );
    if (!mounted) return;
    if (res.hasError) {
      showMangrinSnackBar(context, res.error!, isError: true);
    } else if (res.skipped && res.skipMessage != null) {
      showMangrinSnackBar(context, res.skipMessage!);
    } else if (res.newChapters > 0) {
      showMangrinSnackBar(
        context,
        'Found ${res.newChapters} new chapter${res.newChapters == 1 ? '' : 's'} across ${res.updatedTitles} title${res.updatedTitles == 1 ? '' : 's'}.',
      );
    } else {
      showMangrinSnackBar(context, 'All checked titles are up to date.');
    }
  }

  ({String text, Color color})? _chapterCheckStatus(MangrinColors colors) {
    if (_releaseService.isChecking) {
      final total = _releaseService.totalCount;
      final checked = _releaseService.checkedCount.clamp(0, total == 0 ? 0 : total);
      return (
        text: total > 0 ? 'Checking $checked of $total…' : 'Checking…',
        color: colors.mutedInk,
      );
    }
    final lastResult = _releaseService.lastResult;
    if (lastResult != null && lastResult.skipped) {
      final staleWifiSkip = lastResult.skipReason == 'wifiRequired' &&
          !widget.prefs.chapterCheckWifiOnly;
      final anySourceEnabled =
          widget.prefs.mahomiEnabled || widget.prefs.aniyomiEnabled;
      final staleMahomiSkip = (lastResult.skipReason == 'mahomiDisabled' ||
              lastResult.skipReason == 'sourcesDisabled') &&
          anySourceEnabled;
      final message = lastResult.skipMessage;
      if (!staleWifiSkip &&
          !staleMahomiSkip &&
          message != null &&
          message.isNotEmpty) {
        return (text: message, color: colors.mutedInk);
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
        color: colors.primaryInk,
      );
    }
    if (lastAt == null) {
      return (text: 'Not checked yet', color: colors.mutedInk);
    }
    final newCount = widget.prefs.lastChapterCheckNewChapters;
    final summary = newCount > 0
        ? '$newCount new chapter${newCount == 1 ? '' : 's'}'
        : 'Up to date';
    return (
      text: relative == null ? summary : '$summary · $relative',
      color: colors.mutedInk,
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
          _personalizationEngine,
        ]),
        builder: (context, _) {
          final q = _searchController.query.trim().toLowerCase();
          final filter = _searchController.activeFilter;
          final sortAlpha = _searchController.activeSort == 'A–Z';
          final checkStatus = _chapterCheckStatus(colors);
          final canManualCheck = library != null &&
              !_releaseService.isChecking &&
              widget.prefs.chapterNotificationsEnabled &&
              (widget.prefs.mahomiEnabled || widget.prefs.aniyomiEnabled);

          final items = _buildSettingsItems(
            context: context,
            colors: colors,
            library: library,
            checkStatus: checkStatus,
            canManualCheck: canManualCheck,
          ).where((item) {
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
                padding: EdgeInsets.fromLTRB(
                  20,
                  12,
                  20,
                  40 + MediaQuery.paddingOf(context).bottom,
                ),
                sliver: children.isEmpty
                    ? SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 48),
                          child: Center(
                            child: Text(
                              'No matching settings',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: colors.mutedInk,
                              ),
                            ),
                          ),
                        ),
                      )
                    : SliverList(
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

