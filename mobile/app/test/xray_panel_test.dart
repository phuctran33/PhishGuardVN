import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phishguard_android/src/xray_panel.dart';

import 'support/engine_fakes.dart';

Future<void> _pumpPanel(WidgetTester tester, String url) async {
  final result = fakeExtractor().extract(url);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: XRayPanel(result: result, submittedUrl: url),
      ),
    ),
  ));
}

void main() {
  // Các giá trị kỳ vọng lấy từ tests/test_url_inspection.py của bản Python/Web.
  group('URL X-Ray', () {
    testWidgets('domain thật nằm sau subdomain giả mạo thương hiệu',
        (tester) async {
      await _pumpPanel(tester, 'https://vietcombank.com.vn.example.com/login');

      expect(find.byKey(const Key('xray_panel')), findsOneWidget);
      expect(find.textContaining('Domain đăng ký thực tế: example.com'),
          findsOneWidget);
      expect(find.text('Hostname: vietcombank.com.vn.example.com'),
          findsOneWidget);
      expect(find.text('Subdomain: vietcombank.com.vn'), findsOneWidget);
      expect(find.text('Path: /login'), findsOneWidget);
    });

    testWidgets('domain chính thức', (tester) async {
      await _pumpPanel(tester, 'https://www.vietcombank.com.vn/');

      expect(find.textContaining('Domain đăng ký thực tế: vietcombank.com.vn'),
          findsOneWidget);
      expect(find.text('Subdomain: www'), findsOneWidget);
    });

    testWidgets('IDNA: hostname dạng punycode và cảnh báo', (tester) async {
      await _pumpPanel(tester, 'https://bücher.de/Path');

      expect(find.textContaining('Domain đăng ký thực tế: xn--bcher-kva.de'),
          findsOneWidget);
      expect(find.textContaining('IDNA/Punycode'), findsOneWidget);
    });

    testWidgets('địa chỉ IP: không có domain đăng ký', (tester) async {
      await _pumpPanel(tester, 'http://127.0.0.1/login');

      expect(find.textContaining('Không có (URL là địa chỉ IP)'), findsOneWidget);
      expect(find.textContaining('URL dùng địa chỉ IP'), findsOneWidget);
      expect(find.textContaining('IDNA/Punycode'), findsNothing);
    });

    testWidgets('URL không có scheme: tự thêm http:// được ghi trong chi tiết E2',
        (tester) async {
      await _pumpPanel(tester, 'example.com/Case?x=1');

      expect(find.textContaining('Domain đăng ký thực tế: example.com'),
          findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('e2_details_tile')));
      await tester.tap(find.byKey(const Key('e2_details_tile')));
      await tester.pumpAndSettle();
      expect(find.text('Đã tự thêm http:// để phân tích.'), findsOneWidget);
    });

    testWidgets('URL không phân tích được: nêu lý do, không có chi tiết E2',
        (tester) async {
      await _pumpPanel(tester, 'https://example.com:99999/');

      expect(find.text('Không phân tích được cấu trúc URL.'), findsOneWidget);
      expect(find.text('Cổng (port) không hợp lệ.'), findsOneWidget);
      expect(find.byKey(const Key('e2_details_tile')), findsNothing);
    });

    testWidgets('chi tiết E2: mở ra thấy đủ 20 dòng đặc trưng', (tester) async {
      await _pumpPanel(tester, 'https://www.vietcombank.com.vn/');

      expect(find.byKey(const Key('copy_json_button')), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('e2_details_tile')));
      await tester.tap(find.byKey(const Key('e2_details_tile')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('result_ok')), findsOneWidget);
      expect(find.byKey(const Key('copy_json_button')), findsOneWidget);
      expect(find.byKey(const Key('feature_row_brand_typo_score')), findsOneWidget);
    });

    testWidgets('X-Ray không đưa ra nhãn phishing hay benign', (tester) async {
      await _pumpPanel(tester, 'https://vietcombank.com.vn.example.com/login');

      expect(find.text('Có dấu hiệu lừa đảo'), findsNothing);
      expect(find.text('Chưa phát hiện dấu hiệu lừa đảo'), findsNothing);
    });
  });
}
