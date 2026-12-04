import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:phishguard_web/api_client.dart';
import 'package:phishguard_web/main.dart';
import 'package:phishguard_web/qr_image.dart';
import 'package:phishguard_web/scan_tools.dart';
import 'package:phishguard_web/workspace_pages.dart';

import 'api_client_test.dart' show jsonResponse, predictionFixture;
import 'week7_test.dart' show inspectionFixture;

const noBrand = {
  'scope': 'rule_based_url_inspection_v3',
  'inspection_engine_version': 'fixture-v3',
  'catalog_version': 'fixture-catalog',
  'catalog_sha256': 'fixture-hash',
  'reference_brands': 1976,
  'official_brand_ids': <String>[],
  'findings_truncated': false,
  'findings': <Object>[],
  'anatomy': {
    'hostname': 'example.org',
    'unicode_hostname': 'example.org',
    'registrable_domain': 'example.org',
    'subdomain': '',
    'scheme': 'https',
    'is_ip': false,
    'scheme_was_added': false,
    'path_present': true,
    'query_present': true,
    'fragment_present': false,
    'userinfo_present': false,
    'script_groups': ['Latin'],
  },
};

Future<void> tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  test(
    'batch review preserves exact path and query while bounding the queue',
    () {
      final review = reviewBatch(
        [
          'https://example.org/A?key=A',
          'https://example.org/A?key=A',
          'https://example.org/a?key=a',
          'ftp://example.org/test',
          'two words',
          for (var i = 0; i < 11; i++) 'https://example.org/path$i',
        ].join('\n'),
      );
      expect(review.urls, hasLength(12));
      expect(review.urls.take(2), [
        'https://example.org/A?key=A',
        'https://example.org/a?key=a',
      ]);
      expect(review.duplicates, 1);
      expect(review.invalid, [4, 5]);
      expect(review.overflow, 1);
    },
  );

  test(
    'real QR decoder reads both safe URL samples and distinguishes plain text',
    () {
      expect(decodeQrImage(makeDemoQr(0)), demoQrTexts[0].$2);
      expect(decodeQrImage(makeDemoQr(2)), demoQrTexts[2].$2);
      expect(() => decodeQrImage(makeDemoQr(1)), throwsA(isA<QrFailure>()));
    },
  );

  test('a missing inspection route falls back and a degraded catalog stays visible', () async {
    final routes = <String>[];
    var unavailable = false;
    final api = PredictionApi(
      useInspectionV3: true,
      baseUrl: 'http://localhost:8000',
      client: MockClient((request) async {
        routes.add(request.url.path);
        if (request.url.path == '/inspect/v3') {
          return jsonResponse({}, unavailable ? 503 : 404);
        }
        return jsonResponse(inspectionFixture());
      }),
    );
    addTearDown(api.close);
    expect((await api.inspect('https://example.com/')).engineVersion, isNull);
    expect(routes, ['/inspect/v3', '/inspect']);
    unavailable = true;
    await expectLater(
      api.inspect('https://example.com/'),
      throwsA(
        isA<ApiFailure>().having(
          (failure) => failure.code,
          'code',
          'INSPECTION_UNAVAILABLE',
        ),
      ),
    );
    expect(routes, ['/inspect/v3', '/inspect', '/inspect/v3']);
  });

  test(
    'POSTs share two slots and a cancelled queued URL never leaves the app',
    () async {
      final gates = <Completer<http.Response>>[];
      final api = PredictionApi(
        baseUrl: 'http://localhost:8000',
        client: MockClient((request) {
          final gate = Completer<http.Response>();
          gates.add(gate);
          return gate.future;
        }),
      );
      addTearDown(api.close);
      final cancel = RequestCancellation();
      final one = api.predict('example.com');
      final two = api.predict('example.org');
      final three = api.predict('example.net', cancellation: cancel);
      final cancelled = expectLater(
        three,
        throwsA(
          isA<ApiFailure>().having(
            (failure) => failure.code,
            'code',
            'CANCELLED',
          ),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(gates, hasLength(2));
      cancel.cancel();
      gates[0].complete(jsonResponse(predictionFixture()));
      gates[1].complete(jsonResponse(predictionFixture()));
      await Future.wait<void>([one.then((_) {}), two.then((_) {}), cancelled]);
      expect(gates, hasLength(2));
    },
  );

  testWidgets(
    'comprehensive passes original input to Teacher, then keeps results across evidence tabs',
    (tester) async {
      tester.view.physicalSize = const Size(1350, 1150);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final paths = <String>[];
      const rawUrl = 'https://example.org/Private?key=Unchanged';
      final api = PredictionApi(
        useInspectionV3: true,
        baseUrl: 'http://localhost:8000',
        client: MockClient((request) async {
          if (request.method == 'GET') {
            return jsonResponse({'model_ready': true});
          }
          paths.add(request.url.path);
          expect(jsonDecode(request.body), {'url': rawUrl});
          return switch (request.url.path) {
            '/predict' => jsonResponse(predictionFixture()),
            '/inspect/v3' => jsonResponse(noBrand),
            '/similar-cases' => jsonResponse({'status': 'empty', 'cases': []}),
            _ => throw StateError(request.url.path),
          };
        }),
      );
      await tester.pumpWidget(PhishGuardApp(api: api));
      await tester.pumpAndSettle();
      expect(paths, isEmpty);
      await tester.enterText(find.byKey(const Key('url-input')), rawUrl);
      await tap(tester, find.text('Phân tích toàn diện'));
      await tap(tester, find.byKey(const Key('include-cases')));
      await tap(tester, find.byKey(const Key('check-button')));
      expect(paths, ['/predict', '/inspect/v3', '/similar-cases']);
      expect(find.byKey(const Key('prediction-result')), findsOneWidget);
      final tabs = find.byKey(const Key('result-tabs'));
      await tap(
        tester,
        find.descendant(of: tabs, matching: find.text('URL X-Ray')),
      );
      expect(find.byKey(const Key('inspection-result')), findsOneWidget);
      await tap(
        tester,
        find.descendant(of: tabs, matching: find.text('Ca tương tự')),
      );
      expect(
        find.textContaining('Chưa tìm thấy ca lịch sử đủ tương tự'),
        findsOneWidget,
      );
      expect(paths, hasLength(3));
    },
  );
}
