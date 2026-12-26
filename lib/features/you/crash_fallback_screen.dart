import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/crash/crash_guard.dart';
import '../../core/theme/mangrin_theme.dart';
import '../../core/utils/mangrin_snackbar.dart';

/// Minimal editorial crash fallback screen allowing the user to copy the crash
/// report, see that reporting is currently unavailable, or close the screen to
/// return to the most stable screen before the crash.
class CrashFallbackScreen extends StatelessWidget {
  const CrashFallbackScreen({
    super.key,
    required this.report,
    required this.onClose,
  });

  final CrashReport report;
  final VoidCallback onClose;

  Future<void> _copyReport(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: report.toFormattedText()));
    if (!context.mounted) return;
    showMangrinSnackBar(
      context,
      'Crash details copied',
      duration: const Duration(seconds: 2),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final preview = report.toFormattedText();

    // Provide a local ScaffoldMessenger + Overlay + Scaffold so Copy snackbars
    // and SelectableText handles work above the app Navigator.
    return ScaffoldMessenger(
      child: Overlay(
        initialEntries: [
          OverlayEntry(
            builder: (overlayCtx) => Scaffold(
              backgroundColor: colors.background,
              body: SafeArea(
                child: Builder(
                  builder: (scaffoldCtx) => LayoutBuilder(
                    builder: (context, constraints) => Padding(
                      padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (constraints.maxHeight > 360) ...[
                            const SizedBox(height: 6),
                            Center(
                              child: Container(
                                width: 64,
                                height: 64,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: colors.primaryTint,
                                ),
                                child: Icon(
                                  Icons.bug_report_rounded,
                                  size: 32,
                                  color: colors.primaryInk,
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                          ],
                          Text(
                            'Something went wrong',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                              color: colors.onBackground,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Mangrin caught an unexpected crash.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: colors.mutedInk,
                            ),
                          ),
                          const SizedBox(height: 16),
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: colors.surfaceElevated,
                                borderRadius: BorderRadius.circular(
                                  MangrinSpecs.cardRadius,
                                ),
                                border: Border.all(
                                  color: colors.borderSubtle,
                                ),
                              ),
                              child: SingleChildScrollView(
                                physics: const BouncingScrollPhysics(),
                                child: SelectableText(
                                  preview,
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 11.5,
                                    height: 1.45,
                                    color: colors.onBackground
                                        .withValues(alpha: 0.9),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () => _copyReport(scaffoldCtx),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: colors.onBackground,
                                    side: BorderSide(color: colors.borderSubtle),
                                    shape: const StadiumBorder(),
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 13,
                                    ),
                                  ),
                                  icon: const Icon(Icons.copy_rounded, size: 18),
                                  label: const Text(
                                    'Copy',
                                    style: TextStyle(fontWeight: FontWeight.w800),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: null,
                                  style: OutlinedButton.styleFrom(
                                    shape: const StadiumBorder(),
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 13,
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.flag_outlined,
                                    size: 18,
                                  ),
                                  label: const Text(
                                    'Report',
                                    style: TextStyle(fontWeight: FontWeight.w700),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          FilledButton(
                            onPressed: onClose,
                            style: FilledButton.styleFrom(
                              backgroundColor: colors.primary,
                              foregroundColor: colors.onPrimary,
                              shape: const StadiumBorder(),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                            ),
                            child: const Text(
                              'Close',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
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
          ),
        ],
      ),
    );
  }
}
