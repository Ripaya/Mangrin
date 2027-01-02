import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';

/// Declarative UI item contributed by a plugin into an [Extendable] slot.
///
/// The core always renders the widget using Mangrin's design system so plugins
/// cannot draw arbitrary overlays over protected areas.
@immutable
class PluginSlotContribution {
  const PluginSlotContribution({
    required this.pluginId,
    required this.slotId,
    required this.itemId,
    required this.kind,
    required this.label,
    this.subtitle,
    this.badge,
    this.actionId,
    this.order = 0,
  });

  final String pluginId;
  final String slotId;
  final String itemId;
  /// Supported kinds: `'button'`, `'card'`, `'badge'`, `'section'`.
  final String kind;
  final String label;
  final String? subtitle;
  final String? badge;
  final String? actionId;
  final int order;

  static PluginSlotContribution? fromMap({
    required String pluginId,
    required String slotId,
    required Map<String, dynamic> map,
  }) {
    final itemId = map['id']?.toString().trim() ?? '';
    final kind = map['kind']?.toString().trim().toLowerCase() ?? 'card';
    final label = map['label']?.toString().trim() ?? '';
    if (itemId.isEmpty || label.isEmpty) return null;
    if (!const {'button', 'card', 'badge', 'section'}.contains(kind)) {
      return null;
    }
    return PluginSlotContribution(
      pluginId: pluginId,
      slotId: slotId,
      itemId: itemId,
      kind: kind,
      label: label,
      subtitle: map['subtitle']?.toString(),
      badge: map['badge']?.toString(),
      actionId: map['actionId']?.toString(),
      order: map['order'] is num ? (map['order'] as num).toInt() : 0,
    );
  }
}

/// Core-owned registry of declarative plugin UI contributions.
///
/// Protected areas (permission prompts, basic plugin list, safe mode,
/// signature checks, permission enforcement) never expose [Extendable] slots.
class ExtendableSlotRegistry extends ChangeNotifier {
  ExtendableSlotRegistry();

  static final ExtendableSlotRegistry shared = ExtendableSlotRegistry();

  final Map<String, List<PluginSlotContribution>> _bySlot = {};
  final Map<String, Future<void> Function(String actionId)> _actionHandlers = {};

  static const Set<String> protectedPrefixes = {
    'protected.',
    'security.',
    'safemode.',
    'permissions.',
  };

  static bool isProtectedSlot(String slotId) {
    final lower = slotId.trim().toLowerCase();
    return protectedPrefixes.any(lower.startsWith);
  }

  List<PluginSlotContribution> itemsFor(String slotId) {
    if (isProtectedSlot(slotId)) return const [];
    final list = _bySlot[slotId];
    if (list == null || list.isEmpty) return const [];
    final copy = List<PluginSlotContribution>.from(list)
      ..sort((a, b) => a.order.compareTo(b.order));
    return List.unmodifiable(copy);
  }

  bool register({
    required PluginSlotContribution contribution,
    Future<void> Function(String actionId)? onAction,
  }) {
    if (isProtectedSlot(contribution.slotId)) return false;
    final list = _bySlot.putIfAbsent(contribution.slotId, () => []);
    list.removeWhere(
      (c) =>
          c.pluginId == contribution.pluginId &&
          c.itemId == contribution.itemId,
    );
    list.add(contribution);
    if (onAction != null && contribution.actionId != null) {
      _actionHandlers['${contribution.pluginId}:${contribution.actionId}'] =
          onAction;
    }
    notifyListeners();
    return true;
  }

  void clearForPlugin(String pluginId) {
    var changed = false;
    for (final entry in _bySlot.entries) {
      final before = entry.value.length;
      entry.value.removeWhere((c) => c.pluginId == pluginId);
      if (entry.value.length != before) changed = true;
    }
    _actionHandlers.removeWhere((key, _) => key.startsWith('$pluginId:'));
    if (changed) notifyListeners();
  }

  void clearAll() {
    if (_bySlot.isEmpty && _actionHandlers.isEmpty) return;
    _bySlot.clear();
    _actionHandlers.clear();
    notifyListeners();
  }

  Future<void> triggerAction(PluginSlotContribution item) async {
    final actionId = item.actionId;
    if (actionId == null || actionId.isEmpty) return;
    final handler = _actionHandlers['${item.pluginId}:$actionId'];
    if (handler != null) {
      await handler(actionId);
    }
  }
}

/// Marks a core UI location where plugins with the matching UI permission may
/// contribute declarative elements drawn by the core.
class Extendable extends StatelessWidget {
  const Extendable({
    super.key,
    required this.id,
    this.registry,
    this.child,
    this.padding = EdgeInsets.zero,
  });

  final String id;
  final ExtendableSlotRegistry? registry;
  final Widget? child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final reg = registry ?? ExtendableSlotRegistry.shared;
    final colors = MangrinColors.of(context);
    return ListenableBuilder(
      listenable: reg,
      builder: (context, _) {
        final items = reg.itemsFor(id);
        if (items.isEmpty) {
          return child ?? const SizedBox.shrink();
        }
        return Padding(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ?child,
              for (final item in items) ...[
                const SizedBox(height: 8),
                _renderContribution(context, colors, reg, item),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _renderContribution(
    BuildContext context,
    MangrinColors colors,
    ExtendableSlotRegistry reg,
    PluginSlotContribution item,
  ) {
    switch (item.kind) {
      case 'button':
        return FilledButton.tonal(
          onPressed: item.actionId == null
              ? null
              : () => reg.triggerAction(item),
          child: Text(item.label),
        );
      case 'badge':
        return Align(
          alignment: Alignment.centerLeft,
          child: Chip(
            label: Text(item.label),
            backgroundColor: colors.surfaceControl,
          ),
        );
      default:
        return Material(
          color: colors.surfaceElevated,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: item.actionId == null
                ? null
                : () => reg.triggerAction(item),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.label,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: colors.onBackground,
                          ),
                        ),
                        if (item.subtitle != null &&
                            item.subtitle!.trim().isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            item.subtitle!,
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.mutedInk,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (item.badge != null && item.badge!.trim().isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surfaceControl,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        item.badge!,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: colors.onBackground,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
    }
  }
}
