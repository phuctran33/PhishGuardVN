import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phishguard_android/src/qr_decoder.dart';
import 'package:phishguard_android/src/qr_panel.dart';
import 'package:phishguard_android/src/qr_picker.dart';

class _FakePicker implements QrImagePicker {
  _FakePicker({this.bytes, this.error});
  final Uint8List? bytes;
  final Object? error;
  int calls = 0;

  @override
  Future<Uint8List?> pick() async {
    calls++;
    if (error != null) throw error!;
    return bytes;
  }
}

Future<void> _pump(
  WidgetTester tester, {
  required _FakePicker picker,
  required QrDecode decode,
  bool canAnalyze = true,
  required List<String> confirmed,
  String engine = 'Student MLP KD int8',
}) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: QrPanel(
          engineLabel: engine,
          canAnalyze: canAnalyze,
          onConfirmUrl: confirmed.add,
          picker: picker,
          decode: decode,
        ),
      ),
    ),
  ));
}

Future<void> _pick(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const Key('qr_pick_button')));
  await tester.tap(find.byKey(const Key('qr_pick_button')));
  await tester.pump();
  await tester.pump();
}

QrDecode _ok(String text) => (_) async => QrDecodeResult.success(text);
QrDecode _fail(QrFailureCode c) => (_) async => QrDecodeResult.failure(c);

final _img = Uint8List.fromList([1, 2, 3]);

void main() {
  testWidgets('trạng thái chờ: nút chọn ảnh bật, ghi rõ giới hạn và engine', (tester) async {
    await _pump(tester, picker: _FakePicker(bytes: _img), decode: _ok('x'), confirmed: []);
    expect(tester.widget<FilledButton>(find.byKey(const Key('qr_pick_button'))).onPressed,
        isNotNull);
    expect(find.textContaining('8 MiB, 4 megapixel'), findsOneWidget);
    expect(find.textContaining('Ảnh được đọc tại chỗ'), findsOneWidget);
    expect(find.textContaining('sau khi bạn xác nhận · Student MLP KD int8'), findsOneWidget);
    expect(find.byKey(const Key('qr_preview')), findsNothing);
  });

  testWidgets('QR chứa URL: hiện payload để xem trước, CHƯA tự phân tích', (tester) async {
    final confirmed = <String>[];
    await _pump(tester,
        picker: _FakePicker(bytes: _img),
        decode: _ok('https://example.com/Login?Q=A'),
        confirmed: confirmed);
    await _pick(tester);

    expect(find.byKey(const Key('qr_preview')), findsOneWidget);
    expect(find.text('https://example.com/Login?Q=A'), findsOneWidget);
    expect(find.textContaining('chưa gửi phân tích'), findsOneWidget);
    expect(confirmed, isEmpty);
  });

  testWidgets('xác nhận mới gọi phân tích đúng một lần rồi quay về trạng thái chờ', (tester) async {
    final confirmed = <String>[];
    await _pump(tester,
        picker: _FakePicker(bytes: _img),
        decode: _ok('https://example.com/a'),
        confirmed: confirmed);
    await _pick(tester);
    expect(find.text('https://example.com/a'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('qr_confirm_button')));
    await tester.tap(find.byKey(const Key('qr_confirm_button')));
    await tester.pump();

    expect(confirmed, ['https://example.com/a']);
    expect(find.byKey(const Key('qr_preview')), findsNothing);
  });

  testWidgets('Hủy: bỏ xem trước và không phân tích', (tester) async {
    final confirmed = <String>[];
    await _pump(tester,
        picker: _FakePicker(bytes: _img), decode: _ok('https://example.com/'), confirmed: confirmed);
    await _pick(tester);
    await tester.ensureVisible(find.byKey(const Key('qr_cancel_button')));
    await tester.tap(find.byKey(const Key('qr_cancel_button')));
    await tester.pump();
    expect(find.byKey(const Key('qr_preview')), findsNothing);
    expect(confirmed, isEmpty);
  });

  testWidgets('engine không khả dụng: hiện payload nhưng khóa nút xác nhận', (tester) async {
    await _pump(tester,
        picker: _FakePicker(bytes: _img),
        decode: _ok('https://example.com/'),
        canAnalyze: false,
        confirmed: []);
    await _pick(tester);
    expect(tester.widget<FilledButton>(find.byKey(const Key('qr_confirm_button'))).onPressed,
        isNull);
    expect(find.textContaining('Engine đang chọn không khả dụng'), findsOneWidget);
  });

  group('QR chứa văn bản không phải URL', () {
    for (final text in ['WIFI:S:cafe;T:WPA;P:12345678;;', 'example.com/login', 'ftp://x.example/a']) {
      testWidgets('hiện payload + thông báo, không có nút xác nhận: $text', (tester) async {
        final confirmed = <String>[];
        await _pump(tester,
            picker: _FakePicker(bytes: _img), decode: _ok(text), confirmed: confirmed);
        await _pick(tester);

        expect(find.byKey(const Key('qr_text_preview')), findsOneWidget);
        expect(find.text(text), findsOneWidget);
        expect(find.byKey(const Key('qr_not_url_notice')), findsOneWidget);
        expect(find.textContaining('không tự thêm scheme'), findsOneWidget);
        expect(find.byKey(const Key('qr_confirm_button')), findsNothing);
        expect(confirmed, isEmpty);
      });
    }
  });

  group('lỗi', () {
    for (final entry in {
      QrFailureCode.noQrFound: 'Không tìm thấy QR',
      QrFailureCode.multipleQr: 'nhiều hơn một mã QR',
      QrFailureCode.unreadableImage: 'Không đọc được ảnh',
      QrFailureCode.tooManyPixels: '4 megapixel',
      QrFailureCode.unsupportedFormat: 'PNG, JPEG hoặc WebP',
    }.entries) {
      testWidgets('giải mã thất bại: ${entry.key.name}', (tester) async {
        await _pump(tester,
            picker: _FakePicker(bytes: _img), decode: _fail(entry.key), confirmed: []);
        await _pick(tester);
        expect(find.byKey(const Key('qr_error')), findsOneWidget);
        expect(find.textContaining(entry.value), findsWidgets);
        expect(find.byKey(const Key('qr_confirm_button')), findsNothing);
      });
    }

    testWidgets('tệp quá lớn lúc chọn', (tester) async {
      await _pump(tester,
          picker: _FakePicker(error: const QrFailure(QrFailureCode.fileTooLarge)),
          decode: _ok('x'),
          confirmed: []);
      await _pick(tester);
      expect(find.textContaining('tối đa 8 MiB'), findsWidgets);
      expect(find.byKey(const Key('qr_error')), findsOneWidget);
    });

    testWidgets('picker ném lỗi bất thường: thông báo chung, app không văng', (tester) async {
      await _pump(tester,
          picker: _FakePicker(error: StateError('boom')), decode: _ok('x'), confirmed: []);
      await _pick(tester);
      expect(find.byKey(const Key('qr_error')), findsOneWidget);
      expect(find.textContaining('Không thể chọn hoặc đọc ảnh'), findsOneWidget);
    });

    testWidgets('người dùng đóng hộp chọn tệp: về trạng thái chờ, không lỗi', (tester) async {
      await _pump(tester, picker: _FakePicker(), decode: _ok('x'), confirmed: []);
      await _pick(tester);
      expect(find.byKey(const Key('qr_error')), findsNothing);
      expect(find.byKey(const Key('qr_loading')), findsNothing);
      expect(tester.widget<FilledButton>(find.byKey(const Key('qr_pick_button'))).onPressed,
          isNotNull);
    });
  });

  testWidgets('đang đọc: hiện trạng thái loading và khóa nút chọn', (tester) async {
    final gate = Completer<QrDecodeResult>();
    await _pump(tester,
        picker: _FakePicker(bytes: _img), decode: (_) => gate.future, confirmed: []);
    await _pick(tester);
    expect(find.byKey(const Key('qr_loading')), findsOneWidget);
    expect(find.textContaining('Đang đọc ảnh QR'), findsWidgets);
    expect(tester.widget<FilledButton>(find.byKey(const Key('qr_pick_button'))).onPressed,
        isNull);

    gate.complete(const QrDecodeResult.success('https://example.com/'));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('qr_loading')), findsNothing);
    expect(find.byKey(const Key('qr_preview')), findsOneWidget);
  });
}
