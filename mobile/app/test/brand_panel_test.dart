import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phishguard_android/src/brand_panel.dart';

import 'support/engine_fakes.dart';

Future<void> _pump(WidgetTester tester, Widget panel) => tester.pumpWidget(
      MaterialApp(home: Scaffold(body: SingleChildScrollView(child: panel))),
    );

Future<void> _pumpUrl(WidgetTester tester, String url) {
  final inspection = fakeExtractor().inspect(url)!;
  return _pump(tester, BrandPanel(status: BrandPanelStatus.ready, inspection: inspection));
}

void main() {
  group('trạng thái không có kết quả', () {
    testWidgets('chờ URL: hướng dẫn và tách khỏi nhãn engine', (tester) async {
      await _pump(tester, const BrandPanel());
      expect(find.byKey(const Key('brand_panel')), findsOneWidget);
      expect(find.textContaining('Xem X-Ray'), findsOneWidget);
      expect(find.textContaining('tách biệt với nhãn'), findsOneWidget);
      expect(find.textContaining('Đang phát triển'), findsNothing);
    });
    testWidgets('URL không phân tích được', (tester) async {
      await _pump(tester, const BrandPanel(status: BrandPanelStatus.invalidUrl));
      expect(find.textContaining('không phân tích được cấu trúc'), findsOneWidget);
    });
    testWidgets('extractor không khả dụng', (tester) async {
      await _pump(tester, const BrandPanel(status: BrandPanelStatus.unavailable));
      expect(find.textContaining('không khả dụng'), findsOneWidget);
    });
    testWidgets('lỗi bất thường không nói gì về kết quả engine', (tester) async {
      await _pump(tester, const BrandPanel(status: BrandPanelStatus.error));
      expect(find.textContaining('Kết quả của engine không bị ảnh hưởng'), findsOneWidget);
    });
  });

  group('kết quả theo reference', () {
    testWidgets('domain chính thức: hiện thương hiệu và domain tham chiếu', (tester) async {
      await _pumpUrl(tester, 'https://www.vietcombank.com.vn/');
      expect(find.byKey(const Key('brand_official_vcb')), findsOneWidget);
      expect(find.text('Khớp domain chính thức · Vietcombank (vietcombank.com.vn)'),
          findsOneWidget);
      expect(find.byKey(const Key('brand_not_official')), findsNothing);
      expect(find.text('Thương hiệu trong domain · Vietcombank'), findsOneWidget);
      expect(find.text('Vị trí: Nhãn domain đăng ký'), findsOneWidget);
    });

    testWidgets('thương hiệu trong subdomain giả: hiện vị trí và domain tham chiếu', (tester) async {
      await _pumpUrl(tester, 'https://vietcombank.com.vn.example.org/login');
      expect(find.byKey(const Key('brand_not_official')), findsOneWidget);
      expect(find.text('Thương hiệu trong subdomain · Vietcombank'), findsOneWidget);
      expect(find.text('Vị trí: Subdomain'), findsWidgets);
      expect(find.text('Chuỗi đối chiếu: vietcombankcomvn'), findsWidgets);
      expect(find.text('Tên thương hiệu khác domain tham chiếu · Vietcombank'), findsOneWidget);
      expect(find.text('Domain tham chiếu: vietcombank.com.vn'), findsOneWidget);
      // Từ khóa đáng ngờ không gắn với brand nào nên dùng chính từ khóa làm tiêu đề.
      expect(find.text('Từ khóa theo quy tắc · login'), findsOneWidget);
      expect(find.text('Vị trí: Path hoặc query'), findsOneWidget);
    });

    testWidgets('gõ sai thương hiệu: hiện khoảng cách chỉnh sửa', (tester) async {
      await _pumpUrl(tester, 'https://vietcombnak.com/');
      expect(find.text('Chuỗi gần giống thương hiệu · Vietcombank'), findsOneWidget);
      expect(find.text('Khoảng cách chỉnh sửa: 1'), findsOneWidget);
    });

    testWidgets('không có tín hiệu: nói rõ, không bịa thương hiệu', (tester) async {
      await _pumpUrl(tester, 'https://example.org/');
      expect(find.text('Chưa nhận diện được tín hiệu thương hiệu.'), findsOneWidget);
      expect(find.byKey(const Key('brand_match_0')), findsNothing);
    });

    testWidgets('luôn kèm giới hạn, SHA-256 và tách khỏi nhãn engine', (tester) async {
      await _pumpUrl(tester, 'https://example.org/');
      expect(find.textContaining('brand-reference-v1 · 1 thương hiệu · offline'), findsOneWidget);
      expect(find.textContaining('không phải dự đoán hay giải thích nội tại ML'), findsOneWidget);
      expect(find.textContaining('không chứng nhận website an toàn'), findsOneWidget);
      expect(find.textContaining('tách biệt với nhãn của Student hoặc Teacher'), findsOneWidget);
      expect(find.textContaining('SHA-256 danh mục · '), findsOneWidget);
      // Không được nói như một nhãn phishing/benign.
      expect(find.textContaining('lừa đảo'), findsNothing);
      expect(find.textContaining('benign'), findsNothing);
    });
  });
}
