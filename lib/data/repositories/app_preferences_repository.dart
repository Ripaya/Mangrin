import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/mangrin_theme.dart';
import '../../features/reader/models/reader_settings.dart';
import '../models/media_format.dart';
import '../models/reading_status.dart';
import '../models/tracked_entry.dart';
import '../services/anilist_auth_service.dart';
import '../services/binary_backup_codec.dart';
import 'library_repository.dart';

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

/// Persists user profile (PFP, display name, credentials), app settings, and
/// device-lock security preferences, plus binary backup/restore snapshots.
class AppPreferencesRepository extends ChangeNotifier {
  AppPreferencesRepository({this._prefs});

  SharedPreferences? _prefs;

  String _displayName = 'Reader';
  Uint8List? _pfpBytes;
  Map<String, dynamic> _credentials = {};

  ThemeMode _themeMode = ThemeMode.system;
  ContentViewLayout _preferredLayout = ContentViewLayout.list;
  bool _autoCompleteOnFinish = true;
  MediaFormat _defaultFormat = MediaFormat.manga;
  bool _autoExpireUpdates = true;
  bool _enableMalNews = true;

  bool _usePasswordToUnlock = false;
  bool _useBiometricsToUnlock = false;
  List<String> _syncPriority = const ['Local', 'AniList'];
  Set<String> _seenStoryKeys = {};
  int _gridColumns = 3;
  TrackingMode _trackingMode = TrackingMode.global;
  GlobalUpdateStrategy _globalStrategy = GlobalUpdateStrategy.autoHighest;
  String _priorityTrackingSource = 'Local';
  Set<String> _specificExceptions = {};
  String _readerDefaultMode = 'webtoonVertical';
  String _readerDefaultFit = 'fitWidth';
  bool _readerKeepScreenOn = true;
  bool _notificationPrompted = false;
  bool _mahomiEnabled = true;
  String _defaultCategory = initialDefaultCategory;
  bool _isLoaded = false;
  AppBackgroundMode _backgroundMode = AppBackgroundMode.staticColor;
  String _backgroundHexColor = '#98938B';
  String? _customBackgroundImagePath;
  bool _showTrailers = true;
  bool _batteryOptPrompted = false;

  // Chapter-release notification preferences and last check summary.
  bool _chapterNotificationsEnabled = true;
  Set<String> _chapterNotificationStatuses = {
    ReadingStatus.reading.name,
  };
  ChapterCheckFrequency _chapterCheckFrequency =
      ChapterCheckFrequency.every6Hours;
  bool _chapterCheckWifiOnly = false;
  DateTime? _lastChapterCheckAt;
  String? _lastChapterCheckError;
  int _lastChapterCheckNewChapters = 0;

  static const Set<String> allowedChapterNotificationStatuses = {
    'reading',
    'planToRead',
    'onHold',
  };

  // Focused upgrade settings (Mahomi, Chapters, Reader, Downloads, Stack)
  MahomiSourceMode _mahomiSourceMode = MahomiSourceMode.auto;
  Map<String, String> _mahomiManualSources = {};
  String _defaultChapterLanguage = 'system';
  ReaderSettings _readerSettings = const ReaderSettings();
  ChapterDisplayMode _chapterDisplayMode = ChapterDisplayMode.full;
  ChapterSwipeAction _chapterSwipeLeftAction = ChapterSwipeAction.toggleRead;
  ChapterSwipeAction _chapterSwipeRightAction =
      ChapterSwipeAction.toggleBookmark;
  bool _hideMissingChapterGaps = false;
  bool _autoMarkDuplicateChapters = true;
  bool _downloadWifiOnly = false;
  bool _saveAsCbz = true;
  int _downloadAheadCount = 0;
  AutoDeleteReadMode _autoDeleteReadMode = AutoDeleteReadMode.off;
  bool _autoDeleteProtectBookmarked = true;
  bool _downloadedOnlyMode = false;
  bool _incognitoMode = false;
  bool _alwaysAskCategory = false;
  bool _showUnreadBadges = true;
  bool _showDownloadedBadges = true;
  bool _showLanguageBadges = false;
  int _landscapeGridColumns = 5;
  bool _perCategorySortEnabled = false;
  Map<String, Map<String, dynamic>> _categoryConfigs = {};
  bool _syncOnManualMarkRead = true;

  static const String initialDefaultCategory = 'Pile';

  String get displayName => _displayName;
  Uint8List? get pfpBytes => _pfpBytes;
  Map<String, dynamic> get credentials => Map.unmodifiable(_credentials);

  ThemeMode get themeMode => _themeMode;
  ContentViewLayout get preferredLayout => _preferredLayout;
  bool get autoCompleteOnFinish => _autoCompleteOnFinish;
  MediaFormat get defaultFormat => _defaultFormat;
  bool get autoExpireUpdates => _autoExpireUpdates;
  bool get enableMalNews => _enableMalNews;

  bool get usePasswordToUnlock => _usePasswordToUnlock;
  bool get useBiometricsToUnlock => _useBiometricsToUnlock;
  bool get isLockEnabled => _usePasswordToUnlock || _useBiometricsToUnlock;
  List<String> get syncPriority => List.unmodifiable(_syncPriority);
  int get gridColumns => _gridColumns;
  TrackingMode get trackingMode => _trackingMode;
  GlobalUpdateStrategy get globalStrategy => _globalStrategy;
  String get priorityTrackingSource => _priorityTrackingSource;
  Set<String> get specificExceptions => Set.unmodifiable(_specificExceptions);
  String get readerDefaultMode => _readerDefaultMode;
  String get readerDefaultFit => _readerDefaultFit;
  bool get readerKeepScreenOn => _readerKeepScreenOn;
  bool get notificationPrompted => _notificationPrompted;
  bool get mahomiEnabled => _mahomiEnabled;
  String get defaultCategory => _defaultCategory;
  bool get isLoaded => _isLoaded;
  AppBackgroundMode get backgroundMode => _backgroundMode;
  String get backgroundHexColor => _backgroundHexColor;
  String? get customBackgroundImagePath => _customBackgroundImagePath;
  Color get resolvedBackgroundColor =>
      tryParseHexColor(_backgroundHexColor) ?? MangrinColors.brandTertiary;
  bool get showTrailers => _showTrailers;
  bool get batteryOptPrompted => _batteryOptPrompted;

  bool get chapterNotificationsEnabled => _chapterNotificationsEnabled;
  Set<ReadingStatus> get chapterNotificationStatuses => {
        for (final status in const [
          ReadingStatus.reading,
          ReadingStatus.planToRead,
          ReadingStatus.onHold,
        ])
          if (_chapterNotificationStatuses.contains(status.name)) status,
      };
  ChapterCheckFrequency get chapterCheckFrequency => _chapterCheckFrequency;
  bool get chapterCheckWifiOnly => _chapterCheckWifiOnly;
  DateTime? get lastChapterCheckAt => _lastChapterCheckAt;
  String? get lastChapterCheckError => _lastChapterCheckError;
  int get lastChapterCheckNewChapters => _lastChapterCheckNewChapters;

  MahomiSourceMode get mahomiSourceMode => _mahomiSourceMode;
  Map<String, String> get mahomiManualSources =>
      Map.unmodifiable(_mahomiManualSources);
  String get defaultChapterLanguage => _defaultChapterLanguage;
  ReaderSettings get readerSettings => _readerSettings;
  ChapterDisplayMode get chapterDisplayMode => _chapterDisplayMode;
  ChapterSwipeAction get chapterSwipeLeftAction => _chapterSwipeLeftAction;
  ChapterSwipeAction get chapterSwipeRightAction => _chapterSwipeRightAction;
  bool get hideMissingChapterGaps => _hideMissingChapterGaps;
  bool get autoMarkDuplicateChapters => _autoMarkDuplicateChapters;
  bool get downloadWifiOnly => _downloadWifiOnly;
  bool get saveAsCbz => _saveAsCbz;
  int get downloadAheadCount => _downloadAheadCount;
  AutoDeleteReadMode get autoDeleteReadMode => _autoDeleteReadMode;
  bool get autoDeleteProtectBookmarked => _autoDeleteProtectBookmarked;
  bool get downloadedOnlyMode => _downloadedOnlyMode;
  bool get incognitoMode => _incognitoMode;
  bool get alwaysAskCategory => _alwaysAskCategory;
  bool get showUnreadBadges => _showUnreadBadges;
  bool get showDownloadedBadges => _showDownloadedBadges;
  bool get showLanguageBadges => _showLanguageBadges;
  int get landscapeGridColumns => _landscapeGridColumns;
  bool get perCategorySortEnabled => _perCategorySortEnabled;
  Map<String, Map<String, dynamic>> get categoryConfigs =>
      Map.unmodifiable(_categoryConfigs);
  bool get syncOnManualMarkRead => _syncOnManualMarkRead;

  Future<void> setBackgroundMode(AppBackgroundMode mode) async {
    if (_backgroundMode == mode) return;
    _backgroundMode = mode;
    notifyListeners();
    await _persistSettings();
  }

  /// Validates and persists a hex background color. Returns `false` and leaves
  /// the current color untouched when [raw] is invalid.
  Future<bool> setBackgroundHexColor(String raw) async {
    final parsed = tryParseHexColor(raw);
    if (parsed == null) return false;
    final normalized = normalizeHexColor(raw);
    if (_backgroundHexColor == normalized) return true;
    _backgroundHexColor = normalized;
    notifyListeners();
    await _persistSettings();
    return true;
  }

  Future<void> setCustomBackgroundImagePath(String? path) async {
    final trimmed = path?.trim();
    final next = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
    if (_customBackgroundImagePath == next) return;
    _customBackgroundImagePath = next;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setShowTrailers(bool value) async {
    if (_showTrailers == value) return;
    _showTrailers = value;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> markBatteryOptPrompted() async {
    if (_batteryOptPrompted) return;
    _batteryOptPrompted = true;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setChapterNotificationsEnabled(bool value) async {
    if (_chapterNotificationsEnabled == value) return;
    _chapterNotificationsEnabled = value;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> toggleChapterNotificationStatus(ReadingStatus status) async {
    if (!allowedChapterNotificationStatuses.contains(status.name)) return;
    final next = Set<String>.from(_chapterNotificationStatuses);
    if (!next.add(status.name)) {
      next.remove(status.name);
    }
    _chapterNotificationStatuses = next;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setChapterNotificationStatuses(
    Iterable<ReadingStatus> statuses,
  ) async {
    final next = <String>{
      for (final status in statuses)
        if (allowedChapterNotificationStatuses.contains(status.name))
          status.name,
    };
    if (_chapterNotificationStatuses.length == next.length &&
        _chapterNotificationStatuses.containsAll(next)) {
      return;
    }
    _chapterNotificationStatuses = next;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setChapterCheckFrequency(ChapterCheckFrequency frequency) async {
    if (_chapterCheckFrequency == frequency) return;
    _chapterCheckFrequency = frequency;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setChapterCheckWifiOnly(bool value) async {
    if (_chapterCheckWifiOnly == value) return;
    _chapterCheckWifiOnly = value;
    notifyListeners();
    await _persistSettings();
  }

  /// Records the outcome of a chapter-release check. Pass `checkedAt: null`
  /// when every request failed so the interval timer retries sooner.
  Future<void> recordChapterCheck({
    required DateTime? checkedAt,
    required int newChapterCount,
    String? error,
  }) async {
    var changed = false;
    if (checkedAt != null && _lastChapterCheckAt != checkedAt) {
      _lastChapterCheckAt = checkedAt;
      changed = true;
    }
    final cleanedError = error?.trim();
    final nextError =
        (cleanedError == null || cleanedError.isEmpty) ? null : cleanedError;
    if (checkedAt != null && _lastChapterCheckNewChapters != newChapterCount) {
      _lastChapterCheckNewChapters = newChapterCount < 0 ? 0 : newChapterCount;
      changed = true;
    }
    if (_lastChapterCheckError != nextError) {
      _lastChapterCheckError = nextError;
      changed = true;
    }
    if (!changed) return;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setMahomiSourceMode(MahomiSourceMode mode) async {
    if (_mahomiSourceMode == mode) return;
    _mahomiSourceMode = mode;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setMahomiManualSource(String dataType, String? sourceId) async {
    final next = Map<String, String>.from(_mahomiManualSources);
    if (sourceId == null || sourceId.isEmpty) {
      next.remove(dataType);
    } else {
      next[dataType] = sourceId;
    }
    _mahomiManualSources = next;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setDefaultChapterLanguage(String code) async {
    final cleaned = code.trim().toLowerCase();
    final next = cleaned.isEmpty ? 'system' : cleaned;
    if (_defaultChapterLanguage == next) return;
    _defaultChapterLanguage = next;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> updateReaderSettings(ReaderSettings next) async {
    _readerSettings = next;
    _readerDefaultMode = next.mode.name;
    _readerDefaultFit = next.fitMode.name;
    _readerKeepScreenOn = next.keepScreenOn;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setChapterDisplayMode(ChapterDisplayMode mode) async {
    if (_chapterDisplayMode == mode) return;
    _chapterDisplayMode = mode;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setChapterSwipeLeftAction(ChapterSwipeAction action) async {
    if (_chapterSwipeLeftAction == action) return;
    _chapterSwipeLeftAction = action;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setChapterSwipeRightAction(ChapterSwipeAction action) async {
    if (_chapterSwipeRightAction == action) return;
    _chapterSwipeRightAction = action;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setHideMissingChapterGaps(bool value) async {
    _hideMissingChapterGaps = value;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setAutoMarkDuplicateChapters(bool value) async {
    _autoMarkDuplicateChapters = value;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setDownloadWifiOnly(bool value) async {
    _downloadWifiOnly = value;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setSaveAsCbz(bool value) async {
    _saveAsCbz = value;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setDownloadAheadCount(int count) async {
    _downloadAheadCount = count.clamp(0, 5);
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setAutoDeleteReadMode(AutoDeleteReadMode mode) async {
    _autoDeleteReadMode = mode;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setAutoDeleteProtectBookmarked(bool value) async {
    _autoDeleteProtectBookmarked = value;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setDownloadedOnlyMode(bool value) async {
    _downloadedOnlyMode = value;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setIncognitoMode(bool value) async {
    _incognitoMode = value;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setAlwaysAskCategory(bool value) async {
    _alwaysAskCategory = value;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setShowUnreadBadges(bool value) async {
    _showUnreadBadges = value;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setShowDownloadedBadges(bool value) async {
    _showDownloadedBadges = value;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setShowLanguageBadges(bool value) async {
    _showLanguageBadges = value;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setLandscapeGridColumns(int cols) async {
    _landscapeGridColumns = cols.clamp(3, 8);
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setPerCategorySortEnabled(bool value) async {
    _perCategorySortEnabled = value;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setCategoryConfig(
    String categoryKey,
    Map<String, dynamic> config,
  ) async {
    _categoryConfigs = {
      ..._categoryConfigs,
      categoryKey: Map<String, dynamic>.from(config),
    };
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setSyncOnManualMarkRead(bool value) async {
    _syncOnManualMarkRead = value;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setMahomiEnabled(bool value) async {
    if (_mahomiEnabled == value) return;
    _mahomiEnabled = value;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setDefaultCategory(String raw) async {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || _defaultCategory == trimmed) return;
    _defaultCategory = trimmed;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setGridColumns(int cols) async {
    final clamped = cols.clamp(2, 4);
    if (_gridColumns == clamped) return;
    _gridColumns = clamped;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setTrackingMode(TrackingMode mode) async {
    _trackingMode = mode;
    if (mode == TrackingMode.global) {
      _specificExceptions = {};
    }
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setGlobalStrategy(GlobalUpdateStrategy strategy) async {
    _globalStrategy = strategy;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setPriorityTrackingSource(String source) async {
    _priorityTrackingSource = source;
    notifyListeners();
    await _persistSettings();
  }

  /// Toggles an exception service in Specific Tracking.
  /// If all [availableServices] end up in exceptions, automatically shifts to
  /// Global Tracking and clears the exceptions list.
  Future<void> toggleSpecificException(
    String service, {
    required List<String> availableServices,
  }) async {
    final next = Set<String>.from(_specificExceptions);
    if (!next.add(service)) {
      next.remove(service);
    }
    final allExcepted = availableServices.isNotEmpty &&
        availableServices.every(next.contains);
    if (allExcepted) {
      _trackingMode = TrackingMode.global;
      _specificExceptions = {};
    } else {
      _specificExceptions = next;
    }
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setReaderDefaultMode(String mode) async {
    _readerDefaultMode = mode;
    _readerSettings = _readerSettings.copyWith(mode: ReaderMode.fromKey(mode));
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setReaderDefaultFit(String fit) async {
    _readerDefaultFit = fit;
    _readerSettings =
        _readerSettings.copyWith(fitMode: ReaderFitMode.fromKey(fit));
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setReaderKeepScreenOn(bool value) async {
    _readerKeepScreenOn = value;
    _readerSettings = _readerSettings.copyWith(keepScreenOn: value);
    notifyListeners();
    await _persistSettings();
  }

  Future<void> markNotificationPrompted() async {
    if (_notificationPrompted) return;
    _notificationPrompted = true;
    notifyListeners();
    await _persistSettings();
  }

  bool isStoryBundleSeen(String mediaId, Iterable<String> panelSignatures) {
    final sigs = panelSignatures.toList();
    if (sigs.isEmpty) return false;
    return sigs.every((sig) => _seenStoryKeys.contains('$mediaId::$sig'));
  }

  Future<void> markStoryBundleSeen(
    String mediaId,
    Iterable<String> panelSignatures,
  ) async {
    var changed = false;
    for (final sig in panelSignatures) {
      if (_seenStoryKeys.add('$mediaId::$sig')) {
        changed = true;
      }
    }
    if (!changed) return;
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setStringList(
      AppConstants.seenStoriesStorageKey,
      _seenStoryKeys.toList(),
    );
    notifyListeners();
  }

  Future<void> setSyncPriority(List<String> priority) async {
    if (priority.isEmpty) return;
    _syncPriority = List.unmodifiable(priority);
    await _persistSettings();
    notifyListeners();
  }

  Future<void> load() async {
    _prefs ??= await SharedPreferences.getInstance();

    final rawProfile = _prefs!.getString(AppConstants.profileStorageKey);
    if (rawProfile != null && rawProfile.isNotEmpty) {
      try {
        _applyProfileJson(jsonDecode(rawProfile) as Map<String, dynamic>);
      } catch (_) {}
    }

    final rawSettings = _prefs!.getString(AppConstants.settingsStorageKey);
    if (rawSettings != null && rawSettings.isNotEmpty) {
      try {
        _applySettingsJson(jsonDecode(rawSettings) as Map<String, dynamic>);
      } catch (_) {}
    } else {
      final legacyTheme = _prefs!.getString(AppConstants.themeStorageKey);
      if (legacyTheme != null) {
        _themeMode = _parseThemeMode(legacyTheme);
      }
    }

    final rawSeen = _prefs!.getStringList(AppConstants.seenStoriesStorageKey);
    if (rawSeen != null) {
      _seenStoryKeys = rawSeen.toSet();
    }

    _isLoaded = true;
    notifyListeners();
  }

  Future<void> setDisplayName(String name) async {
    final trimmed = name.trim();
    _displayName = trimmed.isEmpty ? 'Reader' : trimmed;
    notifyListeners();
    await _persistProfile();
  }

  Future<void> setProfilePicture(Uint8List? bytes) async {
    _pfpBytes = (bytes != null && bytes.isNotEmpty) ? bytes : null;
    notifyListeners();
    await _persistProfile();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setPreferredLayout(ContentViewLayout layout) async {
    _preferredLayout = layout;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setAutoCompleteOnFinish(bool value) async {
    _autoCompleteOnFinish = value;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setDefaultFormat(MediaFormat format) async {
    _defaultFormat = format;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setAutoExpireUpdates(bool value) async {
    _autoExpireUpdates = value;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setEnableMalNews(bool value) async {
    _enableMalNews = value;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setUsePasswordToUnlock(bool value) async {
    _usePasswordToUnlock = value;
    if (!value) {
      _useBiometricsToUnlock = false;
    }
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setUseBiometricsToUnlock(bool value) async {
    _useBiometricsToUnlock = value;
    if (value && !_usePasswordToUnlock) {
      _usePasswordToUnlock = true;
    }
    notifyListeners();
    await _persistSettings();
  }

  /// Serializes selected user data into a compressed, checksummed binary `.mgb` payload.
  Uint8List exportBinaryBackup(
    LibraryRepository library, {
    BackupSelection selection = const BackupSelection(),
    AniListAuthService? anilistAuth,
  }) {
    final payload = <String, dynamic>{
      'appVersion': AppConstants.appVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      if (selection.includeProfile) 'profile': _profileToJson(),
      if (selection.includeSettings) 'settings': _settingsToJson(),
      if (selection.includeStack) ...{
        'customCategories': library.customCategories,
        'stack': library.entries.map((e) => e.toJson()).toList(),
      },
      if (selection.includeCredentials)
        'credentialsBundle': {
          'credentials': _credentials,
          if (anilistAuth != null) 'anilistAuth': anilistAuth.exportBackupMap(),
        },
    };
    return BinaryBackupCodec.encode(payload);
  }

  /// Restores selected user data from a binary `.mgb` file.
  Future<void> restoreBinaryBackup(
    Uint8List bytes,
    LibraryRepository library, {
    BackupSelection selection = const BackupSelection(),
    AniListAuthService? anilistAuth,
  }) async {
    final decoded = BinaryBackupCodec.decode(bytes);

    if (selection.includeProfile) {
      final rawProfile = decoded['profile'];
      if (rawProfile is Map) {
        _applyProfileJson(Map<String, dynamic>.from(rawProfile));
      }
    }

    if (selection.includeSettings) {
      final rawSettings = decoded['settings'];
      if (rawSettings is Map) {
        _applySettingsJson(Map<String, dynamic>.from(rawSettings));
      }
    }

    if (selection.includeStack && decoded.containsKey('stack')) {
      final rawCategoriesRaw = decoded['customCategories'];
      final rawCategories = rawCategoriesRaw is List
          ? rawCategoriesRaw.map((e) => e.toString()).toList()
          : <String>[];
      final rawStack = <TrackedEntry>[];
      for (final rawEntry in (decoded['stack'] as List<dynamic>? ?? const [])) {
        if (rawEntry is! Map) continue;
        try {
          rawStack.add(
            TrackedEntry.fromJson(Map<String, dynamic>.from(rawEntry)),
          );
        } catch (_) {}
      }

      await library.replaceAllData(
        entries: rawStack,
        customCategories: rawCategories,
      );
    }

    if (selection.includeCredentials) {
      final bundle = decoded['credentialsBundle'];
      if (bundle is Map) {
        final creds = bundle['credentials'];
        if (creds is Map) {
          _credentials = creds.map((k, v) => MapEntry(k.toString(), v));
        }
        final ani = bundle['anilistAuth'];
        if (ani is Map) {
          final aniMap = Map<String, dynamic>.from(ani);
          if (anilistAuth != null) {
            await anilistAuth.restoreBackupMap(aniMap);
          } else {
            _prefs ??= await SharedPreferences.getInstance();
            await _prefs!.setString(
              AppConstants.anilistAuthStorageKey,
              jsonEncode(aniMap),
            );
          }
        }
      }
    }

    await _persistProfile();
    await _persistSettings();
    notifyListeners();
  }

  /// Deletes all local app data and returns Mangrin to its initial clean state.
  Future<void> deleteAllData(
    LibraryRepository library, {
    AniListAuthService? anilistAuth,
  }) async {
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.clear();
    _displayName = 'Reader';
    _pfpBytes = null;
    _credentials = {};
    _themeMode = ThemeMode.system;
    _preferredLayout = ContentViewLayout.list;
    _autoCompleteOnFinish = true;
    _defaultFormat = MediaFormat.manga;
    _autoExpireUpdates = true;
    _enableMalNews = true;
    _usePasswordToUnlock = false;
    _useBiometricsToUnlock = false;
    _syncPriority = const ['Local', 'AniList'];
    _seenStoryKeys = {};
    _gridColumns = 3;
    _trackingMode = TrackingMode.global;
    _globalStrategy = GlobalUpdateStrategy.autoHighest;
    _priorityTrackingSource = 'Local';
    _specificExceptions = {};
    _readerDefaultMode = 'webtoonVertical';
    _readerDefaultFit = 'fitWidth';
    _readerKeepScreenOn = true;
    _notificationPrompted = false;
    _mahomiEnabled = true;
    _defaultCategory = initialDefaultCategory;
    _backgroundMode = AppBackgroundMode.staticColor;
    _backgroundHexColor = '#98938B';
    _customBackgroundImagePath = null;
    _showTrailers = true;
    _batteryOptPrompted = false;
    _chapterNotificationsEnabled = true;
    _chapterNotificationStatuses = {ReadingStatus.reading.name};
    _chapterCheckFrequency = ChapterCheckFrequency.every6Hours;
    _chapterCheckWifiOnly = false;
    _lastChapterCheckAt = null;
    _lastChapterCheckError = null;
    _lastChapterCheckNewChapters = 0;
    _mahomiSourceMode = MahomiSourceMode.auto;
    _mahomiManualSources = {};
    _defaultChapterLanguage = 'system';
    _readerSettings = const ReaderSettings();
    _chapterDisplayMode = ChapterDisplayMode.full;
    _chapterSwipeLeftAction = ChapterSwipeAction.toggleRead;
    _chapterSwipeRightAction = ChapterSwipeAction.toggleBookmark;
    _hideMissingChapterGaps = false;
    _autoMarkDuplicateChapters = true;
    _downloadWifiOnly = false;
    _saveAsCbz = true;
    _downloadAheadCount = 0;
    _autoDeleteReadMode = AutoDeleteReadMode.off;
    _autoDeleteProtectBookmarked = true;
    _downloadedOnlyMode = false;
    _incognitoMode = false;
    _alwaysAskCategory = false;
    _showUnreadBadges = true;
    _showDownloadedBadges = true;
    _showLanguageBadges = false;
    _landscapeGridColumns = 5;
    _perCategorySortEnabled = false;
    _categoryConfigs = {};
    _syncOnManualMarkRead = true;
    await library.replaceAllData(entries: const [], customCategories: const []);
    if (anilistAuth != null) {
      await anilistAuth.logOut();
    }
    notifyListeners();
  }

  Map<String, dynamic> _profileToJson() {
    return {
      'displayName': _displayName,
      'pfpBase64': _pfpBytes != null ? base64Encode(_pfpBytes!) : null,
      'credentials': _credentials,
    };
  }

  void _applyProfileJson(Map<String, dynamic> json) {
    final rawName = json['displayName'];
    final name = rawName is String ? rawName.trim() : '';
    _displayName = name.isNotEmpty ? name : 'Reader';
    final rawPfp = json['pfpBase64'];
    Uint8List? decodedPfp;
    if (rawPfp is String && rawPfp.isNotEmpty) {
      try {
        decodedPfp = base64Decode(rawPfp);
      } catch (_) {
        decodedPfp = null;
      }
    }
    _pfpBytes = decodedPfp;
    final creds = json['credentials'];
    if (creds is Map) {
      _credentials = creds.map((k, v) => MapEntry(k.toString(), v));
    } else {
      _credentials = {};
    }
  }

  Map<String, dynamic> _settingsToJson() {
    return {
      'themeMode': _themeMode.name,
      'preferredLayout': _preferredLayout.name,
      'autoCompleteOnFinish': _autoCompleteOnFinish,
      'defaultFormat': _defaultFormat.name,
      'autoExpireUpdates': _autoExpireUpdates,
      'enableMalNews': _enableMalNews,
      'usePasswordToUnlock': _usePasswordToUnlock,
      'useBiometricsToUnlock': _useBiometricsToUnlock,
      'syncPriority': _syncPriority,
      'gridColumns': _gridColumns,
      'trackingMode': _trackingMode.name,
      'globalStrategy': _globalStrategy.name,
      'priorityTrackingSource': _priorityTrackingSource,
      'specificExceptions': _specificExceptions.toList(),
      'readerDefaultMode': _readerDefaultMode,
      'readerDefaultFit': _readerDefaultFit,
      'readerKeepScreenOn': _readerKeepScreenOn,
      'mahomiEnabled': _mahomiEnabled,
      'defaultCategory': _defaultCategory,
      'notificationPrompted': _notificationPrompted,
      'mahomiSourceMode': _mahomiSourceMode.name,
      'mahomiManualSources': _mahomiManualSources,
      'defaultChapterLanguage': _defaultChapterLanguage,
      'readerSettings': _readerSettings.toJson(),
      'chapterDisplayMode': _chapterDisplayMode.name,
      'chapterSwipeLeftAction': _chapterSwipeLeftAction.name,
      'chapterSwipeRightAction': _chapterSwipeRightAction.name,
      'hideMissingChapterGaps': _hideMissingChapterGaps,
      'autoMarkDuplicateChapters': _autoMarkDuplicateChapters,
      'downloadWifiOnly': _downloadWifiOnly,
      'saveAsCbz': _saveAsCbz,
      'downloadAheadCount': _downloadAheadCount,
      'autoDeleteReadMode': _autoDeleteReadMode.name,
      'autoDeleteProtectBookmarked': _autoDeleteProtectBookmarked,
      'downloadedOnlyMode': _downloadedOnlyMode,
      'incognitoMode': _incognitoMode,
      'alwaysAskCategory': _alwaysAskCategory,
      'showUnreadBadges': _showUnreadBadges,
      'showDownloadedBadges': _showDownloadedBadges,
      'showLanguageBadges': _showLanguageBadges,
      'landscapeGridColumns': _landscapeGridColumns,
      'perCategorySortEnabled': _perCategorySortEnabled,
      'categoryConfigs': _categoryConfigs,
      'syncOnManualMarkRead': _syncOnManualMarkRead,
      'backgroundMode': _backgroundMode.name,
      'backgroundHexColor': _backgroundHexColor,
      'customBackgroundImagePath': _customBackgroundImagePath,
      'showTrailers': _showTrailers,
      'batteryOptPrompted': _batteryOptPrompted,
      'chapterNotificationsEnabled': _chapterNotificationsEnabled,
      'chapterNotificationStatuses': _chapterNotificationStatuses.toList(),
      'chapterCheckFrequency': _chapterCheckFrequency.name,
      'chapterCheckWifiOnly': _chapterCheckWifiOnly,
      'lastChapterCheckAt': _lastChapterCheckAt?.toIso8601String(),
      'lastChapterCheckError': _lastChapterCheckError,
      'lastChapterCheckNewChapters': _lastChapterCheckNewChapters,
    };
  }

  void _applySettingsJson(Map<String, dynamic> json) {
    String? str(dynamic v) => v is String ? v : null;
    bool? boolean(dynamic v) => v is bool ? v : null;
    int? integer(dynamic v) => v is num ? v.toInt() : null;

    _themeMode = _parseThemeMode(str(json['themeMode']));
    _preferredLayout = ContentViewLayout.fromKey(str(json['preferredLayout']));
    _autoCompleteOnFinish = boolean(json['autoCompleteOnFinish']) ?? true;
    _defaultFormat = MediaFormat.fromKey(str(json['defaultFormat']));
    _autoExpireUpdates = boolean(json['autoExpireUpdates']) ?? true;
    _enableMalNews = boolean(json['enableMalNews']) ?? true;
    _usePasswordToUnlock = boolean(json['usePasswordToUnlock']) ?? false;
    _useBiometricsToUnlock = _usePasswordToUnlock &&
        (boolean(json['useBiometricsToUnlock']) ?? false);
    _gridColumns = (integer(json['gridColumns']) ?? 3).clamp(2, 4);
    _trackingMode = TrackingMode.fromKey(str(json['trackingMode']));
    _globalStrategy =
        GlobalUpdateStrategy.fromKey(str(json['globalStrategy']));
    const knownServices = {'Local', 'AniList'};
    final rawPrioritySource = str(json['priorityTrackingSource']);
    _priorityTrackingSource =
        knownServices.contains(rawPrioritySource) ? rawPrioritySource! : 'Local';
    final rawExceptions = json['specificExceptions'];
    if (rawExceptions is List) {
      _specificExceptions = rawExceptions
          .map((e) => e.toString())
          .where(knownServices.contains)
          .toSet();
    } else {
      _specificExceptions = {};
    }
    const readerModes = {
      'webtoonVertical',
      'continuousVerticalGaps',
      'continuousHorizontal',
      'pagedLeftToRight',
      'pagedRightToLeft',
      'pagedVertical',
    };
    const readerFits = {
      'fitWidth',
      'fitHeight',
      'fitContain',
      'originalSize',
      'smartFit',
      'stretch',
    };
    final rawReaderMode = str(json['readerDefaultMode']);
    _readerDefaultMode = readerModes.contains(rawReaderMode)
        ? rawReaderMode!
        : 'webtoonVertical';
    final rawReaderFit = str(json['readerDefaultFit']);
    _readerDefaultFit =
        readerFits.contains(rawReaderFit) ? rawReaderFit! : 'fitWidth';
    _readerKeepScreenOn = boolean(json['readerKeepScreenOn']) ?? true;
    _notificationPrompted = boolean(json['notificationPrompted']) ?? false;
    _mahomiEnabled = boolean(json['mahomiEnabled']) ?? true;
    final rawDefCat = str(json['defaultCategory'])?.trim();
    _defaultCategory = (rawDefCat != null && rawDefCat.isNotEmpty)
        ? rawDefCat
        : initialDefaultCategory;
    _mahomiSourceMode = MahomiSourceMode.fromKey(str(json['mahomiSourceMode']));
    final rawManual = json['mahomiManualSources'];
    if (rawManual is Map) {
      _mahomiManualSources = rawManual.map(
        (k, v) => MapEntry(k.toString(), v.toString()),
      );
    }
    final rawLang = str(json['defaultChapterLanguage'])?.trim().toLowerCase();
    _defaultChapterLanguage =
        (rawLang != null && rawLang.isNotEmpty) ? rawLang : 'system';
    final rawRS = json['readerSettings'];
    final legacyFallback = ReaderSettings(
      mode: ReaderMode.fromKey(_readerDefaultMode),
      fitMode: ReaderFitMode.fromKey(_readerDefaultFit),
      keepScreenOn: _readerKeepScreenOn,
    );
    _readerSettings = rawRS is Map
        ? ReaderSettings.fromJson(
            Map<String, dynamic>.from(rawRS),
            fallback: legacyFallback,
          )
        : legacyFallback;
    _chapterDisplayMode =
        ChapterDisplayMode.fromKey(str(json['chapterDisplayMode']));
    _chapterSwipeLeftAction =
        ChapterSwipeAction.fromKey(str(json['chapterSwipeLeftAction']));
    _chapterSwipeRightAction =
        ChapterSwipeAction.fromKey(str(json['chapterSwipeRightAction']));
    _hideMissingChapterGaps = boolean(json['hideMissingChapterGaps']) ?? false;
    _autoMarkDuplicateChapters =
        boolean(json['autoMarkDuplicateChapters']) ?? true;
    _backgroundMode = AppBackgroundMode.fromKey(str(json['backgroundMode']));
    final rawBgHex = str(json['backgroundHexColor']);
    _backgroundHexColor =
        tryParseHexColor(rawBgHex) != null
            ? normalizeHexColor(rawBgHex!)
            : '#98938B';
    final rawBgPath = str(json['customBackgroundImagePath'])?.trim();
    _customBackgroundImagePath =
        (rawBgPath != null && rawBgPath.isNotEmpty) ? rawBgPath : null;
    _showTrailers = boolean(json['showTrailers']) ?? true;
    _batteryOptPrompted = boolean(json['batteryOptPrompted']) ?? false;
    _chapterNotificationsEnabled =
        boolean(json['chapterNotificationsEnabled']) ?? true;
    final rawChapterStatuses = json['chapterNotificationStatuses'];
    if (rawChapterStatuses is List) {
      _chapterNotificationStatuses = {};
      for (final item in rawChapterStatuses) {
        final key = item.toString();
        if (allowedChapterNotificationStatuses.contains(key)) {
          _chapterNotificationStatuses.add(key);
        }
      }
    } else {
      _chapterNotificationStatuses = {ReadingStatus.reading.name};
    }
    _chapterCheckFrequency =
        ChapterCheckFrequency.fromKey(str(json['chapterCheckFrequency']));
    _chapterCheckWifiOnly = boolean(json['chapterCheckWifiOnly']) ?? false;
    _lastChapterCheckAt =
        DateTime.tryParse(str(json['lastChapterCheckAt']) ?? '');
    final rawCheckError = str(json['lastChapterCheckError'])?.trim();
    _lastChapterCheckError =
        (rawCheckError == null || rawCheckError.isEmpty) ? null : rawCheckError;
    final rawNewChapters = integer(json['lastChapterCheckNewChapters']) ?? 0;
    _lastChapterCheckNewChapters = rawNewChapters < 0 ? 0 : rawNewChapters;
    _downloadWifiOnly = boolean(json['downloadWifiOnly']) ?? false;
    _saveAsCbz = boolean(json['saveAsCbz']) ?? true;
    _downloadAheadCount = (integer(json['downloadAheadCount']) ?? 0).clamp(0, 5);
    _autoDeleteReadMode =
        AutoDeleteReadMode.fromKey(str(json['autoDeleteReadMode']));
    _autoDeleteProtectBookmarked =
        boolean(json['autoDeleteProtectBookmarked']) ?? true;
    _downloadedOnlyMode = boolean(json['downloadedOnlyMode']) ?? false;
    _incognitoMode = boolean(json['incognitoMode']) ?? false;
    _alwaysAskCategory = boolean(json['alwaysAskCategory']) ?? false;
    _showUnreadBadges = boolean(json['showUnreadBadges']) ?? true;
    _showDownloadedBadges = boolean(json['showDownloadedBadges']) ?? true;
    _showLanguageBadges = boolean(json['showLanguageBadges']) ?? false;
    _landscapeGridColumns =
        (integer(json['landscapeGridColumns']) ?? 5).clamp(3, 8);
    _perCategorySortEnabled = boolean(json['perCategorySortEnabled']) ?? false;
    final rawCats = json['categoryConfigs'];
    if (rawCats is Map) {
      _categoryConfigs = rawCats.map(
        (k, v) => MapEntry(
          k.toString(),
          v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{},
        ),
      );
    }
    _syncOnManualMarkRead = boolean(json['syncOnManualMarkRead']) ?? true;
    final rawPriority = json['syncPriority'];
    if (rawPriority is List) {
      final normalized = <String>[];
      for (final item in rawPriority) {
        final service = item.toString();
        if (knownServices.contains(service) && !normalized.contains(service)) {
          normalized.add(service);
        }
      }
      if (normalized.isNotEmpty) {
        _syncPriority = normalized;
      }
    }
  }

  ThemeMode _parseThemeMode(String? raw) {
    return switch (raw) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  Future<void> _persistProfile() async {
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setString(
      AppConstants.profileStorageKey,
      jsonEncode(_profileToJson()),
    );
  }

  Future<void> _persistSettings() async {
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setString(
      AppConstants.settingsStorageKey,
      jsonEncode(_settingsToJson()),
    );
  }
}
