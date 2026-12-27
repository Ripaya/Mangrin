import 'package:material_ui/material_ui.dart';

import '../../core/theme/mangrin_theme.dart';
import '../../data/repositories/app_preferences_repository.dart';
import '../../data/services/app_lock_service.dart';

/// Fallback screen shown when device lock / biometrics fails or is cancelled.
class AppLockScreen extends StatefulWidget {
  const AppLockScreen({
    super.key,
    required this.prefs,
    required this.authenticator,
    required this.onUnlocked,
  });

  final AppPreferencesRepository prefs;
  final LockAuthenticator authenticator;
  final VoidCallback onUnlocked;

  @override
  State<AppLockScreen> createState() => _AppLockScreenState();
}

class _AppLockScreenState extends State<AppLockScreen> {
  bool _authenticating = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _attemptUnlock());
  }

  Future<void> _attemptUnlock() async {
    if (_authenticating) return;
    setState(() => _authenticating = true);
    final success = await widget.authenticator.authenticate(
      reason: 'Unlock Mangrin',
      biometricOnly: widget.prefs.useBiometricsToUnlock &&
          !widget.prefs.usePasswordToUnlock,
    );
    if (!mounted) return;
    setState(() => _authenticating = false);
    if (success) {
      widget.onUnlocked();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: 24,
                vertical: 34,
              ),
              decoration: BoxDecoration(
                color: colors.surfaceElevated,
                borderRadius: BorderRadius.circular(32),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.16),
                    blurRadius: 24,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(
                      color: colors.primaryTint,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      widget.prefs.useBiometricsToUnlock
                          ? Icons.fingerprint_rounded
                          : Icons.lock_rounded,
                      size: 34,
                      color: colors.primaryInk,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Mangrin',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      color: colors.onBackground,
                    ),
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _authenticating ? null : _attemptUnlock,
                      style: FilledButton.styleFrom(
                        backgroundColor: colors.primary,
                        foregroundColor: colors.onPrimary,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.lock_open_rounded, size: 19),
                      label: const Text(
                        'Unlock',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
