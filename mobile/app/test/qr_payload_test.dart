import 'package:flutter_test/flutter_test.dart';
import 'package:phishguard_android/src/qr_payload.dart';

QrTextReason _reason(String raw) => (classifyQrPayload(raw) as QrTextPayload).reason;

void main() {
  group('QR chứa URL http/https', () {
    test('https và http hợp lệ', () {
      final a = classifyQrPayload('https://example.com/Login?Q=A') as QrUrlPayload;
      expect(a.url, 'https://example.com/Login?Q=A');
      expect(a.trimmed, isFalse);
      expect(classifyQrPayload('HTTP://Example.com'), isA<QrUrlPayload>());
    });

    test('bỏ khoảng trắng hai đầu và báo đã bỏ', () {
      final p = classifyQrPayload('  https://example.com/a \n') as QrUrlPayload;
      expect(p.url, 'https://example.com/a');
      expect(p.trimmed, isTrue);
      expect(p.raw, '  https://example.com/a \n');
    });

    test('lỗi về nội dung (cổng sai) vẫn là URL: parser/engine sẽ báo ở bước phân tích', () {
      expect(classifyQrPayload('https://example.com:99999/x'), isA<QrUrlPayload>());
    });
  });

  group('QR chứa văn bản không phải URL: chỉ hiển thị, không thêm scheme', () {
    test('tên miền trần', () {
      expect(_reason('example.com/login'), QrTextReason.bareDomain);
      expect(_reason('example.com'), QrTextReason.bareDomain);
    });
    test('scheme khác hoặc văn bản thường', () {
      expect(_reason('ftp://files.example.com/a.zip'), QrTextReason.notHttp);
      expect(_reason('WIFI:S:cafe;T:WPA;P:12345678;;'), QrTextReason.notHttp);
      expect(_reason('tel:+84901234567'), QrTextReason.notHttp);
      expect(_reason('javascript:alert(1)'), QrTextReason.notHttp);
      expect(_reason('Xin chào'), QrTextReason.notHttp);
    });
    test('URL nhúng trong câu không được trích tự động', () {
      expect(_reason('Truy cập https://example.com ngay'), QrTextReason.notHttp);
    });
    test('rỗng', () {
      expect(_reason(''), QrTextReason.empty);
      expect(_reason('  \n '), QrTextReason.empty);
    });
    test('http(s):// không có host', () {
      expect(_reason('https://'), QrTextReason.malformedUrl);
      expect(_reason('http:///path'), QrTextReason.malformedUrl);
      expect(_reason('https://:8080/x'), QrTextReason.malformedUrl);
    });
    test('khoảng trắng hoặc ký tự điều khiển bên trong', () {
      expect(_reason('https://example.com/a b'), QrTextReason.whitespace);
      expect(_reason('https://example.com/a\u0007'), QrTextReason.whitespace);
    });
    test('quá dài', () {
      expect(_reason('https://example.com/${'a' * 5000}'), QrTextReason.tooLong);
    });
    test('luôn giữ nguyên nội dung gốc để hiển thị', () {
      expect(classifyQrPayload('ftp://x.example/a').raw, 'ftp://x.example/a');
    });
  });
}
