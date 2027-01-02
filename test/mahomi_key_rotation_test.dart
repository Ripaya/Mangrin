import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/data/services/mahomi/mahomi_plugin_compat.dart';
import 'package:mangrin/data/models/media_format.dart';
import 'package:mangrin/data/models/media_item.dart';
import 'package:mangrin/data/models/publishing_status.dart';
import 'package:mangrin/data/services/mahomi_service.dart';

class _FakeLoader extends MahomiBundleLoader {
  int refreshCalls = 0;
  _FakeLoader() : super(driveFileIdOrUrl: null, appVersion: 'test');

  @override
  Future<BundleRefreshResult> refresh({
    bool force = false,
    bool respectInterval = false,
  }) {
    refreshCalls++;
    return Future.value(
      BundleRefreshResult(
        ok: true,
        updated: false,
        skippedUnchanged: false,
        usedFallbackCache: false,
        checkedAt: DateTime.now(),
      ),
    );
  }

  @override
  Future<MahomiBundle?> loadCached() async => null;
}

void main() {
  test('forced refreshBundle calls are single-flight', () async {
    final loader = _FakeLoader();
    final service = MahomiService(bundleLoader: loader);

    final results = await Future.wait([
      service.refreshBundle(force: true),
      service.refreshBundle(force: true),
    ]);
    expect(loader.refreshCalls, 1);
    for (final r in results) {
      expect(r.ok, isTrue);
    }
  });

  test('non-forced refreshBundle is not deduped', () async {
    final loader = _FakeLoader();
    final service = MahomiService(bundleLoader: loader);

    await Future.wait([
      service.refreshBundle(force: false),
      service.refreshBundle(force: false),
    ]);
    expect(loader.refreshCalls, 2);
  });

  test('public entry points still work without a loaded bundle', () async {
    final loader = _FakeLoader();
    final service = MahomiService(bundleLoader: loader);
    const media = MediaItem(
      id: 'anilist:1',
      source: 'anilist',
      title: 'Some Title',
      format: MediaFormat.manga,
      publishingStatus: PublishingStatus.releasing,
    );
    await expectLater(
      service.loadChaptersForMedia(media),
      throwsStateError,
    );
    await expectLater(
      service.searchCandidatesForMedia(media),
      throwsStateError,
    );
  });
}
