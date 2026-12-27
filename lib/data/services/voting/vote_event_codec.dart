import 'dart:math' as math;

import 'package:dart_nostr/dart_nostr.dart';

import '../../../core/constants/app_constants.dart';
import '../../models/media_item.dart';
import 'vote_models.dart';

/// Pure event-construction, privacy-validation, and pubkey-deduplication logic
/// for Mangrin Nostr voting.
class VoteEventCodec {
  const VoteEventCodec._();

  static final RegExp _safeAliasRe = RegExp(
    r'^[a-z0-9._-]+(?::[a-z0-9._-]+)+$',
  );
  static final RegExp _hex64Re = RegExp(r'^[0-9a-f]{64}$');
  static final RegExp _digitsRe = RegExp(r'^\d+$');

  static const Set<String> _allowedVoteTagNames = {'d', 'i', 't', 'nonce'};
  static const Set<String> _allowedDeleteTagNames = {'e', 'k', 'nonce'};

  /// Builds tags for addressable kind `31700` vote events.
  static List<List<String>> buildKind31700Tags(ResolvedMediaAliases aliases) {
    return [
      ['d', aliases.primaryDTag],
      for (final id in aliases.allITags) ['i', id],
      ['t', AppConstants.nostrVoteTag],
    ];
  }

  /// Builds tags for NIP-25 fallback kind `17` vote events.
  static List<List<String>> buildKind17Tags(ResolvedMediaAliases aliases) {
    return [
      for (final id in aliases.allITags) ['i', id],
      ['t', AppConstants.nostrVoteTag],
    ];
  }

  /// Builds a signed vote event using `NostrEvent.fromPartialData` and light
  /// NIP-13 PoW via `NostrProofOfWork` (`8..12` leading zero bits).
  static Future<NostrEvent> buildSignedVoteEvent({
    required NostrKeyPairs keyPairs,
    required NostrEventSigner signer,
    required int kind,
    required String content,
    required List<List<String>> tags,
    int powBits = AppConstants.nostrVotePowBits,
    int? minCreatedAtSeconds,
    DateTime? now,
    Duration powTimeout = const Duration(seconds: 2),
    MediaItem? mediaForPrivacyCheck,
    Iterable<String> forbiddenValues = const [],
  }) async {
    if (kind == AppConstants.nostrVoteFallbackKind && content.isEmpty) {
      throw ArgumentError.value(
        content,
        'content',
        'Kind 17 events must never use empty content for unvote.',
      );
    }

    final effectiveNowSec =
        (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
    // Start slightly behind wall clock so NostrProofOfWork's forward timestamp
    // stepping stays close to `now` instead of drifting past relay future caps.
    var baseSec = effectiveNowSec - 90;
    if (minCreatedAtSeconds != null && baseSec <= minCreatedAtSeconds) {
      baseSec = minCreatedAtSeconds + 1;
    }
    final baseCreatedAt = DateTime.fromMillisecondsSinceEpoch(baseSec * 1000);

    // Construct baseline event via NostrEvent.fromPartialData.
    NostrEvent event = NostrEvent.fromPartialData(
      kind: kind,
      content: content,
      keyPairs: keyPairs,
      tags: tags,
      createdAt: baseCreatedAt,
    );

    if (powBits > 0) {
      final targetBits = powBits.clamp(8, 12);
      event = await NostrProofOfWork.mineEvent(
        signer: signer,
        kind: kind,
        content: content,
        tags: tags,
        createdAt: baseCreatedAt,
        targetDifficulty: targetBits,
        timeout: powTimeout,
      );
    }

    assertPrivacySafe(
      event,
      media: mediaForPrivacyCheck,
      forbiddenValues: forbiddenValues,
    );
    return event;
  }

  /// Builds a signed NIP-09 deletion event (`kind 5`) for one or more prior
  /// fallback kind-`17` event IDs.
  static Future<NostrEvent> buildSignedDeleteEvent({
    required NostrKeyPairs keyPairs,
    required List<String> eventIds,
    int targetKind = AppConstants.nostrVoteFallbackKind,
    int? minCreatedAtSeconds,
    DateTime? now,
  }) async {
    final cleanIds = eventIds
        .map((id) => id.trim().toLowerCase())
        .where((id) => _hex64Re.hasMatch(id))
        .toSet()
        .toList(growable: false);
    if (cleanIds.isEmpty) {
      throw ArgumentError('At least one valid event ID is required for NIP-09 deletion.');
    }

    final effectiveNowSec =
        (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
    final createdSec = minCreatedAtSeconds != null
        ? math.max(effectiveNowSec, minCreatedAtSeconds + 1)
        : effectiveNowSec;

    final deleteBase = NostrEvent.deleteEvent(
      keyPairs: keyPairs,
      eventIdsToBeDeleted: cleanIds,
      reasonOfDeletion: '',
      createdAt: DateTime.fromMillisecondsSinceEpoch(createdSec * 1000),
    );
    final tags = [
      ...(deleteBase.tags ?? const <List<String>>[]),
      ['k', '$targetKind'],
    ];
    final event = NostrEvent.fromPartialData(
      kind: AppConstants.nostrVoteDeleteKind,
      content: '',
      keyPairs: keyPairs,
      tags: tags,
      createdAt: DateTime.fromMillisecondsSinceEpoch(createdSec * 1000),
    );
    assertPrivacySafe(event);
    return event;
  }

  /// Builds `NostrFilter` OR-matching `#i` across all resolved aliases.
  static NostrFilter buildQueryFilter(
    ResolvedMediaAliases aliases, {
    List<int> kinds = const [
      AppConstants.nostrVoteKind,
      AppConstants.nostrVoteFallbackKind,
    ],
    int limit = 500,
  }) {
    return NostrFilter(
      kinds: kinds,
      limit: limit,
      additionalFilters: {
        '#i': aliases.allITags,
      },
    );
  }

  /// Strict allowlist privacy assertion ensuring no title, cover URL, chapter
  /// URL, or extension name can ever be published in a Nostr event.
  static void assertPrivacySafe(
    NostrEvent event, {
    MediaItem? media,
    Iterable<String> forbiddenValues = const [],
  }) {
    final kind = event.kind;
    final content = event.content ?? '';
    final tags = event.tags ?? const <List<String>>[];

    if (kind == AppConstants.nostrVoteDeleteKind) {
      if (content.isNotEmpty) {
        throw StateError('NIP-09 delete event content must remain empty.');
      }
      for (final tag in tags) {
        if (tag.length < 2 || !_allowedDeleteTagNames.contains(tag[0])) {
          throw StateError('Disallowed tag in delete event: $tag');
        }
        if (tag[0] == 'e' && !_hex64Re.hasMatch(tag[1])) {
          throw StateError('Invalid event id in delete tag: ${tag[1]}');
        }
        if (tag[0] == 'k' && !_digitsRe.hasMatch(tag[1])) {
          throw StateError('Invalid kind in delete tag: ${tag[1]}');
        }
      }
      return;
    }

    if (content != '+' && content != '-' && content != '0') {
      throw StateError('Unexpected vote event content: "$content"');
    }
    if (kind == AppConstants.nostrVoteFallbackKind && content == '0') {
      throw StateError('Kind 17 events may only carry "+" or "-".');
    }

    for (final tag in tags) {
      if (tag.length < 2 || !_allowedVoteTagNames.contains(tag[0])) {
        throw StateError('Disallowed tag in vote event: $tag');
      }
      final name = tag[0];
      final value = tag[1];
      if (value.contains('http://') || value.contains('https://')) {
        throw StateError('URL leaked into Nostr vote event tag: $tag');
      }
      switch (name) {
        case 'd':
        case 'i':
          if (!_safeAliasRe.hasMatch(value)) {
            throw StateError('Unsafe alias tag value: $value');
          }
          break;
        case 't':
          if (value != AppConstants.nostrVoteTag) {
            throw StateError('Unexpected topic tag: $value');
          }
          break;
        case 'nonce':
          if (!_digitsRe.hasMatch(value)) {
            throw StateError('Invalid nonce tag value: $value');
          }
          break;
      }
    }

    final checks = <String>[
      ...forbiddenValues,
      if (media != null) ...[
        if (media.coverUrl != null) media.coverUrl!,
        if (media.bannerUrl != null) media.bannerUrl!,
        if (media.siteUrl != null) media.siteUrl!,
        if (media.title.trim().length >= 5 && !_digitsRe.hasMatch(media.title.trim()))
          media.title.trim(),
      ],
    ];
    final joinedTags = tags.expand((t) => t).join('\n').toLowerCase();
    for (final raw in checks) {
      final needle = raw.trim().toLowerCase();
      if (needle.isEmpty) continue;
      if (joinedTags.contains(needle) || content.toLowerCase().contains(needle)) {
        throw StateError('Sensitive metadata leaked into Nostr vote event.');
      }
    }
  }

  /// Deduplicates vote events in memory by `pubkey`, keeping the event with
  /// the latest `created_at` (and lexicographically lowest `id` on ties), while
  /// honoring same-pubkey NIP-09 kind-`5` deletions for fallback kind-`17` votes.
  static VoteTally deduplicateAndTally(
    Iterable<NostrEvent> events, {
    required String myPubkey,
    bool verifySignatures = true,
    DateTime? fetchedAt,
  }) {
    final deletedByPubkey = <String, Set<String>>{};
    final voteCandidates = <NostrEvent>[];
    var sawFallback = false;

    for (final event in events) {
      final id = event.id;
      final kind = event.kind;
      final pubkey = event.pubkey;
      if (id == null || id.isEmpty || kind == null || pubkey.isEmpty) continue;
      if (verifySignatures && !event.isVerified()) continue;

      if (kind == AppConstants.nostrVoteDeleteKind) {
        final deleted = deletedByPubkey.putIfAbsent(pubkey, () => <String>{});
        for (final tag in event.tags ?? const <List<String>>[]) {
          if (tag.length >= 2 && tag[0] == 'e') {
            deleted.add(tag[1].trim().toLowerCase());
          }
        }
        continue;
      }

      if (kind != AppConstants.nostrVoteKind &&
          kind != AppConstants.nostrVoteFallbackKind) {
        continue;
      }

      if (!_hasVoteTopicTag(event)) continue;
      if (kind == AppConstants.nostrVoteFallbackKind) {
        sawFallback = true;
      }
      voteCandidates.add(event);
    }

    final latestByPubkey = <String, NostrEvent>{};
    for (final event in voteCandidates) {
      final pubkey = event.pubkey;
      final idLower = event.id!.toLowerCase();

      // Only same-pubkey kind-5 deletions apply, and only to kind-17 events.
      if (event.kind == AppConstants.nostrVoteFallbackKind &&
          (deletedByPubkey[pubkey]?.contains(idLower) ?? false)) {
        continue;
      }

      // Reject unrecognized content early so invalid events never shadow valid ones.
      final vote = _parseVoteContent(event.kind!, event.content);
      if (vote == null) continue;

      final existing = latestByPubkey[pubkey];
      if (existing == null || _isNewerOrTieBreakWinner(event, existing)) {
        latestByPubkey[pubkey] = event;
      }
    }

    var upvotes = 0;
    var downvotes = 0;
    var myVote = TitleVote.none;

    for (final entry in latestByPubkey.entries) {
      final vote = _parseVoteContent(entry.value.kind!, entry.value.content);
      if (vote == TitleVote.up) {
        upvotes++;
      } else if (vote == TitleVote.down) {
        downvotes++;
      }
      if (entry.key == myPubkey && vote != null) {
        myVote = vote;
      }
    }

    return VoteTally(
      upvotes: upvotes,
      downvotes: downvotes,
      myVote: myVote,
      fetchedAt: fetchedAt ?? DateTime.now(),
      usedFallback: sawFallback,
    );
  }

  static bool _hasVoteTopicTag(NostrEvent event) {
    final tags = event.tags ?? const <List<String>>[];
    for (final tag in tags) {
      if (tag.length >= 2 &&
          tag[0] == 't' &&
          tag[1] == AppConstants.nostrVoteTag) {
        return true;
      }
    }
    return false;
  }

  static TitleVote? _parseVoteContent(int kind, String? rawContent) {
    if (rawContent == '+') return TitleVote.up;
    if (rawContent == '-') return TitleVote.down;
    if (kind == AppConstants.nostrVoteKind && rawContent == '0') {
      return TitleVote.none;
    }
    return null;
  }

  /// Returns true when [candidate] wins over [current]:
  /// higher `created_at` (epoch seconds) wins; on ties, lexicographically
  /// lowest `id` wins.
  static bool _isNewerOrTieBreakWinner(
    NostrEvent candidate,
    NostrEvent current,
  ) {
    final candSec = (candidate.createdAt?.millisecondsSinceEpoch ?? 0) ~/ 1000;
    final currSec = (current.createdAt?.millisecondsSinceEpoch ?? 0) ~/ 1000;
    if (candSec != currSec) {
      return candSec > currSec;
    }
    final candId = (candidate.id ?? '').toLowerCase();
    final currId = (current.id ?? '').toLowerCase();
    return candId.compareTo(currId) < 0;
  }
}
