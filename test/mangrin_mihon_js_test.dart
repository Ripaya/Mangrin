import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/data/plugins/runtime/extendable_slot.dart';
import 'package:mangrin/data/plugins/runtime/js_plugin_runtime.dart';
import 'package:mangrin/data/plugins/runtime/plugin_manifest.dart';
import 'package:mangrin/data/plugins/runtime/plugin_permission_bridge.dart';
import 'package:mangrin/data/plugins/security/plugin_trust_models.dart';

void main() {
  final pluginDir = Directory(
    '/data/data/com.termux/files/home/mangrin-plugins/plugins/mangrin_mihon',
  );

  test('official mangrin_mihon main.js executes all API methods inside QuickJS',
      () async {
    final manifest = PluginManifest.parse(
      File('${pluginDir.path}/manifest.json').readAsStringSync(),
    );
    final script = File('${pluginDir.path}/main.js').readAsStringSync();
    expect(manifest.id, NativeAddonPolicy.officialMihonPluginId);
    expect(manifest.hasAgplCompatibleLicense, isTrue);

    final calledMethods = <String>[];
    final slots = ExtendableSlotRegistry();
    final storage = MemoryPluginStorageAdapter();

    Future<String> fakeBridge(String method, String argsJson) async {
      calledMethods.add(method);
      final args = jsonDecode(argsJson) as Map<String, dynamic>;
      switch (method) {
        case 'ping':
          return jsonEncode({'ok': true, 'data': {'platform': 'test'}});
        case 'repos.list':
          return jsonEncode({
            'ok': true,
            'data': [{'url': 'https://example.org/index.min.json', 'name': 'Example'}],
          });
        case 'repos.add':
          return jsonEncode({'ok': true, 'data': {'url': args['url']}});
        case 'repos.remove':
          return jsonEncode({'ok': true, 'data': {'removed': true}});
        case 'repos.refresh':
          return jsonEncode({
            'ok': true,
            'data': [{'pkgName': 'eu.kanade.fake', 'name': 'Fake', 'version': '1.0'}],
          });
        case 'extensions.listAvailable':
          return jsonEncode({
            'ok': true,
            'data': [{'pkgName': 'eu.kanade.fake', 'name': 'Fake', 'version': '1.0'}],
          });
        case 'extensions.listInstalled':
          return jsonEncode({
            'ok': true,
            'data': [
              {
                'pkgName': 'eu.kanade.fake',
                'name': 'Fake',
                'sources': [
                  {
                    'id': '42',
                    'name': 'Fake Reader',
                    'lang': 'en',
                    'baseUrl': 'https://reader.example',
                  }
                ],
              }
            ],
          });
        case 'extensions.install':
        case 'extensions.update':
          return jsonEncode({'ok': true, 'data': {'pkgName': args['pkgName']}});
        case 'extensions.uninstall':
          return jsonEncode({'ok': true, 'data': {'uninstalled': true}});
        case 'settings.get':
          return jsonEncode({
            'ok': true,
            'data': [{'key': 'mirror', 'type': 'list', 'value': 'main'}],
          });
        case 'settings.set':
          return jsonEncode({'ok': true, 'data': {'saved': true}});
        case 'source.popular':
        case 'source.latest':
        case 'source.search':
          return jsonEncode({
            'ok': true,
            'data': {
              'hasNextPage': false,
              'items': [
                {
                  'url': '/m/1',
                  'title': 'Solo Leveling',
                  'thumbnailUrl': 'https://img.example/cover.jpg',
                }
              ],
            },
          });
        case 'source.details':
          return jsonEncode({
            'ok': true,
            'data': {'url': '/m/1', 'title': 'Solo Leveling', 'author': 'Chugong'},
          });
        case 'source.chapters':
          return jsonEncode({
            'ok': true,
            'data': [{'url': '/c/1', 'name': 'Ch 1', 'chapterNumber': 1}],
          });
        case 'source.pages':
          return jsonEncode({
            'ok': true,
            'data': [{'index': 0, 'url': 'https://img.example/0.jpg'}],
          });
        default:
          return jsonEncode({'ok': false, 'error': 'unexpected $method'});
      }
    }

    final rt = JsPluginRuntime(
      manifest: manifest,
      scriptSource: script,
      grantedPermissions: manifest.permissions.toSet(),
      isOfficialVerified: true,
      storage: storage,
      slotRegistry: slots,
      mihonBridge: fakeBridge,
    );
    await rt.start(safeMode: false);

    try {
      final ping = await rt.call('init') as Map;
      expect(ping['platform'], 'test');
      expect(slots.itemsFor('plugins.store.items').length, 1);

      expect((await rt.call('addRepo', ['https://example.org/index.min.json']) as Map)['url'],
          'https://example.org/index.min.json');
      expect((await rt.call('listRepos') as List).length, 1);
      expect((await rt.call('refreshRepos') as List).length, 1);
      expect((await rt.call('removeRepo', ['https://example.org/index.min.json']) as Map)['removed'],
          isTrue);
      expect((await rt.call('listAvailableExtensions') as List).length, 1);
      expect((await rt.call('listInstalledExtensions') as List).length, 1);
      expect((await rt.call('installExtension', ['eu.kanade.fake']) as Map)['pkgName'],
          'eu.kanade.fake');
      expect((await rt.call('updateExtension', ['eu.kanade.fake']) as Map)['pkgName'],
          'eu.kanade.fake');
      expect((await rt.call('uninstallExtension', ['eu.kanade.fake']) as Map)['uninstalled'],
          isTrue);
      expect((await rt.call('getExtensionSettings', ['42']) as List).length, 1);
      expect((await rt.call('setExtensionSetting', ['42', 'mirror', 'alt']) as Map)['saved'],
          isTrue);
      expect(((await rt.call('popular', [{'sourceId': '42', 'page': 1}]) as Map)['items'] as List).length, 1);
      expect(((await rt.call('latest', [{'sourceId': '42', 'page': 1}]) as Map)['items'] as List).length, 1);
      final search = await rt.call('search', [{'query': 'Solo Leveling'}]) as List;
      expect(search.length, 1);
      expect((search.first as Map)['score'], 100);
      expect((await rt.call('details', [{'sourceId': '42', 'url': '/m/1'}]) as Map)['author'],
          'Chugong');
      final ch = await rt.call('loadChapters', [{'sourceId': '42', 'url': '/m/1', 'title': 'Solo Leveling'}]) as Map;
      expect((ch['chapters'] as List).length, 1);
      expect((await rt.call('getPages', [{'sourceId': '42', 'url': '/c/1'}]) as List).length, 1);
    } finally {
      await rt.dispose();
    }

    expect(
      calledMethods,
      containsAll([
        'ping',
        'repos.add',
        'repos.list',
        'repos.refresh',
        'repos.remove',
        'extensions.listAvailable',
        'extensions.listInstalled',
        'extensions.install',
        'extensions.update',
        'extensions.uninstall',
        'settings.get',
        'settings.set',
        'source.popular',
        'source.latest',
        'source.search',
        'source.details',
        'source.chapters',
        'source.pages',
      ]),
    );

    // Unverified/community run never receives mangrin_mihon_bridge.
    final unverified = JsPluginRuntime(
      manifest: manifest,
      scriptSource: script,
      grantedPermissions: manifest.permissions.toSet(),
      isOfficialVerified: false,
      storage: storage,
      slotRegistry: slots,
      mihonBridge: fakeBridge,
    );
    await unverified.start(safeMode: false);
    try {
      await expectLater(() => unverified.call('init'), throwsA(anything));
    } finally {
      await unverified.dispose();
    }
  });
}
