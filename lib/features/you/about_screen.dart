import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/mangrin_theme.dart';
import '../shell/widgets/header_search_controller.dart';
import '../shell/widgets/mangrin_header.dart';

/// About screen with morphed "About" header, search, long-press-to-copy fields,
/// latest changelog, and developer/support details.
class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const AboutScreen()),
    );
  }

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  late final HeaderSearchController _searchController;

  static const String _appId = 'com.mangrin.mangrin';
  static const String _description =
      'Minimal tracking companion for manga, manhwa, webtoons, and comics with AniList discovery and MyAnimeList RSS news.';
  static const String _changelog =
      '• Redesigned 3-tab curved UI (Home, Stack, You)\n'
      '• Added You profile, Settings, Data & Security, and App Lock\n'
      '• Added binary .mgb backup & restore\n'
      '• Added expandable header search, filter & sort, and Preferred format layouts';
  static const String _devName = 'Ripaya';
  static const String _githubUser = 'Ripaya';

  @override
  void initState() {
    super.initState();
    _searchController = HeaderSearchController(
      filterOptions: const ['All', 'App', 'Changelog', 'Developer'],
      sortOptions: const ['Default', 'A–Z'],
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _copyText(String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Copied "$value"')),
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

          final sections = <({String section, String title, String value, bool copyable})>[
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
              value: _changelog,
              copyable: false,
            ),
            (
              section: 'Developer',
              title: 'Developer',
              value: '$_devName • GitHub: $_githubUser (repository coming soon)',
              copyable: false,
            ),
            (
              section: 'Developer',
              title: 'Support & Feedback',
              value: 'GitHub: github.com/$_githubUser • Feedback & error reports coming soon',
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
            sections.sort((a, b) => a.title.compareTo(b.title));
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
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    if (!searchMode) ...[
                      Center(
                        child: Container(
                          width: 96,
                          height: 96,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(26),
                            border: Border.all(
                              color: colors.tertiary.withValues(alpha: 0.35),
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Image.asset(iconAsset, fit: BoxFit.cover),
                        ),
                      ),
                      const SizedBox(height: 18),
                    ],
                    ...sections.map(
                      (item) => Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: GestureDetector(
                          onLongPress: item.copyable
                              ? () => _copyText(item.value)
                              : null,
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: colors.surfaceElevated,
                              borderRadius: BorderRadius.circular(22),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.title,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: colors.tertiary,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  item.value,
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                    height: 1.45,
                                    color: colors.onBackground,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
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
