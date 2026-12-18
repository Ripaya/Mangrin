import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../models/media_format.dart';
import '../models/tracked_entry.dart';
import '../services/binary_backup_codec.dart';
import 'library_repository.dart';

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
  bool _isLoaded = false;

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
  bool get isLoaded => _isLoaded;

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

  /// Serializes all user data (pfp, name, credentials, stack, custom categories,
  /// and settings) into a compressed, checksummed binary `.mgb` payload.
  Uint8List exportBinaryBackup(LibraryRepository library) {
    final payload = <String, dynamic>{
      'appVersion': AppConstants.appVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'profile': _profileToJson(),
      'settings': _settingsToJson(),
      'customCategories': library.customCategories,
      'stack': library.entries.map((e) => e.toJson()).toList(),
    };
    return BinaryBackupCodec.encode(payload);
  }

  /// Restores user data from a binary `.mgb` file.
  Future<void> restoreBinaryBackup(
    Uint8List bytes,
    LibraryRepository library,
  ) async {
    final decoded = BinaryBackupCodec.decode(bytes);

    final rawProfile = decoded['profile'];
    if (rawProfile is Map<String, dynamic>) {
      _applyProfileJson(rawProfile);
    }

    final rawSettings = decoded['settings'];
    if (rawSettings is Map<String, dynamic>) {
      _applySettingsJson(rawSettings);
    }

    final rawCategories = (decoded['customCategories'] as List<dynamic>? ?? [])
        .map((e) => e.toString())
        .toList();
    final rawStack = (decoded['stack'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(TrackedEntry.fromJson)
        .toList();

    await library.replaceAllData(
      entries: rawStack,
      customCategories: rawCategories,
    );
    await _persistProfile();
    await _persistSettings();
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
    final name = (json['displayName'] as String?)?.trim();
    _displayName = (name != null && name.isNotEmpty) ? name : 'Reader';
    final b64 = json['pfpBase64'] as String?;
    _pfpBytes = (b64 != null && b64.isNotEmpty) ? base64Decode(b64) : null;
    final creds = json['credentials'];
    _credentials = creds is Map<String, dynamic> ? Map.of(creds) : {};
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
    };
  }

  void _applySettingsJson(Map<String, dynamic> json) {
    _themeMode = _parseThemeMode(json['themeMode'] as String?);
    _preferredLayout =
        ContentViewLayout.fromKey(json['preferredLayout'] as String?);
    _autoCompleteOnFinish = json['autoCompleteOnFinish'] as bool? ?? true;
    _defaultFormat = MediaFormat.fromKey(json['defaultFormat'] as String?);
    _autoExpireUpdates = json['autoExpireUpdates'] as bool? ?? true;
    _enableMalNews = json['enableMalNews'] as bool? ?? true;
    _usePasswordToUnlock = json['usePasswordToUnlock'] as bool? ?? false;
    _useBiometricsToUnlock =
        _usePasswordToUnlock && (json['useBiometricsToUnlock'] as bool? ?? false);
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
