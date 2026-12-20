import 'package:material_ui/material_ui.dart';

import '../../core/navigation/mangrin_page_route.dart';
import '../../core/theme/mangrin_theme.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../shell/widgets/header_search_controller.dart';
import '../shell/widgets/mangrin_header.dart';

/// Minimal Mahomi control screen: morphed "Mahomi" header ("Mah" primary +
/// "homi" secondary curly underline), in-screen search, and the single ON/OFF
/// control governing chapters and reader access.
class MahomiScreen extends StatefulWidget {
  const MahomiScreen({
    super.key,
    required this.prefs,
  });

  final AppPreferencesRepository prefs;

  static Future<void> open(
    BuildContext context, {
    required AppPreferencesRepository prefs,
  }) {
    return Navigator.of(context).push<void>(
      MangrinPageRoute<void>(
        builder: (_) => MahomiScreen(prefs: prefs),
      ),
    );
  }

  @override
  State<MahomiScreen> createState() => _MahomiScreenState();
}

class _MahomiScreenState extends State<MahomiScreen> {
  late final HeaderSearchController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = HeaderSearchController(
      filterOptions: const ['All'],
      sortOptions: const ['Default'],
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
          final showToggle = q.isEmpty || 'mahomi'.contains(q);

          return CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              MangrinSliverHeader(
                searchController: _searchController,
                primaryPrefix: 'Mah',
                contrastSuffix: 'omi',
                underlineFromPrefix: 'Ma',
                wordmarkKey: const ValueKey('mahomi_wordmark'),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 44),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    if (showToggle)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surfaceElevated,
                          borderRadius:
                              BorderRadius.circular(MangrinSpecs.cardRadius),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Mahomi',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: colors.onBackground,
                                ),
                              ),
                            ),
                            Switch.adaptive(
                              value: widget.prefs.mahomiEnabled,
                              activeThumbColor: colors.primary,
                              onChanged: widget.prefs.setMahomiEnabled,
                            ),
                          ],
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
