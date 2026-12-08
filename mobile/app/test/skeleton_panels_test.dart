// W9: QR và Brand Detector đã được triển khai. Các test "khung tuần 8" (khẳng định tính năng chưa
// hoạt động, nút bị khóa) không còn đúng nên được thay bằng kiểm tra hai khối trên màn hình chính.
// Hành vi chi tiết: qr_panel_test.dart, brand_panel_test.dart, w9_home_integration_test.dart.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phishguard_android/src/home_page.dart';

import 'support/engine_fakes.dart';

void main() {
  group('trên màn hình chính', () {
    testWidgets('hai khối có mặt, không gọi classifier và không tạo kết quả',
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

    testWidgets('khối QR hiển thị tên engine đang chọn', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: HomePage(runtime: buildRuntime()),
      ));
      await tester.pump();

      expect(find.textContaining('sau khi bạn xác nhận · Student MLP KD int8'),
          findsOneWidget);

      await tester.tap(find.byKey(const Key('engine_teacher')));
      await tester.pump();
      expect(find.textContaining('sau khi bạn xác nhận · Teacher v2'), findsOneWidget);
    });
  });
}
