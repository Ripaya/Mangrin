import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../models/media_format.dart';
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
  grid('Grid');

  const ContentViewLayout(this.label);
  final String label;

  static ContentViewLayout fromKey(String? key) {
    return ContentViewLayout.values.firstWhere(
      (v) => v.name == key,
      orElse: () => ContentViewLayout.list,
    );
  }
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
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setReaderDefaultFit(String fit) async {
    _readerDefaultFit = fit;
    notifyListeners();
    await _persistSettings();
  }

  Future<void> setReaderKeepScreenOn(bool value) async {
    _readerKeepScreenOn = value;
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
      'pagedLeftToRight',
      'pagedRightToLeft',
    };
    const readerFits = {'fitWidth', 'fitHeight', 'fitContain'};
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
