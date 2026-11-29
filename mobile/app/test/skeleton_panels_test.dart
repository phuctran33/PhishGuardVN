import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phishguard_android/src/brand_panel.dart';
import 'package:phishguard_android/src/home_page.dart';
import 'package:phishguard_android/src/qr_panel.dart';

import 'support/engine_fakes.dart';

void main() {
  group('QrPanel (khung tuần 8)', () {
    testWidgets('hiển thị đủ 4 bước và ghi rõ đang phát triển', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: QrPanel(engineLabel: 'Student MLP KD int8'),
          ),
        ),
      ));

      expect(find.byKey(const Key('qr_panel')), findsOneWidget);
      expect(find.textContaining('đang phát triển (tuần 9)'), findsOneWidget);
      expect(find.textContaining('Chọn ảnh chứa mã QR'), findsOneWidget);
      expect(find.textContaining('Giải mã ngay trên máy'), findsOneWidget);
      expect(find.textContaining('Xem trước URL đầy đủ'), findsOneWidget);
      expect(
        find.textContaining(
            'phân tích bằng engine đang chọn: Student MLP KD int8'),
        findsOneWidget,
      );
    });

    testWidgets('nút chọn ảnh bị khóa vì chưa triển khai', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: QrPanel(engineLabel: 'x')),
        ),
      ));

      final button =
          tester.widget<FilledButton>(find.byKey(const Key('qr_pick_button')));
      expect(button.onPressed, isNull);
    });
  });

  group('BrandPanel (khung tuần 8)', () {
    testWidgets('ghi rõ chưa tính tín hiệu thương hiệu và tách khỏi nhãn',
        (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: BrandPanel())),
      ));

      expect(find.byKey(const Key('brand_panel')), findsOneWidget);
      expect(find.textContaining('Đang phát triển (tuần 9)'), findsOneWidget);
      expect(find.textContaining('chưa tính tín hiệu thương hiệu nào'),
          findsOneWidget);
      expect(find.textContaining('tách biệt với nhãn'), findsOneWidget);
    });
  });

  group('trên màn hình chính', () {
    testWidgets('hai khung có mặt, không gọi classifier và không tạo kết quả',
        (tester) async {
      final student = FakeStudentClassifier();
      final teacher = FakeTeacherClassifier(fakeExtractor());
      await tester.pumpWidget(MaterialApp(
        home: HomePage(
          runtime: buildRuntime(
              studentClassifier: student, teacherClassifier: teacher),
        ),
      ));
      await tester.pump();

      expect(find.byKey(const Key('brand_panel')), findsOneWidget);
      expect(find.byKey(const Key('qr_panel')), findsOneWidget);
      expect(student.classifyCalls, 0);
      expect(teacher.inferCalls, 0);
      expect(find.byKey(const Key('result_student')), findsNothing);
      expect(find.byKey(const Key('result_teacher')), findsNothing);
    });

    testWidgets('khung QR hiển thị tên engine đang chọn', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: HomePage(runtime: buildRuntime()),
      ));
      await tester.pump();

      expect(find.textContaining('đang chọn: Student MLP KD int8'),
          findsOneWidget);

      await tester.tap(find.byKey(const Key('engine_teacher')));
      await tester.pump();
      expect(find.textContaining('đang chọn: Teacher v2'), findsOneWidget);
    });
  });
}
