import 'package:material_ui/material_ui.dart';

/// Inherited bridge allowing child screens (such as Content View) to redirect
/// to the Home tab search with specific AniList genres or tags pre-applied.
class MangrinShellScope extends InheritedWidget {
  const MangrinShellScope({
    super.key,
    required this.onOpenHomeFilter,
    required super.child,
  });

  final void Function({String? genre, String? tag}) onOpenHomeFilter;

  static MangrinShellScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<MangrinShellScope>();
  }

  @override
  bool updateShouldNotify(MangrinShellScope oldWidget) => false;
}
