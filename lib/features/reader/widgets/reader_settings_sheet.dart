import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mangrin_theme.dart';
import '../models/reader_settings.dart';
import '../reader_controller.dart';

/// Frosted curved tabbed bottom sheet opened from the single vertical 3-dots
/// (`⋮`) button inside `ReaderScreen`, keeping the reading canvas uncluttered.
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

  @override
  Widget build(BuildContext context) {
    final colors = MangrinColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 24, 12, 12),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Material(
            color: colors.background.withValues(alpha: 0.94),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(28),
              side: BorderSide(
                color: colors.tertiary.withValues(alpha: 0.28),
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.78,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
                child: ListenableBuilder(
              listenable: widget.controller,
              builder: (context, _) {
                final ctrl = widget.controller;
                final s = ctrl.settings;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: colors.tertiary.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        for (final entry in const [
                          (0, 'Reading'),
                          (1, 'Display'),
                          (2, 'Controls'),
                        ])
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 3),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(999),
                                onTap: () => setState(() => _tab = entry.$1),
                                child: AnimatedContainer(
                                  duration: MangrinSpecs.fastAnim,
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 9),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: _tab == entry.$1
                                        ? colors.primary
                                        : colors.surfaceElevated,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    entry.$2,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: _tab == entry.$1
                                          ? Colors.white
                                          : colors.onBackground,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (ctrl.mediaId != null && ctrl.library != null)
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        activeThumbColor: colors.primary,
                        title: const Text(
                          'Per-series override',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        value: ctrl.hasSeriesOverride,
                        onChanged: ctrl.setUseSeriesOverride,
                      ),
                    const Divider(height: 12),
                    Flexible(
                      child: SingleChildScrollView(
                        child: switch (_tab) {
                          0 => _buildReadingTab(ctrl, s, colors),
                          1 => _buildDisplayTab(ctrl, s, colors),
                          _ => _buildControlsTab(ctrl, s, colors),
                        },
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

  Widget _sectionLabel(String text, MangrinColors colors) => Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 6),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: colors.tertiary,
          ),
        ),
      );

  Widget _chipRow<T>({
    required List<T> values,
    required T selected,
    required String Function(T) labelOf,
    required ValueChanged<T> onSelected,
    required MangrinColors colors,
  }) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: values.map((v) {
        final active = v == selected;
        return ChoiceChip(
          label: Text(labelOf(v), style: const TextStyle(fontSize: 12)),
          selected: active,
          selectedColor: colors.primary.withValues(alpha: 0.2),
          onSelected: (_) => onSelected(v),
        );
      }).toList(),
    );
  }

  Widget _buildReadingTab(
    ReaderController ctrl,
    ReaderSettings s,
    MangrinColors colors,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionLabel('Reading Mode', colors),
        _chipRow<ReaderMode>(
          values: ReaderMode.values,
          selected: s.mode,
          labelOf: (v) => v.label,
          onSelected: (v) => ctrl.updateSettings(s.copyWith(mode: v)),
          colors: colors,
        ),
        _sectionLabel('Dual-Page / Spread', colors),
        _chipRow<ReaderDualPageMode>(
          values: ReaderDualPageMode.values,
          selected: s.dualPageMode,
          labelOf: (v) => v.label,
          onSelected: (v) => ctrl.updateSettings(s.copyWith(dualPageMode: v)),
          colors: colors,
        ),
        _sectionLabel('Auto-Scroll (${s.autoScrollSpeed.round()} px/s)', colors),
        Slider(
          value: s.autoScrollSpeed,
          min: 0,
          max: 240,
          divisions: 24,
          activeColor: colors.primary,
          onChanged: (v) => ctrl.updateSettings(s.copyWith(autoScrollSpeed: v)),
        ),
        _sectionLabel('Preload Pages (${s.preloadPages})', colors),
        Slider(
          value: s.preloadPages.toDouble(),
          min: 0,
          max: 12,
          divisions: 12,
          activeColor: colors.secondary,
          onChanged: (v) =>
              ctrl.updateSettings(s.copyWith(preloadPages: v.round())),
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Auto-Webtoon Detection'),
          value: s.autoWebtoonDetection,
          onChanged: (v) =>
              ctrl.updateSettings(s.copyWith(autoWebtoonDetection: v)),
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Split Wide Pages'),
          value: s.splitWidePages,
          onChanged: (v) => ctrl.updateSettings(s.copyWith(splitWidePages: v)),
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Invert Split Placement'),
          value: s.invertSplitPlacement,
          onChanged: (v) =>
              ctrl.updateSettings(s.copyWith(invertSplitPlacement: v)),
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Rotate Wide Pages'),
          value: s.rotateWidePages,
          onChanged: (v) => ctrl.updateSettings(s.copyWith(rotateWidePages: v)),
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Skip Read Chapters'),
          value: s.skipReadChapters,
          onChanged: (v) =>
              ctrl.updateSettings(s.copyWith(skipReadChapters: v)),
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Always Show Chapter Transition'),
          value: s.alwaysShowTransition,
          onChanged: (v) =>
              ctrl.updateSettings(s.copyWith(alwaysShowTransition: v)),
        ),
      ],
    );
  }

  Widget _buildDisplayTab(
    ReaderController ctrl,
    ReaderSettings s,
    MangrinColors colors,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionLabel('Image Scaling', colors),
        _chipRow<ReaderFitMode>(
          values: ReaderFitMode.values,
          selected: s.fitMode,
          labelOf: (v) => v.label,
          onSelected: (v) => ctrl.updateSettings(s.copyWith(fitMode: v)),
          colors: colors,
        ),
        _sectionLabel('Background', colors),
        _chipRow<ReaderBackground>(
          values: ReaderBackground.values,
          selected: s.background,
          labelOf: (v) => v.label,
          onSelected: (v) => ctrl.updateSettings(s.copyWith(background: v)),
          colors: colors,
        ),
        _sectionLabel('Color Filter', colors),
        _chipRow<ReaderColorFilterPreset>(
          values: ReaderColorFilterPreset.values,
          selected: s.colorFilterPreset,
          labelOf: (v) => v.label,
          onSelected: (v) =>
              ctrl.updateSettings(s.copyWith(colorFilterPreset: v)),
          colors: colors,
        ),
        _sectionLabel(
          'Custom Dimming (${(-s.customBrightness * 100).round()}%)',
          colors,
        ),
        Slider(
          value: -s.customBrightness,
          min: 0,
          max: 0.8,
          activeColor: colors.primary,
          onChanged: (v) =>
              ctrl.updateSettings(s.copyWith(customBrightness: -v)),
        ),
        _sectionLabel(
          'Webtoon Side Padding (${(s.webtoonSidePadding * 100).round()}%)',
          colors,
        ),
        Slider(
          value: s.webtoonSidePadding,
          min: 0,
          max: 0.25,
          activeColor: colors.secondary,
          onChanged: (v) =>
              ctrl.updateSettings(s.copyWith(webtoonSidePadding: v)),
        ),
        _sectionLabel('Zoom Start Position', colors),
        _chipRow<ReaderZoomStart>(
          values: ReaderZoomStart.values,
          selected: s.zoomStart,
          labelOf: (v) => v.label,
          onSelected: (v) => ctrl.updateSettings(s.copyWith(zoomStart: v)),
          colors: colors,
        ),
        _sectionLabel('Double-Tap Zoom Speed', colors),
        _chipRow<ReaderZoomSpeed>(
          values: ReaderZoomSpeed.values,
          selected: s.doubleTapZoomSpeed,
          labelOf: (v) => v.label,
          onSelected: (v) =>
              ctrl.updateSettings(s.copyWith(doubleTapZoomSpeed: v)),
          colors: colors,
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Crop Borders'),
          value: s.cropBorders,
          onChanged: (v) => ctrl.updateSettings(s.copyWith(cropBorders: v)),
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Disable Zoom-Out in Webtoon'),
          value: s.disableWebtoonZoomOut,
          onChanged: (v) =>
              ctrl.updateSettings(s.copyWith(disableWebtoonZoomOut: v)),
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Auto Landscape Zoom'),
          value: s.autoLandscapeZoom,
          onChanged: (v) =>
              ctrl.updateSettings(s.copyWith(autoLandscapeZoom: v)),
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Page Transitions'),
          value: s.pageTransitions,
          onChanged: (v) => ctrl.updateSettings(s.copyWith(pageTransitions: v)),
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('E-Ink / Anti-Retention Flash'),
          value: s.einkFlashEnabled,
          onChanged: (v) =>
              ctrl.updateSettings(s.copyWith(einkFlashEnabled: v)),
        ),
        if (s.einkFlashEnabled) ...[
          _chipRow<ReaderFlashColor>(
            values: ReaderFlashColor.values,
            selected: s.einkFlashColor,
            labelOf: (v) => v.label,
            onSelected: (v) =>
                ctrl.updateSettings(s.copyWith(einkFlashColor: v)),
            colors: colors,
          ),
          _sectionLabel(
            'Flash every ${s.einkFlashInterval} page(s) • ${s.einkFlashDurationMs}ms',
            colors,
          ),
          Slider(
            value: s.einkFlashInterval.toDouble(),
            min: 1,
            max: 10,
            divisions: 9,
            onChanged: (v) =>
                ctrl.updateSettings(s.copyWith(einkFlashInterval: v.round())),
          ),
        ],
      ],
    );
  }

  Widget _buildControlsTab(
    ReaderController ctrl,
    ReaderSettings s,
    MangrinColors colors,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionLabel('Tap Zones', colors),
        _chipRow<ReaderTapZonePreset>(
          values: ReaderTapZonePreset.values,
          selected: s.tapZonePreset,
          labelOf: (v) => v.label,
          onSelected: (v) => ctrl.updateSettings(s.copyWith(tapZonePreset: v)),
          colors: colors,
        ),
        _sectionLabel('Invert Tap Zones', colors),
        _chipRow<ReaderTapZoneInvert>(
          values: ReaderTapZoneInvert.values,
          selected: s.tapZoneInvert,
          labelOf: (v) => v.label,
          onSelected: (v) => ctrl.updateSettings(s.copyWith(tapZoneInvert: v)),
          colors: colors,
        ),
        _sectionLabel('Orientation Lock', colors),
        _chipRow<ReaderOrientationLock>(
          values: ReaderOrientationLock.values,
          selected: s.orientationLock,
          labelOf: (v) => v.label,
          onSelected: (v) =>
              ctrl.updateSettings(s.copyWith(orientationLock: v)),
          colors: colors,
        ),
        _sectionLabel('Cutout / Notch', colors),
        _chipRow<String>(
          values: const ['default', 'shortEdges', 'never'],
          selected: s.cutoutMode,
          labelOf: (v) => switch (v) {
            'shortEdges' => 'Fill Notch',
            'never' => 'Hide',
            _ => 'Default',
          },
          onSelected: (v) => ctrl.updateSettings(s.copyWith(cutoutMode: v)),
          colors: colors,
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Show Tap-Zone Guide on Open'),
          value: s.showTapZoneOverlay,
          onChanged: (v) =>
              ctrl.updateSettings(s.copyWith(showTapZoneOverlay: v)),
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Keep Screen On'),
          value: s.keepScreenOn,
          onChanged: (v) => ctrl.updateSettings(s.copyWith(keepScreenOn: v)),
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Fullscreen Immersive'),
          value: s.fullscreen,
          onChanged: (v) => ctrl.updateSettings(s.copyWith(fullscreen: v)),
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Show Page Number'),
          value: s.showPageNumber,
          onChanged: (v) => ctrl.updateSettings(s.copyWith(showPageNumber: v)),
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Volume Keys Turn Pages'),
          value: s.volumeKeysEnabled,
          onChanged: (v) =>
              ctrl.updateSettings(s.copyWith(volumeKeysEnabled: v)),
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Invert Volume Keys'),
          value: s.invertVolumeKeys,
          onChanged: (v) =>
              ctrl.updateSettings(s.copyWith(invertVolumeKeys: v)),
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Long-Press Page Menu'),
          value: s.longPressPageMenu,
          onChanged: (v) =>
              ctrl.updateSettings(s.copyWith(longPressPageMenu: v)),
        ),
      ],
    );
  }
}
