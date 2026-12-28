import 'dart:async';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../core/navigation/mangrin_page_route.dart';
import '../../core/theme/mangrin_theme.dart';
import '../../core/utils/mangrin_snackbar.dart';
import '../../core/utils/network_error_utils.dart';
import '../../data/models/reading_status.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/services/anilist_auth_service.dart';
import '../shell/widgets/header_search_controller.dart';
import '../shell/widgets/mangrin_controls.dart';
import '../shell/widgets/mangrin_header.dart';
import '../shell/widgets/mangrin_image.dart';
import '../shell/widgets/service_brand_icon.dart';

/// AniList Account management screen with Custom Tab OAuth login gate,
/// mesh-blurred banner + PFP header, service-specific controls, token expiry
/// countdown (`days:hrs:min`), and clean logout.
class AniListAccountScreen extends StatefulWidget {
  const AniListAccountScreen({
    super.key,
    required this.anilistAuth,
    required this.library,
  });

  final AniListAuthService anilistAuth;
  final LibraryRepository library;

  static Future<void> open(
    BuildContext context, {
    required AniListAuthService anilistAuth,
    required LibraryRepository library,
  }) {
    return Navigator.of(context).push<void>(
      MangrinPageRoute<void>(
        builder: (_) =>
            AniListAccountScreen(anilistAuth: anilistAuth, library: library),
      ),
    );
  }

  @override
  State<AniListAccountScreen> createState() => _AniListAccountScreenState();
}

class _AniListAccountScreenState extends State<AniListAccountScreen> {
  late final HeaderSearchController _searchController;
  Timer? _countdownTimer;
  bool _importing = false;

  @override
  void initState() {
    super.initState();
    _searchController = HeaderSearchController(
      filterOptions: const ['All', 'Scoring', 'Display', 'Lists'],
      sortOptions: const ['Default', 'A–Z'],
    );
    _countdownTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && widget.anilistAuth.isLoggedIn) setState(() {});
    });
    if (widget.anilistAuth.isLoggedIn &&
        (widget.anilistAuth.viewerName == null ||
            widget.anilistAuth.viewerName!.isEmpty)) {
      unawaited(widget.anilistAuth.fetchViewer().catchError((_) {}));
    }
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _handleLogIn() async {
    final ok = await widget.anilistAuth.logIn();
    if (!mounted) return;
    if (!ok && widget.anilistAuth.lastError != null) {
      showMangrinSnackBar(
        context,
        widget.anilistAuth.lastError!,
        isError: true,
      );
    }
  }

  Future<void> _handleTokenLogIn() async {
    final token = await showDialog<String>(
      context: context,
      builder: (_) => const _AniListTokenDialog(),
    );
    if (token == null || token.trim().isEmpty || !mounted) return;
    final ok = await widget.anilistAuth.logInWithToken(token);
    if (!mounted) return;
    if (!ok && widget.anilistAuth.lastError != null) {
      showMangrinSnackBar(
        context,
        widget.anilistAuth.lastError!,
        isError: true,
      );
    }
  }

  Future<void> _handleImport() async {
    setState(() => _importing = true);
    try {
      final count = await widget.anilistAuth.importListsToStack(widget.library);
      if (!mounted) return;
      showMangrinSnackBar(context, 'Imported $count titles from AniList');
    } catch (e) {
      if (!mounted) return;
      showMangrinSnackBar(
        context,
        'Import failed: ${friendlyErrorMessage(e)}',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _handleRefreshCustomLists() async {
    final auth = widget.anilistAuth;
    try {
      await auth.fetchViewer();
      if (!mounted) return;
      showMangrinSnackBar(
        context,
        auth.mangaCustomLists.isEmpty
            ? 'No custom lists found'
            : 'Synced ${auth.mangaCustomLists.length} custom list(s)',
      );
    } catch (e) {
      if (!mounted) return;
      showMangrinSnackBar(context, friendlyErrorMessage(e), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      body: ListenableBuilder(
        listenable: Listenable.merge([widget.anilistAuth, _searchController]),
        builder: (context, _) {
          final auth = widget.anilistAuth;
          final loggedIn = auth.isLoggedIn;
          final q = _searchController.query.trim().toLowerCase();
          final filter = _searchController.activeFilter;

          final settingCards =
              <({String category, String title, Widget child})>[
                (
                  category: 'Scoring',
                  title: 'Scoring Format',
                  child: _OptionPickerRow(
                    label: 'Scoring Format',
                    value: _formatLabel(auth.scoreFormat),
                    enabled: loggedIn,
                    options: const [
                      ('POINT_10_DECIMAL', '10-Point Decimal'),
                      ('POINT_10', '10-Point'),
                      ('POINT_5', '5-Star'),
                      ('POINT_3', 'Smiley'),
                      ('POINT_100', '100-Point'),
                    ],
                    selectedKey: auth.scoreFormat,
                    onSelected: auth.setScoreFormat,
                  ),
                ),
                (
                  category: 'Display',
                  title: 'Title Display Language',
                  child: _OptionPickerRow(
                    label: 'Title Display Language',
                    value: _langLabel(auth.titleLanguage),
                    enabled: loggedIn,
                    options: const [
                      ('ROMAJI', 'Romaji'),
                      ('ENGLISH', 'English'),
                      ('NATIVE', 'Native'),
                    ],
                    selectedKey: auth.titleLanguage,
                    onSelected: auth.setTitleLanguage,
                  ),
                ),
                (
                  category: 'Lists',
                  title: 'Default Status',
                  child: _OptionPickerRow(
                    label: 'Default Status',
                    value: auth.defaultStatus.label,
                    enabled: loggedIn,
                    options: ReadingStatus.values
                        .map((s) => (s.name, s.label))
                        .toList(),
                    selectedKey: auth.defaultStatus.name,
                    onSelected: (k) =>
                        auth.setDefaultStatus(ReadingStatus.fromKey(k)),
                  ),
                ),
                (
                  category: 'Lists',
                  title: 'Display Adult Content',
                  child: SwitchListTile.adaptive(
                    value: auth.displayAdultContent,
                    onChanged: loggedIn ? auth.setDisplayAdultContent : null,
                    title: const Text(
                      'Display Adult Content',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                (
                  category: 'Lists',
                  title: 'Custom Lists',
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 8, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Custom Lists',
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Refresh custom lists',
                              onPressed: loggedIn
                                  ? _handleRefreshCustomLists
                                  : null,
                              icon: Icon(
                                Icons.refresh_rounded,
                                size: 20,
                                color: loggedIn
                                    ? colors.primaryInk
                                    : colors.mutedInk,
                              ),
                            ),
                          ],
                        ),
                        if (auth.mangaCustomLists.isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: Text(
                              'No custom lists on AniList',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: colors.mutedInk,
                              ),
                            ),
                          )
                        else
                          Padding(
                            padding: const EdgeInsets.only(top: 6, right: 8),
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: auth.mangaCustomLists
                                  .map(
                                    (name) => MangrinBadge(
                                      label: name,
                                      tone: MangrinTone.secondary,
                                    ),
                                  )
                                  .toList(),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                (
                  category: 'Lists',
                  title: 'Import AniList Lists to Stack',
                  child: ListTile(
                    enabled: loggedIn && !_importing,
                    onTap: loggedIn && !_importing ? _handleImport : null,
                    title: const Text(
                      'Import AniList Lists',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    trailing: _importing
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            Icons.cloud_download_rounded,
                            color: loggedIn ? colors.primary : colors.tertiary,
                          ),
                  ),
                ),
              ].where((item) {
                if (filter != null &&
                    filter != 'All' &&
                    item.category != filter) {
                  return false;
                }
                if (q.isEmpty) return true;
                return item.title.toLowerCase().contains(q) ||
                    item.category.toLowerCase().contains(q);
              }).toList();

          if (_searchController.activeSort == 'A–Z') {
            settingCards.sort((a, b) => a.title.compareTo(b.title));
          }

          return CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              MangrinSliverHeader(
                searchController: _searchController,
                primaryPrefix: 'Ani',
                contrastSuffix: 'List',
                underlineFromPrefix: 'Ani',
                wordmarkKey: const ValueKey('anilist_wordmark'),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  14,
                  20,
                  44 + MediaQuery.paddingOf(context).bottom,
                ),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    if (!_searchController.isActive) ...[
                      // Banner + Mesh Blur + PFP + Name (with heavy blur gate when logged out)
                      _AniListProfileHero(
                        auth: auth,
                        onLogIn: auth.busy ? null : _handleLogIn,
                        onTokenLogIn: auth.busy ? null : _handleTokenLogIn,
                      ),
                      if (auth.lastError != null &&
                          auth.lastError!.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: colors.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(
                              MangrinSpecs.cardRadius,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.error_outline_rounded,
                                color: colors.primary,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  auth.lastError!,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: colors.onBackground,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                    ],
                    // Service-specific settings (unavailable until logged in)
                    if (settingCards.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 32),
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
                      )
                    else
                      AnimatedOpacity(
                        opacity: loggedIn ? 1.0 : 0.45,
                        duration: MangrinSpecs.fastAnim,
                        child: AbsorbPointer(
                          absorbing: !loggedIn,
                          child: Material(
                            color: colors.surfaceElevated,
                            borderRadius: BorderRadius.circular(
                              MangrinSpecs.cardRadius,
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Column(
                              children: [
                                for (var i = 0; i < settingCards.length; i++) ...[
                                  settingCards[i].child,
                                  if (i < settingCards.length - 1)
                                    Divider(
                                      height: 1,
                                      color: colors.borderSubtle.withValues(
                                        alpha: 0.45,
                                      ),
                                    ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 22),
                    // Token expiry countdown (unaccessible button with days:hrs:min timer)
                    AbsorbPointer(
                      child: Container(
                        width: double.infinity,
                        height: MangrinSpecs.actionPillHeight,
                        decoration: BoxDecoration(
                          color: colors.surfaceElevated,
                          borderRadius: BorderRadius.circular(27),
                        ),
                        alignment: Alignment.center,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.timer_outlined,
                              size: 18,
                              color: colors.mutedInk,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              loggedIn
                                  ? 'Session Expires in ${auth.formattedRemainingTime}'
                                  : 'Session Timer • 00d:00h:00m',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: colors.mutedInk,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    // Log Out button
                    SizedBox(
                      width: double.infinity,
                      height: MangrinSpecs.actionPillHeight,
                      child: FilledButton.icon(
                        onPressed: loggedIn ? auth.logOut : null,
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.primary,
                          foregroundColor: Colors.white,
                          disabledBackgroundColor: colors.surfaceControl,
                          disabledForegroundColor: colors.mutedInk,
                          shape: const StadiumBorder(),
                        ),
                        icon: const Icon(Icons.logout_rounded),
                        label: const Text(
                          'Log Out',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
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

  String _formatLabel(String raw) {
    return switch (raw) {
      'POINT_10_DECIMAL' => '10-Point Decimal',
      'POINT_10' => '10-Point',
      'POINT_5' => '5-Star',
      'POINT_3' => 'Smiley',
      'POINT_100' => '100-Point',
      _ => raw,
    };
  }

  String _langLabel(String raw) {
    return switch (raw) {
      'ENGLISH' => 'English',
      'NATIVE' => 'Native',
      _ => 'Romaji',
    };
  }
}

class _AniListProfileHero extends StatelessWidget {
  const _AniListProfileHero({
    required this.auth,
    required this.onLogIn,
    required this.onTokenLogIn,
  });

  final AniListAuthService auth;
  final VoidCallback? onLogIn;
  final VoidCallback? onTokenLogIn;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final loggedIn = auth.isLoggedIn;

    return ClipRRect(
      borderRadius: BorderRadius.circular(MangrinSpecs.sheetRadius),
      child: Container(
        color: colors.surfaceElevated,
        child: Stack(
          children: [
            Column(
              children: [
                // Banner + mesh blur transition into PFP
                SizedBox(
                  height: 178,
                  child: Stack(
                    alignment: Alignment.topCenter,
                    children: [
                      ClipRect(
                        child: SizedBox(
                          height: 132,
                          width: double.infinity,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              if (auth.bannerUrl != null &&
                                  auth.bannerUrl!.isNotEmpty)
                                MangrinNetworkImage(
                                  url: auth.bannerUrl,
                                  fit: BoxFit.cover,
                                  fallbackColor: colors.tertiary,
                                )
                              else
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [
                                        colors.primary.withValues(alpha: 0.72),
                                        colors.tertiary,
                                      ],
                                    ),
                                  ),
                                ),
                              if (loggedIn)
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  bottom: 0,
                                  height: 64,
                                  child: ClipRect(
                                    child: BackdropFilter(
                                      filter: ImageFilter.blur(
                                        sigmaX: 10,
                                        sigmaY: 10,
                                      ),
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            begin: Alignment.topCenter,
                                            end: Alignment.bottomCenter,
                                            colors: [
                                              Colors.transparent,
                                              colors.surfaceElevated.withValues(
                                                alpha: 0.88,
                                              ),
                                              colors.surfaceElevated,
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      Positioned(
                        top: 76,
                        child: Container(
                          width: 94,
                          height: 94,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: colors.surfaceElevated,
                              width: 3,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: MangrinNetworkImage(
                            url: auth.avatarUrl,
                            fit: BoxFit.cover,
                            fallbackIcon: Icons.person_rounded,
                            fallbackColor: colors.background,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
                  child: Text(
                    auth.viewerName ?? 'AniList Reader',
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      color: colors.onBackground,
                    ),
                  ),
                ),
              ],
            ),
            if (!loggedIn)
              Positioned.fill(
                child: ClipRect(
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                    child: Container(
                      color: colors.background.withValues(alpha: 0.56),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 16,
                      ),
                      alignment: Alignment.center,
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const ServiceBrandIcon(
                              brand: ServiceBrand.anilist,
                              size: 40,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Log in your AniList account to access the features',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: colors.onBackground,
                              ),
                            ),
                            const SizedBox(height: 12),
                            FilledButton(
                              onPressed: onLogIn,
                              style: FilledButton.styleFrom(
                                backgroundColor: colors.primary,
                                foregroundColor: Colors.white,
                                shape: const StadiumBorder(),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 26,
                                  vertical: 12,
                                ),
                              ),
                              child: Text(
                                auth.busy ? 'Connecting...' : 'Log In',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: onTokenLogIn,
                              child: Text(
                                'Use Access Token',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: colors.onBackground.withValues(
                                    alpha: 0.8,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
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

class _OptionPickerRow extends StatelessWidget {
  const _OptionPickerRow({
    required this.label,
    required this.value,
    required this.enabled,
    required this.options,
    required this.selectedKey,
    required this.onSelected,
  });

  final String label;
  final String value;
  final bool enabled;
  final List<(String key, String label)> options;
  final String selectedKey;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return ListTile(
      enabled: enabled,
      title: Text(
        label,
        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
      ),
      trailing: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 160),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: colors.mutedInk,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, color: colors.mutedInk),
          ],
        ),
      ),
      onTap: !enabled
          ? null
          : () {
              showModalBottomSheet<void>(
                context: context,
                useSafeArea: true,
                isScrollControlled: true,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(MangrinSpecs.sheetRadius),
                  ),
                ),
                builder: (ctx) => SafeArea(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(height: 10),
                        Center(
                          child: Container(
                            width: 38,
                            height: 4,
                            decoration: BoxDecoration(
                              color: colors.borderSubtle,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        ...options.map(
                          (opt) => ListTile(
                            title: Text(
                              opt.$2,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: opt.$1 == selectedKey
                                    ? colors.primaryInk
                                    : colors.onBackground,
                              ),
                            ),
                            trailing: opt.$1 == selectedKey
                                ? Icon(
                                    Icons.check_rounded,
                                    color: colors.primaryInk,
                                  )
                                : null,
                            onTap: () {
                              Navigator.of(ctx).pop();
                              onSelected(opt.$1);
                            },
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),
                ),
              );
            },
    );
  }
}

class _AniListTokenDialog extends StatefulWidget {
  const _AniListTokenDialog();

  @override
  State<_AniListTokenDialog> createState() => _AniListTokenDialogState();
}

class _AniListTokenDialogState extends State<_AniListTokenDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return AlertDialog(
      title: Text(
        'Paste AniList Token',
        style: TextStyle(
          fontWeight: FontWeight.w800,
          color: colors.onBackground,
        ),
      ),
      content: TextField(
        controller: _controller,
        autofocus: true,
        obscureText: true,
        decoration: const InputDecoration(hintText: 'Access token'),
        onSubmitted: (v) => Navigator.of(context).pop(v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('Sign In'),
        ),
      ],
    );
  }
}
