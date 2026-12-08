// W9: QR từ ảnh -> xem lại -> xác nhận -> phân tích, và Brand Detector, trên màn hình chính.
import 'dart:typed_data';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phishguard_android/src/bootstrap.dart';
import 'package:phishguard_android/src/home_page.dart';
import 'package:phishguard_android/src/offline_brand_catalog.dart';
import 'package:phishguard_android/src/qr_decoder.dart';
import 'package:phishguard_android/src/qr_picker.dart';

import 'support/engine_fakes.dart';

class _Picker implements QrImagePicker {
  @override
  Future<Uint8List?> pick() async => Uint8List.fromList([1, 2, 3]);
}

Future<void> _pump(
  WidgetTester tester,
  AppRuntime runtime, {
  String? qrText,
  QrFailureCode? qrFailure,
  bool catalog = false,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: HomePage(
      runtime: runtime,
      loadBrandCatalog: catalog
          ? () async => OfflineBrandCatalog.fromJson(
              File('assets/brand_catalog_offline.json').readAsStringSync())
          : loadOfflineBrandCatalog,
      qrPicker: _Picker(),
      qrDecode: (_) async => qrText != null
          ? QrDecodeResult.success(qrText)
          : QrDecodeResult.failure(qrFailure ?? QrFailureCode.noQrFound),
    ),
  ));
  await tester.pump();
}

Future<void> _tap(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pump();
  await tester.pump();
}

Future<void> _enter(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(const Key('url_field')), text);
  await tester.pump();
}

String _field(WidgetTester tester) =>
    tester.widget<TextField>(find.byKey(const Key('url_field'))).controller!.text;

void main() {
  group('QR từ ảnh trên màn hình chính', () {
    testWidgets('giải mã xong CHƯA phân tích: chỉ xem trước; xác nhận mới phân tích bằng Student',
        (tester) async {
      final student = FakeStudentClassifier(phishing: true);
      final teacher = FakeTeacherClassifier(fakeExtractor());
      await _pump(tester, buildRuntime(studentClassifier: student, teacherClassifier: teacher),
          qrText: 'https://example.com/login');

      await _tap(tester, 'qr_pick_button');
      expect(find.byKey(const Key('qr_preview')), findsOneWidget);
      expect(_field(tester), isEmpty);
      expect(student.classifyCalls, 0);
      expect(teacher.inferCalls, 0);
      expect(find.byKey(const Key('result_student')), findsNothing);

      await _tap(tester, 'qr_confirm_button');
      expect(_field(tester), 'https://example.com/login');
      expect(student.classifyCalls, 1);
      expect(student.lastUrl, 'https://example.com/login');
      expect(teacher.inferCalls, 0);
      expect(find.byKey(const Key('result_student')), findsOneWidget);
      expect(find.byKey(const Key('qr_preview')), findsNothing);
    });

    testWidgets('đang chọn Teacher: xác nhận QR đi qua Teacher, không qua Student', (tester) async {
      final student = FakeStudentClassifier();
      final teacher = FakeTeacherClassifier(fakeExtractor());
      await _pump(tester, buildRuntime(studentClassifier: student, teacherClassifier: teacher),
          qrText: 'https://example.com/a');
      await _tap(tester, 'engine_teacher');
      await _tap(tester, 'qr_pick_button');
      await _tap(tester, 'qr_confirm_button');

      expect(teacher.inferCalls, 1);
      expect(student.classifyCalls, 0);
      expect(find.byKey(const Key('result_teacher')), findsOneWidget);
    });

    testWidgets('QR chứa văn bản không phải URL: hiện payload, không điền ô nhập, không phân tích',
        (tester) async {
      final student = FakeStudentClassifier();
      await _pump(tester, buildRuntime(studentClassifier: student), qrText: 'example.com/login');
      await _enter(tester, 'https://giu-nguyen.example.com');

      await _tap(tester, 'qr_pick_button');
      expect(find.byKey(const Key('qr_text_preview')), findsOneWidget);
      expect(find.byKey(const Key('qr_confirm_button')), findsNothing);
      expect(_field(tester), 'https://giu-nguyen.example.com');
      expect(student.classifyCalls, 0);
    });

    testWidgets('ảnh lỗi hoặc không có QR: báo lỗi, ô nhập và kết quả không đổi', (tester) async {
      final student = FakeStudentClassifier();
      await _pump(tester, buildRuntime(studentClassifier: student),
          qrFailure: QrFailureCode.noQrFound);
      await _tap(tester, 'qr_pick_button');
      expect(find.byKey(const Key('qr_error')), findsOneWidget);
      expect(find.textContaining('Không tìm thấy QR'), findsOneWidget);
      expect(_field(tester), isEmpty);
      expect(student.classifyCalls, 0);
    });

    testWidgets('Student không khả dụng: xem được payload nhưng không thể xác nhận phân tích',
        (tester) async {
      await _pump(tester, buildRuntime(student: false), qrText: 'https://example.com/');
      await _tap(tester, 'qr_pick_button');
      expect(find.byKey(const Key('qr_preview')), findsOneWidget);
      expect(
          tester.widget<FilledButton>(find.byKey(const Key('qr_confirm_button'))).onPressed, isNull);
    });
  });

  group('Brand Detector trên màn hình chính', () {
    testWidgets('trước khi có URL: khối chờ, chưa quét gì', (tester) async {
      await _pump(tester, buildRuntime());
      expect(find.textContaining('Xem X-Ray'), findsWidgets);
      expect(find.byKey(const Key('brand_match_0')), findsNothing);
    });

    testWidgets('Phân tích: tín hiệu thương hiệu tách biệt với nhãn của engine', (tester) async {
      await _pump(tester, buildRuntime(studentClassifier: FakeStudentClassifier(phishing: false)),
          catalog: true);
      await _enter(tester, 'https://vietcombank.com.vn.example.org/login');
      await _tap(tester, 'analyze_button');

      expect(find.text('Chưa phát hiện dấu hiệu rõ ràng'), findsOneWidget);
      expect(find.text('Tên thương hiệu ở miền khác · Subdomain'), findsOneWidget);
      expect(find.text('Vietcombank'), findsOneWidget);
      expect(find.textContaining('vietcombank.com.vn', findRichText: true), findsWidgets);
    });

    testWidgets('Xem X-Ray: có Brand Detector mà không gọi classifier', (tester) async {
      final student = FakeStudentClassifier();
      await _pump(tester, buildRuntime(studentClassifier: student));
      await _enter(tester, 'https://www.vietcombank.com.vn/');
      await _tap(tester, 'xray_button');

      expect(student.classifyCalls, 0);
      expect(find.text('Khớp domain chính thức · Vietcombank (vietcombank.com.vn)'), findsOneWidget);
    });

    testWidgets('đổi engine không làm đổi kết quả Brand Detector', (tester) async {
      await _pump(tester, buildRuntime());
      await _enter(tester, 'https://vietcombnak.com/');
      await _tap(tester, 'xray_button');
      expect(find.text('Chuỗi gần giống thương hiệu · Vietcombank'), findsOneWidget);

      await _tap(tester, 'engine_teacher');
      expect(find.text('Chuỗi gần giống thương hiệu · Vietcombank'), findsOneWidget);
    });

    testWidgets('URL không phân tích được: Brand Detector nói rõ, không bịa kết quả', (tester) async {
      await _pump(tester, buildRuntime());
      await _enter(tester, 'https://example.com:99999/');
      await _tap(tester, 'analyze_button');
      expect(find.textContaining('Không kiểm tra được thương hiệu'), findsOneWidget);
    });

    testWidgets('extractor không nạp được: Brand Detector báo không khả dụng', (tester) async {
      await _pump(tester, buildRuntime(extractor: false));
      expect(find.textContaining('Brand Detector không khả dụng'), findsOneWidget);
    });
  });
}
