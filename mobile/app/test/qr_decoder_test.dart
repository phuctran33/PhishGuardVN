// Giải mã QR từ ảnh thật (fixture sinh bằng OpenCV, xem fixtures/qr/README.md).
// Chạy bằng `flutter test`: lõi giải mã là hàm thuần Dart nên không cần thiết bị.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:phishguard_android/src/qr_decoder.dart';

Uint8List _fixture(String name) => File('test/fixtures/qr/$name').readAsBytesSync();

QrFailureCode? _failure(String name) => decodeQrBytes(_fixture(name)).failure;

String? _text(String name) => decodeQrBytes(_fixture(name)).text;

void main() {
  group('đọc đúng một mã QR', () {
    const url = 'https://example.com/Login?Q=A';
    test('PNG', () => expect(_text('qr_url.png'), url));
    test('JPEG', () => expect(_text('qr_url.jpg'), url));
    test('WebP', () => expect(_text('qr_url.webp'), url));
    test('văn bản không phải URL vẫn được đọc nguyên văn', () {
      expect(_text('qr_wifi.png'), 'WIFI:S:cafe;T:WPA;P:12345678;;');
      expect(_text('qr_bare_domain.png'), 'example.com/login');
      expect(_text('qr_ftp.png'), 'ftp://files.example.com/a.zip');
    });
    test('hai mã cùng nội dung được coi là một', () {
      expect(_text('qr_two_same.png'), 'https://first.example.com/a');
    });
  });

  group('ảnh lỗi, không có QR, nhiều QR', () {
    test('ảnh không có QR (nhiễu, trắng)', () {
      expect(_failure('no_qr_noise.png'), QrFailureCode.noQrFound);
      expect(_failure('no_qr_blank.png'), QrFailureCode.noQrFound);
    });
    test('hai mã khác nội dung: báo nhiều QR, không chọn bừa một mã', () {
      expect(_failure('qr_two_different.png'), QrFailureCode.multipleQr);
    });
    test('quá 4 megapixel', () {
      expect(_failure('too_many_pixels.png'), QrFailureCode.tooManyPixels);
    });
    test('định dạng không hỗ trợ (BMP)', () {
      expect(_failure('unsupported.bmp'), QrFailureCode.unsupportedFormat);
    });
    test('rỗng hoặc quá 8 MiB', () {
      expect(decodeQrBytes(Uint8List(0)).failure, QrFailureCode.emptyOrTooLarge);
      expect(decodeQrBytes(Uint8List(qrMaxImageBytes + 1)).failure, QrFailureCode.emptyOrTooLarge);
    });
    test('dữ liệu không phải ảnh', () {
      expect(decodeQrBytes(Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8])).failure,
          QrFailureCode.unsupportedFormat);
    });
    test('đầu tệp PNG nhưng nội dung hỏng', () {
      final bytes = Uint8List.fromList(
          [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, ...List.filled(64, 0x42)]);
      expect(decodeQrBytes(bytes).failure, QrFailureCode.unreadableImage);
    });
  });

  test('mọi mã lỗi đều có thông báo tiếng Việt khác rỗng', () {
    for (final code in QrFailureCode.values) {
      expect(describeQrFailure(code), isNotEmpty, reason: code.name);
    }
  });
}
