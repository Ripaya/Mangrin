part of '../stack_tab_view.dart';

class _CategoryCapsuleChip extends StatelessWidget {
  const _CategoryCapsuleChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: AnimatedScale(
        scale: selected ? 1.0 : 0.95,
        duration: MangrinSpecs.fastAnim,
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: MangrinSpecs.normalAnim,
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            color: selected ? colors.onBackground : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(999),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Center(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: selected ? colors.background : colors.onSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OptionChip extends StatelessWidget {
  const _OptionChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MangrinSelectChip(
      label: label,
      selected: selected,
      onTap: onTap,
    );
  }
}
