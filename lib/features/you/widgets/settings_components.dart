part of '../settings_screen.dart';

class _CategoryHeader extends StatelessWidget {
  const _CategoryHeader({required this.title, required this.colors});
  final String title;
  final MangrinColors colors;

  @override
  Widget build(BuildContext context) {
    return MangrinSectionHeader(title: title, padding: EdgeInsets.zero);
  }
}

class _SettingCard extends StatelessWidget {
  const _SettingCard({required this.colors, required this.child});
  final MangrinColors colors;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MangrinSectionCard(child: child);
  }
}

class _SettingDropdownRow<T> extends StatelessWidget {
  const _SettingDropdownRow({
    required this.colors,
    required this.label,
    required this.value,
    required this.options,
    required this.labelOf,
    required this.onChanged,
  });

  final MangrinColors colors;
  final String label;
  final T value;
  final List<T> options;
  final String Function(T option) labelOf;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    final effectiveValue = options.contains(value) ? value : options.first;
    return Row(
      children: [
        Expanded(
          flex: 5,
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: colors.onBackground,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 5,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: colors.surfaceControl,
              borderRadius: BorderRadius.circular(999),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<T>(
                value: effectiveValue,
                isExpanded: true,
                isDense: true,
                dropdownColor: Theme.of(context).popupMenuTheme.color,
                borderRadius: BorderRadius.circular(18),
                icon: Icon(
                  Icons.expand_more_rounded,
                  size: 19,
                  color: colors.onBackground,
                ),
                selectedItemBuilder: (context) => options
                    .map(
                      (option) => Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          labelOf(option),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: colors.primaryInk,
                          ),
                        ),
                      ),
                    )
                    .toList(),
                items: options
                    .map(
                      (option) => DropdownMenuItem<T>(
                        value: option,
                        child: Text(
                          labelOf(option),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: option == effectiveValue
                                ? FontWeight.w800
                                : FontWeight.w700,
                            color: option == effectiveValue
                                ? colors.primaryInk
                                : colors.onBackground,
                          ),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: onChanged,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SegmentChip extends StatelessWidget {
  const _SegmentChip({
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
      expand: true,
    );
  }
}

class _ExplorationSliderControl extends StatelessWidget {
  const _ExplorationSliderControl({
    required this.colors,
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final MangrinColors colors;
  final double value;
  final bool enabled;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final clamped = value.clamp(0.2, 2.0);
    return Opacity(
      opacity: enabled ? 1.0 : 0.45,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Exploration',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: colors.onBackground,
                  ),
                ),
              ),
              Text(
                '${clamped.toStringAsFixed(1)}×',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: colors.primaryInk,
                ),
              ),
            ],
          ),
          Slider(
            key: const ValueKey('exploration_slider'),
            value: clamped,
            min: 0.2,
            max: 2.0,
            divisions: 18,
            onChanged: enabled ? onChanged : null,
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Safe',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: colors.mutedInk,
                ),
              ),
              Text(
                'Adventurous',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: colors.mutedInk,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MutedTagsControl extends StatelessWidget {
  const _MutedTagsControl({
    required this.colors,
    required this.controller,
    required this.mutedTags,
    required this.onAdd,
    required this.onRemove,
  });

  final MangrinColors colors;
  final TextEditingController controller;
  final List<String> mutedTags;
  final VoidCallback onAdd;
  final ValueChanged<String> onRemove;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Muted Tags',
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
            color: colors.onBackground,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('muted_tag_input'),
                controller: controller,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => onAdd(),
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: colors.onBackground,
                ),
                decoration: InputDecoration(
                  hintText: 'Add tag to mute',
                  hintStyle: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.mutedInk,
                  ),
                  isDense: true,
                  filled: true,
                  fillColor: colors.surfaceControl,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(999),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            MangrinPillButton(
              key: const ValueKey('muted_tag_add_btn'),
              label: 'Add',
              size: MangrinButtonSize.compact,
              tone: MangrinTone.secondary,
              onPressed: onAdd,
            ),
          ],
        ),
        if (mutedTags.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final tag in mutedTags)
                InputChip(
                  key: ValueKey('muted_tag_chip_$tag'),
                  label: Text(
                    tag,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: colors.onBackground,
                    ),
                  ),
                  backgroundColor: colors.surfaceControl,
                  deleteIconColor: colors.mutedInk,
                  side: BorderSide.none,
                  shape: const StadiumBorder(),
                  onDeleted: () => onRemove(tag),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
