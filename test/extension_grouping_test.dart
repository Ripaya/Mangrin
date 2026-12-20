import 'package:dartotsu_extension_bridge/dartotsu_extension_bridge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangrin/data/services/mihon_extension_service.dart';

void main() {
  test('normalizeBaseName strips trailing language tags', () {
    expect(MihonExtensionService.normalizeBaseName('MangaDex (EN)'), 'MangaDex');
    expect(MihonExtensionService.normalizeBaseName('Comick [all]'), 'Comick');
    expect(MihonExtensionService.normalizeBaseName('WeebCentral (pt-BR)'), 'WeebCentral');
    expect(MihonExtensionService.normalizeBaseName('Asura Scans'), 'Asura Scans');
  });

  test('groupExtensions combines subextensions and puts EN first', () {
    final svc = MihonExtensionService();
    final sources = [
      Source(id: '1', name: 'MangaDex (FR)', lang: 'fr', version: '1.0'),
      Source(id: '2', name: 'MangaDex (EN)', lang: 'en', version: '1.0'),
      Source(id: '3', name: 'MangaDex (ES)', lang: 'es', version: '1.0'),
      Source(id: '4', name: 'Asura Scans', lang: 'en', version: '2.0'),
    ];

    final groups = svc.groupExtensions(sources, sortAlphabetically: true);
    expect(groups.length, 2);
    expect(groups[0].name, 'Asura Scans');
    expect(groups[0].isMulti, false);

    expect(groups[1].name, 'MangaDex');
    expect(groups[1].isMulti, true);
    expect(groups[1].primary.lang, 'en');
    expect(groups[1].langs, ['EN', 'ES', 'FR']);
  });
}
