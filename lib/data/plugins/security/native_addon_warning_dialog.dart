import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import 'plugin_trust_models.dart';

/// Displays a clear full-access warning before installing or enabling the
/// official Mihon native add-on.
///
/// Follows Mangrin's existing visual style and never shows raw hashes,
/// signatures, contact details, or review notes.
class NativeAddonWarningDialog extends StatelessWidget {
  const NativeAddonWarningDialog({
    super.key,
    required this.addonName,
    required this.version,
    required this.sourceLabel,
  });

  final String addonName;
  final String version;
  final String sourceLabel;

  /// Shows the warning dialog and returns a [NativeAddonConsentRecord] bound
  /// to the exact [addonId], [version], and [sha256Hex] only if the user
  /// explicitly accepts full access. Returns `null` if cancelled or dismissed.
  static Future<NativeAddonConsentRecord?> requestConsent(
    BuildContext context, {
    required String addonId,
    required String addonName,
    required String version,
    required String sha256Hex,
    required String sourceLabel,
  }) async {
    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (_) => NativeAddonWarningDialog(
        addonName: addonName,
        version: version,
        sourceLabel: sourceLabel,
      ),
    );
    if (accepted != true) return null;
    return NativeAddonConsentRecord(
      addonId: addonId,
      version: version,
      sha256Hex: sha256Hex.toLowerCase(),
      acceptedAtUtc: DateTime.now().toUtc(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return AlertDialog(
      title: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: colors.primaryTint,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.warning_amber_rounded,
              color: colors.primaryInk,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(child: Text('Full-access add-on')),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$addonName ($version) is a special official compatibility add-on. '
            'Extensions run through it are not limited by Mangrin\'s JavaScript '
            'permission system.',
          ),
          const SizedBox(height: 12),
          Text(
            'It can access the network, files, app data, and cookies. A '
            'crashing extension may also close the app. You can turn on Safe '
            'mode anytime to stop it from loading.',
            style: TextStyle(color: colors.onBackground.withValues(alpha: 0.9)),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: colors.surfaceControl,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Icon(Icons.verified_outlined, size: 16, color: colors.secondaryInk),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Official • $sourceLabel',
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
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Allow full access'),
        ),
      ],
    );
  }
}
