import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phishguard_android/src/bootstrap.dart';
import 'package:phishguard_android/src/home_page.dart';
import 'package:phishguard_android/src/share_channel.dart';

import 'support/engine_fakes.dart';

Future<void> _pump(
  WidgetTester tester,
  AppRuntime runtime, {
  ShareSource? share,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: HomePage(runtime: runtime, shareSource: share),
  ));
  await tester.pump();
}

Future<void> _enter(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(const Key('url_field')), text);
  await tester.pump();
}

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(Key(key)));
  await tester.pump();
}

String _fieldText(WidgetTester tester) =>
    tester.widget<TextField>(find.byKey(const Key('url_field'))).controller!.text;

bool _analyzeEnabled(WidgetTester tester) =>
    tester.widget<FilledButton>(find.byKey(const Key('analyze_button')))
        .onPressed !=
    null;

void main() {
  group('engine mặc định và chọn engine', () {
    testWidgets('mở app: Student được chọn sẵn và là engine chạy khi Phân tích',
        (tester) async {
      final student = FakeStudentClassifier(phishing: true);
      final teacher = FakeTeacherClassifier(fakeExtractor());
      await _pump(tester,
          buildRuntime(studentClassifier: student, teacherClassifier: teacher));

      expect(
          tester.widget<ChoiceChip>(find.byKey(const Key('engine_student'))).selected,
          isTrue);
      expect(
          tester.widget<ChoiceChip>(find.byKey(const Key('engine_teacher'))).selected,
          isFalse);
      expect(find.byKey(const Key('engine_status')), findsOneWidget);
      expect(find.textContaining('student-mlp-kd-int8-v1'), findsNothing);

      await _enter(tester, 'https://example.com/login');
      await _tap(tester, 'analyze_button');

      expect(find.byKey(const Key('result_student')), findsOneWidget);
      expect(find.byKey(const Key('result_teacher')), findsNothing);
      expect(find.text('Có dấu hiệu lừa đảo'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('decision_details')));
      await _tap(tester, 'decision_details');
      expect(find.textContaining('student-mlp-kd-int8-v1'), findsOneWidget);
      expect(student.classifyCalls, 1);
      expect(teacher.inferCalls, 0);
    });

    testWidgets('chọn Teacher: Phân tích dùng Teacher, Student không bị gọi',
        (tester) async {
      final student = FakeStudentClassifier();
      final teacher = FakeTeacherClassifier(fakeExtractor());
      await _pump(tester,
          buildRuntime(studentClassifier: student, teacherClassifier: teacher));

      await _tap(tester, 'engine_teacher');
      await _enter(tester, 'https://example.com/login');
      await _tap(tester, 'analyze_button');

      expect(find.byKey(const Key('result_teacher')), findsOneWidget);
      expect(find.byKey(const Key('result_student')), findsNothing);
      expect(teacher.inferCalls, 1);
      expect(student.classifyCalls, 0);
    });

    testWidgets('đổi văn bản hoặc đổi engine thì kết quả cũ biến mất',
        (tester) async {
      await _pump(tester, buildRuntime());

      await _enter(tester, 'https://example.com/a');
      await _tap(tester, 'analyze_button');
      expect(find.byKey(const Key('result_student')), findsOneWidget);

      await _enter(tester, 'https://example.com/b');
      expect(find.byKey(const Key('result_student')), findsNothing);

      await _tap(tester, 'analyze_button');
      expect(find.byKey(const Key('result_student')), findsOneWidget);

      await _tap(tester, 'engine_teacher');
      expect(find.byKey(const Key('result_student')), findsNothing);
      expect(find.byKey(const Key('result_teacher')), findsNothing);
    });
  });

  group('lỗi nạp engine', () {
    testWidgets(
        'Student lỗi: báo lỗi rõ, khóa Phân tích, không tự chuyển sang Teacher',
        (tester) async {
      final teacher = FakeTeacherClassifier(fakeExtractor());
      await _pump(tester, buildRuntime(student: false, teacherClassifier: teacher));

      expect(find.byKey(const Key('engine_error')), findsOneWidget);
      expect(find.textContaining('Student MLP KD int8 không khả dụng'),
          findsOneWidget);
      expect(find.textContaining('SHA-256'), findsWidgets);
      expect(find.textContaining('không tự chuyển sang engine khác'),
          findsOneWidget);
      expect(_analyzeEnabled(tester), isFalse);

      await _enter(tester, 'https://example.com/login');
      await _tap(tester, 'analyze_button');
      expect(find.byKey(const Key('result_student')), findsNothing);
      expect(find.byKey(const Key('result_teacher')), findsNothing);
      expect(teacher.inferCalls, 0);

      // Người dùng tự chọn Teacher thì Teacher chạy bình thường.
      await _tap(tester, 'engine_teacher');
      expect(find.byKey(const Key('engine_error')), findsNothing);
      expect(_analyzeEnabled(tester), isTrue);
      await _tap(tester, 'analyze_button');
      expect(find.byKey(const Key('result_teacher')), findsOneWidget);
      expect(teacher.inferCalls, 1);
    });

    testWidgets('Teacher lỗi, Student nạp được: Student vẫn hoạt động',
        (tester) async {
      final student = FakeStudentClassifier();
      await _pump(tester, buildRuntime(teacher: false, studentClassifier: student));

      expect(find.byKey(const Key('engine_error')), findsNothing);
      await _enter(tester, 'https://example.com/a');
      await _tap(tester, 'analyze_button');
      expect(find.byKey(const Key('result_student')), findsOneWidget);
      expect(student.classifyCalls, 1);

      await _tap(tester, 'engine_teacher');
      expect(find.byKey(const Key('engine_error')), findsOneWidget);
      expect(find.textContaining('Teacher v2 không khả dụng'), findsOneWidget);
      expect(_analyzeEnabled(tester), isFalse);
    });

    testWidgets('extractor lỗi: Student vẫn chạy, X-Ray báo không khả dụng',
        (tester) async {
      final student = FakeStudentClassifier();
      await _pump(
          tester, buildRuntime(extractor: false, studentClassifier: student));

      expect(find.byKey(const Key('xray_unavailable')), findsOneWidget);
      expect(tester.widget<OutlinedButton>(find.byKey(const Key('xray_button'))).onPressed,
          isNull);

      await _enter(tester, 'https://example.com/a');
      await _tap(tester, 'analyze_button');
      expect(find.byKey(const Key('result_student')), findsOneWidget);
      expect(find.byKey(const Key('xray_panel')), findsNothing);
    });
  });

  group('X-Ray độc lập với engine', () {
    testWidgets('chạy cùng Phân tích với Student: domain đăng ký thực tế',
        (tester) async {
      await _pump(tester, buildRuntime());

      await _enter(tester, 'https://vietcombank.com.vn.example.com/login');
      await _tap(tester, 'analyze_button');

      expect(find.byKey(const Key('xray_panel')), findsOneWidget);
      expect(find.textContaining('Domain đăng ký thực tế: example.com'),
          findsOneWidget);
      expect(find.textContaining('Subdomain: vietcombank.com.vn'),
          findsWidgets);
    });

    testWidgets('chạy khi chọn Teacher', (tester) async {
      await _pump(tester, buildRuntime());

      await _tap(tester, 'engine_teacher');
      await _enter(tester, 'https://www.vietcombank.com.vn/');
      await _tap(tester, 'analyze_button');

      expect(find.byKey(const Key('xray_panel')), findsOneWidget);
      expect(find.textContaining('Domain đăng ký thực tế: vietcombank.com.vn'),
          findsOneWidget);
    });

    testWidgets('Student lỗi: nút Xem X-Ray vẫn hoạt động, không có kết quả phân loại',
        (tester) async {
      await _pump(tester, buildRuntime(student: false));

      await _enter(tester, 'https://example.com/a');
      await _tap(tester, 'xray_button');

      expect(find.byKey(const Key('xray_panel')), findsOneWidget);
      expect(find.byKey(const Key('result_student')), findsNothing);
      expect(find.byKey(const Key('result_teacher')), findsNothing);
    });

    testWidgets('địa chỉ IP: ghi chú IP, không có domain đăng ký',
        (tester) async {
      await _pump(tester, buildRuntime());

      await _enter(tester, 'http://127.0.0.1/login');
      await _tap(tester, 'xray_button');

      expect(find.textContaining('Không có (URL là địa chỉ IP)'), findsOneWidget);
      expect(find.textContaining('URL dùng địa chỉ IP'), findsOneWidget);
    });

    testWidgets('URL không phân tích được: nêu lý do, không có chi tiết E2',
        (tester) async {
      await _pump(tester, buildRuntime());

      await _enter(tester, 'https://example.com:99999/');
      await _tap(tester, 'xray_button');

      expect(find.byKey(const Key('xray_issue')), findsOneWidget);
      expect(find.byKey(const Key('xray_panel')), findsNothing);
      expect(find.text('Cổng (port) không hợp lệ.'), findsOneWidget);
      expect(find.byKey(const Key('e2_details_tile')), findsNothing);
    });

    testWidgets('đầu vào bị từ chối: không hiển thị X-Ray', (tester) async {
      await _pump(tester, buildRuntime());

      await _enter(tester, ' https://example.com/ ');
      await _tap(tester, 'analyze_button');
      expect(find.byKey(const Key('result_invalid')), findsOneWidget);
      expect(find.byKey(const Key('xray_panel')), findsNothing);

      await _tap(tester, 'xray_button');
      expect(find.byKey(const Key('xray_issue')), findsOneWidget);
      expect(find.byKey(const Key('xray_panel')), findsNothing);
    });
  });

  group('Share Intent', () {
    testWidgets('nội dung chờ sẵn (khởi động nguội): chỉ điền ô, không phân tích',
        (tester) async {
      final student = FakeStudentClassifier();
      final share = FakeShareSource(
        pending: const SharedTextPayload(
          sequence: 1,
          text: 'Xem trang này\nhttps://example.com/a.\n',
        ),
      );
      await _pump(tester, buildRuntime(studentClassifier: student), share: share);
      await tester.pump();

      expect(_fieldText(tester), 'https://example.com/a');
      expect(find.byKey(const Key('candidate_banner')), findsOneWidget);
      expect(find.text('Đã nhận URL từ chia sẻ'), findsOneWidget);
      expect(find.byKey(const Key('result_student')), findsNothing);
      expect(student.classifyCalls, 0);

      // Người dùng xác nhận bằng cách bấm Phân tích.
      await _tap(tester, 'analyze_button');
      expect(find.byKey(const Key('result_student')), findsOneWidget);
      expect(student.classifyCalls, 1);
    });

    testWidgets('intent tới khi app đang chạy (khởi động ấm): điền ô, không phân tích',
        (tester) async {
      final student = FakeStudentClassifier();
      final share = FakeShareSource();
      await _pump(tester, buildRuntime(studentClassifier: student), share: share);
      expect(_fieldText(tester), isEmpty);

      share.emit('https://example.com/b');
      await tester.pump();
      await tester.pump();

      expect(_fieldText(tester), 'https://example.com/b');
      expect(student.classifyCalls, 0);
    });

    testWidgets('không có URL: báo rõ, ô nhập không đổi', (tester) async {
      final share = FakeShareSource();
      await _pump(tester, buildRuntime(), share: share);
      await _enter(tester, 'https://giu-nguyen.example.com/');

      share.emit('example.com');
      await tester.pump();
      await tester.pump();

      expect(find.textContaining('Không tìm thấy URL http(s)'), findsOneWidget);
      expect(find.textContaining('Tên miền trần không được tự động coi là URL'),
          findsOneWidget);
      expect(_fieldText(tester), 'https://giu-nguyen.example.com/');
    });

    testWidgets('chỉ có liên kết ftp: báo đã bỏ qua liên kết không phải http(s)',
        (tester) async {
      final share = FakeShareSource();
      await _pump(tester, buildRuntime(), share: share);

      share.emit('ftp://example.com/file');
      await tester.pump();
      await tester.pump();

      expect(find.textContaining('Đã bỏ qua 1 liên kết không phải http(s)'),
          findsOneWidget);
      expect(_fieldText(tester), isEmpty);
    });

    testWidgets('nhiều URL: hiện danh sách, không tự chọn, chọn xong mới điền',
        (tester) async {
      final student = FakeStudentClassifier();
      final share = FakeShareSource();
      await _pump(tester, buildRuntime(studentClassifier: student), share: share);

      share.emit('https://a.example.com/ https://b.example.com/');
      await tester.pump();
      await tester.pump();

      expect(find.byKey(const Key('shared_url_chooser')), findsOneWidget);
      expect(_fieldText(tester), isEmpty);

      await tester.tap(find.byKey(const Key('shared_url_option_1')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('shared_url_chooser')), findsNothing);
      expect(_fieldText(tester), 'https://b.example.com/');
      expect(student.classifyCalls, 0);
    });

    testWidgets('đóng danh sách chọn URL: ô nhập không đổi', (tester) async {
      final share = FakeShareSource();
      await _pump(tester, buildRuntime(), share: share);

      share.emit('https://a.example.com/ https://b.example.com/');
      await tester.pump();
      await tester.pump();
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('shared_url_chooser')), findsNothing);
      expect(find.text('Chưa chọn URL'), findsOneWidget);
      expect(_fieldText(tester), isEmpty);
    });

    testWidgets('ô đang có chữ: được thay thế và banner nói rõ', (tester) async {
      final share = FakeShareSource();
      await _pump(tester, buildRuntime(), share: share);
      await _enter(tester, 'abc');

      share.emit('https://example.com/moi');
      await tester.pump();
      await tester.pump();

      expect(_fieldText(tester), 'https://example.com/moi');
      expect(find.textContaining('Nội dung cũ trong ô đã được thay thế'),
          findsOneWidget);
    });

    testWidgets('cùng số thứ tự không bị xử lý lại', (tester) async {
      final share = FakeShareSource();
      await _pump(tester, buildRuntime(), share: share);

      share.emit('https://example.com/a', sequence: 5);
      await tester.pump();
      await tester.pump();
      expect(_fieldText(tester), 'https://example.com/a');

      await _enter(tester, 'toi-tu-go');
      share.emit('https://example.com/b', sequence: 5);
      await tester.pump();
      await tester.pump();
      expect(_fieldText(tester), 'toi-tu-go');
    });

    testWidgets('URL lỗi nội dung vẫn được điền; lỗi hiện ở bước phân tích/X-Ray',
        (tester) async {
      final share = FakeShareSource(
        pending: const SharedTextPayload(
            sequence: 1, text: 'https://example.com:99999/'),
      );
      await _pump(tester, buildRuntime(), share: share);
      await tester.pump();

      expect(_fieldText(tester), 'https://example.com:99999/');

      await _tap(tester, 'xray_button');
      expect(find.text('Cổng (port) không hợp lệ.'), findsOneWidget);
    });

    testWidgets('Student lỗi: Share vẫn điền ô nhưng không thể phân tích',
        (tester) async {
      final share = FakeShareSource(
        pending: const SharedTextPayload(
            sequence: 1, text: 'https://example.com/a'),
      );
      await _pump(tester, buildRuntime(student: false), share: share);
      await tester.pump();

      expect(_fieldText(tester), 'https://example.com/a');
      expect(find.byKey(const Key('engine_error')), findsOneWidget);
      expect(_analyzeEnabled(tester), isFalse);
    });

    testWidgets('sửa ô nhập thì banner chia sẻ biến mất', (tester) async {
      final share = FakeShareSource(
        pending: const SharedTextPayload(
            sequence: 1, text: 'https://example.com/a'),
      );
      await _pump(tester, buildRuntime(), share: share);
      await tester.pump();
      expect(find.byKey(const Key('candidate_banner')), findsOneWidget);

      await _enter(tester, 'https://example.com/b');
      expect(find.byKey(const Key('candidate_banner')), findsNothing);
    });
  });

  group('Share Intent: nhiều URL và URL lỗi', () {
    const commaCase = 'https://example.com/one,https://phish.example.org/two';

    Future<void> chooseOption(WidgetTester tester, int index) async {
      await tester.tap(find.byKey(Key('shared_url_option_$index')));
      await tester.pumpAndSettle();
    }

    testWidgets(
        'hai URL dính liền bằng dấu phẩy: tách riêng, cho người dùng chọn, không ghép',
        (tester) async {
      final student = FakeStudentClassifier();
      final share = FakeShareSource();
      await _pump(tester, buildRuntime(studentClassifier: student), share: share);

      share.emit(commaCase);
      await tester.pump();
      await tester.pump();

      expect(find.byKey(const Key('shared_url_chooser')), findsOneWidget);
      expect(find.text('https://example.com/one'), findsOneWidget);
      expect(find.text('https://phish.example.org/two'), findsOneWidget);
      expect(find.text(commaCase), findsNothing);
      expect(_fieldText(tester), isEmpty);
      expect(student.classifyCalls, 0);
    });

    for (final entry in const {
      0: 'https://example.com/one',
      1: 'https://phish.example.org/two',
    }.entries) {
      testWidgets(
          'chọn URL thứ ${entry.key + 1}: ô nhập nhận đúng URL đó và chỉ phân tích khi bấm nút',
          (tester) async {
        final student = FakeStudentClassifier();
        final share = FakeShareSource();
        await _pump(
            tester, buildRuntime(studentClassifier: student), share: share);

        share.emit(commaCase);
        await tester.pump();
        await tester.pump();
        await chooseOption(tester, entry.key);

        expect(_fieldText(tester), entry.value);
        expect(find.byKey(const Key('result_student')), findsNothing);
        expect(student.classifyCalls, 0);

        await _tap(tester, 'analyze_button');
        expect(student.classifyCalls, 1);
        expect(student.lastUrl, entry.value);
        expect(find.byKey(const Key('result_student')), findsOneWidget);
      });
    }

    testWidgets('hai URL cách nhau bằng khoảng trắng hoặc văn bản: cho chọn',
        (tester) async {
      final share = FakeShareSource();
      await _pump(tester, buildRuntime(), share: share);

      share.emit('Xem https://a.example.com/x và https://b.example.com/y nhé');
      await tester.pump();
      await tester.pump();

      expect(find.byKey(const Key('shared_url_chooser')), findsOneWidget);
      expect(find.text('https://a.example.com/x'), findsOneWidget);
      expect(find.text('https://b.example.com/y'), findsOneWidget);

      await chooseOption(tester, 1);
      expect(_fieldText(tester), 'https://b.example.com/y');
    });

    testWidgets('URL trùng lặp chỉ còn một: điền thẳng, không hiện danh sách',
        (tester) async {
      final student = FakeStudentClassifier();
      final share = FakeShareSource();
      await _pump(tester, buildRuntime(studentClassifier: student), share: share);

      share.emit('https://example.com/a,https://example.com/a');
      await tester.pump();
      await tester.pump();

      expect(find.byKey(const Key('shared_url_chooser')), findsNothing);
      expect(_fieldText(tester), 'https://example.com/a');
      expect(student.classifyCalls, 0);
    });

    testWidgets(
        'không có URL: báo thông báo, giữ nguyên URL trong ô và kết quả cũ',
        (tester) async {
      final student = FakeStudentClassifier();
      final share = FakeShareSource();
      await _pump(tester, buildRuntime(studentClassifier: student), share: share);
      await _enter(tester, 'https://giu-nguyen.example.com/');
      await _tap(tester, 'analyze_button');
      expect(find.byKey(const Key('result_student')), findsOneWidget);

      share.emit('chỉ là chữ, không có liên kết nào');
      await tester.pump();
      await tester.pump();

      expect(find.textContaining('Không tìm thấy URL http(s)'), findsOneWidget);
      expect(_fieldText(tester), 'https://giu-nguyen.example.com/');
      expect(find.byKey(const Key('result_student')), findsOneWidget);
      expect(student.classifyCalls, 1);
    });

    testWidgets(
        'chỉ có URL sai định dạng (https://): giữ nguyên ô và kết quả cũ, báo đã bỏ qua',
        (tester) async {
      final student = FakeStudentClassifier();
      final share = FakeShareSource();
      await _pump(tester, buildRuntime(studentClassifier: student), share: share);
      await _enter(tester, 'https://giu-nguyen.example.com/');
      await _tap(tester, 'analyze_button');

      share.emit('https://');
      await tester.pump();
      await tester.pump();

      expect(find.textContaining('Không tìm thấy URL http(s)'), findsOneWidget);
      expect(find.textContaining('Đã bỏ qua 1 URL sai định dạng'),
          findsOneWidget);
      expect(_fieldText(tester), 'https://giu-nguyen.example.com/');
      expect(find.byKey(const Key('result_student')), findsOneWidget);
      expect(student.classifyCalls, 1);
    });

    testWidgets(
        'một URL hợp lệ và một URL sai định dạng: điền URL hợp lệ, báo đã bỏ qua',
        (tester) async {
      final share = FakeShareSource();
      await _pump(tester, buildRuntime(), share: share);

      share.emit('https://example.com/ok https://');
      await tester.pump();
      await tester.pump();

      expect(find.byKey(const Key('shared_url_chooser')), findsNothing);
      expect(_fieldText(tester), 'https://example.com/ok');
      expect(find.textContaining('Đã bỏ qua 1 URL sai định dạng'),
          findsOneWidget);
    });

    testWidgets(
        'nhiều URL, một URL lỗi nội dung: danh sách đánh dấu URL lỗi, chọn URL tốt thì điền đúng',
        (tester) async {
      final share = FakeShareSource();
      await _pump(tester, buildRuntime(), share: share);

      share.emit('https://example.com/ok https://example.com:99999/');
      await tester.pump();
      await tester.pump();

      expect(find.byKey(const Key('shared_url_chooser')), findsOneWidget);
      expect(find.byKey(const Key('shared_url_problem_0')), findsNothing);
      expect(find.byKey(const Key('shared_url_problem_1')), findsOneWidget);
      expect(find.text('Không hợp lệ: Cổng (port) không hợp lệ.'),
          findsOneWidget);

      await chooseOption(tester, 0);
      expect(_fieldText(tester), 'https://example.com/ok');
    });

    testWidgets('chọn URL lỗi nội dung: không crash, lỗi hiện ở X-Ray',
        (tester) async {
      final student = FakeStudentClassifier();
      final share = FakeShareSource();
      await _pump(tester, buildRuntime(studentClassifier: student), share: share);

      share.emit('https://example.com/ok https://example.com:99999/');
      await tester.pump();
      await tester.pump();
      await chooseOption(tester, 1);

      expect(_fieldText(tester), 'https://example.com:99999/');
      expect(student.classifyCalls, 0);
      expect(find.textContaining('Lưu ý: URL này không hợp lệ'), findsOneWidget);

      await _tap(tester, 'xray_button');
      expect(find.text('Cổng (port) không hợp lệ.'), findsOneWidget);
    });

    testWidgets('đóng danh sách chọn: giữ nguyên ô và kết quả cũ',
        (tester) async {
      final student = FakeStudentClassifier();
      final share = FakeShareSource();
      await _pump(tester, buildRuntime(studentClassifier: student), share: share);
      await _enter(tester, 'https://giu-nguyen.example.com/');
      await _tap(tester, 'analyze_button');

      share.emit(commaCase);
      await tester.pump();
      await tester.pump();
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('shared_url_chooser')), findsNothing);
      expect(_fieldText(tester), 'https://giu-nguyen.example.com/');
      expect(find.byKey(const Key('result_student')), findsOneWidget);
      expect(student.classifyCalls, 1);
    });

    testWidgets(
        'nhận Share rồi chọn URL: không tự phân tích; kết quả cũ chỉ bị xóa vì ô đã đổi sang URL khác',
        (tester) async {
      final student = FakeStudentClassifier();
      final share = FakeShareSource();
      await _pump(tester, buildRuntime(studentClassifier: student), share: share);
      await _enter(tester, 'https://cu.example.com/');
      await _tap(tester, 'analyze_button');
      expect(student.classifyCalls, 1);

      share.emit(commaCase);
      await tester.pump();
      await tester.pump();
      await chooseOption(tester, 0);

      expect(_fieldText(tester), 'https://example.com/one');
      expect(student.classifyCalls, 1);
      expect(find.byKey(const Key('result_student')), findsNothing);
    });
  });
}
