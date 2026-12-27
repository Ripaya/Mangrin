import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_constants.dart';
import '../../core/navigation/mangrin_page_route.dart';
import '../../core/theme/mangrin_theme.dart';
import '../../core/utils/mangrin_snackbar.dart';
import '../shell/widgets/header_search_controller.dart';
import '../shell/widgets/mangrin_header.dart';

/// Sleek, editorial About screen with morphed "About" header, search/filter,
/// long-press-to-copy metadata, changelog, and developer details.
class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push<void>(
      MangrinPageRoute<void>(builder: (_) => const AboutScreen()),
    );
  }

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  late final HeaderSearchController _searchController;

  static const String _appId = AppConstants.appId;
  static const String _description =
      'Minimal tracking companion for manga, manhwa, webtoons, and comics with AniList discovery, MyAnimeList RSS news, Mahomi chapter sources, and a gesture-driven reader.';
  static const List<String> _changelogItems = [
    'Added full on-device personalization with genre-pair synergy, 14-day mood drift, creator affinity, negative feedback, and targeted AniList discovery',
    'Replaced Home Best with a personalized For You section directly below Updates & News, and personalized the banner carousel and Search ranking',
    'Added liquid-glass surfaces, directional specular bevel rims, scroll-reactive hero sheen, and glossy highlights across chrome, controls, cards, and sheets',
    'Fixed the Home banner carousel drag crash, MangrinPressScale unmount pointer crash, ExpandableMediaSection threshold flicker, and chip toggle border jumps',
    'Updated app, adaptive, monochrome, and notification icons with smooth scroll-anchored inline expansion and synopsis cross-fade transitions',
  ];
  static const String _mahomiModuleTitle = 'Mahomi Module';
  static const String _mahomiModuleDescription =
      'Integrated chapter source module with automatic source selection, WebView session verification, and optional manual source overrides.';

  @override
  void initState() {
    super.initState();
    _searchController = HeaderSearchController(
      filterOptions: const ['All', 'App', 'Changelog', 'Mahomi'],
      sortOptions: const ['Default', 'A–Z'],
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _copyText(String value) async {
    await HapticFeedback.selectionClick();
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    showMangrinSnackBar(
      context,
      'Copied "$value"',
      duration: const Duration(milliseconds: 1400),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final iconAsset = isDark
        ? 'assets/branding/mangrin_icon_dark.png'
        : 'assets/branding/mangrin_icon_light.png';

    return Scaffold(
      backgroundColor: colors.background,
      body: ListenableBuilder(
        listenable: _searchController,
        builder: (context, _) {
          final q = _searchController.query.trim().toLowerCase();
          final filter = _searchController.activeFilter;
          final searchMode = _searchController.isActive;

          final searchableItems = <({
            String section,
            String title,
            String value,
            bool copyable,
          })>[
            (
              section: 'App',
              title: 'App Name',
              value: AppConstants.appName,
              copyable: true,
            ),
            (
              section: 'App',
              title: 'Version',
              value: AppConstants.appVersion,
              copyable: true,
            ),
            (
              section: 'App',
              title: 'App ID',
              value: _appId,
              copyable: true,
            ),
            (
              section: 'App',
              title: 'Description',
              value: _description,
              copyable: true,
            ),
            (
              section: 'Changelog',
              title: 'Latest Changelog (${AppConstants.appVersion})',
              value: _changelogItems.map((e) => '• $e').join('\n'),
              copyable: false,
            ),
            (
              section: 'Mahomi',
              title: _mahomiModuleTitle,
              value: _mahomiModuleDescription,
              copyable: false,
            ),
          ].where((item) {
            if (filter != null && filter != 'All' && item.section != filter) {
              return false;
            }
            if (q.isEmpty) return true;
            return item.title.toLowerCase().contains(q) ||
                item.value.toLowerCase().contains(q);
          }).toList();

          if (_searchController.activeSort == 'A–Z') {
            searchableItems.sort((a, b) => a.title.compareTo(b.title));
          }

          return CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              MangrinSliverHeader(
                searchController: _searchController,
                primaryPrefix: 'Abo',
                contrastSuffix: 'ut',
                underlineFromPrefix: 'Ab',
                wordmarkKey: const ValueKey('about_wordmark'),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  18,
                  20,
                  44 + MediaQuery.paddingOf(context).bottom,
                ),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    if (searchMode)
                      ...(searchableItems.isEmpty
                          ? [
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 48,
                                ),
                                child: Center(
                                  child: Text(
                                    'No matching items',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: colors.mutedInk,
                                    ),
                                  ),
                                ),
                              ),
                            ]
                          : searchableItems.map(
                              (item) => Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: GestureDetector(
                                  onLongPress: item.copyable
                                      ? () => _copyText(item.value)
                                      : null,
                                  child: Container(
                                    padding: const EdgeInsets.all(16),
                                    decoration: BoxDecoration(
                                      color: colors.surfaceElevated,
                                      borderRadius: BorderRadius.circular(22),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.title,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w800,
                                            color: colors.primaryInk,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          item.value,
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                            height: 1.45,
                                            color: colors.onBackground,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ))
                    else ...[
                      // Editorial Hero Identity Card
                      Container(
                        padding: const EdgeInsets.all(22),
                        decoration: BoxDecoration(
                          color: colors.surfaceElevated,
                          borderRadius: BorderRadius.circular(28),
                        ),
                        child: Column(
                          children: [
                            Text(
                              'About',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.6,
                                color: colors.secondaryInk,
                              ),
                            ),
                            const SizedBox(height: 14),
                            Container(
                              width: 88,
                              height: 88,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(24),
                                boxShadow: [
                                  BoxShadow(
                                    color: colors.primary.withValues(alpha: 0.16),
                                    blurRadius: 20,
                                    offset: const Offset(0, 8),
                                  ),
                                ],
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Image.asset(iconAsset, fit: BoxFit.cover),
                            ),
                            const SizedBox(height: 14),
                            GestureDetector(
                              onLongPress: () => _copyText(AppConstants.appName),
                              child: Text(
                                AppConstants.appName,
                                style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w800,
                                  color: colors.onBackground,
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              alignment: WrapAlignment.center,
                              children: [
                                GestureDetector(
                                  onLongPress: () =>
                                      _copyText(AppConstants.appVersion),
                                  child: _InfoPill(
                                    label: AppConstants.appVersion,
                                    bg: colors.primaryTint,
                                    fg: colors.primaryInk,
                                  ),
                                ),
                                GestureDetector(
                                  onLongPress: () => _copyText(
                                    '${AppConstants.buildNumber}',
                                  ),
                                  child: _InfoPill(
                                    label: 'Build ${AppConstants.buildNumber}',
                                    bg: colors.tertiary.withValues(alpha: 0.16),
                                    fg: colors.onBackground,
                                  ),
                                ),
                                GestureDetector(
                                  onLongPress: () => _copyText(_appId),
                                  child: _InfoPill(
                                    label: _appId,
                                    bg: colors.tertiary.withValues(alpha: 0.16),
                                    fg: colors.onBackground,
                                  ),
                                ),
                                _InfoPill(
                                  label: _mahomiModuleTitle,
                                  bg: colors.secondaryTint,
                                  fg: colors.secondaryInk,
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            GestureDetector(
                              onLongPress: () => _copyText(_description),
                              child: Text(
                                _description,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  height: 1.5,
                                  color: colors.onBackground
                                      .withValues(alpha: 0.82),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      // Latest Changelog Card
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: colors.surfaceElevated,
                          borderRadius: BorderRadius.circular(26),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.auto_awesome_rounded,
                                  size: 18,
                                  color: colors.primary,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'What’s New • ${AppConstants.appVersion}',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                    color: colors.onBackground,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            ..._changelogItems.map(
                              (line) => Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      margin: const EdgeInsets.only(top: 7),
                                      width: 6,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        color: colors.secondaryInk,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        line,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                          height: 1.4,
                                          color: colors.onBackground
                                              .withValues(alpha: 0.86),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      // Mahomi Module Card
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: colors.surfaceElevated,
                          borderRadius: BorderRadius.circular(26),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                CircleAvatar(
                                  radius: 20,
                                  backgroundColor: colors.secondaryTint,
                                  child: Icon(
                                    Icons.auto_awesome_mosaic_outlined,
                                    size: 20,
                                    color: colors.secondaryInk,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    'Mahomi Sources',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                      color: colors.onBackground,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _mahomiModuleDescription,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                height: 1.45,
                                color: colors.mutedInk,
                              ),
                            ),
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

class _InfoPill extends StatelessWidget {
  const _InfoPill({
    required this.label,
    required this.bg,
    required this.fg,
  });

  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          color: fg,
        ),
      ),
    );
  }
}
