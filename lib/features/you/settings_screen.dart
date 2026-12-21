import 'package:material_ui/material_ui.dart';

import '../../core/navigation/mangrin_page_route.dart';
import '../../core/theme/mangrin_theme.dart';
import '../../data/models/media_format.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../reader/models/reader_settings.dart';
import '../shell/widgets/header_search_controller.dart';
import '../shell/widgets/mangrin_header.dart';

/// Settings screen with morphed "Settings" header, expandable header search,
/// and categorised controls without extra descriptive text.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.prefs});

  final AppPreferencesRepository prefs;

  static Future<void> open(
    BuildContext context, {
    required AppPreferencesRepository prefs,
  }) {
    return Navigator.of(context).push<void>(
      MangrinPageRoute<void>(
        builder: (_) => SettingsScreen(prefs: prefs),
      ),
    );
  }

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final HeaderSearchController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = HeaderSearchController(
      filterOptions: const ['All', 'Appearance', 'Reading', 'Feed'],
      sortOptions: const ['Default', 'A–Z'],
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      body: ListenableBuilder(
        listenable: Listenable.merge([widget.prefs, _searchController]),
        builder: (context, _) {
          final q = _searchController.query.trim().toLowerCase();
          final filter = _searchController.activeFilter;
          final sortAlpha = _searchController.activeSort == 'A–Z';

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
                    Row(
                      children: ContentViewLayout.values.map((layout) {
                        final isLast = layout == ContentViewLayout.values.last;
                        return Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(right: isLast ? 0 : 8),
                            child: _SegmentChip(
                              label: layout.label,
                              selected: widget.prefs.preferredLayout == layout,
                              onTap: () =>
                                  widget.prefs.setPreferredLayout(layout),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    if (widget.prefs.preferredLayout ==
                        ContentViewLayout.grid) ...[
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
                      Text(
                        widget.prefs.defaultCategory,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: colors.primary,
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
                          child: Container(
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
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Chapter swipe left',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                    ),
                    DropdownButton<ChapterSwipeAction>(
                      value: widget.prefs.chapterSwipeLeftAction,
                      underline: const SizedBox.shrink(),
                      items: ChapterSwipeAction.values
                          .map(
                            (a) => DropdownMenuItem(
                              value: a,
                              child: Text(a.label),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) widget.prefs.setChapterSwipeLeftAction(v);
                      },
                    ),
                  ],
                ),
              ),
            ),
            (
              category: 'Reading',
              title: 'Chapter swipe right',
              card: _SettingCard(
                colors: colors,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Chapter swipe right',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                    ),
                    DropdownButton<ChapterSwipeAction>(
                      value: widget.prefs.chapterSwipeRightAction,
                      underline: const SizedBox.shrink(),
                      items: ChapterSwipeAction.values
                          .map(
                            (a) => DropdownMenuItem(
                              value: a,
                              child: Text(a.label),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          widget.prefs.setChapterSwipeRightAction(v);
                        }
                      },
                    ),
                  ],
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
              title: 'Auto-delete read downloads',
              card: _SettingCard(
                colors: colors,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Auto-delete read downloads',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                    ),
                    DropdownButton<AutoDeleteReadMode>(
                      value: widget.prefs.autoDeleteReadMode,
                      underline: const SizedBox.shrink(),
                      items: AutoDeleteReadMode.values
                          .map(
                            (m) => DropdownMenuItem(
                              value: m,
                              child: Text(m.label),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) widget.prefs.setAutoDeleteReadMode(v);
                      },
                    ),
                  ],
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
