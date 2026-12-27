/// User's vote state for a single title.
enum TitleVote {
  none,
  up,
  down;

  /// Canonical Nostr event content for addressable kind `31700`.
  String get kind31700Content => switch (this) {
        TitleVote.up => '+',
        TitleVote.down => '-',
        TitleVote.none => '0',
      };

  /// Canonical Nostr event content for NIP-25 fallback kind `17`.
  ///
  /// Throws [StateError] for [TitleVote.none] because kind `17` must never
  /// publish empty content `""` for unvote — unvotes must use NIP-09 kind `5`.
  String get kind17Content => switch (this) {
        TitleVote.up => '+',
        TitleVote.down => '-',
        TitleVote.none => throw StateError(
            'Kind 17 unvote must use a NIP-09 deletion event, never empty content.',
          ),
      };

  int get direction => switch (this) {
        TitleVote.up => 1,
        TitleVote.down => -1,
        TitleVote.none => 0,
      };

  static TitleVote fromKey(String? raw) => switch (raw) {
        'up' || '+' => TitleVote.up,
        'down' || '-' => TitleVote.down,
        _ => TitleVote.none,
      };
}

/// Cross-source canonical identifiers resolved lazily for a title.
///
/// Priority order for [primaryDTag]:
/// `anilist > mal > mu > kitsu > mangadex > fallback source:id`.
class ResolvedMediaAliases {
  const ResolvedMediaAliases({
    required this.primaryDTag,
    required this.allITags,
  });

  final String primaryDTag;
  final List<String> allITags;

  bool get isEmpty => primaryDTag.isEmpty || allITags.isEmpty;
}

/// Live vote counts plus the current user's vote for a title.
class VoteTally {
  const VoteTally({
    required this.upvotes,
    required this.downvotes,
    required this.myVote,
    required this.fetchedAt,
    this.usedFallback = false,
  });

  final int upvotes;
  final int downvotes;
  final TitleVote myVote;
  final DateTime fetchedAt;
  final bool usedFallback;

  int get net => upvotes - downvotes;

  factory VoteTally.empty({
    TitleVote myVote = TitleVote.none,
    DateTime? fetchedAt,
  }) {
    return VoteTally(
      upvotes: myVote == TitleVote.up ? 1 : 0,
      downvotes: myVote == TitleVote.down ? 1 : 0,
      myVote: myVote,
      fetchedAt: fetchedAt ?? DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  /// Returns a new [VoteTally] reflecting an optimistic local transition from
  /// [myVote] to [nextVote] without double-counting.
  VoteTally applyOptimistic(TitleVote nextVote) {
    if (nextVote == myVote) return this;
    var up = upvotes;
    var down = downvotes;
    if (myVote == TitleVote.up && up > 0) up--;
    if (myVote == TitleVote.down && down > 0) down--;
    if (nextVote == TitleVote.up) up++;
    if (nextVote == TitleVote.down) down++;
    return VoteTally(
      upvotes: up,
      downvotes: down,
      myVote: nextVote,
      fetchedAt: fetchedAt,
      usedFallback: usedFallback,
    );
  }

  /// Formats integer vote counts compactly (e.g. `12`, `-3`, `1.2k`, `2.5m`).
  static String formatCompact(int count) {
    final abs = count.abs();
    final sign = count < 0 ? '-' : '';
    if (abs < 1000) return '$count';
    if (abs < 1000000) {
      final value = abs / 1000.0;
      final formatted = value >= 100
          ? value.toStringAsFixed(0)
          : _trimTrailingZero(value.toStringAsFixed(1));
      return '$sign${formatted}k';
    }
    final value = abs / 1000000.0;
    final formatted = value >= 100
        ? value.toStringAsFixed(0)
        : _trimTrailingZero(value.toStringAsFixed(1));
    return '$sign${formatted}m';
  }

  static String _trimTrailingZero(String raw) =>
      raw.endsWith('.0') ? raw.substring(0, raw.length - 2) : raw;

  Map<String, dynamic> toJson() => {
        'u': upvotes,
        'd': downvotes,
        'm': myVote.name,
        't': fetchedAt.millisecondsSinceEpoch,
        if (usedFallback) 'f': true,
      };

  static VoteTally? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final u = (raw['u'] as num?)?.toInt();
    final d = (raw['d'] as num?)?.toInt();
    final t = (raw['t'] as num?)?.toInt();
    if (u == null || d == null || t == null) return null;
    return VoteTally(
      upvotes: u < 0 ? 0 : u,
      downvotes: d < 0 ? 0 : d,
      myVote: TitleVote.fromKey(raw['m']?.toString()),
      fetchedAt: DateTime.fromMillisecondsSinceEpoch(t),
      usedFallback: raw['f'] == true,
    );
  }
}

/// Persisted local record of this device's active vote for a title.
class LocalVoteRecord {
  const LocalVoteRecord({
    required this.mediaId,
    required this.vote,
    required this.updatedAt,
    this.lastEventKind,
    this.activeEventId,
    this.lastCreatedAtSeconds,
  });

  final String mediaId;
  final TitleVote vote;
  final DateTime updatedAt;
  final int? lastEventKind;
  final String? activeEventId;
  final int? lastCreatedAtSeconds;

  Map<String, dynamic> toJson() => {
        'v': vote.name,
        't': updatedAt.millisecondsSinceEpoch,
        if (lastEventKind != null) 'k': lastEventKind,
        if (activeEventId != null && activeEventId!.isNotEmpty)
          'e': activeEventId,
        if (lastCreatedAtSeconds != null) 'c': lastCreatedAtSeconds,
      };

  static LocalVoteRecord? fromJson(String mediaId, dynamic raw) {
    if (raw is! Map) return null;
    final t = (raw['t'] as num?)?.toInt();
    if (t == null) return null;
    return LocalVoteRecord(
      mediaId: mediaId,
      vote: TitleVote.fromKey(raw['v']?.toString()),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(t),
      lastEventKind: (raw['k'] as num?)?.toInt(),
      activeEventId: raw['e']?.toString(),
      lastCreatedAtSeconds: (raw['c'] as num?)?.toInt(),
    );
  }
}

/// Per-relay acknowledgement captured during event publish.
class RelayAck {
  const RelayAck({
    required this.relayUrl,
    required this.accepted,
    this.message,
    this.rejectedByRelay = false,
    this.timedOut = false,
    this.connectionError = false,
  });

  final String relayUrl;
  final bool accepted;
  final String? message;

  /// True only when the relay explicitly replied `["OK", id, false, ...]`.
  final bool rejectedByRelay;
  final bool timedOut;
  final bool connectionError;
}

/// Summary returned after publishing a vote or unvote event.
class RelayPublishResult {
  const RelayPublishResult({
    required this.accepted,
    required this.publishedKind,
    required this.relayAcks,
    this.usedFallback = false,
    this.eventId,
    this.createdAtSeconds,
    this.error,
  });

  final bool accepted;
  final int publishedKind;
  final Map<String, RelayAck> relayAcks;
  final bool usedFallback;
  final String? eventId;
  final int? createdAtSeconds;
  final String? error;

  bool get hadExplicitRejection =>
      relayAcks.values.any((ack) => ack.rejectedByRelay);
}

/// Thrown when publishing a vote fails and optimistic UI state is rolled back.
class VotePublishException implements Exception {
  const VotePublishException(this.message, {this.result});

  final String message;
  final RelayPublishResult? result;

  @override
  String toString() => message;
}
