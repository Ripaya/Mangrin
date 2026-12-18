import 'package:material_ui/material_ui.dart';

import '../../core/navigation/mangrin_page_route.dart';
import '../../core/theme/mangrin_theme.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/services/anilist_auth_service.dart';
import '../shell/widgets/header_search_controller.dart';
import '../shell/widgets/mangrin_header.dart';
import 'anilist_account_screen.dart';

/// Accounts & Sync hub with morphed "Accounts" header, deep sub-screen search,
/// service account tiles (AniList live; MAL/Kitsu/Google/GitHub coming soon),
/// and a configurable conflict-resolution priority list.
class AccountsScreen extends StatefulWidget {
  const AccountsScreen({
    super.key,
    required this.prefs,
    required this.library,
    required this.anilistAuth,
  });

  final AppPreferencesRepository prefs;
  final LibraryRepository library;
  final AniListAuthService anilistAuth;

  static Future<void> open(
    BuildContext context, {
    required AppPreferencesRepository prefs,
    required LibraryRepository library,
    required AniListAuthService anilistAuth,
  }) {
    return Navigator.of(context).push<void>(
      MangrinPageRoute<void>(
        builder: (_) => AccountsScreen(
          prefs: prefs,
          library: library,
          anilistAuth: anilistAuth,
        ),
      ),
    );
  }

  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  late final HeaderSearchController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = HeaderSearchController(
      filterOptions: const ['All', 'Services', 'Device Sync', 'Priority'],
      sortOptions: const ['Default', 'A–Z'],
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _movePriority(int index, int delta) {
    final list = [...widget.prefs.syncPriority];
    final target = index + delta;
    if (target < 0 || target >= list.length) return;
    final item = list.removeAt(index);
    list.insert(target, item);
    widget.prefs.setSyncPriority(list);
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      body: ListenableBuilder(
        listenable: Listenable.merge([
          widget.prefs,
          widget.anilistAuth,
          _searchController,
        ]),
        builder: (context, _) {
          final q = _searchController.query.trim().toLowerCase();
          final filter = _searchController.activeFilter;
          final searchMode = _searchController.isActive;

          final serviceEntries = <({
            String section,
            String title,
            String subtitle,
            IconData icon,
            bool enabled,
            VoidCallback? onTap,
          })>[
            (
              section: 'Services',
              title: 'AniList',
              subtitle: widget.anilistAuth.isLoggedIn
                  ? 'Connected as ${widget.anilistAuth.viewerName ?? 'Reader'}'
                  : 'Tap to manage & log in',
              icon: Icons.auto_awesome_rounded,
              enabled: true,
              onTap: () => AniListAccountScreen.open(
                context,
                anilistAuth: widget.anilistAuth,
                library: widget.library,
              ),
            ),
            (
              section: 'Services',
              title: 'MyAnimeList',
              subtitle: 'Coming soon',
              icon: Icons.bookmark_added_outlined,
              enabled: false,
              onTap: null,
            ),
            (
              section: 'Services',
              title: 'Kitsu',
              subtitle: 'Coming soon',
              icon: Icons.pets_rounded,
              enabled: false,
              onTap: null,
            ),
            (
              section: 'Device Sync',
              title: 'Google',
              subtitle: 'Coming soon',
              icon: Icons.cloud_sync_outlined,
              enabled: false,
              onTap: null,
            ),
            (
              section: 'Device Sync',
              title: 'GitHub',
              subtitle: 'Coming soon',
              icon: Icons.code_rounded,
              enabled: false,
              onTap: null,
            ),
          ];

          // Deep search also surfaces AniList sub-screen controls.
          final subScreenHits = <({String title, VoidCallback onTap})>[
            (
              title: 'AniList • Scoring Format',
              onTap: () => AniListAccountScreen.open(
                context,
                anilistAuth: widget.anilistAuth,
                library: widget.library,
              ),
            ),
            (
              title: 'AniList • Title Display Language',
              onTap: () => AniListAccountScreen.open(
                context,
                anilistAuth: widget.anilistAuth,
                library: widget.library,
              ),
            ),
            (
              title: 'AniList • Import Lists to Stack',
              onTap: () => AniListAccountScreen.open(
                context,
                anilistAuth: widget.anilistAuth,
                library: widget.library,
              ),
            ),
            (
              title: 'AniList • Session Timer & Log Out',
              onTap: () => AniListAccountScreen.open(
                context,
                anilistAuth: widget.anilistAuth,
                library: widget.library,
              ),
            ),
          ];

          final filteredServices = serviceEntries.where((e) {
            if (filter != null &&
                filter != 'All' &&
                filter != 'Priority' &&
                e.section != filter) {
              return false;
            }
            if (q.isEmpty) return true;
            return e.title.toLowerCase().contains(q) ||
                e.subtitle.toLowerCase().contains(q);
          }).toList();

          if (_searchController.activeSort == 'A–Z') {
            filteredServices.sort((a, b) => a.title.compareTo(b.title));
          }

          final showPriority =
              (filter == null || filter == 'All' || filter == 'Priority') &&
                  (q.isEmpty ||
                      'priority conflict ranking local anilist'.contains(q));

          final filteredSubHits = searchMode
              ? subScreenHits
                  .where((h) => h.title.toLowerCase().contains(q))
                  .toList()
              : const <({String title, VoidCallback onTap})>[];

          final availableServices = <String>[
            'Local',
            if (widget.anilistAuth.isLoggedIn) 'AniList',
          ];
          final hiddenEntries =
              widget.library.entries.where((e) => e.isHidden).toList();

          return CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              MangrinSliverHeader(
                searchController: _searchController,
                primaryPrefix: 'Acc',
                contrastSuffix: 'ounts',
                underlineFromPrefix: 'Ac',
                wordmarkKey: const ValueKey('accounts_wordmark'),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 44),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    if (filteredServices.isNotEmpty) ...[
                      Container(
                        decoration: BoxDecoration(
                          color: colors.surfaceElevated,
                          borderRadius:
                              BorderRadius.circular(MangrinSpecs.cardRadius),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: [
                            for (var i = 0; i < filteredServices.length; i++) ...[
                              _AccountTile(item: filteredServices[i]),
                              if (i < filteredServices.length - 1)
                                Divider(
                                  height: 1,
                                  color:
                                      colors.tertiary.withValues(alpha: 0.14),
                                ),
                            ],
                          ],
                        ),
                      ),
                    ],
                    if (filteredSubHits.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Container(
                        decoration: BoxDecoration(
                          color: colors.surfaceElevated,
                          borderRadius:
                              BorderRadius.circular(MangrinSpecs.cardRadius),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: [
                            for (var i = 0; i < filteredSubHits.length; i++) ...[
                              ListTile(
                                title: Text(
                                  filteredSubHits[i].title,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: colors.onBackground,
                                  ),
                                ),
                                trailing: Icon(
                                  Icons.chevron_right_rounded,
                                  color: colors.tertiary,
                                ),
                                onTap: filteredSubHits[i].onTap,
                              ),
                              if (i < filteredSubHits.length - 1)
                                Divider(
                                  height: 1,
                                  color:
                                      colors.tertiary.withValues(alpha: 0.14),
                                ),
                            ],
                          ],
                        ),
                      ),
                    ],
                    if (showPriority) ...[
                      const SizedBox(height: 20),
                      Padding(
                        padding: const EdgeInsets.only(left: 6, bottom: 8),
                        child: Text(
                          'Conflict Priority',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: colors.tertiary,
                          ),
                        ),
                      ),
                      Container(
                        decoration: BoxDecoration(
                          color: colors.surfaceElevated,
                          borderRadius:
                              BorderRadius.circular(MangrinSpecs.cardRadius),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: [
                            for (var i = 0;
                                i < widget.prefs.syncPriority.length;
                                i++) ...[
                              ListTile(
                                leading: CircleAvatar(
                                  radius: 14,
                                  backgroundColor:
                                      colors.primary.withValues(alpha: 0.14),
                                  child: Text(
                                    '${i + 1}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: colors.primary,
                                    ),
                                  ),
                                ),
                                title: Text(
                                  widget.prefs.syncPriority[i],
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: colors.onBackground,
                                  ),
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(Icons.arrow_upward_rounded,
                                          size: 18),
                                      onPressed: i > 0
                                          ? () => _movePriority(i, -1)
                                          : null,
                                    ),
                                    IconButton(
                                      icon: const Icon(
                                          Icons.arrow_downward_rounded,
                                          size: 18),
                                      onPressed: i <
                                              widget.prefs.syncPriority.length -
                                                  1
                                          ? () => _movePriority(i, 1)
                                          : null,
                                    ),
                                  ],
                                ),
                              ),
                              if (i < widget.prefs.syncPriority.length - 1)
                                Divider(
                                  height: 1,
                                  color:
                                      colors.tertiary.withValues(alpha: 0.14),
                                ),
                            ],
                          ],
                        ),
                      ),
                    ],
                    if (!searchMode ||
                        'global specific tracking mode auto priority exception'
                            .contains(q)) ...[
                      const SizedBox(height: 20),
                      Padding(
                        padding: const EdgeInsets.only(left: 6, bottom: 8),
                        child: Text(
                          'Tracking Mode',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: colors.tertiary,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: colors.surfaceElevated,
                          borderRadius:
                              BorderRadius.circular(MangrinSpecs.cardRadius),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: TrackingMode.values.map((m) {
                                final selected = widget.prefs.trackingMode == m;
                                return ChoiceChip(
                                  label: Text(m.label),
                                  selected: selected,
                                  selectedColor:
                                      colors.primary.withValues(alpha: 0.20),
                                  onSelected: (_) =>
                                      widget.prefs.setTrackingMode(m),
                                );
                              }).toList(),
                            ),
                            const SizedBox(height: 12),
                            if (widget.prefs.trackingMode ==
                                TrackingMode.global) ...[
                              Text(
                                'Global Update Strategy',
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
                                children: GlobalUpdateStrategy.values.map((s) {
                                  final selected =
                                      widget.prefs.globalStrategy == s;
                                  return ChoiceChip(
                                    label: Text(s.label),
                                    selected: selected,
                                    selectedColor: colors.secondary
                                        .withValues(alpha: 0.35),
                                    onSelected: (_) =>
                                        widget.prefs.setGlobalStrategy(s),
                                  );
                                }).toList(),
                              ),
                              if (widget.prefs.globalStrategy ==
                                  GlobalUpdateStrategy.priority) ...[
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  children: availableServices.map((svc) {
                                    final selected =
                                        widget.prefs.priorityTrackingSource ==
                                            svc;
                                    return ChoiceChip(
                                      label: Text(svc),
                                      selected: selected,
                                      onSelected: (_) => widget.prefs
                                          .setPriorityTrackingSource(svc),
                                    );
                                  }).toList(),
                                ),
                              ],
                            ] else ...[
                              Text(
                                'Exception Services',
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
                                children: availableServices.map((svc) {
                                  final excepted = widget.prefs.specificExceptions
                                      .contains(svc);
                                  return FilterChip(
                                    label: Text(svc),
                                    selected: excepted,
                                    selectedColor: colors.secondary
                                        .withValues(alpha: 0.35),
                                    onSelected: (_) =>
                                        widget.prefs.toggleSpecificException(
                                      svc,
                                      availableServices: availableServices,
                                    ),
                                  );
                                }).toList(),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                    if (hiddenEntries.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      Padding(
                        padding: const EdgeInsets.only(left: 6, bottom: 8),
                        child: Text(
                          'Hidden Content (${hiddenEntries.length})',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: colors.tertiary,
                          ),
                        ),
                      ),
                      Container(
                        decoration: BoxDecoration(
                          color: colors.surfaceElevated,
                          borderRadius:
                              BorderRadius.circular(MangrinSpecs.cardRadius),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: [
                            for (var i = 0; i < hiddenEntries.length; i++) ...[
                              ListTile(
                                title: Text(
                                  hiddenEntries[i].media.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: colors.onBackground,
                                  ),
                                ),
                                trailing: TextButton(
                                  onPressed: () => widget.library.upsertEntry(
                                    hiddenEntries[i].copyWith(isHidden: false),
                                  ),
                                  child: Text(
                                    'Unhide',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: colors.primary,
                                    ),
                                  ),
                                ),
                              ),
                              if (i < hiddenEntries.length - 1)
                                Divider(
                                  height: 1,
                                  color:
                                      colors.tertiary.withValues(alpha: 0.14),
                                ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ]),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _AccountTile extends StatelessWidget {
  const _AccountTile({required this.item});

  final ({
    String section,
    String title,
    String subtitle,
    IconData icon,
    bool enabled,
    VoidCallback? onTap,
  }) item;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return Opacity(
      opacity: item.enabled ? 1.0 : 0.45,
      child: ListTile(
        enabled: item.enabled,
        onTap: item.onTap,
        leading: Icon(
          item.icon,
          color: item.enabled ? colors.primary : colors.tertiary,
        ),
        title: Text(
          item.title,
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: colors.onBackground,
          ),
        ),
        subtitle: Text(
          item.subtitle,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: colors.tertiary,
          ),
        ),
        trailing: Icon(
          item.enabled ? Icons.chevron_right_rounded : Icons.lock_outline_rounded,
          size: 20,
          color: colors.tertiary,
        ),
      ),
    );
  }
}
