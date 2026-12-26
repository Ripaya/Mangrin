import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/navigation/mangrin_page_route.dart';
import '../../core/theme/mangrin_theme.dart';
import '../../core/utils/mangrin_snackbar.dart';
import '../../core/utils/text_utils.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/services/anilist_auth_service.dart';
import '../../data/services/history_service.dart';
import '../content/content_detail_screen.dart';
import '../content/stack_category_sheet.dart';
import '../shell/widgets/header_search_controller.dart';
import '../shell/widgets/mangrin_header.dart';
import '../shell/widgets/mangrin_image.dart';

/// Full History screen showing content visited, read, and tracked.
/// Features a morphed "History" header (`His` primary + `tory` secondary curly
/// underline), header search + filter/sort, trash button to clear all, and
/// long-tap multi-select with an action tool menu.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({
    super.key,
    required this.library,
    required this.prefs,
    this.anilistAuth,
    this.history,
  });

  final LibraryRepository library;
  final AppPreferencesRepository prefs;
  final AniListAuthService? anilistAuth;
  final HistoryService? history;

  static Future<void> open(
    BuildContext context, {
    required LibraryRepository library,
    required AppPreferencesRepository prefs,
    AniListAuthService? anilistAuth,
    HistoryService? history,
  }) {
    return Navigator.of(context).push<void>(
      MangrinPageRoute<void>(
        builder: (_) => HistoryScreen(
          library: library,
          prefs: prefs,
          anilistAuth: anilistAuth,
          history: history,
        ),
      ),
    );
  }

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  late final HistoryService _history = widget.history ?? HistoryService.shared;
  late final HeaderSearchController _searchController;
  final Set<String> _selectedIds = {};

  bool get _selecting => _selectedIds.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _searchController = HeaderSearchController(
      filterOptions: const ['All', 'Visited', 'Read', 'Tracked'],
      sortOptions: const ['Newest', 'Oldest', 'A–Z'],
    );
    _history.load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<HistoryEntry> _visibleEntries() {
    final q = _searchController.query.trim().toLowerCase();
    final filter = _searchController.activeFilter;
    final sort = _searchController.activeSort ?? 'Newest';

    final list = _history.entries.where((e) {
      if (filter != null && filter != 'All') {
        if (e.type.label.toLowerCase() != filter.toLowerCase()) return false;
      }
      if (q.isNotEmpty) {
        final haystack =
            '${e.media.title} ${e.media.subtitle ?? ''} ${e.subtitleText}'
                .toLowerCase();
        if (!haystack.contains(q)) return false;
      }
      return true;
    }).toList();

    switch (sort) {
      case 'Oldest':
        list.sort((a, b) => a.timestamp.compareTo(b.timestamp));
      case 'A–Z':
        list.sort((a, b) =>
            a.media.title.toLowerCase().compareTo(b.media.title.toLowerCase()));
      default:
        list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    }
    return list;
  }

  void _toggleSelection(String id) {
    HapticFeedback.selectionClick();
    setState(() {
      if (!_selectedIds.add(id)) {
        _selectedIds.remove(id);
      }
    });
  }

  Future<void> _confirmClearAll() async {
    if (_history.isEmpty) {
      showMangrinSnackBar(context, 'History is already empty');
      return;
    }
    final colors = MangrinColors.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MangrinSpecs.sheetRadius),
        ),
        title: Text(
          'Clear History',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: colors.onBackground,
          ),
        ),
        content: const Text(
          'Remove all visited, read, and tracked history entries?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Cancel', style: TextStyle(color: colors.mutedInk)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.primary,
              foregroundColor: colors.onPrimary,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      await _history.clearAll();
      if (!mounted) return;
      setState(() => _selectedIds.clear());
      showMangrinSnackBar(context, 'History cleared');
    }
  }

  Future<void> _addSelectedToStack(List<HistoryEntry> visible) async {
    final chosen = visible.where((e) => _selectedIds.contains(e.id)).toList();
    if (chosen.isEmpty) return;
    if (chosen.length == 1) {
      await StackCategorySheet.show(
        context,
        media: chosen.first.media,
        library: widget.library,
        prefs: widget.prefs,
        anilistAuth: widget.anilistAuth,
      );
      if (mounted) setState(() => _selectedIds.clear());
      return;
    }
    final seen = <String>{};
    var added = 0;
    for (final entry in chosen) {
      if (!seen.add(entry.media.id)) continue;
      if (!widget.library.isTracked(entry.media.id)) {
        await widget.library.ensureState(entry.media);
        added++;
      }
    }
    if (!mounted) return;
    setState(() => _selectedIds.clear());
    showMangrinSnackBar(
      context,
      added > 0 ? 'Added $added title(s) to Stack' : 'Already in Stack',
    );
  }

  Future<void> _removeSelected(List<HistoryEntry> visible) async {
    final ids = visible
        .where((e) => _selectedIds.contains(e.id))
        .map((e) => e.id)
        .toSet();
    if (ids.isEmpty) {
      setState(() => _selectedIds.clear());
      return;
    }
    await _history.removeIds(ids);
    if (!mounted) return;
    setState(() => _selectedIds.clear());
    showMangrinSnackBar(context, 'Removed ${ids.length} item(s) from history');
  }

  Future<void> _openFirstForDownload(List<HistoryEntry> visible) async {
    final chosen = visible.where((e) => _selectedIds.contains(e.id)).toList();
    if (chosen.isEmpty) return;
    setState(() => _selectedIds.clear());
    await ContentDetailScreen.open(
      context,
      media: chosen.first.media,
      library: widget.library,
    );
  }

  String _relativeTime(DateTime time) {
    final diff = DateTime.now().difference(time);
    if (!diff.isNegative && diff.inDays == 1) return 'Yesterday';
    final formatted = TextUtils.formatRelativeTime(time);
    return formatted.isEmpty ? 'Just now' : formatted;
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final barBg = colors.onBackground;
    final isLightBar = barBg.computeLuminance() > 0.5;
    final stackActionColor =
        isLightBar ? const Color(0xFF3F4904) : colors.secondary;
    final removeActionColor =
        isLightBar ? const Color(0xFFB00001) : const Color(0xFFFF6B6B);

    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selecting) {
          setState(() => _selectedIds.clear());
        }
      },
      child: Scaffold(
      backgroundColor: colors.background,
      body: ListenableBuilder(
        listenable: Listenable.merge([_history, _searchController]),
        builder: (context, _) {
          final visible = _visibleEntries();

          return Stack(
            children: [
              CustomScrollView(
                physics: const BouncingScrollPhysics(),
                slivers: [
                  MangrinSliverHeader(
                    searchController: _searchController,
                    primaryPrefix: 'His',
                    contrastSuffix: 'tory',
                    underlineFromPrefix: 'His',
                    wordmarkKey: const ValueKey('history_wordmark'),
                    trailingActions: [
                      Material(
                        color: colors.background,
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: _confirmClearAll,
                          child: SizedBox(
                            width: 44,
                            height: 44,
                            child: Icon(
                              Icons.delete_outline_rounded,
                              size: 21,
                              color: colors.primary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (visible.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(32),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.history_rounded,
                                size: 48,
                                color: colors.mutedInk,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                _history.isEmpty
                                    ? 'No history yet'
                                    : 'No matching entries',
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: colors.onBackground,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Content you visit, read, or track appears here.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: colors.mutedInk,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        16,
                        14,
                        16,
                        (_selecting ? 110 : 32) + bottomPad,
                      ),
                      sliver: SliverList.separated(
                        itemCount: visible.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final entry = visible[index];
                          final selected = _selectedIds.contains(entry.id);
                          final badgeBg = switch (entry.type) {
                            HistoryEventType.read => colors.primaryTint,
                            HistoryEventType.tracked => colors.secondaryTint,
                            HistoryEventType.visited => colors.surfaceControl,
                          };
                          final badgeFg = switch (entry.type) {
                            HistoryEventType.read => colors.primaryInk,
                            HistoryEventType.tracked => colors.secondaryInk,
                            HistoryEventType.visited => colors.mutedInk,
                          };

                          return AnimatedScale(
                            scale: selected ? 0.98 : 1.0,
                            duration: MangrinSpecs.fastAnim,
                            curve: Curves.easeOutCubic,
                            child: Material(
                            color: selected
                                ? colors.primary.withValues(alpha: 0.14)
                                : colors.surfaceElevated,
                            borderRadius: BorderRadius.circular(20),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: _selecting
                                  ? () => _toggleSelection(entry.id)
                                  : () => ContentDetailScreen.open(
                                        context,
                                        media: entry.media,
                                        library: widget.library,
                                      ),
                              onLongPress: () => _toggleSelection(entry.id),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Row(
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(14),
                                      child: SizedBox(
                                        width: 54,
                                        height: 76,
                                        child: MangrinNetworkImage(
                                          url: entry.media.coverUrl,
                                          width: 54,
                                          height: 76,
                                          fit: BoxFit.cover,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            entry.media.title,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w800,
                                              color: colors.onBackground,
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          Row(
                                            children: [
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 8,
                                                  vertical: 3,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: badgeBg,
                                                  borderRadius:
                                                      BorderRadius.circular(999),
                                                ),
                                                child: Text(
                                                  entry.type.label,
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w800,
                                                    color: badgeFg,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Text(
                                                  entry.subtitleText,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 12.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: colors.mutedInk,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    if (_selecting)
                                      Icon(
                                        selected
                                            ? Icons.check_circle_rounded
                                            : Icons.circle_outlined,
                                        color: selected
                                            ? colors.primary
                                            : colors.mutedInk,
                                      )
                                    else
                                      Text(
                                        _relativeTime(entry.timestamp),
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: colors.mutedInk,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          );
                        },
                      ),
                    ),
                ],
              ),
              Positioned(
                left: 16,
                right: 16,
                bottom: 20,
                child: IgnorePointer(
                  ignoring: !_selecting,
                  child: AnimatedSlide(
                    offset: _selecting ? Offset.zero : const Offset(0, 1.5),
                    duration: MangrinSpecs.fastAnim,
                    curve: Curves.easeOutCubic,
                    child: AnimatedOpacity(
                      opacity: _selecting ? 1.0 : 0.0,
                      duration: MangrinSpecs.fastAnim,
                      child: SafeArea(
                        top: false,
                        child: Material(
                          color: barBg,
                          elevation: 10,
                          borderRadius: BorderRadius.circular(24),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceAround,
                              children: [
                                _ToolAction(
                                  icon: Icons.close_rounded,
                                  label: '${_selectedIds.length}',
                                  color: colors.background,
                                  onTap: () =>
                                      setState(() => _selectedIds.clear()),
                                ),
                                _ToolAction(
                                  icon: Icons.select_all_rounded,
                                  label: 'All',
                                  color: colors.background,
                                  onTap: () => setState(() {
                                    _selectedIds
                                      ..clear()
                                      ..addAll(visible.map((e) => e.id));
                                  }),
                                ),
                                _ToolAction(
                                  icon: Icons.library_add_rounded,
                                  label: 'Stack',
                                  color: stackActionColor,
                                  onTap: () => _addSelectedToStack(visible),
                                ),
                                if (_selectedIds.length == 1)
                                  _ToolAction(
                                    icon: Icons.menu_book_rounded,
                                    label: 'Open',
                                    color: colors.background,
                                    onTap: () => _openFirstForDownload(visible),
                                  ),
                                _ToolAction(
                                  icon: Icons.delete_outline_rounded,
                                  label: 'Remove',
                                  color: removeActionColor,
                                  onTap: () => _removeSelected(visible),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
      ),
    );
  }
}

class _ToolAction extends StatelessWidget {
  const _ToolAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
