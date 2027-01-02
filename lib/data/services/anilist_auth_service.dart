import 'dart:convert';

import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../../core/utils/network_error_utils.dart';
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
  }) : _client = client ?? http.Client(),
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
  ReadingStatus _defaultStatus = ReadingStatus.reading;
  bool _displayAdultContent = false;
  List<String> _mangaCustomLists = const [];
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
  ReadingStatus get defaultStatus => _defaultStatus;
  bool get displayAdultContent => _displayAdultContent;
  List<String> get mangaCustomLists => List.unmodifiable(_mangaCustomLists);
  bool get busy => _busy;
  String? get lastError => _lastError;

  Duration get remainingTokenDuration {
    if (_expiresAt == null) return Duration.zero;
    final diff = _expiresAt!.difference(DateTime.now());
    return diff.isNegative ? Duration.zero : diff;
  }

  /// Maximum value of the user's configured AniList rating scale.
  double get ratingScaleMax => switch (_scoreFormat) {
    'POINT_100' => 100,
    'POINT_5' => 5,
    'POINT_3' => 3,
    _ => 10,
  };

  /// Slider increment on the configured rating scale. Ratings are stored
  /// canonically on a 0-10 scale across Mangrin.
  double get ratingScaleStep => switch (_scoreFormat) {
    'POINT_100' => 1,
    'POINT_5' => 0.5,
    'POINT_3' => 1,
    'POINT_10' => 1,
    _ => 0.1,
  };

  /// Slider divisions for the configured rating scale.
  int get ratingScaleDivisions =>
      (ratingScaleMax / ratingScaleStep).round().clamp(1, 200);

  /// Converts a canonical (0-10) rating into the configured display scale.
  double ratingToDisplay(double rating) {
    final clamped = rating.clamp(0.0, 10.0);
    return switch (_scoreFormat) {
      'POINT_100' => (clamped * 10).clamp(0, 100),
      'POINT_5' => clamped / 2,
      'POINT_3' =>
        clamped < 4.75
            ? 1
            : clamped < 7.25
            ? 2
            : 3,
      _ => clamped,
    };
  }

  /// Converts a value on the configured display scale back to canonical 0-10.
  double ratingFromDisplay(double display) {
    final clamped = display.clamp(0.0, ratingScaleMax);
    return switch (_scoreFormat) {
      'POINT_100' => clamped / 10,
      'POINT_5' => clamped * 2,
      'POINT_3' => switch (clamped.round().clamp(1, 3)) {
        1 => 3.5,
        2 => 6.0,
        _ => 8.5,
      },
      _ => clamped,
    };
  }

  /// Human-readable label for a canonical rating in the configured format.
  String formatRating(double? rating) {
    if (rating == null) return 'Unrated';
    final display = ratingToDisplay(rating);
    switch (_scoreFormat) {
      case 'POINT_100':
        return '${display.round()}/100';
      case 'POINT_5':
        return '${display.toStringAsFixed(display == display.roundToDouble() ? 0 : 1)}/5';
      case 'POINT_3':
        return switch (display.round().clamp(1, 3)) {
          1 => 'Bad (1/3)',
          2 => 'Neutral (2/3)',
          _ => 'Good (3/3)',
        };
      default:
        return _scoreFormat == 'POINT_10'
            ? '${display.round()}/10'
            : '${display.toStringAsFixed(1)}/10';
    }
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
    final prevToken = _accessToken;
    final prevExpires = _expiresAt;
    final prevClientId = _clientId;
    final prevViewerId = _viewerId;
    final prevViewerName = _viewerName;
    final prevAvatar = _avatarUrl;
    final prevBanner = _bannerUrl;
    try {
      final cid = (clientId ?? _clientId ?? AppConstants.anilistDefaultClientId)
          .trim();
      if (cid.isEmpty) {
        throw const FormatException(
          'Enter your AniList Developer Client ID (redirect: mangrin://auth/anilist).',
        );
      }
      _clientId = cid;
      final authUri = Uri.parse(
        AppConstants.anilistAuthUrl,
      ).replace(queryParameters: {'client_id': cid, 'response_type': 'token'});
      final resultUrl = await _authLauncher(
        url: authUri.toString(),
        callbackUrlScheme: AppConstants.anilistRedirectScheme,
      );
      final parsed = Uri.parse(resultUrl);
      final fragmentParams = Uri.splitQueryString(parsed.fragment);
      final token =
          fragmentParams['access_token'] ??
          parsed.queryParameters['access_token'];
      if (token == null || token.isEmpty) {
        throw const FormatException('AniList did not return an access token.');
      }
      final expiresSec =
          int.tryParse(
            fragmentParams['expires_in'] ??
                parsed.queryParameters['expires_in'] ??
                '',
          ) ??
          31536000;
      _accessToken = token;
      _expiresAt = DateTime.now().add(Duration(seconds: expiresSec));
      // Verify and fetch the viewer before persisting so a rejected/expired
      // token is never stored as a logged-in session.
      await fetchViewer();
      await _persist();
      return true;
    } catch (e) {
      _accessToken = prevToken;
      _expiresAt = prevExpires;
      _clientId = prevClientId;
      _viewerId = prevViewerId;
      _viewerName = prevViewerName;
      _avatarUrl = prevAvatar;
      _bannerUrl = prevBanner;
      _lastError = _describeError(e);
      return false;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// Allows direct token sign-in without any third-party OAuth mediator.
  Future<bool> logInWithToken(
    String rawToken, {
    int expiresInSeconds = 31536000,
  }) async {
    final token = rawToken.trim();
    if (token.isEmpty) {
      _lastError = 'Access token cannot be empty.';
      return false;
    }
    _busy = true;
    _lastError = null;
    notifyListeners();
    final prevToken = _accessToken;
    final prevExpires = _expiresAt;
    final prevViewerId = _viewerId;
    final prevViewerName = _viewerName;
    final prevAvatar = _avatarUrl;
    final prevBanner = _bannerUrl;
    try {
      _accessToken = token;
      _expiresAt = DateTime.now().add(Duration(seconds: expiresInSeconds));
      await fetchViewer();
      await _persist();
      return true;
    } catch (e) {
      _accessToken = prevToken;
      _expiresAt = prevExpires;
      _viewerId = prevViewerId;
      _viewerName = prevViewerName;
      _avatarUrl = prevAvatar;
      _bannerUrl = prevBanner;
      _lastError = _describeError(e);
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
            mangaList {
              customLists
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
              'User-Agent': AppConstants.userAgent,
              'Authorization': 'Bearer $_accessToken',
            },
            body: jsonEncode({'query': query}),
          )
          .timeout(const Duration(seconds: 15)),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        _extractHttpError(response.body, response.statusCode, 'AniList Viewer'),
      );
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw Exception('AniList returned an invalid Viewer response.');
    }
    final error = _graphqlError(decoded);
    if (error != null) throw Exception(error);
    final data = decoded['data'];
    final rawViewer = data is Map ? data['Viewer'] : null;
    if (rawViewer is! Map) {
      throw Exception('AniList rejected the access token.');
    }
    final viewer = Map<String, dynamic>.from(rawViewer);

    _viewerId = (viewer['id'] as num?)?.toInt();
    _viewerName = viewer['name'] as String?;
    final avatar = viewer['avatar'];
    final avatarMap = avatar is Map
        ? Map<String, dynamic>.from(avatar)
        : const <String, dynamic>{};
    _avatarUrl = (avatarMap['large'] ?? avatarMap['medium']) as String?;
    _bannerUrl = viewer['bannerImage'] as String?;

    final options = viewer['options'];
    if (options is Map) {
      _titleLanguage = (options['titleLanguage'] as String?) ?? _titleLanguage;
      _displayAdultContent =
          (options['displayAdultContent'] as bool?) ?? _displayAdultContent;
    }
    final listOpts = viewer['mediaListOptions'];
    if (listOpts is Map) {
      _scoreFormat = (listOpts['scoreFormat'] as String?) ?? _scoreFormat;
      final mangaList = listOpts['mangaList'];
      if (mangaList is Map && mangaList['customLists'] is List) {
        final fetched = <String>[];
        for (final rawName in mangaList['customLists'] as List) {
          final name = rawName?.toString().trim() ?? '';
          if (name.isNotEmpty && !fetched.contains(name)) {
            fetched.add(name);
          }
        }
        _mangaCustomLists = fetched;
      }
    }

    _lastError = null;
    await _persist();
    notifyListeners();
  }

  /// Imports the logged-in user's AniList manga lists and custom lists into
  /// Mangrin's Stack. Status lists set `status`, while AniList custom lists are
  /// stored as both Stack categories and `trackerStates['AniList'].customLists`.
  Future<int> importListsToStack(LibraryRepository library) async {
    if (!isLoggedIn) return 0;
    if (_viewerId == null) {
      await fetchViewer();
      if (_viewerId == null) return 0;
    }
    const query = '''
      query(\$userId: Int) {
        MediaListCollection(userId: \$userId, type: MANGA) {
          lists {
            name
            isCustomList
            entries {
              status
              score(format: POINT_10_DECIMAL)
              progress
              repeat
              notes
              hiddenFromStatusLists
              customLists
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
      throw Exception(
        _extractHttpError(
          response.body,
          response.statusCode,
          'AniList list import',
        ),
      );
    }

    final rawDecoded = jsonDecode(response.body);
    if (rawDecoded is! Map<String, dynamic>) {
      throw Exception('AniList returned an invalid list response.');
    }
    final error = _graphqlError(rawDecoded);
    if (error != null) throw Exception(error);
    final data = rawDecoded['data'];
    final collection = data is Map ? data['MediaListCollection'] : null;
    final lists =
        (collection is Map ? collection['lists'] : null) as List<dynamic>? ??
        const [];

    // Deduplicate across status lists + custom lists by media ID so custom
    // list membership accumulates cleanly instead of overwriting entries.
    final aggregated = <String, ({
      MediaItem media,
      ReadingStatus status,
      double progress,
      double? rating,
      int repeat,
      DateTime? startDate,
      DateTime? endDate,
      String notes,
      bool hidden,
      Set<String> customLists,
    })>{};
    final discoveredCustomLists = <String>{..._mangaCustomLists};

    for (final rawList in lists.whereType<Map>()) {
      final listName = (rawList['name']?.toString() ?? '').trim();
      final isCustomList = rawList['isCustomList'] == true;
      if (isCustomList && listName.isNotEmpty) {
        discoveredCustomLists.add(listName);
      }
      final entries = (rawList['entries'] as List<dynamic>?) ?? const [];
      for (final rawEntry in entries.whereType<Map>()) {
        final rawMedia = rawEntry['media'];
        if (rawMedia is! Map) continue;
        final mediaMap = Map<String, dynamic>.from(rawMedia);
        final entryMap = Map<String, dynamic>.from(rawEntry);
        final media = MediaItem.fromAniListJson(mediaMap);
        final entryCustom = _parseCustomLists(
          entryMap['customLists'],
          knownCollector: discoveredCustomLists,
        );
        if (isCustomList && listName.isNotEmpty) {
          entryCustom.add(listName);
        }
        final rawStatus = entryMap['status'] as String?;
        final status = _mapAniListStatus(rawStatus);
        final progress = ((entryMap['progress'] as num?)?.toDouble() ?? 0);
        final score = (entryMap['score'] as num?)?.toDouble();
        var repeat = (entryMap['repeat'] as num?)?.toInt() ?? 0;
        if (rawStatus?.toUpperCase() == 'REPEATING' && repeat <= 0) {
          repeat = 1;
        }
        final notes = (entryMap['notes'] as String?) ?? '';
        final hidden = (entryMap['hiddenFromStatusLists'] as bool?) ?? false;
        final startDate = _parseFuzzyDate(entryMap['startedAt']);
        final endDate = _parseFuzzyDate(entryMap['completedAt']);
        final rating = score != null && score > 0 ? score : null;

        final prev = aggregated[media.id];
        if (prev == null) {
          aggregated[media.id] = (
            media: media,
            status: status,
            progress: progress,
            rating: rating,
            repeat: repeat,
            startDate: startDate,
            endDate: endDate,
            notes: notes,
            hidden: hidden,
            customLists: entryCustom,
          );
        } else {
          final mergedLists = {...prev.customLists, ...entryCustom};
          aggregated[media.id] = (
            media: prev.media,
            status: isCustomList ? prev.status : status,
            progress: progress > prev.progress ? progress : prev.progress,
            rating: prev.rating ?? rating,
            repeat: repeat > prev.repeat ? repeat : prev.repeat,
            startDate: prev.startDate ?? startDate,
            endDate: prev.endDate ?? endDate,
            notes: prev.notes.isNotEmpty ? prev.notes : notes,
            hidden: prev.hidden || hidden,
            customLists: mergedLists,
          );
        }
      }
    }

    var listsChanged = false;
    final nextKnown = discoveredCustomLists.toList()..sort();
    if (nextKnown.length != _mangaCustomLists.length ||
        !_mangaCustomLists.every(discoveredCustomLists.contains)) {
      _mangaCustomLists = nextKnown;
      listsChanged = true;
    }

    for (final listName in nextKnown) {
      await library.addCustomCategory(listName);
    }

    final batch = <TrackedEntry>[];
    final now = DateTime.now();
    for (final item in aggregated.values) {
      final sortedCustom = item.customLists.toList()..sort();
      final aniState = TrackerServiceState(
        service: 'AniList',
        status: item.status,
        chaptersRead: item.progress,
        rating: item.rating,
        rereads: item.repeat,
        startDate: item.startDate,
        endDate: item.endDate,
        notes: item.notes,
        isHidden: item.hidden,
        customLists: sortedCustom,
      );
      final existing = library.stateFor(item.media.id);
      if (existing != null && existing.inStack) {
        // Importing AniList state must never clobber local progress/fields,
        // while syncing custom list tags and backfilling missing reading dates.
        final mergedStart =
            (item.startDate != null &&
                (existing.startDate == null ||
                    item.startDate!.isBefore(existing.startDate!)))
            ? item.startDate
            : existing.startDate;
        final mergedEnd = existing.endDate ?? item.endDate;
        final mergedTags = <String>{
          ...existing.customTags,
          ...sortedCustom,
        }.toList();
        batch.add(
          existing.copyWith(
            startDate: mergedStart,
            endDate: mergedEnd,
            customTags: mergedTags,
            anilistTrackingEnabled: true,
            trackerStates: {...existing.trackerStates, 'AniList': aniState},
          ),
        );
      } else if (existing != null) {
        final mergedTags = <String>{
          ...existing.customTags,
          ...sortedCustom,
        }.toList();
        batch.add(
          existing.copyWith(
            media: item.media,
            inStack: true,
            status: item.status,
            chaptersRead: item.progress,
            chapterReadWatermark: item.progress,
            rating: item.rating,
            clearRating: item.rating == null,
            rereads: item.repeat,
            startDate: item.startDate,
            clearStartDate: item.startDate == null,
            endDate: item.endDate,
            clearEndDate: item.endDate == null,
            notes: item.notes,
            isHidden: item.hidden,
            customTags: mergedTags,
            anilistTrackingEnabled: true,
            addedAt: existing.addedAt ?? now,
            trackerStates: {...existing.trackerStates, 'AniList': aniState},
          ),
        );
      } else {
        batch.add(
          TrackedEntry(
            media: item.media,
            status: item.status,
            chaptersRead: item.progress,
            chapterReadWatermark: item.progress,
            updatedAt: now,
            addedAt: now,
            inStack: true,
            rating: item.rating,
            rereads: item.repeat,
            startDate: item.startDate,
            endDate: item.endDate,
            notes: item.notes,
            isHidden: item.hidden,
            customTags: sortedCustom,
            anilistTrackingEnabled: true,
            trackerStates: {'AniList': aniState},
          ),
        );
      }
    }
    if (batch.isNotEmpty) {
      await library.upsertBatch(batch);
    }
    if (listsChanged) {
      await _persist();
      notifyListeners();
    }
    return aggregated.length;
  }

  /// Fetches a single tracked entry's state (including custom lists) from AniList.
  Future<TrackerServiceState?> fetchMediaListEntry(int anilistMediaId) async {
    if (!isLoggedIn) return null;
    if (_viewerId == null) {
      try {
        await fetchViewer();
      } catch (_) {}
      if (_viewerId == null) return null;
    }
    const query = '''
      query(\$userId: Int, \$mediaId: Int) {
        MediaList(userId: \$userId, mediaId: \$mediaId) {
          status
          score(format: POINT_10_DECIMAL)
          progress
          repeat
          notes
          hiddenFromStatusLists
          customLists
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
    if (response.statusCode == 404) return null;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final msg = _extractHttpError(
        response.body,
        response.statusCode,
        'AniList entry fetch',
      );
      if (msg.toLowerCase().contains('not found')) return null;
      throw Exception(msg);
    }
    final decodedRaw = jsonDecode(response.body);
    if (decodedRaw is! Map<String, dynamic>) {
      throw Exception('AniList returned an invalid entry response.');
    }
    final error = _graphqlError(decodedRaw);
    if (error != null) {
      if (error.toLowerCase().contains('not found')) return null;
      throw Exception(error);
    }
    final data = decodedRaw['data'];
    final raw = data is Map ? data['MediaList'] : null;
    if (raw is! Map) return null;
    final entry = Map<String, dynamic>.from(raw);
    final score = (entry['score'] as num?)?.toDouble();
    final rawStatus = entry['status'] as String?;
    var repeat = (entry['repeat'] as num?)?.toInt() ?? 0;
    if (rawStatus?.toUpperCase() == 'REPEATING' && repeat <= 0) {
      repeat = 1;
    }
    final discovered = <String>{..._mangaCustomLists};
    final entryCustom = _parseCustomLists(
      entry['customLists'],
      knownCollector: discovered,
    );
    final nextKnown = discovered.toList()..sort();
    if (nextKnown.length != _mangaCustomLists.length ||
        !_mangaCustomLists.every(discovered.contains)) {
      _mangaCustomLists = nextKnown;
      await _persist();
      notifyListeners();
    }
    final sortedCustom = entryCustom.toList()..sort();
    return TrackerServiceState(
      service: 'AniList',
      status: _mapAniListStatus(rawStatus),
      chaptersRead: (entry['progress'] as num?)?.toDouble() ?? 0,
      rating: score != null && score > 0 ? score : null,
      rereads: repeat,
      startDate: _parseFuzzyDate(entry['startedAt']),
      endDate: _parseFuzzyDate(entry['completedAt']),
      notes: (entry['notes'] as String?) ?? '',
      isHidden: (entry['hiddenFromStatusLists'] as bool?) ?? false,
      customLists: sortedCustom,
    );
  }

  /// Builds the exact GraphQL `variables` map sent by [saveMediaListEntry].
  /// Exposed so the Tracking popup preview can display the literal payload.
  Map<String, dynamic> buildSaveMediaListPayload({
    required int anilistMediaId,
    required ReadingStatus status,
    required num progress,
    double? score,
    int repeat = 0,
    DateTime? startedAt,
    DateTime? completedAt,
    String notes = '',
    bool hiddenFromStatusLists = false,
    List<String>? customLists,
  }) {
    final safeRepeat = repeat < 0 ? 0 : repeat;
    final scoreRaw = _toScoreRaw(score);
    final cleanedCustomLists = customLists
        ?.map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList()
      ?..sort();
    return <String, dynamic>{
      'mediaId': anilistMediaId,
      'status': _toAniListStatus(status, rereads: safeRepeat),
      'progress': progress.isFinite ? progress.floor().clamp(0, 999999) : 0,
      'repeat': safeRepeat,
      'notes': notes,
      'hiddenFromStatusLists': hiddenFromStatusLists,
      'scoreRaw': ?scoreRaw,
      if (startedAt != null) 'startedAt': _toFuzzyDate(startedAt),
      if (completedAt != null) 'completedAt': _toFuzzyDate(completedAt),
      'customLists': ?cleanedCustomLists,
    };
  }

  /// Pushes reading progress, status, score, dates, re-reads, notes, hidden
  /// flag, and optional [customLists] to AniList via `SaveMediaListEntry`.
  ///
  /// Passing `customLists: null` leaves existing custom list memberships on
  /// AniList untouched.
  Future<bool> saveMediaListEntry({
    required int anilistMediaId,
    required ReadingStatus status,
    required num progress,
    double? score,
    int repeat = 0,
    DateTime? startedAt,
    DateTime? completedAt,
    String notes = '',
    bool hiddenFromStatusLists = false,
    List<String>? customLists,
  }) async {
    if (!isLoggedIn) {
      _lastError = 'Not signed in to AniList.';
      return false;
    }
    final includeCustomLists = customLists != null;
    final mutation = includeCustomLists
        ? '''
      mutation(
        \$mediaId: Int,
        \$status: MediaListStatus,
        \$progress: Int,
        \$scoreRaw: Int,
        \$repeat: Int,
        \$notes: String,
        \$hiddenFromStatusLists: Boolean,
        \$customLists: [String],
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
          customLists: \$customLists,
          startedAt: \$startedAt,
          completedAt: \$completedAt
        ) {
          id
        }
      }
    '''
        : '''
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

    final variables = buildSaveMediaListPayload(
      anilistMediaId: anilistMediaId,
      status: status,
      progress: progress,
      score: score,
      repeat: repeat,
      startedAt: startedAt,
      completedAt: completedAt,
      notes: notes,
      hiddenFromStatusLists: hiddenFromStatusLists,
      customLists: customLists,
    );

    try {
      final response = await _engine.executeHttp(
        () => _client
            .post(
              Uri.parse(AppConstants.anilistGraphqlUrl),
              headers: {
                'Content-Type': 'application/json',
                'Accept': 'application/json',
                'User-Agent': AppConstants.userAgent,
                'Authorization': 'Bearer $_accessToken',
              },
              body: jsonEncode({'query': mutation, 'variables': variables}),
            )
            .timeout(const Duration(seconds: 15)),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        _lastError = _extractHttpError(
          response.body,
          response.statusCode,
          'AniList sync',
        );
        return false;
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        _lastError = 'AniList returned an invalid sync response.';
        return false;
      }
      final errors = decoded['errors'] as List<dynamic>?;
      if (errors != null && errors.isNotEmpty) {
        _lastError = _readGraphqlErrorMessage(errors);
        return false;
      }
      final data = decoded['data'];
      final saved = data is Map ? data['SaveMediaListEntry'] : null;
      if (saved == null) {
        _lastError = 'AniList did not save the entry.';
        return false;
      }
      _lastError = null;
      return true;
    } catch (e) {
      _lastError = _describeError(e);
      return false;
    }
  }

  /// Fetches the AniList `MediaList.id` for [anilistMediaId], or `null` when
  /// the title is not present on the signed-in user's list.
  Future<int?> fetchMediaListEntryId(int anilistMediaId) async {
    if (!isLoggedIn) {
      _lastError = 'Not signed in to AniList.';
      return null;
    }
    if (_viewerId == null) {
      try {
        await fetchViewer();
      } catch (_) {}
      if (_viewerId == null) return null;
    }
    const query = '''
      query(\$userId: Int, \$mediaId: Int) {
        MediaList(userId: \$userId, mediaId: \$mediaId) {
          id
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
              'User-Agent': AppConstants.userAgent,
              'Authorization': 'Bearer $_accessToken',
            },
            body: jsonEncode({
              'query': query,
              'variables': {'userId': _viewerId, 'mediaId': anilistMediaId},
            }),
          )
          .timeout(const Duration(seconds: 15)),
    );
    if (response.statusCode == 404) {
      _lastError = null;
      return null;
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final msg = _extractHttpError(
        response.body,
        response.statusCode,
        'AniList entry lookup',
      );
      if (msg.toLowerCase().contains('not found')) {
        _lastError = null;
        return null;
      }
      throw Exception(msg);
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw Exception('AniList returned an invalid entry response.');
    }
    final error = _graphqlError(decoded);
    if (error != null) {
      if (error.toLowerCase().contains('not found')) {
        _lastError = null;
        return null;
      }
      throw Exception(error);
    }
    final data = decoded['data'];
    final entry = data is Map ? data['MediaList'] : null;
    if (entry is! Map) {
      _lastError = null;
      return null;
    }
    _lastError = null;
    return (entry['id'] as num?)?.toInt();
  }

  /// Removes [anilistMediaId] from the signed-in user's AniList manga list via
  /// `DeleteMediaListEntry`. Treats an already-absent entry as success.
  Future<bool> deleteMediaListEntry(int anilistMediaId) async {
    if (!isLoggedIn) {
      _lastError = 'Not signed in to AniList.';
      return false;
    }
    try {
      final listEntryId = await fetchMediaListEntryId(anilistMediaId);
      if (listEntryId == null) {
        _lastError = null;
        return true;
      }
      const mutation = '''
        mutation(\$id: Int) {
          DeleteMediaListEntry(id: \$id) {
            deleted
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
                'User-Agent': AppConstants.userAgent,
                'Authorization': 'Bearer $_accessToken',
              },
              body: jsonEncode({
                'query': mutation,
                'variables': {'id': listEntryId},
              }),
            )
            .timeout(const Duration(seconds: 15)),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        _lastError = _extractHttpError(
          response.body,
          response.statusCode,
          'AniList delete',
        );
        return false;
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        _lastError = 'AniList returned an invalid delete response.';
        return false;
      }
      final error = _graphqlError(decoded);
      if (error != null) {
        _lastError = error;
        return false;
      }
      final data = decoded['data'];
      final deleted =
          data is Map &&
          data['DeleteMediaListEntry'] is Map &&
          (data['DeleteMediaListEntry'] as Map)['deleted'] == true;
      if (!deleted) {
        _lastError = 'AniList did not delete the entry.';
        return false;
      }
      _lastError = null;
      return true;
    } catch (e) {
      _lastError = _describeError(e);
      return false;
    }
  }

  String _extractHttpError(String body, int statusCode, String context) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final errors = decoded['errors'];
        if (errors is List && errors.isNotEmpty) {
          return _readGraphqlErrorMessage(errors);
        }
      }
    } catch (_) {}
    return '$context failed ($statusCode)';
  }

  int? _toScoreRaw(double? rating) {
    if (rating == null || !rating.isFinite || rating <= 0) return null;
    final canonical = rating.clamp(0.0, 10.0);
    switch (_scoreFormat) {
      case 'POINT_10':
        return (canonical.round() * 10).clamp(0, 100);
      case 'POINT_5':
        // Half-star steps => canonical steps of 1.0.
        return (canonical.round() * 10).clamp(0, 100);
      case 'POINT_3':
        const rawValues = [35, 60, 85];
        final raw = canonical * 10;
        var best = rawValues.first;
        var bestDiff = (raw - best).abs();
        for (final candidate in rawValues.skip(1)) {
          final diff = (raw - candidate).abs();
          if (diff < bestDiff) {
            best = candidate;
            bestDiff = diff;
          }
        }
        return best;
      case 'POINT_100':
      case 'POINT_10_DECIMAL':
      default:
        return (canonical * 10).round().clamp(0, 100);
    }
  }

  String? _graphqlError(Map<String, dynamic> decoded) {
    final errors = decoded['errors'];
    if (errors is List && errors.isNotEmpty) {
      return _readGraphqlErrorMessage(errors);
    }
    return null;
  }

  String _readGraphqlErrorMessage(List<dynamic> errors) {
    for (final error in errors) {
      if (error is Map) {
        final message = error['message']?.toString();
        if (message != null && message.isNotEmpty) return message;
      } else if (error != null) {
        return error.toString();
      }
    }
    return 'AniList request failed';
  }

  String _describeError(Object e) {
    return friendlyErrorMessage(
      e,
      fallback: 'AniList request failed. Check your connection and try again.',
    );
  }

  Set<String> _parseCustomLists(
    dynamic raw, {
    Set<String>? knownCollector,
  }) {
    final enabled = <String>{};
    if (raw is Map) {
      for (final entry in raw.entries) {
        final name = entry.key.toString().trim();
        if (name.isEmpty) continue;
        knownCollector?.add(name);
        if (entry.value == true) {
          enabled.add(name);
        }
      }
    } else if (raw is List) {
      for (final item in raw) {
        final name = item?.toString().trim() ?? '';
        if (name.isEmpty) continue;
        knownCollector?.add(name);
        enabled.add(name);
      }
    }
    return enabled;
  }

  DateTime? _parseFuzzyDate(dynamic raw) {
    if (raw is! Map) return null;
    final y = (raw['year'] as num?)?.toInt();
    if (y == null || y <= 0) return null;
    final rawMonth = (raw['month'] as num?)?.toInt();
    final rawDay = (raw['day'] as num?)?.toInt();
    final m = (rawMonth == null || rawMonth <= 0) ? 1 : rawMonth;
    if (m < 1 || m > 12) return null;
    final d = (rawDay == null || rawDay <= 0) ? 1 : rawDay;
    if (d < 1 || d > 31) return null;
    final daysInMonth = DateTime(y, m + 1, 0).day;
    if (d > daysInMonth) return null;
    return DateTime(y, m, d);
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
    _clientId = null;
    _viewerId = null;
    _viewerName = null;
    _avatarUrl = null;
    _bannerUrl = null;
    _mangaCustomLists = const [];
    _lastError = null;
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.remove(AppConstants.anilistAuthStorageKey);
    notifyListeners();
  }

  /// Fetches whether [mediaId] is in the signed-in user's AniList favourites.
  Future<bool?> fetchIsFavourite(int mediaId) async {
    if (!isLoggedIn || _accessToken == null) return null;
    const query = r'''
      query ($id: Int) {
        Media(id: $id, type: MANGA) {
          id
          isFavourite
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
              'User-Agent': AppConstants.userAgent,
              'Authorization': 'Bearer $_accessToken',
            },
            body: jsonEncode({
              'query': query,
              'variables': {'id': mediaId},
            }),
          )
          .timeout(const Duration(seconds: 12)),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) return null;
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    final data = decoded is Map ? decoded['data'] as Map? : null;
    final media = data?['Media'];
    if (media is Map && media['isFavourite'] is bool) {
      return media['isFavourite'] as bool;
    }
    return null;
  }

  /// Toggles [mediaId] in the signed-in user's AniList manga favourites.
  /// Returns the updated `isFavourite` state.
  Future<bool> toggleFavourite(int mediaId) async {
    if (!isLoggedIn || _accessToken == null) {
      throw StateError('Sign in to AniList first');
    }
    const mutation = r'''
      mutation ($id: Int) {
        ToggleFavourite(mangaId: $id) {
          manga {
            nodes {
              id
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
              'User-Agent': AppConstants.userAgent,
              'Authorization': 'Bearer $_accessToken',
            },
            body: jsonEncode({
              'query': mutation,
              'variables': {'id': mediaId},
            }),
          )
          .timeout(const Duration(seconds: 15)),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('Could not update AniList favourites');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is Map && decoded['errors'] is List && (decoded['errors'] as List).isNotEmpty) {
      throw StateError('AniList rejected favourite update');
    }
    final data = decoded is Map ? decoded['data'] as Map? : null;
    final toggle = data?['ToggleFavourite'] as Map?;
    final manga = toggle?['manga'] as Map?;
    final nodes = manga?['nodes'];
    if (nodes is List) {
      return nodes.any((n) => n is Map && (n['id'] as num?)?.toInt() == mediaId);
    }
    return false;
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
      'defaultStatus': _defaultStatus.name,
      'displayAdultContent': _displayAdultContent,
      if (_mangaCustomLists.isNotEmpty) 'mangaCustomLists': _mangaCustomLists,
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
    String? str(dynamic v) => v is String ? v : null;
    bool? boolean(dynamic v) => v is bool ? v : null;
    _accessToken = str(json['accessToken']);
    final rawExp = str(json['expiresAt']);
    _expiresAt = rawExp != null ? DateTime.tryParse(rawExp) : null;
    _clientId = str(json['clientId']);
    _viewerId = (json['viewerId'] as num?)?.toInt();
    _viewerName = str(json['viewerName']);
    _avatarUrl = str(json['avatarUrl']);
    _bannerUrl = str(json['bannerUrl']);
    const validScoreFormats = {
      'POINT_100',
      'POINT_10_DECIMAL',
      'POINT_10',
      'POINT_5',
      'POINT_3',
    };
    final rawFormat = str(json['scoreFormat']);
    _scoreFormat = validScoreFormats.contains(rawFormat)
        ? rawFormat!
        : 'POINT_10_DECIMAL';
    const validTitleLanguages = {'ROMAJI', 'ENGLISH', 'NATIVE'};
    final rawLang = str(json['titleLanguage']);
    _titleLanguage = validTitleLanguages.contains(rawLang)
        ? rawLang!
        : 'ROMAJI';
    _defaultStatus = ReadingStatus.fromKey(str(json['defaultStatus']));
    _displayAdultContent = boolean(json['displayAdultContent']) ?? false;
    final rawCustom = json['mangaCustomLists'];
    if (rawCustom is List) {
      _mangaCustomLists = rawCustom
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toSet()
          .toList()
        ..sort();
    } else {
      _mangaCustomLists = const [];
    }
  }

  Future<void> _persist() async {
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setString(
      AppConstants.anilistAuthStorageKey,
      jsonEncode(exportBackupMap()),
    );
  }
}
