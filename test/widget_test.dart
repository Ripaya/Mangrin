import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/news_item.dart';
import 'package:mangrin/data/repositories/library_repository.dart';
import 'package:mangrin/data/repositories/metadata_repository.dart';
import 'package:mangrin/data/repositories/news_repository.dart';
import 'package:mangrin/data/sources/mal_rss_source.dart';
import 'package:mangrin/data/sources/metadata_source.dart';
import 'package:mangrin/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeMetadataSource implements MetadataSource {
  @override
  String get sourceId => 'fake';

  @override
  bool get isConfigured => true;

  @override
  Future<List<MediaItem>> fetchTrending({
    MediaFormat? formatFilter,
    int page = 1,
    int perPage = 24,
  }) async =>
      const [];

  @override
  Future<List<MediaItem>> search(
    String query, {
    MediaFormat? formatFilter,
    int page = 1,
    int perPage = 24,
  }) async =>
      const [];
}

class _FakeNewsSource implements NewsSource {
  @override
  Future<List<NewsItem>> fetchFeed({bool includeFeatured = true}) async =>
      const [];
}

void main() {
  testWidgets('Mangrin renders minimal navigation and loads starter list',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final library = LibraryRepository();
    await library.load();

    await tester.pumpWidget(
      MangrinApp(
        library: library,
        metadata: MetadataRepository(primarySource: _FakeMetadataSource()),
        newsRepository: NewsRepository(source: _FakeNewsSource()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Mangrin'), findsOneWidget);
    expect(find.text('Your reading index is empty'), findsOneWidget);

    await tester.tap(find.text('Load Starter List'));
    await tester.pumpAndSettle();

    expect(find.text('One Piece'), findsOneWidget);
    expect(find.text('Ch. 1132'), findsOneWidget);

    // Tap the first +1 button (One Piece is the most recently updated entry)
    await tester.tap(find.text('+1').first);
    await tester.pumpAndSettle();

    expect(find.text('Ch. 1133'), findsOneWidget);
  });
}
