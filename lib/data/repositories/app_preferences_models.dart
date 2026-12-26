part of 'app_preferences_repository.dart';

/// User-selected categories for selective `.mgb` backup or restore.
class BackupSelection {
  const BackupSelection({
    this.includeProfile = true,
    this.includeStack = true,
    this.includeSettings = true,
    this.includeCredentials = true,
  });

  final bool includeProfile;
  final bool includeStack;
  final bool includeSettings;
  final bool includeCredentials;

  bool get isEmpty =>
      !includeProfile && !includeStack && !includeSettings && !includeCredentials;
}

/// Preferred presentation layout for unstyled content collections.
enum ContentViewLayout {
  list('List'),
  cards('Cards'),
  grid('Grid'),
  compactGrid('Compact Grid'),
  coverOnlyGrid('Cover Grid');

  const ContentViewLayout(this.label);
  final String label;

  bool get isGrid =>
      this == ContentViewLayout.grid ||
      this == ContentViewLayout.compactGrid ||
      this == ContentViewLayout.coverOnlyGrid;

  static ContentViewLayout fromKey(String? key) {
    return ContentViewLayout.values.firstWhere(
      (v) => v.name == key,
      orElse: () => ContentViewLayout.list,
    );
  }
}

enum MahomiSourceMode {
  auto('Auto'),
  manual('Manual');

  const MahomiSourceMode(this.label);
  final String label;

  static MahomiSourceMode fromKey(String? key) {
    return MahomiSourceMode.values.firstWhere(
      (v) => v.name == key,
      orElse: () => MahomiSourceMode.auto,
    );
  }
}

enum AutoDeleteReadMode {
  off('Off'),
  onRead('On Finish'),
  afterTwo('2 Chapters Back'),
  afterFive('5 Chapters Back');

  const AutoDeleteReadMode(this.label);
  final String label;

  static AutoDeleteReadMode fromKey(String? key) =>
      AutoDeleteReadMode.values.firstWhere(
        (v) => v.name == key,
        orElse: () => AutoDeleteReadMode.off,
      );
}

/// Cadence for automatic Mahomi chapter-release checks while Mangrin is active.
enum ChapterCheckFrequency {
  every30Minutes('Every 30 minutes', Duration(minutes: 30)),
  hourly('Every hour', Duration(hours: 1)),
  every3Hours('Every 3 hours', Duration(hours: 3)),
  every6Hours('Every 6 hours', Duration(hours: 6)),
  every12Hours('Every 12 hours', Duration(hours: 12)),
  daily('Every 24 hours', Duration(hours: 24));

  const ChapterCheckFrequency(this.label, this.interval);

  final String label;
  final Duration interval;

  static ChapterCheckFrequency fromKey(String? key) {
    return ChapterCheckFrequency.values.firstWhere(
      (v) => v.name == key,
      orElse: () => ChapterCheckFrequency.every6Hours,
    );
  }
}

/// Visual treatment of the app-wide background layer.
enum AppBackgroundMode {
  staticColor('Solid'),
  vibrantGlow('Glow'),
  banner('Banner');

  const AppBackgroundMode(this.label);
  final String label;

  static AppBackgroundMode fromKey(String? key) {
    return AppBackgroundMode.values.firstWhere(
      (v) => v.name == key,
      orElse: () => AppBackgroundMode.staticColor,
    );
  }
}

/// Parses `#RRGGBB`, `RRGGBB`, `#AARRGGBB`, `AARRGGBB`, or `#RGB` hex strings.
/// Returns `null` when [raw] is not a valid hex color.
Color? tryParseHexColor(String? raw) {
  if (raw == null) return null;
  var hex = raw.trim();
  if (hex.startsWith('#')) hex = hex.substring(1);
  if (!RegExp(r'^[0-9a-fA-F]+$').hasMatch(hex)) return null;
  if (hex.length == 3) {
    hex = hex.split('').map((c) => '$c$c').join();
  }
  if (hex.length == 6) {
    hex = 'FF$hex';
  }
  if (hex.length != 8) return null;
  final value = int.tryParse(hex, radix: 16);
  return value == null ? null : Color(value);
}

String normalizeHexColor(String raw) {
  final alphaRemoved = raw.trim().replaceFirst('#', '');
  final upper = alphaRemoved.toUpperCase();
  if (upper.length == 8 && upper.startsWith('FF')) {
    return '#${upper.substring(2)}';
  }
  return '#$upper';
}

enum TrackingMode {
  global('Global Tracking'),
  specific('Specific Tracking');

  const TrackingMode(this.label);
  final String label;

  static TrackingMode fromKey(String? key) {
    return TrackingMode.values.firstWhere(
      (v) => v.name == key,
      orElse: () => TrackingMode.global,
    );
  }
}

enum GlobalUpdateStrategy {
  autoHighest('Auto-Update (Highest)'),
  priority('Priority Update');

  const GlobalUpdateStrategy(this.label);
  final String label;

  static GlobalUpdateStrategy fromKey(String? key) {
    return GlobalUpdateStrategy.values.firstWhere(
      (v) => v.name == key,
      orElse: () => GlobalUpdateStrategy.autoHighest,
    );
  }
}

