import 'dart:convert';

import 'package:dart_nostr/dart_nostr.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/models/reading_status.dart';
import 'package:mangrin/data/models/tracked_entry.dart';
import 'package:mangrin/data/services/anilist_auth_service.dart';
import 'package:mangrin/data/services/request_engine.dart';
import 'package:mangrin/data/services/voting/nostr_relay_client.dart';
import 'package:mangrin/data/services/voting/vote_models.dart';

MediaItem testMedia({
  String id = 'anilist:123',
  String title = 'Test Manga',
  MediaFormat format = MediaFormat.manga,
  PublishingStatus publishingStatus = PublishingStatus.finished,
  int? totalChapters = 10,
}) {
  return MediaItem(
    id: id,
    source: 'anilist',
    title: title,
    format: format,
    publishingStatus: publishingStatus,
    totalChapters: totalChapters,
  );
}

TrackedEntry testEntry({
  MediaItem? media,
  ReadingStatus status = ReadingStatus.reading,
  double chaptersRead = 0,
  double? chapterReadWatermark,
  double? rating,
  String notes = '',
  int rereads = 0,
  DateTime? startDate,
  DateTime? endDate,
  bool isHidden = false,
  String? sourceExtensionId,
  bool anilistTrackingEnabled = false,
  Map<String, TrackerServiceState> trackerStates = const {},
  Set<String> readChapterKeys = const {},
  Set<String> unreadChapterKeys = const {},
  Set<String> bookmarkedChapterKeys = const {},
  Set<String> downloadedChapterKeys = const {},
}) {
  return TrackedEntry(
    media: media ?? testMedia(),
    status: status,
    chaptersRead: chaptersRead,
    chapterReadWatermark: chapterReadWatermark,
    updatedAt: DateTime(2026, 1, 1),
    rating: rating,
    notes: notes,
    rereads: rereads,
    startDate: startDate,
    endDate: endDate,
    isHidden: isHidden,
    sourceExtensionId: sourceExtensionId,
    anilistTrackingEnabled: anilistTrackingEnabled,
    trackerStates: trackerStates,
    readChapterKeys: readChapterKeys,
    unreadChapterKeys: unreadChapterKeys,
    bookmarkedChapterKeys: bookmarkedChapterKeys,
    downloadedChapterKeys: downloadedChapterKeys,
  );
}

/// In-memory AniList GraphQL endpoint used by service and sync tests.
class MockAniListServer {
  MockAniListServer({
    this.remoteEntry,
    this.scoreFormat = 'POINT_10_DECIMAL',
    this.mediaListCollection,
    this.mangaCustomLists = const [],
  });

  Map<String, dynamic>? remoteEntry;
  String scoreFormat;
  Map<String, dynamic>? mediaListCollection;
  List<String> mangaCustomLists;
  String? mediaListError;
  String? saveError;
  int saveStatus = 200;
  int listStatus = 200;

  final List<Map<String, dynamic>> savePayloads = [];
  final List<Map<String, dynamic>> listPayloads = [];
  final List<Map<String, dynamic>> deletePayloads = [];
  int remoteListEntryId = 555;
  bool deleteResult = true;
  int viewerRequests = 0;

  Future<http.Response> handle(http.Request request) async {
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    final query = body['query'] as String? ?? '';
    if (query.contains('Viewer')) {
      viewerRequests++;
      return _json({
        'data': {
          'Viewer': {
            'id': 77,
            'name': 'Tester',
            'avatar': {'large': 'https://example.com/avatar.png'},
            'bannerImage': null,
            'options': {
              'titleLanguage': 'ROMAJI',
              'displayAdultContent': false,
            },
            'mediaListOptions': {
              'scoreFormat': scoreFormat,
              'mangaList': {'customLists': mangaCustomLists},
            },
          },
        },
      });
    }
    if (query.contains('SaveMediaListEntry')) {
      savePayloads.add(body);
      if (saveError != null) {
        return _json({
          'errors': [
            {'message': saveError},
          ],
        });
      }
      if (saveStatus != 200) {
        return http.Response('server error', saveStatus);
      }
      return _json({
        'data': {
          'SaveMediaListEntry': {'id': 1},
        },
      });
    }
    if (query.contains('MediaListCollection')) {
      return _json({
        'data': {'MediaListCollection': mediaListCollection},
      });
    }
    if (query.contains('DeleteMediaListEntry')) {
      deletePayloads.add(body);
      if (saveError != null) {
        return _json({
          'errors': [
            {'message': saveError},
          ],
        });
      }
      return _json({
        'data': {
          'DeleteMediaListEntry': {'deleted': deleteResult},
        },
      });
    }
    if (query.contains('MediaList(')) {
      listPayloads.add(body);
      if (mediaListError != null) {
        return _json({
          'errors': [
            {'message': mediaListError},
          ],
        });
      }
      if (listStatus != 200) {
        return http.Response('server error', listStatus);
      }
      final payload = remoteEntry == null
          ? null
          : {'id': remoteListEntryId, ...remoteEntry!};
      return _json({
        'data': {'MediaList': payload},
      });
    }
    return _json({
      'errors': [
        {'message': 'Unhandled query'},
      ],
    });
  }

  http.Response _json(Object value) => http.Response(
        jsonEncode(value),
        200,
        headers: const {'content-type': 'application/json'},
      );

  AniListAuthService createService() {
    return AniListAuthService(
      client: MockClient(handle),
      engine: RequestEngine(
        maxConcurrent: 4,
        minSpacing: Duration.zero,
        maxRetries: 0,
      ),
    );
  }

  Future<AniListAuthService> createLoggedInService() async {
    final service = createService();
    final ok = await service.logInWithToken('test-token');
    if (!ok) {
      throw StateError('Mock login failed: ${service.lastError}');
    }
    return service;
  }
}

/// Inert Nostr relay transport so widget tests that open `ContentDetailScreen`
/// never open real WebSockets or leave pending connection-timeout timers.
class InertVoteRelayTransport implements VoteRelayTransport {
  const InertVoteRelayTransport();

  @override
  Future<void> disconnect() async {}

  @override
  Future<Map<String, RelayAck>> publishEvent({
    required List<String> relays,
    required NostrEvent event,
    NostrEventSigner? signer,
    Duration connectTimeout = const Duration(seconds: 5),
    Duration publishTimeout = const Duration(seconds: 6),
  }) async =>
      {
        for (final url in relays)
          url: RelayAck(relayUrl: url, accepted: true, message: ''),
      };

  @override
  Future<List<NostrEvent>> queryEvents({
    required List<String> relays,
    required List<NostrFilter> filters,
    NostrEventSigner? signer,
    Duration connectTimeout = const Duration(seconds: 5),
    Duration queryTimeout = const Duration(seconds: 6),
  }) async =>
      const [];
}
