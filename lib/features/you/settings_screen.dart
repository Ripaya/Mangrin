import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../core/theme/mangrin_theme.dart';
import '../../data/models/media_format.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../shell/widgets/mangrin_header.dart';

/// Settings screen with morphed "Settings" header, in-screen search, and
/// categorised controls without extra descriptive text.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.prefs});

  final AppPreferencesRepository prefs;

  static Future<void> open(
    BuildContext context, {
    required AppPreferencesRepository prefs,
  }) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(prefs: prefs),
      ),
    );
  }

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String _searchQuery = '';

  void _openSearch() {
    final colors = MangrinColors.of(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        final bottomInset = MediaQuery.of(context).viewInsets.bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 20 + bottomInset),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colors.background.withValues(alpha: 0.90),
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(
                    color: colors.tertiary.withValues(alpha: 0.30),
                  ),
                ),
                child: TextField(
                  autofocus: true,
                  controller: TextEditingController(text: _searchQuery)
                    ..selection = TextSelection.collapsed(
                      offset: _searchQuery.length,
                    ),
                  onChanged: (v) => setState(() => _searchQuery = v),
                  decoration: InputDecoration(
                    hintText: 'Search',
                    prefixIcon:
                        Icon(Icons.search_rounded, color: colors.primary),
                    suffixIcon: IconButton(
                      onPressed: () {
                        setState(() => _searchQuery = '');
                        Navigator.of(context).pop();
                      },
                      icon: Icon(Icons.close_rounded, color: colors.tertiary),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  bool _matches(String category, String title) {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return true;
    return category.toLowerCase().contains(q) ||
        title.toLowerCase().contains(q);
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      body: ListenableBuilder(
        listenable: widget.prefs,
        builder: (context, _) {
          final showTheme = _matches('Appearance', 'Theme');
          final showAutoComplete =
              _matches('Reading', 'Auto-complete on finish');
          final showDefaultFormat = _matches('Reading', 'Default format');
          final showAutoExpire = _matches('Feed', 'Auto-expire updates');
          final showMalRss = _matches('Feed', 'MAL RSS news');

          return CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              MangrinSliverHeader(
                primaryPrefix: 'Sett',
                contrastSuffix: 'ings',
                underlineFromPrefix: 'Set',
                wordmarkKey: const ValueKey('settings_wordmark'),
                onSearchTap: _openSearch,
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    if (showTheme) ...[
                      _CategoryHeader(title: 'Appearance', colors: colors),
                      const SizedBox(height: 10),
                      _SettingCard(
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
                                _ThemeOptionChip(
                                  label: 'System',
                                  selected:
                                      widget.prefs.themeMode == ThemeMode.system,
                                  onTap: () => widget.prefs
                                      .setThemeMode(ThemeMode.system),
                                ),
                                const SizedBox(width: 8),
                                _ThemeOptionChip(
                                  label: 'Dark',
                                  selected:
                                      widget.prefs.themeMode == ThemeMode.dark,
                                  onTap: () =>
                                      widget.prefs.setThemeMode(ThemeMode.dark),
                                ),
                                const SizedBox(width: 8),
                                _ThemeOptionChip(
                                  label: 'Light',
                                  selected:
                                      widget.prefs.themeMode == ThemeMode.light,
                                  onTap: () => widget.prefs
                                      .setThemeMode(ThemeMode.light),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 22),
                    ],
                    if (showAutoComplete || showDefaultFormat) ...[
                      _CategoryHeader(title: 'Reading', colors: colors),
                      const SizedBox(height: 10),
                      if (showAutoComplete) ...[
                        _SettingCard(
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
                        const SizedBox(height: 10),
                      ],
                      if (showDefaultFormat)
                        _SettingCard(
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
                                  final selected =
                                      widget.prefs.defaultFormat == f;
                                  return InkWell(
                                    onTap: () =>
                                        widget.prefs.setDefaultFormat(f),
                                    borderRadius: BorderRadius.circular(999),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 13,
                                        vertical: 7,
                                      ),
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? colors.secondary
                                            : colors.background,
                                        borderRadius:
                                            BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        f.label,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w800,
                                          color: colors.onBackground,
                                        ),
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 22),
                    ],
                    if (showAutoExpire || showMalRss) ...[
                      _CategoryHeader(title: 'Feed', colors: colors),
                      const SizedBox(height: 10),
                      if (showAutoExpire) ...[
                        _SettingCard(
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
                        const SizedBox(height: 10),
                      ],
                      if (showMalRss)
                        _SettingCard(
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

class _ThemeOptionChip extends StatelessWidget {
  const _ThemeOptionChip({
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
    return Expanded(
      child: InkWell(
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
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: selected ? Colors.white : colors.onBackground,
            ),
          ),
        ),
      ),
    );
  }
}
