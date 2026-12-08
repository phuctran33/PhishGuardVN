import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:phishguard_android/src/extractor_loader.dart';
import 'package:phishguard_android/src/offline_brand_catalog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late OfflineBrandCatalog catalog;
  late LoadedExtractor extractor;

  setUpAll(() async {
    catalog = await OfflineBrandCatalog.load();
    extractor = await loadE2Extractor();
  });

  test('the packaged catalog resolves the same direct brand signals', () {
    final fixtures = jsonDecode(
      File('../../tests/fixtures/brand_product_review.json').readAsStringSync(),
    ) as List<dynamic>;
    expect(catalog.brands.length, greaterThan(1900));
    for (final raw in fixtures.cast<Map<String, dynamic>>()) {
      final host = raw['host'] as String;
      final parsed = extractor.extractor.extract('https://$host/').parsed;
      final evidence = catalog.inspect(parsed);
      final brand = raw['brand'];
      if (brand == null) {
        expect(evidence, isEmpty, reason: host);
      } else {
        final kind = raw['type'] == 'reference_domain_match'
            ? 'Miền khớp danh mục'
            : 'Tên thương hiệu ở miền khác';
        final matches =
            evidence.where((item) => item.id == brand && item.kind == kind);
        expect(matches, isNotEmpty, reason: host);
        if (raw['name'] case final String name) {
          expect(matches.first.brand.name, name);
        }
      }
    }
  });

  test('private suffix yields tenant evidence and no ownership claim', () {
    final parsed =
        extractor.extractor.extract('https://foo.napas.github.io/').parsed;
    final evidence = catalog.inspect(parsed);
    expect(evidence.any((item) => item.kind == 'Miền khớp danh mục'), isFalse);
    expect(evidence.any((item) => item.id == 'napas' && item.zone == 'Tenant'),
        isTrue);
  });
}
