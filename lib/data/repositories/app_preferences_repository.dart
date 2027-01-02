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

part 'app_preferences_models.dart';
part 'app_preferences_storage.dart';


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
  bool _personalizationEnabled = true;

  bool _usePasswordToUnlock = false;
  bool _useBiometricsToUnlock = false;
  Set<String> _seenStoryKeys = {};
  int _gridColumns = 3;
  String _readerDefaultMode = 'webtoonVertical';
  String _readerDefaultFit = 'fitWidth';
  bool _readerKeepScreenOn = true;
  bool _notificationPrompted = false;
  bool _mahomiEnabled = false;
  bool _aniyomiEnabled = false;
  PluginPriority _pluginPriority = PluginPriority.mihon;
  String _defaultCategory = initialDefaultCategory;
  bool _isLoaded = false;
  AppBackgroundMode _backgroundMode = AppBackgroundMode.staticColor;
  String _backgroundHexColor = '#98938B';
  String? _customBackgroundImagePath;
  bool _showTrailers = false;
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

  // App & Mahomi update preferences and Drive metadata cache.
  bool _autoUpdatesEnabled = true;
  String? _ignoredAppVersionKey;
  String? _ignoredMahomiVersionKey;
  DateTime? _lastUpdateCheckAt;
  String? _lastDriveApkModifiedAt;
  int? _lastDriveApkSizeBytes;
  String? _lastDriveApkVersionKey;
  String? _lastDriveApkVersionName;
  int? _lastDriveApkVersionCode;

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
  bool get personalizationEnabled => _personalizationEnabled;

  bool get usePasswordToUnlock => _usePasswordToUnlock;
  bool get useBiometricsToUnlock => _useBiometricsToUnlock;
  bool get isLockEnabled => _usePasswordToUnlock || _useBiometricsToUnlock;
  int get gridColumns => _gridColumns;
  String get readerDefaultMode => _readerDefaultMode;
  String get readerDefaultFit => _readerDefaultFit;
  bool get readerKeepScreenOn => _readerKeepScreenOn;
  bool get notificationPrompted => _notificationPrompted;
  bool get mahomiEnabled => _mahomiEnabled;
  bool get aniyomiEnabled => _aniyomiEnabled;
  PluginPriority get pluginPriority => _pluginPriority;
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

  bool get autoUpdatesEnabled => _autoUpdatesEnabled;
  String? get ignoredAppVersionKey => _ignoredAppVersionKey;
  String? get ignoredMahomiVersionKey => _ignoredMahomiVersionKey;
  DateTime? get lastUpdateCheckAt => _lastUpdateCheckAt;
  String? get lastDriveApkModifiedAt => _lastDriveApkModifiedAt;
  int? get lastDriveApkSizeBytes => _lastDriveApkSizeBytes;
  String? get lastDriveApkVersionKey => _lastDriveApkVersionKey;
  String? get lastDriveApkVersionName => _lastDriveApkVersionName;
  int? get lastDriveApkVersionCode => _lastDriveApkVersionCode;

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

  Future<void> setAutoUpdatesEnabled(bool value) async {
    if (_autoUpdatesEnabled == value) return;
    _autoUpdatesEnabled = value;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setIgnoredAppVersionKey(String? key) async {
    final cleaned = key?.trim();
    final next = (cleaned == null || cleaned.isEmpty) ? null : cleaned;
    if (_ignoredAppVersionKey == next) return;
    _ignoredAppVersionKey = next;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setIgnoredMahomiVersionKey(String? key) async {
    final cleaned = key?.trim();
    final next = (cleaned == null || cleaned.isEmpty) ? null : cleaned;
    if (_ignoredMahomiVersionKey == next) return;
    _ignoredMahomiVersionKey = next;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> recordUpdateCheck(DateTime checkedAt) async {
    if (_lastUpdateCheckAt == checkedAt) return;
    _lastUpdateCheckAt = checkedAt;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> recordDriveApkMetadata({
    String? modifiedAtIso,
    int? sizeBytes,
    String? versionKey,
    String? versionName,
    int? versionCode,
  }) async {
    var changed = false;
    final cleanMod = modifiedAtIso?.trim();
    final nextMod = (cleanMod == null || cleanMod.isEmpty) ? null : cleanMod;
    if (_lastDriveApkModifiedAt != nextMod) {
      _lastDriveApkModifiedAt = nextMod;
      changed = true;
    }
    if (_lastDriveApkSizeBytes != sizeBytes) {
      _lastDriveApkSizeBytes = sizeBytes;
      changed = true;
    }
    final cleanKey = versionKey?.trim();
    final nextKey = (cleanKey == null || cleanKey.isEmpty) ? null : cleanKey;
    if (_lastDriveApkVersionKey != nextKey) {
      _lastDriveApkVersionKey = nextKey;
      changed = true;
    }
    final cleanName = versionName?.trim();
    final nextName =
        (cleanName == null || cleanName.isEmpty) ? null : cleanName;
    if (_lastDriveApkVersionName != nextName) {
      _lastDriveApkVersionName = nextName;
      changed = true;
    }
    if (_lastDriveApkVersionCode != versionCode) {
      _lastDriveApkVersionCode = versionCode;
      changed = true;
    }
    if (!changed) return;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setMahomiEnabled(bool value) async {
    if (_mahomiEnabled == value) return;
    _mahomiEnabled = value;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setAniyomiEnabled(bool value) async {
    if (_aniyomiEnabled == value) return;
    _aniyomiEnabled = value;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setPluginPriority(PluginPriority priority) async {
    if (_pluginPriority == priority) return;
    _pluginPriority = priority;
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

  Future<void> setPersonalizationEnabled(bool value) async {
    if (_personalizationEnabled == value) return;
    _personalizationEnabled = value;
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

  void _notify() => notifyListeners();
}
