import 'dart:convert';

import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../models/media_item.dart';
import '../models/reading_status.dart';
import '../models/tracked_entry.dart';
import '../repositories/library_repository.dart';
import 'request_engine.dart';

typedef WebAuthLauncher = Future<String> Function({
  required String url,
  required String callbackUrlScheme,
});

/// Service managing AniList OAuth login via Custom Tab (`flutter_web_auth_2`),
/// Viewer profile, service-specific settings, list import, token expiry, and logout.
class AniListAuthService extends ChangeNotifier {
  AniListAuthService({
    http.Client? client,
    RequestEngine? engine,
    WebAuthLauncher? authLauncher,
    this._prefs,
  })  : _client = client ?? http.Client(),
        _engine = engine ?? RequestEngine.shared,
        _authLauncher = authLauncher ?? _defaultLauncher;

  static Future<String> _defaultLauncher({
    required String url,
    required String callbackUrlScheme,
  }) {
    return FlutterWebAuth2.authenticate(
      url: url,
      callbackUrlScheme: callbackUrlScheme,
    );
  }

  final http.Client _client;
  final RequestEngine _engine;
  final WebAuthLauncher _authLauncher;
  SharedPreferences? _prefs;

  String? _accessToken;
  DateTime? _expiresAt;
  String? _clientId;
  int? _viewerId;
  String? _viewerName;
  String? _avatarUrl;
  String? _bannerUrl;

  // Service-specific settings
  String _scoreFormat = 'POINT_10_DECIMAL';
  String _titleLanguage = 'ROMAJI';
  bool _autoUpdateProgress = true;
  bool _autoMarkCompleted = true;
  ReadingStatus _defaultStatus = ReadingStatus.reading;
  bool _displayAdultContent = false;
  bool _busy = false;
  String? _lastError;

  bool get isLoggedIn =>
      _accessToken != null &&
      _accessToken!.isNotEmpty &&
      (_expiresAt == null || DateTime.now().isBefore(_expiresAt!));

  String? get accessToken => _accessToken;
  DateTime? get expiresAt => _expiresAt;
  String? get clientId => _clientId;
  int? get viewerId => _viewerId;
  String? get viewerName => _viewerName;
  String? get avatarUrl => _avatarUrl;
  String? get bannerUrl => _bannerUrl;

  String get scoreFormat => _scoreFormat;
  String get titleLanguage => _titleLanguage;
  bool get autoUpdateProgress => _autoUpdateProgress;
  bool get autoMarkCompleted => _autoMarkCompleted;
  ReadingStatus get defaultStatus => _defaultStatus;
  bool get displayAdultContent => _displayAdultContent;
  bool get busy => _busy;
  String? get lastError => _lastError;

  Duration get remainingTokenDuration {
    if (_expiresAt == null) return Duration.zero;
    final diff = _expiresAt!.difference(DateTime.now());
    return diff.isNegative ? Duration.zero : diff;
  }

  /// Formats remaining token lifetime as `days:hrs:min`.
  String get formattedRemainingTime {
    final rem = remainingTokenDuration;
    final days = rem.inDays;
    final hours = rem.inHours.remainder(24);
    final mins = rem.inMinutes.remainder(60);
    return '${days.toString().padLeft(2, '0')}d:${hours.toString().padLeft(2, '0')}h:${mins.toString().padLeft(2, '0')}m';
  }

  Future<void> load() async {
    _prefs ??= await SharedPreferences.getInstance();
    final raw = _prefs!.getString(AppConstants.anilistAuthStorageKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        _applyJson(jsonDecode(raw) as Map<String, dynamic>);
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<bool> logIn({String? clientId}) async {
    _busy = true;
    _lastError = null;
    notifyListeners();
    try {
      final cid = (clientId ?? _clientId ?? AppConstants.anilistDefaultClientId)
          .trim();
      if (cid.isEmpty) {
        throw const FormatException(
          'Enter your AniList Developer Client ID (redirect: mangrin://auth).',
        );
      }
      _clientId = cid;
      final authUri = Uri.parse(AppConstants.anilistAuthUrl).replace(
        queryParameters: {
          'client_id': cid,
          'response_type': 'token',
        },
      );
      final resultUrl = await _authLauncher(
        url: authUri.toString(),
        callbackUrlScheme: AppConstants.anilistRedirectScheme,
      );
      final parsed = Uri.parse(resultUrl);
      final fragmentParams = Uri.splitQueryString(parsed.fragment);
      final token =
          fragmentParams['access_token'] ?? parsed.queryParameters['access_token'];
      if (token == null || token.isEmpty) {
        throw const FormatException('AniList did not return an access token.');
      }
      final expiresSec = int.tryParse(
            fragmentParams['expires_in'] ??
                parsed.queryParameters['expires_in'] ??
                '',
          ) ??
          31536000;
      _accessToken = token;
      _expiresAt = DateTime.now().add(Duration(seconds: expiresSec));
      await _persist();
      await fetchViewer();
      return true;
    } catch (e) {
      _lastError = e.toString();
      return false;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// Allows direct token sign-in without any third-party OAuth mediator.
  Future<bool> logInWithToken(String rawToken, {int expiresInSeconds = 31536000}) async {
    final token = rawToken.trim();
    if (token.isEmpty) return false;
    _busy = true;
    _lastError = null;
    notifyListeners();
    try {
      _accessToken = token;
      _expiresAt = DateTime.now().add(Duration(seconds: expiresInSeconds));
      await _persist();
      await fetchViewer();
      return true;
    } catch (e) {
      _accessToken = null;
      _expiresAt = null;
      _lastError = e.toString();
      return false;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> fetchViewer() async {
    if (_accessToken == null || _accessToken!.isEmpty) return;
    const query = '''
      query {
        Viewer {
          id
          name
          avatar {
            large
            medium
          }
          bannerImage
          options {
            titleLanguage
            displayAdultContent
          }
          mediaListOptions {
            scoreFormat
          }
        }
      }
    ''';

    final response = await _engine.executeHttp(
      () => _client
          .post(
            Uri.parse(AppConstants.anilistGraphqlUrl),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'Authorization': 'Bearer $_accessToken',
            },
            body: jsonEncode({'query': query}),
          )
          .timeout(const Duration(seconds: 15)),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('AniList Viewer error (${response.statusCode})');
    }

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final viewer = decoded['data']?['Viewer'] as Map<String, dynamic>?;
    if (viewer == null) return;

    _viewerId = viewer['id'] as int?;
    _viewerName = viewer['name'] as String?;
    final avatar = viewer['avatar'] as Map<String, dynamic>?;
    _avatarUrl = (avatar?['large'] ?? avatar?['medium']) as String?;
    _bannerUrl = viewer['bannerImage'] as String?;

    final options = viewer['options'] as Map<String, dynamic>?;
    if (options != null) {
      _titleLanguage =
          (options['titleLanguage'] as String?) ?? _titleLanguage;
      _displayAdultContent =
          (options['displayAdultContent'] as bool?) ?? _displayAdultContent;
    }
    final listOpts = viewer['mediaListOptions'] as Map<String, dynamic>?;
    if (listOpts != null) {
      _scoreFormat = (listOpts['scoreFormat'] as String?) ?? _scoreFormat;
    }

    await _persist();
    notifyListeners();
  }

  /// Imports the logged-in user's AniList manga lists into Mangrin's Stack.
  Future<int> importListsToStack(LibraryRepository library) async {
    if (!isLoggedIn || _viewerId == null) return 0;
    const query = '''
      query(\$userId: Int) {
        MediaListCollection(userId: \$userId, type: MANGA) {
          lists {
            name
            entries {
              status
              score(format: POINT_10_DECIMAL)
              progress
              repeat
              notes
              hiddenFromStatusLists
              startedAt { year month day }
              completedAt { year month day }
              media {
                id
                title { romaji english native }
                format
                countryOfOrigin
                status
                chapters
                averageScore
                genres
                description(asHtml: false)
                siteUrl
                bannerImage
                coverImage { extraLarge large medium color }
                tags { name }
              }
            }
          }
        }
      }
    ''';

    final response = await _engine.executeHttp(
      () => _client
          .post(
            Uri.parse(AppConstants.anilistGraphqlUrl),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'Authorization': 'Bearer $_accessToken',
            },
            body: jsonEncode({
              'query': query,
              'variables': {'userId': _viewerId},
            }),
          )
          .timeout(const Duration(seconds: 20)),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Failed to import AniList lists (${response.statusCode})');
    }

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final lists = (decoded['data']?['MediaListCollection']?['lists']
            as List<dynamic>?) ??
        const [];
    var imported = 0;

    for (final rawList in lists.whereType<Map<String, dynamic>>()) {
      final entries = (rawList['entries'] as List<dynamic>?) ?? const [];
      for (final rawEntry in entries.whereType<Map<String, dynamic>>()) {
        final rawMedia = rawEntry['media'] as Map<String, dynamic>?;
        if (rawMedia == null) continue;
        final media = MediaItem.fromAniListJson(rawMedia);
        final status = _mapAniListStatus(rawEntry['status'] as String?);
        final progress = (rawEntry['progress'] as int?) ?? 0;
        final score = (rawEntry['score'] as num?)?.toDouble();
        final repeat = (rawEntry['repeat'] as int?) ?? 0;
        final notes = (rawEntry['notes'] as String?) ?? '';
        final hidden = (rawEntry['hiddenFromStatusLists'] as bool?) ?? false;
        final startDate = _parseFuzzyDate(rawEntry['startedAt']);
        final endDate = _parseFuzzyDate(rawEntry['completedAt']);

        final tracked = await library.trackMedia(
          media,
          status: status,
          chaptersRead: progress,
        );
        final aniState = TrackerServiceState(
          service: 'AniList',
          status: status,
          chaptersRead: progress,
          rating: score != null && score > 0 ? score : null,
          rereads: repeat,
          startDate: startDate,
          endDate: endDate,
          notes: notes,
          isHidden: hidden,
        );
        await library.upsertEntry(
          tracked.copyWith(
            status: status,
            chaptersRead: progress,
            rating: score != null && score > 0 ? score : null,
            rereads: repeat,
            startDate: startDate,
            endDate: endDate,
            notes: notes,
            isHidden: hidden,
            trackerStates: {
              ...tracked.trackerStates,
              'AniList': aniState,
            },
          ),
        );
        imported++;
      }
    }
    return imported;
  }

  /// Fetches a single tracked entry's state from AniList.
  Future<TrackerServiceState?> fetchMediaListEntry(int anilistMediaId) async {
    if (!isLoggedIn || _viewerId == null) return null;
    const query = '''
      query(\$userId: Int, \$mediaId: Int) {
        MediaList(userId: \$userId, mediaId: \$mediaId) {
          status
          score(format: POINT_10_DECIMAL)
          progress
          repeat
          notes
          hiddenFromStatusLists
          startedAt { year month day }
          completedAt { year month day }
        }
      }
    ''';
    final response = await _engine.executeHttp(
      () => _client
          .post(
            Uri.parse(AppConstants.anilistGraphqlUrl),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'Authorization': 'Bearer $_accessToken',
            },
            body: jsonEncode({
              'query': query,
              'variables': {'userId': _viewerId, 'mediaId': anilistMediaId},
            }),
          )
          .timeout(const Duration(seconds: 15)),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) return null;
    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final raw = decoded['data']?['MediaList'] as Map<String, dynamic>?;
    if (raw == null) return null;
    final score = (raw['score'] as num?)?.toDouble();
    return TrackerServiceState(
      service: 'AniList',
      status: _mapAniListStatus(raw['status'] as String?),
      chaptersRead: (raw['progress'] as int?) ?? 0,
      rating: score != null && score > 0 ? score : null,
      rereads: (raw['repeat'] as int?) ?? 0,
      startDate: _parseFuzzyDate(raw['startedAt']),
      endDate: _parseFuzzyDate(raw['completedAt']),
      notes: (raw['notes'] as String?) ?? '',
      isHidden: (raw['hiddenFromStatusLists'] as bool?) ?? false,
    );
  }

  /// Pushes reading progress, status, score, dates, re-reads, notes, and
  /// hidden flag to AniList using `SaveMediaListEntry`.
  Future<bool> saveMediaListEntry({
    required int anilistMediaId,
    required ReadingStatus status,
    required int progress,
    double? score,
    int repeat = 0,
    DateTime? startedAt,
    DateTime? completedAt,
    String notes = '',
    bool hiddenFromStatusLists = false,
  }) async {
    if (!isLoggedIn) return false;
    const mutation = '''
      mutation(
        \$mediaId: Int,
        \$status: MediaListStatus,
        \$progress: Int,
        \$scoreRaw: Int,
        \$repeat: Int,
        \$notes: String,
        \$hiddenFromStatusLists: Boolean,
        \$startedAt: FuzzyDateInput,
        \$completedAt: FuzzyDateInput
      ) {
        SaveMediaListEntry(
          mediaId: \$mediaId,
          status: \$status,
          progress: \$progress,
          scoreRaw: \$scoreRaw,
          repeat: \$repeat,
          notes: \$notes,
          hiddenFromStatusLists: \$hiddenFromStatusLists,
          startedAt: \$startedAt,
          completedAt: \$completedAt
        ) {
          id
        }
      }
    ''';

    final variables = <String, dynamic>{
      'mediaId': anilistMediaId,
      'status': _toAniListStatus(status, rereads: repeat),
      'progress': progress,
      'repeat': repeat,
      'notes': notes,
      'hiddenFromStatusLists': hiddenFromStatusLists,
      if (score != null && score > 0)
        'scoreRaw': (score * 10).round().clamp(0, 100),
      if (startedAt != null) 'startedAt': _toFuzzyDate(startedAt),
      if (completedAt != null) 'completedAt': _toFuzzyDate(completedAt),
    };

    try {
      final response = await _engine.executeHttp(
        () => _client
            .post(
              Uri.parse(AppConstants.anilistGraphqlUrl),
              headers: {
                'Content-Type': 'application/json',
                'Accept': 'application/json',
                'Authorization': 'Bearer $_accessToken',
              },
              body: jsonEncode({'query': mutation, 'variables': variables}),
            )
            .timeout(const Duration(seconds: 15)),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        _lastError = 'AniList sync failed (${response.statusCode})';
        return false;
      }
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      final errors = decoded['errors'] as List<dynamic>?;
      if (errors != null && errors.isNotEmpty) {
        _lastError = errors.first['message']?.toString() ?? 'AniList sync error';
        return false;
      }
      _lastError = null;
      return decoded['data']?['SaveMediaListEntry'] != null;
    } catch (e) {
      _lastError = e.toString();
      return false;
    }
  }

  DateTime? _parseFuzzyDate(dynamic raw) {
    if (raw is! Map<String, dynamic>) return null;
    final y = raw['year'] as int?;
    if (y == null || y <= 0) return null;
    final m = (raw['month'] as int?) ?? 1;
    final d = (raw['day'] as int?) ?? 1;
    return DateTime(y, m.clamp(1, 12), d.clamp(1, 28));
  }

  Map<String, int> _toFuzzyDate(DateTime dt) => {
        'year': dt.year,
        'month': dt.month,
        'day': dt.day,
      };

  String _toAniListStatus(ReadingStatus status, {int rereads = 0}) {
    if (status == ReadingStatus.reading && rereads > 0) return 'REPEATING';
    return switch (status) {
      ReadingStatus.reading => 'CURRENT',
      ReadingStatus.planToRead => 'PLANNING',
      ReadingStatus.completed => 'COMPLETED',
      ReadingStatus.onHold => 'PAUSED',
      ReadingStatus.dropped => 'DROPPED',
    };
  }

  ReadingStatus _mapAniListStatus(String? raw) {
    return switch (raw?.toUpperCase()) {
      'CURRENT' || 'REPEATING' => ReadingStatus.reading,
      'PLANNING' => ReadingStatus.planToRead,
      'COMPLETED' => ReadingStatus.completed,
      'PAUSED' => ReadingStatus.onHold,
      'DROPPED' => ReadingStatus.dropped,
      _ => _defaultStatus,
    };
  }

  Future<void> setScoreFormat(String value) async {
    _scoreFormat = value;
    await _persist();
    notifyListeners();
  }

  Future<void> setTitleLanguage(String value) async {
    _titleLanguage = value;
    await _persist();
    notifyListeners();
  }

  Future<void> setAutoUpdateProgress(bool value) async {
    _autoUpdateProgress = value;
    await _persist();
    notifyListeners();
  }

  Future<void> setAutoMarkCompleted(bool value) async {
    _autoMarkCompleted = value;
    await _persist();
    notifyListeners();
  }

  Future<void> setDefaultStatus(ReadingStatus value) async {
    _defaultStatus = value;
    await _persist();
    notifyListeners();
  }

  Future<void> setDisplayAdultContent(bool value) async {
    _displayAdultContent = value;
    await _persist();
    notifyListeners();
  }

  Future<void> logOut() async {
    _accessToken = null;
    _expiresAt = null;
    _viewerId = null;
    _viewerName = null;
    _avatarUrl = null;
    _bannerUrl = null;
    _lastError = null;
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.remove(AppConstants.anilistAuthStorageKey);
    notifyListeners();
  }

  Map<String, dynamic> exportBackupMap() {
    return {
      'accessToken': _accessToken,
      'expiresAt': _expiresAt?.toIso8601String(),
      'clientId': _clientId,
      'viewerId': _viewerId,
      'viewerName': _viewerName,
      'avatarUrl': _avatarUrl,
      'bannerUrl': _bannerUrl,
      'scoreFormat': _scoreFormat,
      'titleLanguage': _titleLanguage,
      'autoUpdateProgress': _autoUpdateProgress,
      'autoMarkCompleted': _autoMarkCompleted,
      'defaultStatus': _defaultStatus.name,
      'displayAdultContent': _displayAdultContent,
    };
  }

  Future<void> restoreBackupMap(Map<String, dynamic> json) async {
    _applyJson(json);
    await _persist();
    notifyListeners();
    if (isLoggedIn) {
      try {
        await fetchViewer();
      } catch (_) {}
    }
  }

  void _applyJson(Map<String, dynamic> json) {
    _accessToken = json['accessToken'] as String?;
    final rawExp = json['expiresAt'] as String?;
    _expiresAt = rawExp != null ? DateTime.tryParse(rawExp) : null;
    _clientId = json['clientId'] as String?;
    _viewerId = json['viewerId'] as int?;
    _viewerName = json['viewerName'] as String?;
    _avatarUrl = json['avatarUrl'] as String?;
    _bannerUrl = json['bannerUrl'] as String?;
    _scoreFormat = json['scoreFormat'] as String? ?? 'POINT_10_DECIMAL';
    _titleLanguage = json['titleLanguage'] as String? ?? 'ROMAJI';
    _autoUpdateProgress = json['autoUpdateProgress'] as bool? ?? true;
    _autoMarkCompleted = json['autoMarkCompleted'] as bool? ?? true;
    _defaultStatus = ReadingStatus.fromKey(json['defaultStatus'] as String?);
    _displayAdultContent = json['displayAdultContent'] as bool? ?? false;
  }

  Future<void> _persist() async {
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setString(
      AppConstants.anilistAuthStorageKey,
      jsonEncode(exportBackupMap()),
    );
  }
}
