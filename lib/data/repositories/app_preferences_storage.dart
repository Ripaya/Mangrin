part of 'app_preferences_repository.dart';

/// Persistence, JSON serialization, selective `.mgb` backup restore, and reset
/// helpers for [AppPreferencesRepository].
extension AppPreferencesStorageX on AppPreferencesRepository {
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
    _notify();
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
    _personalizationEnabled = true;
    _usePasswordToUnlock = false;
    _useBiometricsToUnlock = false;
    _seenStoryKeys = {};
    _gridColumns = 3;
    _readerDefaultMode = 'webtoonVertical';
    _readerDefaultFit = 'fitWidth';
    _readerKeepScreenOn = true;
    _notificationPrompted = false;
    _mahomiEnabled = false;
    _aniyomiEnabled = false;
    _pluginPriority = PluginPriority.mihon;
    _defaultCategory = AppPreferencesRepository.initialDefaultCategory;
    _backgroundMode = AppBackgroundMode.staticColor;
    _backgroundHexColor = '#98938B';
    _customBackgroundImagePath = null;
    _showTrailers = false;
    _batteryOptPrompted = false;
    _chapterNotificationsEnabled = true;
    _chapterNotificationStatuses = {ReadingStatus.reading.name};
    _chapterCheckFrequency = ChapterCheckFrequency.every6Hours;
    _chapterCheckWifiOnly = false;
    _lastChapterCheckAt = null;
    _lastChapterCheckError = null;
    _lastChapterCheckNewChapters = 0;
    _autoUpdatesEnabled = true;
    _ignoredAppVersionKey = null;
    _ignoredMahomiVersionKey = null;
    _lastUpdateCheckAt = null;
    _lastDriveApkModifiedAt = null;
    _lastDriveApkSizeBytes = null;
    _lastDriveApkVersionKey = null;
    _lastDriveApkVersionName = null;
    _lastDriveApkVersionCode = null;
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
    _notify();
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
      'personalizationEnabled': _personalizationEnabled,
      'usePasswordToUnlock': _usePasswordToUnlock,
      'useBiometricsToUnlock': _useBiometricsToUnlock,
      'gridColumns': _gridColumns,
      'readerDefaultMode': _readerDefaultMode,
      'readerDefaultFit': _readerDefaultFit,
      'readerKeepScreenOn': _readerKeepScreenOn,
      'mahomiEnabled': _mahomiEnabled,
      'aniyomiEnabled': _aniyomiEnabled,
      'pluginPriority': _pluginPriority.name,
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
      'autoUpdatesEnabled': _autoUpdatesEnabled,
      'ignoredAppVersionKey': _ignoredAppVersionKey,
      'ignoredMahomiVersionKey': _ignoredMahomiVersionKey,
      'lastUpdateCheckAt': _lastUpdateCheckAt?.toIso8601String(),
      'lastDriveApkModifiedAt': _lastDriveApkModifiedAt,
      'lastDriveApkSizeBytes': _lastDriveApkSizeBytes,
      'lastDriveApkVersionKey': _lastDriveApkVersionKey,
      'lastDriveApkVersionName': _lastDriveApkVersionName,
      'lastDriveApkVersionCode': _lastDriveApkVersionCode,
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
    _personalizationEnabled = boolean(json['personalizationEnabled']) ?? true;
    _usePasswordToUnlock = boolean(json['usePasswordToUnlock']) ?? false;
    _useBiometricsToUnlock = _usePasswordToUnlock &&
        (boolean(json['useBiometricsToUnlock']) ?? false);
    _gridColumns = (integer(json['gridColumns']) ?? 3).clamp(2, 4);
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
    _mahomiEnabled = boolean(json['mahomiEnabled']) ?? false;
    _aniyomiEnabled = boolean(json['aniyomiEnabled']) ?? false;
    _pluginPriority = PluginPriority.fromKey(str(json['pluginPriority']));
    final rawDefCat = str(json['defaultCategory'])?.trim();
    _defaultCategory = (rawDefCat != null && rawDefCat.isNotEmpty)
        ? rawDefCat
        : AppPreferencesRepository.initialDefaultCategory;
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
    _showTrailers = boolean(json['showTrailers']) ?? false;
    _batteryOptPrompted = boolean(json['batteryOptPrompted']) ?? false;
    _chapterNotificationsEnabled =
        boolean(json['chapterNotificationsEnabled']) ?? true;
    final rawChapterStatuses = json['chapterNotificationStatuses'];
    if (rawChapterStatuses is List) {
      _chapterNotificationStatuses = {};
      for (final item in rawChapterStatuses) {
        final key = item.toString();
        if (AppPreferencesRepository.allowedChapterNotificationStatuses.contains(key)) {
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
    _autoUpdatesEnabled = boolean(json['autoUpdatesEnabled']) ?? true;
    final rawIgnoredApp = str(json['ignoredAppVersionKey'])?.trim();
    _ignoredAppVersionKey =
        (rawIgnoredApp == null || rawIgnoredApp.isEmpty) ? null : rawIgnoredApp;
    final rawIgnoredMahomi = str(json['ignoredMahomiVersionKey'])?.trim();
    _ignoredMahomiVersionKey =
        (rawIgnoredMahomi == null || rawIgnoredMahomi.isEmpty)
            ? null
            : rawIgnoredMahomi;
    _lastUpdateCheckAt = DateTime.tryParse(str(json['lastUpdateCheckAt']) ?? '');
    final rawMod = str(json['lastDriveApkModifiedAt'])?.trim();
    _lastDriveApkModifiedAt = (rawMod == null || rawMod.isEmpty) ? null : rawMod;
    _lastDriveApkSizeBytes = integer(json['lastDriveApkSizeBytes']);
    final rawApkKey = str(json['lastDriveApkVersionKey'])?.trim();
    _lastDriveApkVersionKey =
        (rawApkKey == null || rawApkKey.isEmpty) ? null : rawApkKey;
    final rawApkName = str(json['lastDriveApkVersionName'])?.trim();
    _lastDriveApkVersionName =
        (rawApkName == null || rawApkName.isEmpty) ? null : rawApkName;
    _lastDriveApkVersionCode = integer(json['lastDriveApkVersionCode']);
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
