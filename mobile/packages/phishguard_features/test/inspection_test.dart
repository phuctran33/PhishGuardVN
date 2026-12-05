// Đối chiếu Brand Detector / URL X-Ray của Dart với Python (`inspect_url`).
//
// Kỳ vọng nằm trong test/fixtures/inspection_cases.json, sinh bằng
// `python scripts/export_inspection_cases.py` từ chính `inspect_url` của Python.
// Cần PSL thật (assets/) và brand_reference_v1.csv thật như parity_test.dart.
import 'dart:convert';
import 'dart:io';

import 'package:phishguard_features/io.dart';
import 'package:phishguard_features/phishguard_features.dart';
import 'package:phishguard_features/src/brand.dart' show BrandEvent, scanBrandFeatures;
import 'package:test/test.dart';

const double _tol = 1e-9;

void main() {
  final doc = jsonDecode(File('test/fixtures/inspection_cases.json').readAsStringSync())
      as Map<String, dynamic>;
  final cases = (doc['cases'] as List).cast<Map<String, dynamic>>();
  late final E2Extractor ex;

  setUpAll(() => ex = loadExtractorFromRepo());

  test('reference: cùng sha256 và số brand với fixture Python', () {
    expect(ex.reference.sha256Hex, doc['reference_sha256']);
    expect(ex.reference.nBrands, doc['reference_brands']);
  });

  for (final c in cases) {
    final name = c['name'] as String;
    final url = c['url'] as String;
    final exp = c['expected'] as Map<String, dynamic>;

    group('$name ($url)', () {
      late final UrlInspection r;
      setUpAll(() => r = ex.inspect(url)!);

      test('X-Ray: hostname, domain đăng ký, subdomain, path, IP, scheme', () {
        expect(r.parsed.hostname, exp['hostname']);
        expect(r.parsed.registrableDomain, exp['registrable_domain']);
        expect(r.parsed.subdomain, exp['subdomain']);
        expect(r.parsed.path, exp['path']);
        expect(r.parsed.isIp, exp['is_ip']);
        expect(r.parsed.schemeWasAdded, exp['scheme_was_added']);
      });

      test('trạng thái domain theo reference', () {
        expect(r.officialBrands.map((b) => b.brandId).toList(),
            (exp['official_brand_ids'] as List).cast<String>());
        expect(r.referenceSha256, doc['reference_sha256']);
        expect(r.referenceBrands, doc['reference_brands']);
      });

      test('8 brand feature khớp Python và khớp extractor E2', () {
        final features = (exp['features'] as Map<String, dynamic>);
        for (final n in brandFeatureOrder) {
          expect(r.brandFeatures[n], closeTo((features[n] as num).toDouble(), _tol), reason: n);
        }
        final fromExtractor = ex.extract(url).toMap()!;
        for (final n in brandFeatureOrder) {
          expect(r.brandFeatures[n], fromExtractor[n], reason: 'lệch E2: $n');
        }
      });

      test('các tín hiệu khớp Python theo đúng thứ tự', () {
        final expected = (exp['matches'] as List).cast<Map<String, dynamic>>();
        expect(r.matches.length, expected.length,
            reason: r.matches.map((m) => m.rule).join(','));
        for (var i = 0; i < expected.length; i++) {
          final e = expected[i];
          final m = r.matches[i];
          expect(m.rule, e['rule'], reason: 'match[$i]');
          expect(m.brandId, e['brand_id'], reason: 'match[$i]');
          expect(m.brandName, e['brand_name'], reason: 'match[$i]');
          expect(m.key, e['key'], reason: 'match[$i]');
          expect(m.text, e['text'], reason: 'match[$i]');
          expect(m.value, closeTo((e['value'] as num).toDouble(), _tol), reason: 'match[$i]');
          expect(m.distance, e['distance'], reason: 'match[$i]');
        }
      });

      test('mỗi feature bật đều có ít nhất một tín hiệu giải thích', () {
        const ruleOf = {
          'brand_in_domain': 'brand_in_domain',
          'brand_in_subdomain': 'brand_in_subdomain',
          'brand_in_path': 'brand_in_path',
          'brand_domain_mismatch': 'brand_domain_mismatch',
          'brand_typo_score': 'brand_typo_score',
          'homoglyph_brand_hit': 'homoglyph_brand_hit',
        };
        final rules = r.matches.map((m) => m.rule).toSet();
        ruleOf.forEach((feature, rule) {
          if (r.brandFeatures[feature]! > 0) expect(rules, contains(rule), reason: feature);
        });
        final susp = r.matches.where((m) => m.rule == 'susp_token').length;
        expect(susp, r.brandFeatures['susp_token_cnt']!.toInt());
      });
    });
  }

  group('vùng tín hiệu (zone) — bổ sung của Dart, suy ra từ quy tắc quét', () {
    String zoneOf(String url, String rule, {String? key}) => ex
        .inspect(url)!
        .matches
        .firstWhere((m) => m.rule == rule && (key == null || m.key == key))
        .zone;

    test('subdomain giả mạo thương hiệu', () {
      const url = 'https://vietcombank.com.vn.example.com/login';
      expect(zoneOf(url, 'brand_in_subdomain'), 'subdomain');
      expect(zoneOf(url, 'brand_domain_mismatch'), 'subdomain');
      expect(zoneOf(url, 'susp_token', key: 'login'), 'path');
    });
    test('thương hiệu chỉ có trong path/query', () {
      const url = 'https://example.com/vietcombank?login=1';
      expect(zoneOf(url, 'brand_in_path'), 'path');
      expect(zoneOf(url, 'brand_domain_mismatch'), 'path');
    });
    test('gõ sai và homoglyph nằm ở nhãn domain đăng ký', () {
      expect(zoneOf('https://vietcombnak.com/', 'brand_typo_score'), 'domain');
      expect(zoneOf('https://vietc0mbank.top/', 'homoglyph_brand_hit'), 'domain');
    });
    test('từ khóa đáng ngờ ghi vùng đầu tiên có tín hiệu', () {
      const url = 'https://vietcombank-login.top/verify';
      expect(zoneOf(url, 'susp_token', key: 'login'), 'domain');
      expect(zoneOf(url, 'susp_token', key: 'verify'), 'path');
    });
  });

  group('không đổi hành vi hiện có', () {
    test('truyền events không làm đổi giá trị feature', () {
      for (final c in cases) {
        final parsed = ex.parser.parse(c['url'] as String);
        final plain = scanBrandFeatures(parsed, ex.reference);
        final events = <BrandEvent>[];
        final withEvents = scanBrandFeatures(parsed, ex.reference, events: events);
        expect(withEvents, plain, reason: c['name'] as String);
      }
    });
    test('URL không hợp lệ: inspect trả null, giống inspect_url ném lỗi', () {
      expect(ex.inspect('https://example.com:99999/'), isNull);
      expect(ex.inspect('https://'), isNull);
      expect(ex.inspect(''), isNull);
      expect(ex.inspect(null), isNull);
    });
  });
}
