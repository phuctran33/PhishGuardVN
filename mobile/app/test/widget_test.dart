import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phishguard_android/main.dart';
import 'package:phishguard_android/src/bootstrap.dart';
import 'package:phishguard_android/src/extractor_loader.dart';
import 'package:phishguard_android/src/home_page.dart';
import 'package:phishguard_android/src/offline_brand_catalog.dart';
import 'package:phishguard_android/src/parity_page.dart';
import 'package:phishguard_android/src/student_loader.dart';
import 'package:phishguard_android/src/teacher_contract.dart';
import 'package:phishguard_android/src/teacher_loader.dart';
import 'package:phishguard_features/phishguard_features.dart';

import 'support/engine_fakes.dart';
import 'support/map_bundle.dart';

Future<void> _pumpHome(WidgetTester tester, AppRuntime runtime,
    {bool catalog = false}) async {
  await tester.pumpWidget(MaterialApp(
      home: HomePage(
    runtime: runtime,
    loadBrandCatalog: catalog
        ? () async => OfflineBrandCatalog.fromJson(
            File('assets/brand_catalog_offline.json').readAsStringSync())
        : loadOfflineBrandCatalog,
  )));
}

/// Các test dưới đây kiểm thẻ kết quả Teacher nên chọn Teacher tường minh
/// (mặc định của app là Student).
Future<void> _useTeacher(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('engine_teacher')));
  await tester.pump();
}

Future<void> _analyze(WidgetTester tester, String url) async {
  await tester.enterText(find.byKey(const Key('url_field')), url);
  await tester.tap(find.byKey(const Key('analyze_button')));
  await tester.pump();
}

Map<String, dynamic> _parityCase(
    E2Extractor extractor, String name, String url) {
  final r = extractor.extract(url);
  final p = r.parsed;
  return {
    'name': name,
    'group': 'test',
    'url': url,
    'parsed': {
      'is_valid': p.isValid,
      'error_reason': p.errorReason,
      'hostname': p.hostname,
      'registrable_domain': p.registrableDomain,
      'subdomain': p.subdomain,
      'path': p.path,
      'query': p.query,
      'is_ip': p.isIp,
    },
    'expected': r.isClassifiable
        ? r.toMap()
        : {for (final n in e2FeatureOrder) n: null},
  };
}

AppRuntime _runtimeWith(FakeTeacherClassifier teacher) =>
    buildRuntime(teacherClassifier: teacher);

void main() {
  group('màn hình chính (Teacher chọn tường minh)', () {
    testWidgets(
        'phishing: hiển thị nhãn, điểm, ngưỡng, quy tắc, phiên bản và cảnh báo',
        (tester) async {
      final classifier = FakeTeacherClassifier(fakeExtractor(), phishing: true);
      await _pumpHome(tester, _runtimeWith(classifier));
      await _useTeacher(tester);
      await _analyze(tester, 'https://vietcombank-login.top/verify');

      expect(find.byKey(const Key('result_teacher')), findsOneWidget);
      expect(find.text('Nguy cơ cao'), findsOneWidget);
      expect(find.text('Chưa phát hiện dấu hiệu rõ ràng'), findsNothing);
      final details = find.byKey(const Key('decision_details'));
      expect(find.textContaining('0.910000', findRichText: true), findsNothing);
      await tester.ensureVisible(details);
      await tester.tap(details);
      await tester.pumpAndSettle();
      expect(find.textContaining('0.910000', findRichText: true), findsWidgets);
      expect(find.textContaining('0.6945740700635259', findRichText: true),
          findsWidgets);
      expect(find.textContaining('score >= threshold', findRichText: true),
          findsWidgets);
      expect(find.textContaining(teacherModelVersion, findRichText: true),
          findsWidgets);
      expect(find.textContaining('chưa được hiệu chuẩn'), findsOneWidget);
      expect(find.textContaining('%'), findsNothing);
      expect(classifier.inferCalls, 1);
    });

    testWidgets('benign: nhãn đúng, không khẳng định an toàn', (tester) async {
      await _pumpHome(tester,
          _runtimeWith(FakeTeacherClassifier(fakeExtractor(), phishing: false)),
          catalog: true);
      await _useTeacher(tester);
      await _analyze(tester, 'https://www.vietcombank.com.vn/');

      expect(find.byKey(const Key('result_teacher')), findsOneWidget);
      expect(find.text('Chưa phát hiện dấu hiệu rõ ràng'), findsOneWidget);
      expect(find.text('Nguy cơ cao'), findsNothing);
      expect(find.textContaining('Đã kiểm tra cấu trúc URL'), findsOneWidget);
      expect(find.textContaining('Kiểm tra nguồn gửi trước khi mở'),
          findsOneWidget);
      expect(find.textContaining('%'), findsNothing);
    });

    testWidgets('chi tiết E2: mở ra thấy đủ 20 dòng đặc trưng', (tester) async {
      await _pumpHome(tester, buildRuntime());
      await _useTeacher(tester);
      await _analyze(tester, 'https://vietcombank-login.top/verify');

      expect(find.byKey(const Key('feature_row_url_len')), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('e2_details_tile')));
      await tester.tap(find.byKey(const Key('e2_details_tile')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('result_ok')), findsOneWidget);
      for (final name in e2FeatureOrder) {
        expect(find.byKey(Key('feature_row_$name')), findsOneWidget,
            reason: name);
      }
    });

    testWidgets(
        'URL không phân loại được: báo lỗi, không gọi mô hình, không có dòng đặc trưng',
        (tester) async {
      final classifier = FakeTeacherClassifier(fakeExtractor());
      await _pumpHome(tester, _runtimeWith(classifier));
      await _useTeacher(tester);
      await _analyze(tester, 'https://example.com:99999/');

      expect(find.byKey(const Key('result_invalid')), findsOneWidget);
      expect(find.text('Không phân loại được'), findsOneWidget);
      expect(find.byKey(const Key('result_teacher')), findsNothing);
      expect(find.byKey(const Key('e2_details_tile')), findsNothing);
      expect(find.byKey(const Key('feature_row_url_len')), findsNothing);
      expect(classifier.inferCalls, 0);
    });

    testWidgets('ô trống bị từ chối, không gọi mô hình', (tester) async {
      final classifier = FakeTeacherClassifier(fakeExtractor());
      await _pumpHome(tester, _runtimeWith(classifier));
      await _useTeacher(tester);
      await tester.tap(find.byKey(const Key('analyze_button')));
      await tester.pump();

      expect(find.byKey(const Key('result_invalid')), findsOneWidget);
      expect(find.text('Đầu vào không hợp lệ'), findsOneWidget);
      expect(classifier.inferCalls, 0);
    });

    testWidgets('khoảng trắng hai đầu bị từ chối, không trim ngầm',
        (tester) async {
      final classifier = FakeTeacherClassifier(fakeExtractor());
      await _pumpHome(tester, _runtimeWith(classifier));
      await _useTeacher(tester);
      await _analyze(tester, ' https://example.com/ ');

      expect(find.byKey(const Key('result_invalid')), findsOneWidget);
      expect(find.textContaining('không tự cắt bỏ'), findsOneWidget);
      expect(find.byKey(const Key('result_teacher')), findsNothing);
      expect(classifier.inferCalls, 0);
    });

    testWidgets('lỗi suy luận không bao giờ hiện như một nhãn', (tester) async {
      await _pumpHome(
          tester,
          _runtimeWith(FakeTeacherClassifier(fakeExtractor(),
              failWith: StateError('hỏng'))));
      await _useTeacher(tester);
      await _analyze(tester, 'https://vietcombank-login.top/verify');

      expect(find.byKey(const Key('result_error')), findsOneWidget);
      expect(find.text('Lỗi khi chạy mô hình'), findsOneWidget);
      expect(find.byKey(const Key('result_teacher')), findsNothing);
      expect(find.text('Nguy cơ cao'), findsNothing);
      expect(find.text('Chưa phát hiện dấu hiệu rõ ràng'), findsNothing);
    });

    testWidgets('chân trang hiển thị phiên bản Teacher và thời gian nạp',
        (tester) async {
      await _pumpHome(tester, buildRuntime());

      final details = find.byKey(const Key('runtime_details'));
      await tester.ensureVisible(details);
      await tester.tap(details);
      await tester.pumpAndSettle();
      expect(
          find.textContaining('Teacher $teacherModelVersion',
              findRichText: true),
          findsOneWidget);
      expect(
          find.textContaining('nạp 10 ms', findRichText: true), findsOneWidget);
    });

    testWidgets('chân trang hiển thị cả phiên bản Student', (tester) async {
      await _pumpHome(tester, buildRuntime());

      final details = find.byKey(const Key('runtime_details'));
      await tester.ensureVisible(details);
      await tester.tap(details);
      await tester.pumpAndSettle();
      expect(
          find.textContaining('Student student-mlp-kd-int8-v1',
              findRichText: true),
          findsOneWidget);
    });
  });

  group('khởi tạo ứng dụng', () {
    testWidgets(
        'khởi tạo thành công -> vào màn hình phân tích, Student là mặc định',
        (tester) async {
      await tester.pumpWidget(PhishGuardApp(
        bootstrap: () async => buildRuntime(),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('analyze_button')), findsOneWidget);
      expect(find.byKey(const Key('boot_error')), findsNothing);
      expect(
          tester
              .widget<ChoiceChip>(find.byKey(const Key('engine_student')))
              .selected,
          isTrue);
    });

    testWidgets(
        'Teacher không nạp được nhưng Student nạp được -> app vẫn khởi động',
        (tester) async {
      await tester.pumpWidget(PhishGuardApp(
        bootstrap: () async => buildRuntime(teacher: false),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('boot_error')), findsNothing);
      expect(find.byKey(const Key('analyze_button')), findsOneWidget);
      expect(find.byKey(const Key('engine_error')), findsNothing);
    });

    testWidgets(
        'Student không nạp được nhưng Teacher nạp được -> app vẫn khởi động, báo lỗi Student',
        (tester) async {
      await tester.pumpWidget(PhishGuardApp(
        bootstrap: () async => buildRuntime(student: false),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('boot_error')), findsNothing);
      expect(find.byKey(const Key('engine_error')), findsOneWidget);
    });

    testWidgets(
        'cả hai engine không nạp được -> màn hình lỗi, không có ô phân tích',
        (tester) async {
      await tester.pumpWidget(PhishGuardApp(
        bootstrap: () async => throw const BootstrapFailure(
          TeacherLoadException(
              TeacherLoadFailure.missingAsset, 'thiếu asset thử nghiệm'),
          studentError: StudentLoadException(
              StudentLoadFailure.missingAsset, 'thiếu Student thử nghiệm'),
          teacherError: TeacherLoadException(
              TeacherLoadFailure.missingAsset, 'thiếu asset thử nghiệm'),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('boot_error')), findsOneWidget);
      expect(find.byKey(const Key('retry_button')), findsOneWidget);
      expect(find.byKey(const Key('url_field')), findsNothing);
      expect(find.byKey(const Key('analyze_button')), findsNothing);
      expect(find.byKey(const Key('open_parity_button')), findsNothing);
      expect(find.textContaining('sync_assets.sh'), findsWidgets);
    });

    testWidgets('Thử lại: lần sau thành công thì vào màn hình phân tích',
        (tester) async {
      var calls = 0;
      await tester.pumpWidget(PhishGuardApp(
        bootstrap: () async {
          calls++;
          if (calls == 1) {
            throw const BootstrapFailure(
              TeacherLoadException(
                  TeacherLoadFailure.hashMismatch, 'lệch thử nghiệm'),
              studentError: StudentLoadException(
                  StudentLoadFailure.hashMismatch, 'lệch Student thử nghiệm'),
              teacherError: TeacherLoadException(
                  TeacherLoadFailure.hashMismatch, 'lệch thử nghiệm'),
            );
          }
          return buildRuntime();
        },
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('analyze_button')), findsNothing);

      await tester.tap(find.byKey(const Key('retry_button')));
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(find.byKey(const Key('analyze_button')), findsOneWidget);
    });

    testWidgets(
        'extractor đã nạp: màn hình lỗi cho mở parity E2 (không phải dự đoán)',
        (tester) async {
      final extractor = fakeExtractor();
      await tester.pumpWidget(PhishGuardApp(
        bootstrap: () async => throw BootstrapFailure(
          const TeacherLoadException(
              TeacherLoadFailure.contractMismatch, 'sai hợp đồng thử nghiệm'),
          extractorInfo: LoadedExtractor(extractor, 4, 1, 'a' * 64),
          studentError: const StudentLoadException(
              StudentLoadFailure.contractMismatch, 'sai hợp đồng Student'),
          teacherError: const TeacherLoadException(
              TeacherLoadFailure.contractMismatch, 'sai hợp đồng thử nghiệm'),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('analyze_button')), findsNothing);
      await tester.tap(find.byKey(const Key('open_parity_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('run_parity_button')), findsOneWidget);
    });
  });

  group('parity E2 không bị hồi quy', () {
    testWidgets('trang parity vẫn chạy bộ ca và báo khớp', (tester) async {
      final extractor = fakeExtractor();
      final fixture = {
        'tolerance': 1e-6,
        'cases': [
          _parityCase(extractor, 'ok', 'https://vietcombank-login.top/verify'),
          _parityCase(extractor, 'invalid', 'https://example.com:99999/'),
        ],
      };
      final bundle = MapBundle({
        'assets/mobile_parity_cases.json':
            Uint8List.fromList(utf8.encode(jsonEncode(fixture))),
      });
      await tester.pumpWidget(
          MaterialApp(home: ParityPage(extractor: extractor, bundle: bundle)));
      await tester.tap(find.byKey(const Key('run_parity_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('parity_result')), findsOneWidget);
      expect(find.textContaining('2/2 ca khớp'), findsWidgets);
    });
  });
}
