import 'package:dart_nostr/dart_nostr.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/core/constants/app_constants.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/repositories/library_repository.dart';
import 'package:mangrin/data/services/personalization_service.dart';
import 'package:mangrin/data/services/voting/nostr_relay_client.dart';
import 'package:mangrin/data/services/voting/nostr_vote_service.dart';
import 'package:mangrin/data/services/voting/vote_alias_resolver.dart';
import 'package:mangrin/data/services/voting/vote_event_codec.dart';
import 'package:mangrin/data/services/voting/vote_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

MediaItem _sampleMedia({
  String id = 'anilist:12345',
  String source = 'anilist',
  String title = 'Secret Manga Title',
  int? idMal = 2,
  MediaFormat format = MediaFormat.manhwa,
  List<String> genres = const ['Action', 'Fantasy'],
  List<String> tags = const ['Dungeon', 'Leveling'],
  List<MediaExternalLink> externalLinks = const [],
  String? coverUrl = 'https://cdn.example.com/cover.jpg',
  String? bannerUrl = 'https://cdn.example.com/banner.jpg',
  String? siteUrl = 'https://anilist.co/manga/12345',
}) {
  return MediaItem(
    id: id,
    source: source,
    title: title,
    idMal: idMal,
    format: format,
    publishingStatus: PublishingStatus.releasing,
    genres: genres,
    tags: tags,
    externalLinks: externalLinks,
    coverUrl: coverUrl,
    bannerUrl: bannerUrl,
    siteUrl: siteUrl,
  );
}

class _FakeRelayTransport implements VoteRelayTransport {
  List<NostrEvent> eventsToReturn = [];
  bool throwOnQuery = false;
  int queryCount = 0;
  List<List<NostrFilter>> recordedFilters = [];
  List<NostrEvent> publishedEvents = [];
  bool rejectKind31700 = false;
  bool offlineOnPublish = false;

  @override
  Future<void> disconnect() async {}

  @override
  Future<Map<String, RelayAck>> publishEvent({
    required List<String> relays,
    required NostrEvent event,
    NostrEventSigner? signer,
    Duration connectTimeout = const Duration(seconds: 5),
    Duration publishTimeout = const Duration(seconds: 6),
  }) async {
    publishedEvents.add(event);
    if (offlineOnPublish) {
      return {
        for (final url in relays)
          url: RelayAck(
            relayUrl: url,
            accepted: false,
            connectionError: true,
            message: 'Offline',
          ),
      };
    }
    if (rejectKind31700 && event.kind == AppConstants.nostrVoteKind) {
      return {
        for (final url in relays)
          url: RelayAck(
            relayUrl: url,
            accepted: false,
            rejectedByRelay: true,
            message: 'blocked: unsupported event kind',
          ),
      };
    }
    return {
      for (final url in relays)
        url: RelayAck(
          relayUrl: url,
          accepted: true,
          message: '',
        ),
    };
  }

  @override
  Future<List<NostrEvent>> queryEvents({
    required List<String> relays,
    required List<NostrFilter> filters,
    NostrEventSigner? signer,
    Duration connectTimeout = const Duration(seconds: 5),
    Duration queryTimeout = const Duration(seconds: 6),
  }) async {
    queryCount++;
    recordedFilters.add(filters);
    if (throwOnQuery) {
      throw StateError('No Nostr relays reachable.');
    }
    final wantsKind5 = filters.any(
      (f) => f.kinds?.contains(AppConstants.nostrVoteDeleteKind) == true,
    );
    if (wantsKind5) {
      return eventsToReturn
          .where((e) => e.kind == AppConstants.nostrVoteDeleteKind)
          .toList();
    }
    return eventsToReturn
        .where((e) => e.kind != AppConstants.nostrVoteDeleteKind)
        .toList();
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('VoteAliasResolver & privacy', () {
    test('resolves all sources in deterministic priority order', () {
      final resolver = VoteAliasResolver();
      final media = _sampleMedia(
        id: 'anilist:12345',
        idMal: 2,
        externalLinks: const [
          MediaExternalLink(
            site: 'MangaDex',
            url: 'https://mangadex.org/title/a96676e5-8ae2-425e-b549-7f15dd34a6d8/some-slug',
          ),
          MediaExternalLink(
            site: 'Kitsu',
            url: 'https://kitsu.io/manga/berserk',
          ),
          MediaExternalLink(
            site: 'MangaUpdates',
            url: 'https://www.mangaupdates.com/series/abc1234/berserk',
          ),
        ],
      );

      final aliases = resolver.resolveLocal(media);
      expect(aliases.primaryDTag, 'anilist:manga:12345');
      expect(aliases.allITags, [
        'anilist:manga:12345',
        'mal:manga:2',
        'mu:manga:abc1234',
        'kitsu:manga:berserk',
        'mangadex:manga:a96676e5-8ae2-425e-b549-7f15dd34a6d8',
      ]);
    });

    test('falls back in exact priority mal > mu > kitsu > mangadex > source:id', () {
      final resolver = VoteAliasResolver();

      final malFirst = resolver.resolveLocal(
        _sampleMedia(
          id: 'mal:99',
          source: 'mal',
          idMal: 99,
          siteUrl: 'https://myanimelist.net/manga/99',
          externalLinks: const [
            MediaExternalLink(
              site: 'Kitsu',
              url: 'https://kitsu.app/manga/foo-bar',
            ),
          ],
        ),
      );
      expect(malFirst.primaryDTag, 'mal:manga:99');
      expect(malFirst.allITags, ['mal:manga:99', 'kitsu:manga:foo-bar']);

      final muFirst = resolver.resolveLocal(
        _sampleMedia(
          id: 'custom:10',
          source: 'custom',
          idMal: null,
          siteUrl: null,
          externalLinks: const [
            MediaExternalLink(
              site: 'MangaDex',
              url: 'https://mangadex.org/title/11111111-2222-3333-4444-555555555555',
            ),
            MediaExternalLink(
              site: 'MangaUpdates',
              url: 'https://www.mangaupdates.com/series.html?id=4242',
            ),
          ],
        ),
      );
      expect(muFirst.primaryDTag, 'mu:manga:4242');
      expect(muFirst.allITags, [
        'mu:manga:4242',
        'mangadex:manga:11111111-2222-3333-4444-555555555555',
      ]);

      final safeFallback = resolver.resolveLocal(
        _sampleMedia(
          id: 'catalog:item-77',
          source: 'catalog',
          idMal: null,
          siteUrl: null,
        ),
      );
      expect(safeFallback.primaryDTag, 'catalog:item-77');
      expect(safeFallback.allITags, ['catalog:item-77']);

      final extFallback = resolver.resolveLocal(
        _sampleMedia(
          id: 'mahomi:mangafire:secret-slug',
          source: 'mahomi:mangafire',
          idMal: null,
          siteUrl: null,
        ),
      );
      expect(extFallback.primaryDTag, startsWith('opaque:'));
      expect(extFallback.primaryDTag, isNot(contains('mangafire')));
      expect(extFallback.primaryDTag, isNot(contains('mahomi')));
    });

    test('lazy enrichment fetches missing cross-source links once and caches', () async {
      var calls = 0;
      final resolver = VoteAliasResolver(
        enricher: (media) async {
          calls++;
          return media.copyWith(
            idMal: 777,
            externalLinks: const [
              MediaExternalLink(
                site: 'MangaDex',
                url: 'https://mangadex.org/title/aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee',
              ),
            ],
          );
        },
      );
      final bare = _sampleMedia(
        id: 'anilist:12345',
        idMal: null,
        externalLinks: const [],
      );
      final first = await resolver.resolve(bare);
      final second = await resolver.resolve(bare);
      expect(calls, 1);
      expect(first.allITags, [
        'anilist:manga:12345',
        'mal:manga:777',
        'mangadex:manga:aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee',
      ]);
      expect(second.allITags, first.allITags);
    });

    test('excludes titles, URLs, and extension names from signed vote events', () async {
      final kp = NostrKeyPairs.generate();
      final signer = NostrLocalKeySigner(kp);
      final media = _sampleMedia(
        title: 'Chainsaw Hidden Title',
        coverUrl: 'https://cdn.secret/cover.png',
        bannerUrl: 'https://cdn.secret/banner.png',
        siteUrl: 'https://anilist.co/manga/12345',
        externalLinks: const [
          MediaExternalLink(
            site: 'MangaDex',
            url: 'https://mangadex.org/title/a96676e5-8ae2-425e-b549-7f15dd34a6d8',
          ),
        ],
      );
      final aliases = VoteAliasResolver().resolveLocal(media);
      final tags = VoteEventCodec.buildKind31700Tags(aliases);

      final event = await VoteEventCodec.buildSignedVoteEvent(
        keyPairs: kp,
        signer: signer,
        kind: AppConstants.nostrVoteKind,
        content: '+',
        tags: tags,
        powBits: 8,
        mediaForPrivacyCheck: media,
        forbiddenValues: const ['mangafire', 'chapter-url'],
      );
      expect(NostrProofOfWork.getDifficulty(event.id!), greaterThanOrEqualTo(8));
      expect(event.isVerified(), isTrue);
      expect(
        event.tags,
        contains(equals(['t', AppConstants.nostrVoteTag])),
      );
      expect(
        event.tags,
        contains(equals(['d', 'anilist:manga:12345'])),
      );
      expect(
        event.tags,
        contains(equals(['i', 'anilist:manga:12345'])),
      );
      expect(
        event.tags,
        contains(equals(['i', 'mangadex:manga:a96676e5-8ae2-425e-b549-7f15dd34a6d8'])),
      );

      final leaked = NostrEvent.fromPartialData(
        kind: AppConstants.nostrVoteKind,
        content: '+',
        keyPairs: kp,
        tags: [
          ['d', 'anilist:manga:12345'],
          ['i', 'https://cdn.secret/cover.png'],
          ['t', AppConstants.nostrVoteTag],
        ],
      );
      expect(
        () => VoteEventCodec.assertPrivacySafe(leaked, media: media),
        throwsStateError,
      );
      expect(() => TitleVote.none.kind17Content, throwsStateError);
    });
  });

  group('Pubkey deduplication & tie-breaking', () {
    test('keeps latest created_at per pubkey and lowest id on ties', () {
      final kpA = NostrKeyPairs.generate();
      final kpB = NostrKeyPairs.generate();
      final kpC = NostrKeyPairs.generate();
      final kpTie = NostrKeyPairs.generate();

      // User A upvotes at t=100, then flips to downvote at t=200.
      final aOld = NostrEvent.fromPartialData(
        kind: 31700,
        content: '+',
        keyPairs: kpA,
        createdAt: DateTime.fromMillisecondsSinceEpoch(100 * 1000),
        tags: const [
          ['d', 'anilist:manga:1'],
          ['i', 'anilist:manga:1'],
          ['t', AppConstants.nostrVoteTag],
        ],
      );
      final aNew = NostrEvent.fromPartialData(
        kind: 31700,
        content: '-',
        keyPairs: kpA,
        createdAt: DateTime.fromMillisecondsSinceEpoch(200 * 1000),
        tags: const [
          ['d', 'anilist:manga:1'],
          ['i', 'anilist:manga:1'],
          ['t', AppConstants.nostrVoteTag],
        ],
      );

      // User B upvotes at t=100, then neutralizes with "0" at t=150.
      final bOld = NostrEvent.fromPartialData(
        kind: 31700,
        content: '+',
        keyPairs: kpB,
        createdAt: DateTime.fromMillisecondsSinceEpoch(100 * 1000),
        tags: const [
          ['d', 'anilist:manga:1'],
          ['i', 'anilist:manga:1'],
          ['t', AppConstants.nostrVoteTag],
        ],
      );
      final bNeutral = NostrEvent.fromPartialData(
        kind: 31700,
        content: '0',
        keyPairs: kpB,
        createdAt: DateTime.fromMillisecondsSinceEpoch(150 * 1000),
        tags: const [
          ['d', 'anilist:manga:1'],
          ['i', 'anilist:manga:1'],
          ['t', AppConstants.nostrVoteTag],
        ],
      );

      // User C upvotes, missing topic tag -> ignored.
      final cInvalid = NostrEvent.fromPartialData(
        kind: 31700,
        content: '+',
        keyPairs: kpC,
        createdAt: DateTime.fromMillisecondsSinceEpoch(100 * 1000),
        tags: const [
          ['d', 'anilist:manga:1'],
          ['i', 'anilist:manga:1'],
        ],
      );

      // User Tie: two events with identical created_at; lowest id must win.
      final tieTime = DateTime.fromMillisecondsSinceEpoch(300 * 1000);
      final tiePlus = NostrEvent.fromPartialData(
        kind: 31700,
        content: '+',
        keyPairs: kpTie,
        createdAt: tieTime,
        tags: const [
          ['d', 'anilist:manga:1'],
          ['i', 'anilist:manga:1'],
          ['t', AppConstants.nostrVoteTag],
        ],
      );
      final tieMinus = NostrEvent.fromPartialData(
        kind: 31700,
        content: '-',
        keyPairs: kpTie,
        createdAt: tieTime,
        tags: const [
          ['d', 'anilist:manga:1'],
          ['i', 'anilist:manga:1'],
          ['t', AppConstants.nostrVoteTag],
        ],
      );
      final expectedTieVote =
          tiePlus.id!.compareTo(tieMinus.id!) < 0 ? TitleVote.up : TitleVote.down;

      final tally = VoteEventCodec.deduplicateAndTally(
        [aOld, aNew, bOld, bNeutral, cInvalid, tiePlus, tieMinus],
        myPubkey: kpTie.public,
      );

      expect(tally.myVote, expectedTieVote);
      expect(tally.upvotes, expectedTieVote == TitleVote.up ? 1 : 0);
      expect(tally.downvotes, expectedTieVote == TitleVote.down ? 2 : 1);
    });

    test('honors same-pubkey NIP-09 deletion on kind 17 and rejects spoofed deletion', () {
      final kpAuthor = NostrKeyPairs.generate();
      final kpAttacker = NostrKeyPairs.generate();
      final kpKept = NostrKeyPairs.generate();

      final deletedVote = NostrEvent.fromPartialData(
        kind: 17,
        content: '+',
        keyPairs: kpAuthor,
        createdAt: DateTime.fromMillisecondsSinceEpoch(100 * 1000),
        tags: const [
          ['i', 'anilist:manga:5'],
          ['t', AppConstants.nostrVoteTag],
        ],
      );
      final ownDelete = NostrEvent.deleteEvent(
        keyPairs: kpAuthor,
        eventIdsToBeDeleted: [deletedVote.id!],
        createdAt: DateTime.fromMillisecondsSinceEpoch(110 * 1000),
      );

      final keptVote = NostrEvent.fromPartialData(
        kind: 17,
        content: '+',
        keyPairs: kpKept,
        createdAt: DateTime.fromMillisecondsSinceEpoch(100 * 1000),
        tags: const [
          ['i', 'anilist:manga:5'],
          ['t', AppConstants.nostrVoteTag],
        ],
      );
      final spoofedDelete = NostrEvent.deleteEvent(
        keyPairs: kpAttacker,
        eventIdsToBeDeleted: [keptVote.id!],
        createdAt: DateTime.fromMillisecondsSinceEpoch(120 * 1000),
      );

      final tally = VoteEventCodec.deduplicateAndTally(
        [deletedVote, ownDelete, keptVote, spoofedDelete],
        myPubkey: kpAuthor.public,
      );
      expect(tally.upvotes, 1);
      expect(tally.downvotes, 0);
      expect(tally.myVote, TitleVote.none);
      expect(tally.usedFallback, isTrue);
    });
  });

  group('NostrVoteService lifecycle, fallback & caching', () {
    test('persists silently generated keypair and caches tallies within TTL', () async {
      var now = DateTime(2026, 12, 28, 12, 0);
      final transport = _FakeRelayTransport();
      final other = NostrKeyPairs.generate();
      transport.eventsToReturn = [
        NostrEvent.fromPartialData(
          kind: 31700,
          content: '+',
          keyPairs: other,
          createdAt: now.subtract(const Duration(minutes: 1)),
          tags: const [
            ['d', 'anilist:manga:12345'],
            ['i', 'anilist:manga:12345'],
            ['t', AppConstants.nostrVoteTag],
          ],
        ),
      ];

      final service = NostrVoteService(
        transport: transport,
        cacheTtl: const Duration(minutes: 4),
        clock: () => now,
      );
      await service.load();
      final prefs = await SharedPreferences.getInstance();
      final privKey = prefs.getString(AppConstants.nostrPrivateKeyStorageKey);
      expect(privKey, isNotNull);
      expect(NostrKeyPairs.isValidPrivateKey(privKey!), isTrue);

      final media = _sampleMedia();
      final first = await service.fetchVotes(media, allowNetworkEnrichment: false);
      expect(first.upvotes, 1);
      expect(transport.queryCount, 1);
      expect(
        transport.recordedFilters.first.first.toMap()['#i'],
        ['anilist:manga:12345', 'mal:manga:2'],
      );

      // Within TTL: served from cache without hitting relays.
      now = now.add(const Duration(minutes: 2));
      final second = await service.fetchVotes(media, allowNetworkEnrichment: false);
      expect(second.upvotes, 1);
      expect(transport.queryCount, 1);

      // After TTL: queries relays again.
      now = now.add(const Duration(minutes: 3));
      await service.fetchVotes(media, allowNetworkEnrichment: false);
      expect(transport.queryCount, 2);

      // Second instance reloads same persisted keypair.
      final service2 = NostrVoteService(transport: _FakeRelayTransport());
      await service2.load();
      expect(
        prefs.getString(AppConstants.nostrPrivateKeyStorageKey),
        privKey,
      );
    });

    test('falls back to kind 17 and NIP-09 kind 5 deletion when kind 31700 is rejected', () async {
      final transport = _FakeRelayTransport()..rejectKind31700 = true;
      final service = NostrVoteService(transport: transport);
      final media = _sampleMedia();

      final up = await service.setVote(
        media,
        TitleVote.up,
        allowNetworkEnrichment: false,
      );
      expect(up.myVote, TitleVote.up);
      expect(up.net, 1);
      expect(up.usedFallback, isTrue);
      expect(service.usingKind17Fallback, isTrue);
      expect(transport.publishedEvents.map((e) => e.kind).toList(), [31700, 17]);
      expect(transport.publishedEvents[1].content, '+');
      final upEventId = transport.publishedEvents[1].id!;

      // Unvote emits NIP-09 kind 5 deletion referencing the kind-17 event ID.
      final cleared = await service.setVote(
        media,
        TitleVote.none,
        allowNetworkEnrichment: false,
      );
      expect(cleared.myVote, TitleVote.none);
      expect(cleared.net, 0);
      expect(transport.publishedEvents.last.kind, 5);
      expect(
        transport.publishedEvents.last.tags,
        contains(equals(['e', upEventId])),
      );
      expect(
        transport.publishedEvents.where((e) => e.kind == 17 && e.content == ''),
        isEmpty,
      );
    });

    test('rolls back optimistic update when relays are offline', () async {
      final transport = _FakeRelayTransport()..offlineOnPublish = true;
      final service = NostrVoteService(transport: transport);
      final media = _sampleMedia();

      await expectLater(
        service.setVote(
          media,
          TitleVote.up,
          allowNetworkEnrichment: false,
        ),
        throwsA(isA<VotePublishException>()),
      );
      expect(service.peekTally(media.id)?.myVote, TitleVote.none);
      expect(service.peekTally(media.id)?.net ?? 0, 0);
      expect(service.localVoteFor(media.id), TitleVote.none);
    });
  });

  group('Personalization exact vote delta & reversal math', () {
    test('upvote raises and downvote lowers matching genre/tag/format affinities with exact reversal', () async {
      var now = DateTime(2026, 12, 28, 12, 0);
      final library = LibraryRepository();
      await library.load();
      final pers = PersonalizationService(clock: () => now);
      await pers.load();

      final target = _sampleMedia(
        id: 'anilist:100',
        format: MediaFormat.manhwa,
        genres: const ['Sci-Fi', 'Mystery'],
        tags: const ['Time Loop', 'Smart MC'],
      );
      final similar = _sampleMedia(
        id: 'anilist:200',
        format: MediaFormat.manhwa,
        genres: const ['Sci-Fi', 'Mystery'],
        tags: const ['Time Loop'],
      );
      final unrelated = _sampleMedia(
        id: 'anilist:300',
        format: MediaFormat.manga,
        genres: const ['Romance', 'Comedy'],
        tags: const ['School Life'],
      );

      final baseline = pers.buildProfile(library: library);
      expect(baseline.isEmpty, isTrue);

      // Upvote increases genre, pair, tag, and format affinities and ranks similar first.
      await pers.recordVote(target, TitleVote.up);
      final afterUp = pers.buildProfile(library: library);
      expect(afterUp.genreAffinities['sci-fi']!, greaterThan(0));
      expect(afterUp.pairAffinities['mystery+sci-fi']!, greaterThan(0));
      expect(afterUp.tagAffinities['time loop']!, greaterThan(0));
      expect(afterUp.formatAffinities[MediaFormat.manhwa]!, greaterThan(0));
      expect(
        pers.selectForYou(candidates: [unrelated, similar], library: library).first.id,
        'anilist:200',
      );

      // Repeating upvote is idempotent (no double-counting or score inflation).
      await pers.recordVote(target, TitleVote.up);
      final afterRepeatUp = pers.buildProfile(library: library);
      expect(afterRepeatUp.genreAffinities, afterUp.genreAffinities);
      expect(afterRepeatUp.tagAffinities, afterUp.tagAffinities);
      expect(afterRepeatUp.formatAffinities, afterUp.formatAffinities);

      // Flipping up -> down applies exact reversal and symmetric negative weight.
      await pers.recordVote(target, TitleVote.down);
      final afterDown = pers.buildProfile(library: library);
      expect(
        afterDown.genreAffinities['sci-fi']!,
        closeTo(-afterUp.genreAffinities['sci-fi']!, 1e-12),
      );
      expect(
        afterDown.pairAffinities['mystery+sci-fi']!,
        closeTo(-afterUp.pairAffinities['mystery+sci-fi']!, 1e-12),
      );
      expect(
        afterDown.tagAffinities['time loop']!,
        closeTo(-afterUp.tagAffinities['time loop']!, 1e-12),
      );
      expect(
        afterDown.formatAffinities[MediaFormat.manhwa]!,
        closeTo(-afterUp.formatAffinities[MediaFormat.manhwa]!, 1e-12),
      );
      expect(
        pers.selectForYou(candidates: [similar, unrelated], library: library).first.id,
        'anilist:300',
      );

      // Repeated rapid toggling + 45-day jump, then unvote -> exact baseline restoration.
      for (var i = 0; i < 6; i++) {
        await pers.recordVote(target, i.isEven ? TitleVote.up : TitleVote.down);
      }
      now = now.add(const Duration(days: 45));
      await pers.recordVote(target, TitleVote.none);
      final afterReset = pers.buildProfile(library: library);
      expect(afterReset.isEmpty, isTrue);
      expect(afterReset.genreAffinities, isEmpty);
      expect(afterReset.pairAffinities, isEmpty);
      expect(afterReset.tagAffinities, isEmpty);
      expect(afterReset.formatAffinities, isEmpty);
      expect(afterReset.signature, baseline.signature);

      // Incognito and disabled flags prevent mutation.
      await pers.recordVote(target, TitleVote.up, incognito: true);
      expect(pers.voteFor(target.id), TitleVote.none);
      await pers.recordVote(target, TitleVote.up, enabled: false);
      expect(pers.voteFor(target.id), TitleVote.none);
    });
  });
}
