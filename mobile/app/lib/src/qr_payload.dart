import 'shared_url_extractor.dart' show maxSharedUrlCodePoints;

/// Phân loại nội dung đọc được từ mã QR. Không tự thêm scheme và không tự phân tích.
sealed class QrPayload {
  const QrPayload(this.raw);

  /// Nội dung nguyên văn của mã QR.
  final String raw;
}

/// QR chứa một URL http(s) hợp lệ về hình thức. Có thể xem trước và xác nhận để phân tích.
/// Lỗi về nội dung (ví dụ cổng 99999) không bị chặn ở đây: engine/parser sẽ báo, như luồng Share.
final class QrUrlPayload extends QrPayload {
  const QrUrlPayload(super.raw, {required this.url, required this.trimmed});

  /// URL sẽ được điền vào ô nhập khi người dùng xác nhận (đã bỏ khoảng trắng hai đầu).
  final String url;

  /// `true` nếu [raw] có khoảng trắng hai đầu đã bị bỏ (UI nói rõ điều này).
  final bool trimmed;
}

enum QrTextReason {
  /// Mã QR không có nội dung.
  empty,

  /// Không bắt đầu bằng http:// hoặc https:// (văn bản, tel:, WIFI:, ftp://, javascript:...).
  notHttp,

  /// Trông như tên miền trần (không scheme). Ứng dụng không tự thêm scheme.
  bareDomain,

  /// Bắt đầu bằng http(s):// nhưng không có host.
  malformedUrl,

  /// Có khoảng trắng hoặc ký tự điều khiển bên trong nên không phải một URL.
  whitespace,

  /// Dài hơn [maxSharedUrlCodePoints] code point.
  tooLong,
}

/// QR chứa nội dung không phải URL http(s) dùng được. Chỉ hiển thị, không phân tích.
final class QrTextPayload extends QrPayload {
  const QrTextPayload(super.raw, {required this.reason});

  final QrTextReason reason;
}

final RegExp _httpStart = RegExp(r'^https?://', caseSensitive: false);
final RegExp _unsafeChars = RegExp(r'[\s\x00-\x1f\x7f]');
final RegExp _bareDomain = RegExp(r'^[^\s/:@?#]+\.[^\s/:@?#]+([/?#]\S*)?$');

QrPayload classifyQrPayload(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return QrTextPayload(raw, reason: QrTextReason.empty);
  if (!_httpStart.hasMatch(text)) {
    return QrTextPayload(
      raw,
      reason: _bareDomain.hasMatch(text) ? QrTextReason.bareDomain : QrTextReason.notHttp,
    );
  }
  if (_unsafeChars.hasMatch(text)) {
    return QrTextPayload(raw, reason: QrTextReason.whitespace);
  }
  if (text.runes.length > maxSharedUrlCodePoints) {
    return QrTextPayload(raw, reason: QrTextReason.tooLong);
  }
  final rest = text.replaceFirst(_httpStart, '');
  if (rest.isEmpty || '/?#:'.contains(rest[0])) {
    return QrTextPayload(raw, reason: QrTextReason.malformedUrl);
  }
  return QrUrlPayload(raw, url: text, trimmed: text != raw);
}
