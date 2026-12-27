import 'package:dart_nostr/dart_nostr.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/core/constants/app_constants.dart';
import 'package:mangrin/core/theme/mangrin_theme.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/repositories/library_repository.dart';
import 'package:mangrin/data/services/personalization_service.dart';
import 'package:mangrin/data/services/voting/nostr_relay_client.dart';
import 'package:mangrin/data/services/voting/nostr_vote_service.dart';
import 'package:mangrin/data/services/voting/vote_models.dart';
import 'package:mangrin/features/content/content_detail_screen.dart';
import 'package:mangrin/features/content/widgets/content_vote_pill.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestRelayTransport implements VoteRelayTransport {
  _TestRelayTransport({this.initialEvents = const []});

  bool failPublish = false;
  List<NostrEvent> initialEvents;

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
    return {
      for (final url in relays)
        url: RelayAck(
          relayUrl: url,
          accepted: !failPublish,
          connectionError: failPublish,
          message: failPublish ? 'Offline' : '',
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
    return initialEvents;
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('VoteTally.formatCompact formats counts cleanly', () {
    expect(VoteTally.formatCompact(0), '0');
    expect(VoteTally.formatCompact(12), '12');
    expect(VoteTally.formatCompact(-3), '-3');
    expect(VoteTally.formatCompact(999), '999');
    expect(VoteTally.formatCompact(1000), '1k');
    expect(VoteTally.formatCompact(1200), '1.2k');
    expect(VoteTally.formatCompact(12500), '12.5k');
    expect(VoteTally.formatCompact(-1500), '-1.5k');
    expect(VoteTally.formatCompact(2300000), '2.3m');
  });

  testWidgets('broken-pill displays two separated segments and handles all tap states', (tester) async {
    var netScore = 12;
    var activeVote = TitleVote.none;

    await tester.pumpWidget(
      MaterialApp(
        theme: MangrinTheme.light(),
        home: Scaffold(
          body: Center(
            child: StatefulBuilder(
              builder: (context, setState) => ContentVotePill(
                netScore: netScore,
                vote: activeVote,
                onVoteChanged: (next) {
                  setState(() {
                    if (activeVote == TitleVote.up) netScore--;
                    if (activeVote == TitleVote.down) netScore++;
                    if (next == TitleVote.up) netScore++;
                    if (next == TitleVote.down) netScore--;
                    activeVote = next;
                  });
                },
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('12'), findsOneWidget);
    final upFinder = find.byKey(const ValueKey('vote_pill_up'));
    final downFinder = find.byKey(const ValueKey('vote_pill_down'));

    // Verify narrow visible gap separating the two pill-half segments.
    final upRect = tester.getRect(upFinder);
    final downRect = tester.getRect(downFinder);
    expect(downRect.left - upRect.right, closeTo(4.0, 0.5));

    // Neutral -> Upvote
    await tester.tap(upFinder);
    await tester.pumpAndSettle();
    expect(activeVote, TitleVote.up);
    expect(find.text('13'), findsOneWidget);
    expect(find.byIcon(Icons.thumb_up_rounded), findsOneWidget);
    expect(find.byIcon(Icons.thumb_down_outlined), findsOneWidget);

    // Upvote -> Neutral (unvote)
    await tester.tap(upFinder);
    await tester.pumpAndSettle();
    expect(activeVote, TitleVote.none);
    expect(find.text('12'), findsOneWidget);
    expect(find.byIcon(Icons.thumb_up_outlined), findsOneWidget);

    // Neutral -> Downvote
    await tester.tap(downFinder);
    await tester.pumpAndSettle();
    expect(activeVote, TitleVote.down);
    expect(find.text('11'), findsOneWidget);
    expect(find.byIcon(Icons.thumb_down_rounded), findsOneWidget);

    // Downvote -> Flip to Upvote (net delta +2)
    await tester.tap(upFinder);
    await tester.pumpAndSettle();
    expect(activeVote, TitleVote.up);
    expect(find.text('13'), findsOneWidget);
    expect(find.byIcon(Icons.thumb_up_rounded), findsOneWidget);
    expect(find.byIcon(Icons.thumb_down_outlined), findsOneWidget);
  });

  testWidgets('ContentDetailScreen mounts broken pill top-right, updates personalization, and rolls back on failure', (tester) async {
    final other = NostrKeyPairs.generate();
    final transport = _TestRelayTransport(
      initialEvents: [
        NostrEvent.fromPartialData(
          kind: AppConstants.nostrVoteKind,
          content: '+',
          keyPairs: other,
          tags: const [
            ['d', 'anilist:manga:42'],
            ['i', 'anilist:manga:42'],
            ['t', AppConstants.nostrVoteTag],
          ],
        ),
      ],
    );
    final voteService = NostrVoteService(transport: transport);
    final pers = PersonalizationService();
    final library = LibraryRepository();
    await Future.wait([library.load(), pers.load(), voteService.load()]);

    const media = MediaItem(
      id: 'anilist:42',
      source: 'anilist',
      title: 'Test Title',
      format: MediaFormat.manga,
      publishingStatus: PublishingStatus.releasing,
      genres: ['Action'],
      tags: ['Adventure'],
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: MangrinTheme.light(),
        home: ContentDetailScreen(
          media: media,
          library: library,
          voteService: voteService,
          personalization: pers,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Live count loaded lazily from relay on open.
    expect(find.text('1'), findsOneWidget);

    // Position check: top-right of screen aligned with back button.
    final pillRect = tester.getRect(find.byType(ContentVotePill));
    expect(pillRect.right, closeTo(tester.view.physicalSize.width / tester.view.devicePixelRatio - 16, 1.0));

    // Tap upvote -> succeeds and updates personalization.
    await tester.tap(find.byKey(const ValueKey('vote_pill_up')));
    await tester.pumpAndSettle();
    expect(find.text('2'), findsOneWidget);
    expect(pers.voteFor(media.id), TitleVote.up);

    // Now simulate publish failure on flip to downvote -> rolls back to 2 / up.
    transport.failPublish = true;
    await tester.tap(find.byKey(const ValueKey('vote_pill_down')));
    await tester.pumpAndSettle();
    expect(find.text('2'), findsOneWidget);
    expect(voteService.peekTally(media.id)?.myVote, TitleVote.up);
    expect(pers.voteFor(media.id), TitleVote.up);
  });
}
