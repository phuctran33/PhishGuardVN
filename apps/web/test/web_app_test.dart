import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:phishguard_ui/guard_theme.dart';
import 'package:phishguard_web/api_client.dart';
import 'package:phishguard_web/guard_theme.dart';
import 'package:phishguard_web/main.dart';
import 'package:phishguard_web/scan_shield.dart';

import 'api_client_test.dart' show predictionFixture, jsonResponse;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await (FontLoader(guardBodyFont)
          ..addFont(
            rootBundle.load(
              'packages/phishguard_ui/assets/fonts/Roboto-Regular.ttf',
            ),
          )
          ..addFont(
            rootBundle.load(
              'packages/phishguard_ui/assets/fonts/Roboto-Bold.ttf',
            ),
          ))
        .load();
    await (FontLoader(guardHeadingFont)..addFont(
          rootBundle.load(
            'packages/phishguard_ui/assets/fonts/BeVietnamPro-Bold.ttf',
          ),
        ))
        .load();
  });
  Future<void> start(
    WidgetTester tester,
    Future<http.Response> Function(http.Request) post,
  ) async {
    final api = PredictionApi(
      baseUrl: 'http://localhost:8000',
      client: MockClient(
        (r) async => r.method == 'GET'
            ? jsonResponse({'model_ready': true})
            : await post(r),
      ),
    );
    await tester.pumpWidget(PhishGuardApp(api: api));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String key) async {
    final button = find.byKey(Key(key));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  Future<void> check(WidgetTester tester) => tap(tester, 'check-button');

  bool urlFocused(WidgetTester tester) =>
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus;

  testWidgets('empty URL is validated locally without POST', (tester) async {
    var requests = 0;
    await start(tester, (_) async {
      requests++;
      return jsonResponse(predictionFixture());
    });
    await check(tester);
    expect(find.text('Vui lòng nhập một URL.'), findsOneWidget);
    expect(requests, 0);
    final input = find.byKey(const Key('url-input'));
    expect(urlFocused(tester), isTrue);
    await tester.enterText(input, 'example.com');
    await tester.pumpAndSettle();
    expect(find.text('Vui lòng nhập một URL.'), findsNothing);
    expect(requests, 0);
  });

  testWidgets('a malformed port preserves the URL and returns focus', (
    tester,
  ) async {
    var requests = 0;
    await start(tester, (_) async {
      requests++;
      return jsonResponse(predictionFixture());
    });
    const url = 'https://example.org:65536/';
    final input = find.byKey(const Key('url-input'));
    await tester.enterText(input, url);
    await check(tester);
    expect(find.text('Cổng (port) không hợp lệ.'), findsOneWidget);
    expect(tester.widget<TextFormField>(input).controller!.text, url);
    expect(urlFocused(tester), isTrue);
    expect(requests, 0);
  });

  testWidgets('paste fills the field, Enter scans and clear drops the result', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      return call.method == 'Clipboard.getData'
          ? {'text': 'example.com/Login?Q=A'}
          : null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    var requests = 0;
    await start(tester, (request) async {
      requests++;
      expect(request.body, '{"url":"example.com/Login?Q=A"}');
      return jsonResponse(predictionFixture());
    });
    final paste = find.byKey(const Key('paste-url'));
    await tester.ensureVisible(paste);
    await tester.tap(paste);
    await tester.pumpAndSettle();
    final field = tester.widget<TextFormField>(
      find.byKey(const Key('url-input')),
    );
    expect(field.controller!.text, 'example.com/Login?Q=A');
    expect(urlFocused(tester), isTrue);
    expect(requests, 0);
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();
    final result = find.byKey(const Key('prediction-result'));
    expect(result, findsOneWidget);
    expect(requests, 1);
    final clear = find.byKey(const Key('clear-url'));
    await tester.ensureVisible(clear);
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(field.controller!.text, isEmpty);
    expect(urlFocused(tester), isTrue);
    expect(result, findsNothing);
    expect(requests, 1);
  });

  testWidgets('late clipboard response cannot replace freshly typed text', (
    tester,
  ) async {
    final clipboard = Completer<Map<String, String>>();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      return call.method == 'Clipboard.getData' ? await clipboard.future : null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await start(tester, (_) async => throw StateError('Unexpected scan'));
    final paste = find.byKey(const Key('paste-url'));
    await tester.ensureVisible(paste);
    await tester.tap(paste);
    await tester.pump();
    final input = find.byKey(const Key('url-input'));
    await tester.enterText(input, 'example.org');
    clipboard.complete({'text': 'example.com'});
    await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(input).controller!.text, 'example.org');
  });

  testWidgets('late startup health cannot overwrite a successful prediction', (
    tester,
  ) async {
    final health = Completer<http.Response>();
    final api = PredictionApi(
      baseUrl: 'http://localhost:8000',
      client: MockClient(
        (request) async => request.method == 'GET'
            ? await health.future
            : jsonResponse(predictionFixture()),
      ),
    );
    await tester.pumpWidget(PhishGuardApp(api: api));
    await tester.enterText(find.byKey(const Key('url-input')), 'example.com');
    await check(tester);
    expect(find.text('API sẵn sàng'), findsOneWidget);
    health.complete(jsonResponse({'model_ready': false}));
    await tester.pumpAndSettle();
    expect(find.text('API sẵn sàng'), findsOneWidget);
    expect(find.text('API chờ model'), findsNothing);
  });

  testWidgets('cloud startup shares one probe and sends the current URL once', (
    tester,
  ) async {
    final health = Completer<http.Response>();
    final requests = <http.Request>[];
    final api = PredictionApi(
      baseUrl: 'https://api.example.org',
      client: MockClient((request) async {
        requests.add(request);
        return request.method == 'GET'
            ? await health.future
            : jsonResponse(predictionFixture());
      }),
    );
    await tester.pumpWidget(PhishGuardApp(api: api));
    final input = find.byKey(const Key('url-input'));
    final submit = find.byKey(const Key('check-button'));
    await tester.enterText(input, 'example.org');
    await tester.tap(submit);
    await tester.pump();
    await tester.enterText(input, 'example.com');
    await tester.pump();
    await tester.tap(submit);
    await tester.pump();
    expect(requests.map((request) => request.method), ['GET']);
    health.complete(jsonResponse({'model_ready': true}));
    await tester.pumpAndSettle();
    expect(requests.map((request) => request.method), ['GET', 'POST']);
    expect(requests.last.body, '{"url":"example.com"}');
    await tap(tester, 'tech-details');
    expect(find.text('Nhãn mô hình: benign'), findsOneWidget);
  });

  testWidgets(
    'missing scheme is sent unchanged and label/model/score are displayed',
    (tester) async {
      await start(tester, (r) async {
        expect(r.body, '{"url":"example.com"}');
        return jsonResponse(predictionFixture());
      });
      await tester.enterText(find.byKey(const Key('url-input')), 'example.com');
      await check(tester);
      expect(find.byKey(const Key('score-value')), findsNothing);
      await tap(tester, 'tech-details');
      expect(find.text('Nhãn mô hình: benign'), findsOneWidget);
      expect(find.text('0.490000'), findsOneWidget);
      expect(find.text('synthetic_fixture'), findsOneWidget);
      expect(find.text('Chưa thể đánh giá đầy đủ'), findsOneWidget);
      expect(
        find.textContaining('xác minh qua kênh chính thức', findRichText: true),
        findsOneWidget,
      );
    },
  );
  testWidgets('margin UI never uses percentage', (tester) async {
    await start(
      tester,
      (_) async => jsonResponse(
        predictionFixture(kind: 'decision_function', score: 1.25),
      ),
    );
    await tester.enterText(
      find.byKey(const Key('url-input')),
      'https://example.com',
    );
    await check(tester);
    await tap(tester, 'tech-details');
    expect(find.text('1.2500'), findsOneWidget);
    expect(find.text('Biên quyết định'), findsOneWidget);
    expect(find.text('Decision margin · không phải xác suất'), findsOneWidget);
    expect(
      tester
          .widget<Text>(find.byKey(const Key('score-value')))
          .data!
          .contains('%'),
      false,
    );
  });
  testWidgets(
    'stacking shows backend benign above .5 without inferring a label',
    (tester) async {
      await start(
        tester,
        (_) async => jsonResponse({
          ...predictionFixture(score: .6),
          'model': 'teacher_fixture',
          'decision_rule': 'score >= threshold',
          'threshold': .7,
        }),
      );
      await tester.enterText(find.byKey(const Key('url-input')), 'example.com');
      await check(tester);
      await tap(tester, 'tech-details');
      expect(find.text('Nhãn mô hình: benign'), findsOneWidget);
      expect(find.text('0.600000'), findsOneWidget);
      expect(find.text('Quy tắc backend: score ≥ 0.7'), findsOneWidget);
      expect(find.textContaining('chưa được hiệu chuẩn'), findsOneWidget);
      expect(find.text('Nguy cơ cao'), findsNothing);
      expect(find.text('Chưa thể đánh giá đầy đủ'), findsOneWidget);
    },
  );
  testWidgets('invalid URL error keeps input editable', (tester) async {
    await start(
      tester,
      (_) async => jsonResponse({
        'error': {
          'code': 'INVALID_URL',
          'message': 'invalid',
          'reason': 'invalid_port',
        },
      }, 422),
    );
    await tester.enterText(
      find.byKey(const Key('url-input')),
      'http://example.invalid/test',
    );
    await check(tester);
    expect(find.byKey(const Key('prediction-error')), findsOneWidget);
    final edit = find.byKey(const Key('edit-url-button'));
    await tester.ensureVisible(edit);
    await tester.tap(edit);
    await tester.pumpAndSettle();
    expect(urlFocused(tester), isTrue);
    await tester.enterText(find.byKey(const Key('url-input')), 'example.com');
    await tester.pump();
    expect(find.byKey(const Key('prediction-error')), findsNothing);
  });
  testWidgets('offline then retry recovers without rebuilding app', (
    tester,
  ) async {
    var attempts = 0;
    await start(tester, (_) async {
      if (++attempts == 1) throw http.ClientException('offline');
      return jsonResponse(predictionFixture());
    });
    await tester.enterText(find.byKey(const Key('url-input')), 'example.com');
    await check(tester);
    expect(find.textContaining('Không kết nối được máy chủ'), findsOneWidget);
    final retry = find.byKey(const Key('retry-button'));
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('prediction-result')), findsOneWidget);
    expect(attempts, 2);
  });
  testWidgets('loading disables duplicate requests', (tester) async {
    final pending = Completer<http.Response>();
    await start(tester, (_) => pending.future);
    await tester.enterText(find.byKey(const Key('url-input')), 'example.com');
    final button = find.byKey(const Key('check-button'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    expect(find.text('Đang phân tích…'), findsOneWidget);
    pending.complete(jsonResponse(predictionFixture()));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('prediction-result')), findsOneWidget);
  });
  testWidgets('320px mobile layout has no overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await start(tester, (_) async => jsonResponse(predictionFixture()));
    await tester.enterText(find.byKey(const Key('url-input')), 'example.com');
    await check(tester);
    expect(tester.takeException(), isNull);
    final result = find.byKey(const Key('prediction-result'));
    expect(tester.getTopLeft(result).dy, greaterThanOrEqualTo(0));
    expect(tester.getBottomRight(result).dy, lessThanOrEqualTo(844));
  });
  testWidgets('phishing warning has explicit text, icon and red emphasis', (
    tester,
  ) async {
    await start(
      tester,
      (_) async => jsonResponse({
        ...predictionFixture(score: .9),
        'label': 'phishing',
        'model': 'teacher-stacking-v2',
        'decision_rule': 'score >= threshold',
        'threshold': .6945740700635259,
      }),
    );
    await tester.enterText(find.byKey(const Key('url-input')), 'example.com');
    await check(tester);
    final warningText = find.text('Nguy cơ cao');
    expect(warningText, findsOneWidget);
    expect(
      tester.widget<Text>(warningText).style!.color,
      GuardPalette.light.danger,
    );
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    expect(find.textContaining('Dừng trước khi mở'), findsOneWidget);
  });

  testWidgets(
    'product caution is shown above the unchanged benign model label',
    (tester) async {
      await start(
        tester,
        (_) async => jsonResponse({
          ...predictionFixture(score: .3),
          'decision_rule': 'score >= threshold',
          'threshold': .6945740700635259,
          'model': 'teacher-stacking-v2',
          'risk': {
            'risk_level': 'caution',
            'risk_reasons': ['brand_credential_cue'],
            'inspection_complete': true,
            'hostname': 'example.org',
            'policy_version': 'url-risk-v1+brand-preview',
            'model_version': 'teacher-stacking-v2',
            'inspection_engine_version': 'brand-inspection-v3.2.0',
            'capabilities': ['model', 'brand_direct'],
            'scope_limits': [],
            'brand_ids': ['paypal'],
          },
        }),
      );
      await tester.enterText(find.byKey(const Key('url-input')), 'example.org');
      await check(tester);
      expect(find.text('Cần thận trọng'), findsOneWidget);
      expect(find.textContaining('dấu hiệu yêu cầu xác thực'), findsOneWidget);
      expect(find.text('Nhãn mô hình: benign'), findsNothing);
      await tap(tester, 'tech-details');
      expect(find.text('Nhãn mô hình: benign'), findsOneWidget);
      expect(find.text('Cần thận trọng'), findsOneWidget);
    },
  );
  testWidgets(
    '200% text at 320px and reduced motion retain controls without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(320, 844);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await start(tester, (_) async => jsonResponse(predictionFixture()));
      await tester.enterText(find.byKey(const Key('url-input')), 'example.com');
      await check(tester);
      expect(find.byKey(const Key('prediction-result')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  test(
    'light and dark text, status and control roles meet contrast thresholds',
    () {
      double contrast(Color a, Color b) {
        final first = a.computeLuminance();
        final second = b.computeLuminance();
        return first > second
            ? (first + .05) / (second + .05)
            : (second + .05) / (first + .05);
      }

      for (final p in [GuardPalette.light, GuardPalette.dark]) {
        for (final bg in [
          p.canvas,
          p.surface,
          p.panel,
          p.dangerSurface,
          p.signalSurface,
        ]) {
          for (final fg in [p.ink, p.muted]) {
            expect(contrast(fg, bg), greaterThanOrEqualTo(4.5));
          }
        }
        for (final (fg, bg) in [
          (p.onPrimary, p.primary),
          (p.danger, p.dangerSurface),
          (p.signal, p.signalSurface),
          (p.warning, p.warningSurface),
          (p.info, p.infoSurface),
        ]) {
          expect(contrast(fg, bg), greaterThanOrEqualTo(4.5));
        }
        expect(contrast(p.control, p.canvas), greaterThanOrEqualTo(3));
        expect(contrast(p.control, p.surface), greaterThanOrEqualTo(3));
      }
    },
  );

  testWidgets(
    'report and history contain the defanged host and discard input secrets',
    (tester) async {
      String? clipboard;
      var deny = true;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          if (deny) throw PlatformException(code: 'not_allowed');
          clipboard = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await start(tester, (_) async => jsonResponse(predictionFixture()));
      await tester.enterText(
        find.byKey(const Key('url-input')),
        'https://sub.example.com/private-path?token=private-query#private-fragment',
      );
      await check(tester);
      await tap(tester, 'copy-report');
      await tap(tester, 'report-copy');
      expect(find.textContaining('Clipboard chưa khả dụng.'), findsOneWidget);
      expect(clipboard, isNull);
      deny = false;
      await tap(tester, 'report-copy');
      expect(clipboard, contains('sub[.]example[.]com'));
      expect(clipboard, isNot(contains('private-')));
      expect(clipboard, isNot(contains('Brand Detector')));
      expect(clipboard, isNot(contains('Similar Cases')));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tap(tester, 'open-history');
      expect(find.text('sub[.]example[.]com'), findsOneWidget);
      await tap(tester, 'clear-history');
      expect(find.text('sub[.]example[.]com'), findsNothing);
      expect(find.text('Chưa có kết quả trong phiên này.'), findsOneWidget);
    },
  );

  testWidgets(
    'slash focuses URL and Escape dismisses help; theme preserves a pending scan',
    (tester) async {
      final pending = Completer<http.Response>();
      var calls = 0;
      await start(tester, (_) {
        calls++;
        return pending.future;
      });
      final input = find.byKey(const Key('url-input'));
      expect(urlFocused(tester), isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.slash);
      await tester.pump();
      expect(urlFocused(tester), isTrue);
      expect(await tester.sendKeyEvent(LogicalKeyboardKey.slash), isFalse);
      await tester.enterText(input, 'example.com');
      await tap(tester, 'open-help');
      expect(find.text('Trợ giúp và thuật ngữ'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Trợ giúp và thuật ngữ'), findsNothing);
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pump();
      expect(calls, 1);
      await tester.ensureVisible(find.byKey(const Key('theme-menu')));
      await tester.tap(find.byKey(const Key('theme-menu')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<ThemeMode>, 'Tối'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(Theme.of(tester.element(input)).brightness, Brightness.dark);
      expect(
        tester.widget<TextFormField>(input).controller!.text,
        'example.com',
      );
      pending.complete(jsonResponse(predictionFixture()));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('prediction-result')), findsOneWidget);
      expect(calls, 1);
    },
  );

  testWidgets('mascot ticks only while scanning and respects reduced motion', (
    tester,
  ) async {
    Future<void> render(ScanPhase phase, {bool reduced = false}) =>
        tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: Center(
                child: SizedBox.square(
                  dimension: 120,
                  child: ScanShield(phase: phase),
                ),
              ),
            ),
          ),
        );
    await render(ScanPhase.scanning);
    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    await render(ScanPhase.scanning, reduced: true);
    await tester.pumpAndSettle();
    expect(tester.binding.transientCallbackCount, 0);
    await render(ScanPhase.benign);
    await tester.pumpAndSettle();
    expect(tester.binding.transientCallbackCount, 0);
  });
}
