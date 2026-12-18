import 'dart:async';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../core/theme/mangrin_theme.dart';
import '../../data/models/media_item.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/repositories/metadata_repository.dart';
import '../../data/repositories/news_repository.dart';
import '../content/content_detail_screen.dart';
import '../home/home_tab_view.dart';
import '../stack/stack_tab_view.dart';
import 'widgets/mangrin_floating_nav_bar.dart';
import 'widgets/mangrin_header.dart';

/// Root 3-tab shell (`Home`, `Stack`, `You`) with scroll-hiding frosted capsule
/// nav bar and Universal Search sheet.
class MangrinShell extends StatefulWidget {
  const MangrinShell({
    super.key,
    required this.library,
    required this.metadata,
    required this.newsRepository,
  });

  final LibraryRepository library;
  final MetadataRepository metadata;
  final NewsRepository newsRepository;

  @override
  State<MangrinShell> createState() => _MangrinShellState();
}

class _MangrinShellState extends State<MangrinShell> {
  MangrinTab _currentTab = MangrinTab.home;
  bool _navVisible = true;

  bool _handleScrollNotification(ScrollNotification notification) {
    // Ignore horizontal carousels & inner strips; only react to primary vertical scroll.
    if (notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical) {
      return false;
    }

    if (notification is ScrollUpdateNotification) {
      final delta = notification.scrollDelta ?? 0;
      if (notification.metrics.pixels <= 16) {
        if (!_navVisible) setState(() => _navVisible = true);
      } else if (delta > 6 && _navVisible) {
        setState(() => _navVisible = false);
      } else if (delta < -6 && !_navVisible) {
        setState(() => _navVisible = true);
      }
    }
    return false;
  }

  void _openGlobalSearch() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _GlobalSearchSheet(
        metadata: widget.metadata,
        library: widget.library,
      ),
    );
  }

  Widget _buildTabBody() {
    switch (_currentTab) {
      case MangrinTab.home:
        return HomeTabView(
          key: const ValueKey(MangrinTab.home),
          library: widget.library,
          metadata: widget.metadata,
          newsRepository: widget.newsRepository,
          onSearchTap: _openGlobalSearch,
        );
      case MangrinTab.stack:
        return StackTabView(
          key: const ValueKey(MangrinTab.stack),
          library: widget.library,
          onSearchTap: _openGlobalSearch,
        );
      case MangrinTab.you:
        return _PlaceholderTabCanvas(
          key: ValueKey(_currentTab),
          onSearchTap: _openGlobalSearch,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      body: NotificationListener<ScrollNotification>(
        onNotification: _handleScrollNotification,
        child: Stack(
          children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: _buildTabBody(),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: IgnorePointer(
                ignoring: !_navVisible,
                child: AnimatedSlide(
                  offset: _navVisible ? Offset.zero : const Offset(0, 1.6),
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  child: AnimatedOpacity(
                    opacity: _navVisible ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 180),
                    child: MangrinFloatingNavBar(
                      currentTab: _currentTab,
                      onTabSelected: (tab) {
                        if (tab == _currentTab) return;
                        setState(() {
                          _currentTab = tab;
                          _navVisible = true;
                        });
                      },
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GlobalSearchSheet extends StatefulWidget {
  const _GlobalSearchSheet({
    required this.metadata,
    required this.library,
  });

  final MetadataRepository metadata;
  final LibraryRepository library;

  @override
  State<_GlobalSearchSheet> createState() => _GlobalSearchSheetState();
}

class _GlobalSearchSheetState extends State<_GlobalSearchSheet> {
  final _controller = TextEditingController();
  Timer? _debounce;
  List<MediaItem> _results = const [];
  bool _loading = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String query) {
    _debounce?.cancel();
    if (query.trim().isEmpty) {
      setState(() {
        _results = const [];
        _loading = false;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 380), () async {
      setState(() => _loading = true);
      try {
        final items = await widget.metadata.search(query);
        if (!mounted) return;
        setState(() {
          _results = items.take(12).toList();
          _loading = false;
        });
      } catch (_) {
        if (!mounted) return;
        setState(() => _loading = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 48, 16, 16 + bottomInset),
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
                width: 1,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: _controller,
                  autofocus: true,
                  onChanged: _onChanged,
                  textInputAction: TextInputAction.search,
                  style: TextStyle(
                    color: colors.onBackground,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Search',
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      color: colors.primary,
                    ),
                    suffixIcon: IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(
                        Icons.close_rounded,
                        color: colors.tertiary,
                      ),
                    ),
                  ),
                ),
                if (_loading)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: CircularProgressIndicator(color: colors.primary),
                  )
                else if (_results.isNotEmpty)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 320),
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.only(top: 10),
                      itemCount: _results.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (context, index) {
                        final item = _results[index];
                        return ListTile(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          leading: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              width: 38,
                              height: 52,
                              color: colors.surfaceElevated,
                              child: item.coverUrl != null
                                  ? Image.network(
                                      item.coverUrl!,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) =>
                                          const SizedBox.shrink(),
                                    )
                                  : null,
                            ),
                          ),
                          title: Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: colors.onBackground,
                            ),
                          ),
                          subtitle: Text(
                            item.format.label,
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.tertiary,
                            ),
                          ),
                          onTap: () {
                            Navigator.of(context).pop();
                            ContentDetailScreen.open(
                              context,
                              media: item,
                              library: widget.library,
                            );
                          },
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Minimal text-free scrollable canvas for Stack and You until their views are built.
class _PlaceholderTabCanvas extends StatelessWidget {
  const _PlaceholderTabCanvas({
    super.key,
    required this.onSearchTap,
  });

  final VoidCallback onSearchTap;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);

    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      slivers: [
        MangrinSliverHeader(onSearchTap: onSearchTap),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 110),
          sliver: SliverList.separated(
            itemCount: 8,
            separatorBuilder: (_, _) => const SizedBox(height: 14),
            itemBuilder: (context, index) {
              return Container(
                height: index.isEven ? 112 : 84,
                decoration: BoxDecoration(
                  color: colors.surfaceElevated,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: colors.tertiary.withValues(alpha: 0.16),
                    width: 1,
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
