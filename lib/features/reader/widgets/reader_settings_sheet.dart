import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../../shell/widgets/mangrin_controls.dart';
import '../models/reader_settings.dart';
import '../reader_controller.dart';

/// Frosted curved tabbed bottom sheet opened from the single vertical 3-dots
/// (`⋮`) button inside `ReaderScreen`. Every control here maps directly to a
/// live reader behavior; unimplemented flags remain preserved on the model for
/// backwards-compatible JSON deserialization only.
class ReaderSettingsSheet extends StatefulWidget {
  const ReaderSettingsSheet({super.key, required this.controller});

  final ReaderController controller;

  static Future<void> show(
    BuildContext context, {
    required ReaderController controller,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      useSafeArea: true,
      builder: (_) => ReaderSettingsSheet(controller: controller),
    );
  }

  @override
  State<ReaderSettingsSheet> createState() => _ReaderSettingsSheetState();
}

class _ReaderSettingsSheetState extends State<ReaderSettingsSheet> {
  int _tab = 0; // 0: Reading, 1: Display, 2: Controls

  static const ReaderSettings _defaults = ReaderSettings();
  static const List<ReaderFitMode> _visibleFitModes = [
    ReaderFitMode.fitWidth,
    ReaderFitMode.fitHeight,
    ReaderFitMode.fitContain,
    ReaderFitMode.originalSize,
    ReaderFitMode.stretch,
  ];
  static const List<({String label, int argb})> _customTints = [
    (label: 'Amber', argb: 0x22FFD580),
    (label: 'Peach', argb: 0x22FFB085),
    (label: 'Sage', argb: 0x22A8D5BA),
    (label: 'Sky', argb: 0x2290CAF9),
    (label: 'Lavender', argb: 0x22C5B4E3),
    (label: 'Rose', argb: 0x22F4A7B9),
  ];

  bool _isAtDefaults(ReaderSettings s) =>
      mapEquals(s.toJson(), _defaults.toJson());

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    final mq = MediaQuery.of(context);
    final maxHeight =
        (mq.size.height - mq.padding.top - mq.viewInsets.bottom - 48).clamp(
          260.0,
          mq.size.height * 0.84,
        );

    return Padding(
      padding: EdgeInsets.fromLTRB(12, 20, 12, 12 + mq.viewInsets.bottom),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(MangrinSpecs.sheetRadius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: Material(
            color: colors.background.withValues(alpha: 0.94),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(MangrinSpecs.sheetRadius),
              side: BorderSide(color: colors.borderSubtle),
            ),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxHeight),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
                child: ListenableBuilder(
                  listenable: widget.controller,
                  builder: (context, _) {
                    final ctrl = widget.controller;
                    final s = ctrl.settings;
                    final atDefaults = _isAtDefaults(s);

                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const MangrinSheetHandle(),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Reader Settings',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: colors.onBackground,
                                ),
                              ),
                            ),
                            if (ctrl.mediaId != null && ctrl.library != null)
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: MangrinBadge(
                                  label: ctrl.hasSeriesOverride
                                      ? 'Series'
                                      : 'Global',
                                  tone: ctrl.hasSeriesOverride
                                      ? MangrinTone.secondary
                                      : MangrinTone.neutral,
                                ),
                              ),
                            TextButton(
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                foregroundColor: colors.primaryInk,
                                disabledForegroundColor: colors.mutedInk
                                    .withValues(alpha: 0.5),
                              ),
                              onPressed: atDefaults
                                  ? null
                                  : () => ctrl.updateSettings(_defaults),
                              child: const Text(
                                'Reset',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                          ],
                        ),
                        if (ctrl.mediaId != null && ctrl.library != null) ...[
                          const SizedBox(height: 8),
                          MangrinSectionCard(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 4,
                            ),
                            child: SwitchListTile.adaptive(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              title: Text(
                                'Per-series override',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: colors.onBackground,
                                ),
                              ),
                              subtitle: Text(
                                ctrl.hasSeriesOverride
                                    ? 'Saved for this title only'
                                    : 'Uses your global reader defaults',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: colors.mutedInk,
                                ),
                              ),
                              value: ctrl.hasSeriesOverride,
                              onChanged: ctrl.setUseSeriesOverride,
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        MangrinSegmentGroup<int>(
                          options: const [0, 1, 2],
                          value: _tab,
                          labelOf: (idx) => switch (idx) {
                            0 => 'Reading',
                            1 => 'Display',
                            _ => 'Controls',
                          },
                          onChanged: (idx) => setState(() => _tab = idx),
                        ),
                        const SizedBox(height: 12),
                        Flexible(
                          child: SingleChildScrollView(
                            physics: const BouncingScrollPhysics(),
                            child: AnimatedSwitcher(
                              duration: MangrinSpecs.fastAnim,
                              switchInCurve: Curves.easeOutCubic,
                              switchOutCurve: Curves.easeInCubic,
                              child: KeyedSubtree(
                                key: ValueKey<int>(_tab),
                                child: switch (_tab) {
                                  0 => _buildReadingTab(ctrl, s, colors),
                                  1 => _buildDisplayTab(ctrl, s, colors),
                                  _ => _buildControlsTab(ctrl, s, colors),
                                },
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _groupLabel(String text, MangrinColors colors) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          color: colors.mutedInk,
        ),
      ),
    );
  }

  Widget _chipRow<T>({
    required List<T> values,
    required T selected,
    required String Function(T) labelOf,
    required ValueChanged<T> onSelected,
  }) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final v in values)
          MangrinSelectChip(
            label: labelOf(v),
            selected: v == selected,
            dense: true,
            onTap: () => onSelected(v),
          ),
      ],
    );
  }

  Widget _sliderRow({
    required BuildContext context,
    required MangrinColors colors,
    required String label,
    required String valueLabel,
    required double value,
    required double min,
    required double max,
    int? divisions,
    Color? activeColor,
    required ValueChanged<double> onChanged,
  }) {
    final tint = activeColor ?? colors.primary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: colors.onBackground,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              valueLabel,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: colors.mutedInk,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 4,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
            activeTrackColor: tint,
            inactiveTrackColor: colors.surfaceControl,
            thumbColor: tint,
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }

  Widget _switchRow({
    required String title,
    String? subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
    required MangrinColors colors,
  }) {
    return SwitchListTile.adaptive(
      contentPadding: EdgeInsets.zero,
      dense: true,
      visualDensity: VisualDensity.compact,
      title: Text(
        title,
        style: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w700,
          color: colors.onBackground,
        ),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: colors.mutedInk,
              ),
            ),
      value: value,
      onChanged: onChanged,
    );
  }

  Widget _buildReadingTab(
    ReaderController ctrl,
    ReaderSettings s,
    MangrinColors colors,
  ) {
    final isContinuous = s.mode.isContinuous;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const MangrinSectionHeader(title: 'Layout'),
        MangrinSectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _groupLabel('Reading Mode', colors),
              _chipRow<ReaderMode>(
                values: ReaderMode.values,
                selected: s.mode,
                labelOf: (v) => v.label,
                onSelected: (v) => ctrl.updateSettings(s.copyWith(mode: v)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const MangrinSectionHeader(title: 'Pacing & Loading'),
        MangrinSectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isContinuous) ...[
                _sliderRow(
                  context: context,
                  colors: colors,
                  label: 'Auto-Scroll',
                  valueLabel: s.autoScrollSpeed <= 0
                      ? 'Off'
                      : '${s.autoScrollSpeed.round()} px/s',
                  value: s.autoScrollSpeed,
                  min: 0,
                  max: 320,
                  divisions: 32,
                  onChanged: (v) =>
                      ctrl.updateSettings(s.copyWith(autoScrollSpeed: v)),
                ),
                const SizedBox(height: 4),
              ],
              _sliderRow(
                context: context,
                colors: colors,
                label: 'Preload Ahead',
                valueLabel: '${s.preloadPages} pg',
                value: s.preloadPages.toDouble(),
                min: 0,
                max: 12,
                divisions: 12,
                activeColor: colors.secondaryInk,
                onChanged: (v) =>
                    ctrl.updateSettings(s.copyWith(preloadPages: v.round())),
              ),
              const SizedBox(height: 4),
              _sliderRow(
                context: context,
                colors: colors,
                label: 'Overscroll Pull Distance',
                valueLabel: '${s.overscrollThreshold.round()} px',
                value: s.overscrollThreshold,
                min: 56,
                max: 160,
                divisions: 13,
                onChanged: (v) =>
                    ctrl.updateSettings(s.copyWith(overscrollThreshold: v)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const MangrinSectionHeader(title: 'Progression'),
        MangrinSectionCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Column(
            children: [
              _switchRow(
                title: 'Skip Read Chapters',
                subtitle: 'Jump past chapters already marked read',
                value: s.skipReadChapters,
                colors: colors,
                onChanged: (v) =>
                    ctrl.updateSettings(s.copyWith(skipReadChapters: v)),
              ),
              Divider(height: 1, color: colors.borderSubtle),
              _switchRow(
                title: 'Page Transitions',
                subtitle: 'Animate page and jump movements',
                value: s.pageTransitions,
                colors: colors,
                onChanged: (v) =>
                    ctrl.updateSettings(s.copyWith(pageTransitions: v)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDisplayTab(
    ReaderController ctrl,
    ReaderSettings s,
    MangrinColors colors,
  ) {
    final fitModes = s.fitMode == ReaderFitMode.smartFit
        ? [..._visibleFitModes, ReaderFitMode.smartFit]
        : _visibleFitModes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const MangrinSectionHeader(title: 'Canvas'),
        MangrinSectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _groupLabel('Image Scaling', colors),
              _chipRow<ReaderFitMode>(
                values: fitModes,
                selected: s.fitMode,
                labelOf: (v) => v.label,
                onSelected: (v) => ctrl.updateSettings(s.copyWith(fitMode: v)),
              ),
              const SizedBox(height: 12),
              _groupLabel('Background', colors),
              _chipRow<ReaderBackground>(
                values: ReaderBackground.values,
                selected: s.background,
                labelOf: (v) => v.label,
                onSelected: (v) =>
                    ctrl.updateSettings(s.copyWith(background: v)),
              ),
              const SizedBox(height: 12),
              _groupLabel('Double-Tap Zoom Speed', colors),
              _chipRow<ReaderZoomSpeed>(
                values: ReaderZoomSpeed.values,
                selected: s.doubleTapZoomSpeed,
                labelOf: (v) => v.label,
                onSelected: (v) =>
                    ctrl.updateSettings(s.copyWith(doubleTapZoomSpeed: v)),
              ),
              if (s.mode.isContinuous) ...[
                const SizedBox(height: 12),
                _sliderRow(
                  context: context,
                  colors: colors,
                  label: 'Side Padding',
                  valueLabel: '${(s.webtoonSidePadding * 100).round()}%',
                  value: s.webtoonSidePadding,
                  min: 0,
                  max: 0.25,
                  activeColor: colors.secondaryInk,
                  onChanged: (v) =>
                      ctrl.updateSettings(s.copyWith(webtoonSidePadding: v)),
                ),
                _switchRow(
                  title: 'Disable Zoom-Out',
                  subtitle: 'Keep scale at 100% or higher',
                  value: s.disableWebtoonZoomOut,
                  colors: colors,
                  onChanged: (v) =>
                      ctrl.updateSettings(s.copyWith(disableWebtoonZoomOut: v)),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        const MangrinSectionHeader(title: 'Tone & Filter'),
        MangrinSectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _groupLabel('Color Filter', colors),
              _chipRow<ReaderColorFilterPreset>(
                values: ReaderColorFilterPreset.values,
                selected: s.colorFilterPreset,
                labelOf: (v) => v.label,
                onSelected: (v) =>
                    ctrl.updateSettings(s.copyWith(colorFilterPreset: v)),
              ),
              if (s.colorFilterPreset == ReaderColorFilterPreset.custom) ...[
                const SizedBox(height: 10),
                _groupLabel('Custom Tint', colors),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final tint in _customTints)
                      _TintSwatch(
                        label: tint.label,
                        color: Color(tint.argb | 0xFF000000),
                        selected: s.customTintArgb == tint.argb,
                        onTap: () => ctrl.updateSettings(
                          s.copyWith(customTintArgb: tint.argb),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              _sliderRow(
                context: context,
                colors: colors,
                label: 'Dimming',
                valueLabel: '${(-s.customBrightness * 100).round()}%',
                value: -s.customBrightness,
                min: 0,
                max: 0.8,
                onChanged: (v) =>
                    ctrl.updateSettings(s.copyWith(customBrightness: -v)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const MangrinSectionHeader(title: 'E-Ink Flash'),
        MangrinSectionCard(
          padding: EdgeInsets.fromLTRB(
            16,
            6,
            16,
            s.einkFlashEnabled ? 14 : 6,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _switchRow(
                title: 'Anti-Retention Flash',
                subtitle: 'Briefly flash between turns on E-Ink screens',
                value: s.einkFlashEnabled,
                colors: colors,
                onChanged: (v) =>
                    ctrl.updateSettings(s.copyWith(einkFlashEnabled: v)),
              ),
              if (s.einkFlashEnabled) ...[
                const SizedBox(height: 8),
                _groupLabel('Flash Color', colors),
                _chipRow<ReaderFlashColor>(
                  values: ReaderFlashColor.values,
                  selected: s.einkFlashColor,
                  labelOf: (v) => v.label,
                  onSelected: (v) =>
                      ctrl.updateSettings(s.copyWith(einkFlashColor: v)),
                ),
                const SizedBox(height: 10),
                _sliderRow(
                  context: context,
                  colors: colors,
                  label: 'Flash Interval',
                  valueLabel: s.einkFlashInterval == 1
                      ? 'Every page'
                      : 'Every ${s.einkFlashInterval} pg',
                  value: s.einkFlashInterval.toDouble(),
                  min: 1,
                  max: 20,
                  divisions: 19,
                  onChanged: (v) => ctrl.updateSettings(
                    s.copyWith(einkFlashInterval: v.round()),
                  ),
                ),
                const SizedBox(height: 4),
                _sliderRow(
                  context: context,
                  colors: colors,
                  label: 'Flash Duration',
                  valueLabel: '${s.einkFlashDurationMs} ms',
                  value: s.einkFlashDurationMs.toDouble(),
                  min: 40,
                  max: 400,
                  divisions: 18,
                  activeColor: colors.secondaryInk,
                  onChanged: (v) => ctrl.updateSettings(
                    s.copyWith(einkFlashDurationMs: v.round()),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildControlsTab(
    ReaderController ctrl,
    ReaderSettings s,
    MangrinColors colors,
  ) {
    final tapZonesActive = s.tapZonePreset != ReaderTapZonePreset.off;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const MangrinSectionHeader(title: 'Touch & Tap Zones'),
        MangrinSectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _groupLabel('Tap Zones', colors),
              _chipRow<ReaderTapZonePreset>(
                values: ReaderTapZonePreset.values,
                selected: s.tapZonePreset,
                labelOf: (v) => v.label,
                onSelected: (v) =>
                    ctrl.updateSettings(s.copyWith(tapZonePreset: v)),
              ),
              if (tapZonesActive) ...[
                const SizedBox(height: 12),
                _groupLabel('Invert Tap Zones', colors),
                _chipRow<ReaderTapZoneInvert>(
                  values: ReaderTapZoneInvert.values,
                  selected: s.tapZoneInvert,
                  labelOf: (v) => v.label,
                  onSelected: (v) =>
                      ctrl.updateSettings(s.copyWith(tapZoneInvert: v)),
                ),
                const SizedBox(height: 8),
                _switchRow(
                  title: 'Show Tap-Zone Guide on Open',
                  value: s.showTapZoneOverlay,
                  colors: colors,
                  onChanged: (v) =>
                      ctrl.updateSettings(s.copyWith(showTapZoneOverlay: v)),
                ),
              ] else
                const SizedBox(height: 8),
              Divider(height: 1, color: colors.borderSubtle),
              _switchRow(
                title: 'Long-Press Page Menu',
                subtitle: 'Save, share, or set page as custom cover',
                value: s.longPressPageMenu,
                colors: colors,
                onChanged: (v) =>
                    ctrl.updateSettings(s.copyWith(longPressPageMenu: v)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const MangrinSectionHeader(title: 'Hardware & Display'),
        MangrinSectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _groupLabel('Orientation Lock', colors),
              _chipRow<ReaderOrientationLock>(
                values: ReaderOrientationLock.values,
                selected: s.orientationLock,
                labelOf: (v) => v.label,
                onSelected: (v) =>
                    ctrl.updateSettings(s.copyWith(orientationLock: v)),
              ),
              const SizedBox(height: 12),
              _groupLabel('Cutout / Notch', colors),
              _chipRow<String>(
                values: const ['default', 'shortEdges', 'never'],
                selected: s.cutoutMode,
                labelOf: (v) => switch (v) {
                  'shortEdges' => 'Fill Notch',
                  'never' => 'Hide',
                  _ => 'Default',
                },
                onSelected: (v) =>
                    ctrl.updateSettings(s.copyWith(cutoutMode: v)),
              ),
              const SizedBox(height: 8),
              Divider(height: 1, color: colors.borderSubtle),
              _switchRow(
                title: 'Volume Keys Turn Pages',
                value: s.volumeKeysEnabled,
                colors: colors,
                onChanged: (v) =>
                    ctrl.updateSettings(s.copyWith(volumeKeysEnabled: v)),
              ),
              if (s.volumeKeysEnabled) ...[
                Divider(height: 1, color: colors.borderSubtle),
                _switchRow(
                  title: 'Invert Volume Keys',
                  value: s.invertVolumeKeys,
                  colors: colors,
                  onChanged: (v) =>
                      ctrl.updateSettings(s.copyWith(invertVolumeKeys: v)),
                ),
              ],
              Divider(height: 1, color: colors.borderSubtle),
              _switchRow(
                title: 'Keep Screen On',
                value: s.keepScreenOn,
                colors: colors,
                onChanged: (v) =>
                    ctrl.updateSettings(s.copyWith(keepScreenOn: v)),
              ),
              Divider(height: 1, color: colors.borderSubtle),
              _switchRow(
                title: 'Fullscreen Immersive',
                value: s.fullscreen,
                colors: colors,
                onChanged: (v) =>
                    ctrl.updateSettings(s.copyWith(fullscreen: v)),
              ),
              Divider(height: 1, color: colors.borderSubtle),
              _switchRow(
                title: 'Show Page Number',
                value: s.showPageNumber,
                colors: colors,
                onChanged: (v) =>
                    ctrl.updateSettings(s.copyWith(showPageNumber: v)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TintSwatch extends StatelessWidget {
  const _TintSwatch({
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return Tooltip(
      message: label,
      child: Material(
        color: colors.surfaceControl,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(999),
          side: BorderSide(
            color: selected ? colors.primary : colors.borderSubtle,
            width: selected ? 1.8 : 1.0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 5, 10, 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: colors.onBackground.withValues(alpha: 0.2),
                      width: 0.7,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: selected ? colors.primaryInk : colors.onBackground,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
