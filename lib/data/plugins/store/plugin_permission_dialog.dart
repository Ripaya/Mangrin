import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../runtime/plugin_manifest.dart';

/// Displays a plugin's requested permissions in plain words before install or
/// when an update requests new permissions.
///
/// Never displays raw hashes, signatures, contact details, or review notes.
class PluginPermissionDialog extends StatelessWidget {
  const PluginPermissionDialog({
    super.key,
    required this.name,
    required this.version,
    required this.license,
    required this.sourceLabel,
    required this.isOfficial,
    required this.permissions,
    this.newlyAdded = const [],
    this.networkDomains = const [],
  });

  final String name;
  final String version;
  final String license;
  final String sourceLabel;
  final bool isOfficial;
  final List<PluginPermission> permissions;
  final List<PluginPermission> newlyAdded;
  final List<String> networkDomains;

  static Future<bool> requestApproval(
    BuildContext context, {
    required String name,
    required String version,
    required String license,
    required String sourceLabel,
    required bool isOfficial,
    required List<PluginPermission> permissions,
    List<PluginPermission> newlyAdded = const [],
    List<String> networkDomains = const [],
  }) async {
    final res = await showDialog<bool>(
      context: context,
      builder: (_) => PluginPermissionDialog(
        name: name,
        version: version,
        license: license,
        sourceLabel: sourceLabel,
        isOfficial: isOfficial,
        permissions: permissions,
        newlyAdded: newlyAdded,
        networkDomains: networkDomains,
      ),
    );
    return res == true;
  }

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final isUpdate = newlyAdded.isNotEmpty;
    return AlertDialog(
      title: Text(isUpdate ? 'New permissions needed' : 'Install $name'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                Chip(
                  label: Text(isOfficial ? 'Official' : 'Community'),
                  backgroundColor: isOfficial
                      ? colors.secondaryTint
                      : colors.surfaceControl,
                ),
                Chip(label: Text('v$version')),
                Chip(label: Text(license)),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              sourceLabel,
              style: TextStyle(fontSize: 12.5, color: colors.mutedInk),
            ),
            const SizedBox(height: 12),
            Text(
              isUpdate
                  ? 'This update requests new permissions:'
                  : 'This plugin asks for:',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: colors.onBackground,
              ),
            ),
            const SizedBox(height: 8),
            if (permissions.isEmpty)
              const Text('No special permissions required.')
            else
              for (final p in permissions) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        newlyAdded.contains(p)
                            ? Icons.fiber_new_rounded
                            : Icons.check_circle_outline_rounded,
                        size: 16,
                        color: p.officialOnly
                            ? colors.primaryInk
                            : colors.secondaryInk,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          p.description,
                          style: TextStyle(
                            fontSize: 13,
                            color: colors.onBackground,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            if (networkDomains.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Declared websites: ${networkDomains.join(', ')}',
                style: TextStyle(fontSize: 12, color: colors.mutedInk),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(isUpdate ? 'Approve & Update' : 'Approve & Install'),
        ),
      ],
    );
  }
}
