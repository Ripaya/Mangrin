import 'package:material_ui/material_ui.dart';

/// All supported reading directions / layouts.
enum ReaderMode {
  webtoonVertical('Webtoon'),
  continuousVerticalGaps('Vertical (Gaps)'),
  continuousHorizontal('Horizontal'),
  pagedRightToLeft('RTL'),
  pagedLeftToRight('LTR'),
  pagedVertical('Paged Vertical');

  const ReaderMode(this.label);
  final String label;

  bool get isContinuous =>
      this == ReaderMode.webtoonVertical ||
      this == ReaderMode.continuousVerticalGaps ||
      this == ReaderMode.continuousHorizontal;

  bool get isHorizontal =>
      this == ReaderMode.pagedLeftToRight ||
      this == ReaderMode.pagedRightToLeft ||
      this == ReaderMode.continuousHorizontal;

  bool get isRtl => this == ReaderMode.pagedRightToLeft;

  static ReaderMode fromKey(String? key) {
    for (final mode in ReaderMode.values) {
      if (mode.name == key) return mode;
    }
    return ReaderMode.webtoonVertical;
  }
}

/// Image scaling strategies inside the reader canvas.
enum ReaderFitMode {
  fitWidth('Fit Width'),
  fitHeight('Fit Height'),
  fitContain('Fit Screen'),
  originalSize('Original'),
  smartFit('Smart Fit'),
  stretch('Stretch');

  const ReaderFitMode(this.label);
  final String label;

  BoxFit get boxFit => switch (this) {
        ReaderFitMode.fitWidth => BoxFit.fitWidth,
        ReaderFitMode.fitHeight => BoxFit.fitHeight,
        ReaderFitMode.fitContain => BoxFit.contain,
        ReaderFitMode.originalSize => BoxFit.none,
        ReaderFitMode.smartFit => BoxFit.contain,
        ReaderFitMode.stretch => BoxFit.fill,
      };

  static ReaderFitMode fromKey(String? key) {
    for (final mode in ReaderFitMode.values) {
      if (mode.name == key) return mode;
    }
    return ReaderFitMode.fitWidth;
  }
}

enum ReaderBackground {
  black('Black', Color(0xFF000000)),
  darkGray('Gray', Color(0xFF1F1F1E)),
  white('White', Color(0xFFFFFFFF)),
  auto('Auto', null);

  const ReaderBackground(this.label, this.color);
  final String label;
  final Color? color;

  Color resolve(Brightness brightness) =>
      color ?? (brightness == Brightness.dark ? Colors.black : Colors.white);

  static ReaderBackground fromKey(String? key) =>
      ReaderBackground.values.firstWhere(
        (v) => v.name == key,
        orElse: () => ReaderBackground.black,
      );
}

enum ReaderTapZonePreset {
  defaultZone('Default'),
  lShaped('L-Shaped'),
  kindle('Kindle'),
  edge('Edge'),
  rightAndLeft('Right & Left'),
  off('Off');

  const ReaderTapZonePreset(this.label);
  final String label;

  static ReaderTapZonePreset fromKey(String? key) =>
      ReaderTapZonePreset.values.firstWhere(
        (v) => v.name == key,
        orElse: () => ReaderTapZonePreset.defaultZone,
      );
}

enum ReaderTapZoneInvert {
  none('None'),
  horizontal('Horizontal'),
  vertical('Vertical'),
  both('Both');

  const ReaderTapZoneInvert(this.label);
  final String label;

  static ReaderTapZoneInvert fromKey(String? key) =>
      ReaderTapZoneInvert.values.firstWhere(
        (v) => v.name == key,
        orElse: () => ReaderTapZoneInvert.none,
      );
}

enum ReaderZoomSpeed {
  none('None', Duration.zero),
  fast('Fast', Duration(milliseconds: 110)),
  normal('Normal', Duration(milliseconds: 220));

  const ReaderZoomSpeed(this.label, this.duration);
  final String label;
  final Duration duration;

  static ReaderZoomSpeed fromKey(String? key) =>
      ReaderZoomSpeed.values.firstWhere(
        (v) => v.name == key,
        orElse: () => ReaderZoomSpeed.normal,
      );
}

enum ReaderZoomStart {
  automatic('Auto'),
  left('Left'),
  right('Right'),
  center('Center');

  const ReaderZoomStart(this.label);
  final String label;

  static ReaderZoomStart fromKey(String? key) =>
      ReaderZoomStart.values.firstWhere(
        (v) => v.name == key,
        orElse: () => ReaderZoomStart.automatic,
      );
}

enum ReaderDualPageMode {
  single('Single'),
  double('Double'),
  auto('Auto');

  const ReaderDualPageMode(this.label);
  final String label;

  static ReaderDualPageMode fromKey(String? key) =>
      ReaderDualPageMode.values.firstWhere(
        (v) => v.name == key,
        orElse: () => ReaderDualPageMode.single,
      );
}

enum ReaderColorFilterPreset {
  none('None'),
  grayscale('Grayscale'),
  inverted('Invert'),
  sepia('Sepia'),
  warm('Warm'),
  custom('Custom');

  const ReaderColorFilterPreset(this.label);
  final String label;

  static ReaderColorFilterPreset fromKey(String? key) =>
      ReaderColorFilterPreset.values.firstWhere(
        (v) => v.name == key,
        orElse: () => ReaderColorFilterPreset.none,
      );
}

enum ReaderOrientationLock {
  free('Free'),
  portrait('Portrait'),
  landscape('Landscape');

  const ReaderOrientationLock(this.label);
  final String label;

  static ReaderOrientationLock fromKey(String? key) =>
      ReaderOrientationLock.values.firstWhere(
        (v) => v.name == key,
        orElse: () => ReaderOrientationLock.free,
      );
}

enum ReaderFlashColor {
  black('Black', Colors.black),
  white('White', Colors.white),
  whiteAndBlack('White & Black', Colors.white);

  const ReaderFlashColor(this.label, this.color);
  final String label;
  final Color color;

  static ReaderFlashColor fromKey(String? key) =>
      ReaderFlashColor.values.firstWhere(
        (v) => v.name == key,
        orElse: () => ReaderFlashColor.white,
      );
}

/// Configurable swipe action for a row in `ChaptersScreen`.
enum ChapterSwipeAction {
  disabled('Disabled'),
  toggleBookmark('Bookmark'),
  toggleRead('Mark Read/Unread'),
  download('Download');

  const ChapterSwipeAction(this.label);
  final String label;

  static ChapterSwipeAction fromKey(String? key) =>
      ChapterSwipeAction.values.firstWhere(
        (v) => v.name == key,
        orElse: () => ChapterSwipeAction.disabled,
      );
}

/// Display style for rows in `ChaptersScreen`.
enum ChapterDisplayMode {
  full('Full Title'),
  compact('Chapter Number');

  const ChapterDisplayMode(this.label);
  final String label;

  static ChapterDisplayMode fromKey(String? key) =>
      ChapterDisplayMode.values.firstWhere(
        (v) => v.name == key,
        orElse: () => ChapterDisplayMode.full,
      );
}

/// Complete typed reader configuration, usable both globally and per-series.
class ReaderSettings {
  const ReaderSettings({
    this.mode = ReaderMode.webtoonVertical,
    this.autoWebtoonDetection = false,
    this.fitMode = ReaderFitMode.fitWidth,
    this.dualPageMode = ReaderDualPageMode.single,
    this.splitWidePages = false,
    this.invertSplitPlacement = false,
    this.rotateWidePages = false,
    this.invertRotation = false,
    this.zoomStart = ReaderZoomStart.automatic,
    this.doubleTapZoomSpeed = ReaderZoomSpeed.normal,
    this.disableWebtoonZoomOut = true,
    this.navigateToPan = true,
    this.autoLandscapeZoom = false,
    this.cropBorders = false,
    this.webtoonSidePadding = 0.0,
    this.pageTransitions = true,
    this.background = ReaderBackground.black,
    this.customBrightness = 0.0,
    this.colorFilterPreset = ReaderColorFilterPreset.none,
    this.customTintArgb = 0x22FFD580,
    this.einkFlashEnabled = false,
    this.einkFlashDurationMs = 90,
    this.einkFlashInterval = 1,
    this.einkFlashColor = ReaderFlashColor.white,
    this.showPageNumber = true,
    this.keepScreenOn = true,
    this.fullscreen = true,
    this.cutoutMode = 'default',
    this.orientationLock = ReaderOrientationLock.free,
    this.tapZonePreset = ReaderTapZonePreset.defaultZone,
    this.tapZoneInvert = ReaderTapZoneInvert.none,
    this.showTapZoneOverlay = false,
    this.volumeKeysEnabled = false,
    this.invertVolumeKeys = false,
    this.longPressPageMenu = true,
    this.alwaysShowTransition = false,
    this.skipReadChapters = false,
    this.skipFilteredChapters = false,
    this.preloadPages = 4,
    this.autoScrollSpeed = 0.0,
    this.overscrollThreshold = 84.0,
  });

  final ReaderMode mode;
  final bool autoWebtoonDetection;
  final ReaderFitMode fitMode;
  final ReaderDualPageMode dualPageMode;
  final bool splitWidePages;
  final bool invertSplitPlacement;
  final bool rotateWidePages;
  final bool invertRotation;
  final ReaderZoomStart zoomStart;
  final ReaderZoomSpeed doubleTapZoomSpeed;
  final bool disableWebtoonZoomOut;
  final bool navigateToPan;
  final bool autoLandscapeZoom;
  final bool cropBorders;
  /// Horizontal side padding fraction (`0.0` to `0.25`) in webtoon modes.
  final double webtoonSidePadding;
  final bool pageTransitions;
  final ReaderBackground background;
  /// `-0.8` (dimmed) to `0.0` (normal).
  final double customBrightness;
  final ReaderColorFilterPreset colorFilterPreset;
  final int customTintArgb;
  final bool einkFlashEnabled;
  final int einkFlashDurationMs;
  final int einkFlashInterval;
  final ReaderFlashColor einkFlashColor;
  final bool showPageNumber;
  final bool keepScreenOn;
  final bool fullscreen;
  final String cutoutMode;
  final ReaderOrientationLock orientationLock;
  final ReaderTapZonePreset tapZonePreset;
  final ReaderTapZoneInvert tapZoneInvert;
  final bool showTapZoneOverlay;
  final bool volumeKeysEnabled;
  final bool invertVolumeKeys;
  final bool longPressPageMenu;
  final bool alwaysShowTransition;
  final bool skipReadChapters;
  final bool skipFilteredChapters;
  final int preloadPages;
  /// Pixels per second (`0` = off).
  final double autoScrollSpeed;
  final double overscrollThreshold;

  ReaderSettings copyWith({
    ReaderMode? mode,
    bool? autoWebtoonDetection,
    ReaderFitMode? fitMode,
    ReaderDualPageMode? dualPageMode,
    bool? splitWidePages,
    bool? invertSplitPlacement,
    bool? rotateWidePages,
    bool? invertRotation,
    ReaderZoomStart? zoomStart,
    ReaderZoomSpeed? doubleTapZoomSpeed,
    bool? disableWebtoonZoomOut,
    bool? navigateToPan,
    bool? autoLandscapeZoom,
    bool? cropBorders,
    double? webtoonSidePadding,
    bool? pageTransitions,
    ReaderBackground? background,
    double? customBrightness,
    ReaderColorFilterPreset? colorFilterPreset,
    int? customTintArgb,
    bool? einkFlashEnabled,
    int? einkFlashDurationMs,
    int? einkFlashInterval,
    ReaderFlashColor? einkFlashColor,
    bool? showPageNumber,
    bool? keepScreenOn,
    bool? fullscreen,
    String? cutoutMode,
    ReaderOrientationLock? orientationLock,
    ReaderTapZonePreset? tapZonePreset,
    ReaderTapZoneInvert? tapZoneInvert,
    bool? showTapZoneOverlay,
    bool? volumeKeysEnabled,
    bool? invertVolumeKeys,
    bool? longPressPageMenu,
    bool? alwaysShowTransition,
    bool? skipReadChapters,
    bool? skipFilteredChapters,
    int? preloadPages,
    double? autoScrollSpeed,
    double? overscrollThreshold,
  }) {
    return ReaderSettings(
      mode: mode ?? this.mode,
      autoWebtoonDetection: autoWebtoonDetection ?? this.autoWebtoonDetection,
      fitMode: fitMode ?? this.fitMode,
      dualPageMode: dualPageMode ?? this.dualPageMode,
      splitWidePages: splitWidePages ?? this.splitWidePages,
      invertSplitPlacement: invertSplitPlacement ?? this.invertSplitPlacement,
      rotateWidePages: rotateWidePages ?? this.rotateWidePages,
      invertRotation: invertRotation ?? this.invertRotation,
      zoomStart: zoomStart ?? this.zoomStart,
      doubleTapZoomSpeed: doubleTapZoomSpeed ?? this.doubleTapZoomSpeed,
      disableWebtoonZoomOut:
          disableWebtoonZoomOut ?? this.disableWebtoonZoomOut,
      navigateToPan: navigateToPan ?? this.navigateToPan,
      autoLandscapeZoom: autoLandscapeZoom ?? this.autoLandscapeZoom,
      cropBorders: cropBorders ?? this.cropBorders,
      webtoonSidePadding:
          (webtoonSidePadding ?? this.webtoonSidePadding).clamp(0.0, 0.25),
      pageTransitions: pageTransitions ?? this.pageTransitions,
      background: background ?? this.background,
      customBrightness:
          (customBrightness ?? this.customBrightness).clamp(-0.8, 0.0),
      colorFilterPreset: colorFilterPreset ?? this.colorFilterPreset,
      customTintArgb: customTintArgb ?? this.customTintArgb,
      einkFlashEnabled: einkFlashEnabled ?? this.einkFlashEnabled,
      einkFlashDurationMs:
          (einkFlashDurationMs ?? this.einkFlashDurationMs).clamp(40, 400),
      einkFlashInterval:
          (einkFlashInterval ?? this.einkFlashInterval).clamp(1, 20),
      einkFlashColor: einkFlashColor ?? this.einkFlashColor,
      showPageNumber: showPageNumber ?? this.showPageNumber,
      keepScreenOn: keepScreenOn ?? this.keepScreenOn,
      fullscreen: fullscreen ?? this.fullscreen,
      cutoutMode: cutoutMode ?? this.cutoutMode,
      orientationLock: orientationLock ?? this.orientationLock,
      tapZonePreset: tapZonePreset ?? this.tapZonePreset,
      tapZoneInvert: tapZoneInvert ?? this.tapZoneInvert,
      showTapZoneOverlay: showTapZoneOverlay ?? this.showTapZoneOverlay,
      volumeKeysEnabled: volumeKeysEnabled ?? this.volumeKeysEnabled,
      invertVolumeKeys: invertVolumeKeys ?? this.invertVolumeKeys,
      longPressPageMenu: longPressPageMenu ?? this.longPressPageMenu,
      alwaysShowTransition: alwaysShowTransition ?? this.alwaysShowTransition,
      skipReadChapters: skipReadChapters ?? this.skipReadChapters,
      skipFilteredChapters: skipFilteredChapters ?? this.skipFilteredChapters,
      preloadPages: (preloadPages ?? this.preloadPages).clamp(0, 12),
      autoScrollSpeed:
          (autoScrollSpeed ?? this.autoScrollSpeed).clamp(0.0, 320.0),
      overscrollThreshold:
          (overscrollThreshold ?? this.overscrollThreshold).clamp(56.0, 160.0),
    );
  }

  Map<String, dynamic> toJson() => {
        'mode': mode.name,
        'autoWebtoonDetection': autoWebtoonDetection,
        'fitMode': fitMode.name,
        'dualPageMode': dualPageMode.name,
        'splitWidePages': splitWidePages,
        'invertSplitPlacement': invertSplitPlacement,
        'rotateWidePages': rotateWidePages,
        'invertRotation': invertRotation,
        'zoomStart': zoomStart.name,
        'doubleTapZoomSpeed': doubleTapZoomSpeed.name,
        'disableWebtoonZoomOut': disableWebtoonZoomOut,
        'navigateToPan': navigateToPan,
        'autoLandscapeZoom': autoLandscapeZoom,
        'cropBorders': cropBorders,
        'webtoonSidePadding': webtoonSidePadding,
        'pageTransitions': pageTransitions,
        'background': background.name,
        'customBrightness': customBrightness,
        'colorFilterPreset': colorFilterPreset.name,
        'customTintArgb': customTintArgb,
        'einkFlashEnabled': einkFlashEnabled,
        'einkFlashDurationMs': einkFlashDurationMs,
        'einkFlashInterval': einkFlashInterval,
        'einkFlashColor': einkFlashColor.name,
        'showPageNumber': showPageNumber,
        'keepScreenOn': keepScreenOn,
        'fullscreen': fullscreen,
        'cutoutMode': cutoutMode,
        'orientationLock': orientationLock.name,
        'tapZonePreset': tapZonePreset.name,
        'tapZoneInvert': tapZoneInvert.name,
        'showTapZoneOverlay': showTapZoneOverlay,
        'volumeKeysEnabled': volumeKeysEnabled,
        'invertVolumeKeys': invertVolumeKeys,
        'longPressPageMenu': longPressPageMenu,
        'alwaysShowTransition': alwaysShowTransition,
        'skipReadChapters': skipReadChapters,
        'skipFilteredChapters': skipFilteredChapters,
        'preloadPages': preloadPages,
        'autoScrollSpeed': autoScrollSpeed,
        'overscrollThreshold': overscrollThreshold,
      };

  factory ReaderSettings.fromJson(
    Map<String, dynamic>? json, {
    ReaderSettings fallback = const ReaderSettings(),
  }) {
    if (json == null) return fallback;
    bool b(String k, bool d) => json[k] is bool ? json[k] as bool : d;
    double d(String k, double def) =>
        json[k] is num ? (json[k] as num).toDouble() : def;
    int i(String k, int def) => json[k] is num ? (json[k] as num).toInt() : def;
    String s(String k, String def) => json[k] is String ? json[k] as String : def;

    return ReaderSettings(
      mode: json['mode'] is String
          ? ReaderMode.fromKey(json['mode'] as String)
          : fallback.mode,
      autoWebtoonDetection:
          b('autoWebtoonDetection', fallback.autoWebtoonDetection),
      fitMode: json['fitMode'] is String
          ? ReaderFitMode.fromKey(json['fitMode'] as String)
          : fallback.fitMode,
      dualPageMode: json['dualPageMode'] is String
          ? ReaderDualPageMode.fromKey(json['dualPageMode'] as String)
          : fallback.dualPageMode,
      splitWidePages: b('splitWidePages', fallback.splitWidePages),
      invertSplitPlacement:
          b('invertSplitPlacement', fallback.invertSplitPlacement),
      rotateWidePages: b('rotateWidePages', fallback.rotateWidePages),
      invertRotation: b('invertRotation', fallback.invertRotation),
      zoomStart: json['zoomStart'] is String
          ? ReaderZoomStart.fromKey(json['zoomStart'] as String)
          : fallback.zoomStart,
      doubleTapZoomSpeed: json['doubleTapZoomSpeed'] is String
          ? ReaderZoomSpeed.fromKey(json['doubleTapZoomSpeed'] as String)
          : fallback.doubleTapZoomSpeed,
      disableWebtoonZoomOut:
          b('disableWebtoonZoomOut', fallback.disableWebtoonZoomOut),
      navigateToPan: b('navigateToPan', fallback.navigateToPan),
      autoLandscapeZoom: b('autoLandscapeZoom', fallback.autoLandscapeZoom),
      cropBorders: b('cropBorders', fallback.cropBorders),
      webtoonSidePadding:
          d('webtoonSidePadding', fallback.webtoonSidePadding).clamp(0.0, 0.25),
      pageTransitions: b('pageTransitions', fallback.pageTransitions),
      background: json['background'] is String
          ? ReaderBackground.fromKey(json['background'] as String)
          : fallback.background,
      customBrightness:
          d('customBrightness', fallback.customBrightness).clamp(-0.8, 0.0),
      colorFilterPreset: json['colorFilterPreset'] is String
          ? ReaderColorFilterPreset.fromKey(json['colorFilterPreset'] as String)
          : fallback.colorFilterPreset,
      customTintArgb: i('customTintArgb', fallback.customTintArgb),
      einkFlashEnabled: b('einkFlashEnabled', fallback.einkFlashEnabled),
      einkFlashDurationMs:
          i('einkFlashDurationMs', fallback.einkFlashDurationMs).clamp(40, 400),
      einkFlashInterval:
          i('einkFlashInterval', fallback.einkFlashInterval).clamp(1, 20),
      einkFlashColor: json['einkFlashColor'] is String
          ? ReaderFlashColor.fromKey(json['einkFlashColor'] as String)
          : fallback.einkFlashColor,
      showPageNumber: b('showPageNumber', fallback.showPageNumber),
      keepScreenOn: b('keepScreenOn', fallback.keepScreenOn),
      fullscreen: b('fullscreen', fallback.fullscreen),
      cutoutMode: s('cutoutMode', fallback.cutoutMode),
      orientationLock: json['orientationLock'] is String
          ? ReaderOrientationLock.fromKey(json['orientationLock'] as String)
          : fallback.orientationLock,
      tapZonePreset: json['tapZonePreset'] is String
          ? ReaderTapZonePreset.fromKey(json['tapZonePreset'] as String)
          : fallback.tapZonePreset,
      tapZoneInvert: json['tapZoneInvert'] is String
          ? ReaderTapZoneInvert.fromKey(json['tapZoneInvert'] as String)
          : fallback.tapZoneInvert,
      showTapZoneOverlay: b('showTapZoneOverlay', fallback.showTapZoneOverlay),
      volumeKeysEnabled: b('volumeKeysEnabled', fallback.volumeKeysEnabled),
      invertVolumeKeys: b('invertVolumeKeys', fallback.invertVolumeKeys),
      longPressPageMenu: b('longPressPageMenu', fallback.longPressPageMenu),
      alwaysShowTransition:
          b('alwaysShowTransition', fallback.alwaysShowTransition),
      skipReadChapters: b('skipReadChapters', fallback.skipReadChapters),
      skipFilteredChapters:
          b('skipFilteredChapters', fallback.skipFilteredChapters),
      preloadPages: i('preloadPages', fallback.preloadPages).clamp(0, 12),
      autoScrollSpeed:
          d('autoScrollSpeed', fallback.autoScrollSpeed).clamp(0.0, 320.0),
      overscrollThreshold:
          d('overscrollThreshold', fallback.overscrollThreshold)
              .clamp(56.0, 160.0),
    );
  }
}
