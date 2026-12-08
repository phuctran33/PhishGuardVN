import 'package:phishguard_features/url_input.dart';

/// Giới hạn độ dài URL khi nhận từ Share/QR, tính theo Unicode code point
/// (thống nhất với API contract và `qr_image.dart` của Web).
const int maxSharedUrlCodePoints = maxUrlCodePoints;

/// Số code point của [value]. Không dùng `String.length`: giá trị đó đếm đơn vị
/// UTF-16 nên ký tự ngoài BMP (ví dụ emoji) bị đếm thành 2.
int urlCodePointLength(String value) => value.runes.length;

/// Kết quả tách URL khỏi văn bản được chia sẻ.
class SharedUrlExtraction {
  const SharedUrlExtraction({
    required this.urls,
    this.tooLongCount = 0,
    this.unsupportedSchemeCount = 0,
    this.malformedCount = 0,
  });

  /// URL http(s) hợp lệ về mặt hình thức, đã bỏ trùng, giữ thứ tự xuất hiện.
  final List<String> urls;

  /// Số URL http(s) bị loại vì dài hơn [maxSharedUrlCodePoints] code point.
  final int tooLongCount;

  /// Số liên kết có scheme khác http/https (ví dụ ftp://) bị bỏ qua.
  final int unsupportedSchemeCount;

  /// Số chuỗi bắt đầu bằng http(s):// nhưng sai định dạng về cấu trúc (không có
  /// host, host bắt đầu bằng ':'...) nên bị bỏ qua. URL sai về nội dung (ví dụ
  /// cổng 99999) không nằm ở đây: chúng vẫn được trả về để engine báo lỗi.
  final int malformedCount;
}

final RegExp _httpUrl = RegExp(
  r'https?://[^\s<>"\u0000-\u001F\u007F]*',
  caseSensitive: false,
);

final RegExp _httpStart = RegExp(r'^https?://', caseSensitive: false);

/// Dấu phân cách có thể đứng ngay trước một URL tiếp theo trong cùng một chuỗi
/// không có khoảng trắng, ví dụ `https://a.com/x,https://b.org/y`.
const String _separators = ',;|\uFF0C\u3001\uFF1B';

final RegExp _anyScheme = RegExp(r'([A-Za-z][A-Za-z0-9+.\-]*)://');

const String _trailingPunctuation =
    '.,;:!?|\'"\u2026\u201D\u2019\u00BB\u3002\uFF0C\u3001\uFF01\uFF1F\uFF1B';

const Map<String, String> _closers = {')': '(', ']': '[', '}': '{'};

bool _isSchemeChar(int unit) =>
    (unit >= 0x30 && unit <= 0x39) ||
    (unit >= 0x41 && unit <= 0x5A) ||
    (unit >= 0x61 && unit <= 0x7A) ||
    unit == 0x2B ||
    unit == 0x2E ||
    unit == 0x2D;

int _count(String value, String ch) {
  var n = 0;
  for (var i = 0; i < value.length; i++) {
    if (value[i] == ch) {
      n++;
    }
  }
  return n;
}

String _trimTrailing(String url) {
  var end = url.length;
  while (end > 0) {
    final ch = url[end - 1];
    if (_trailingPunctuation.contains(ch)) {
      end--;
      continue;
    }
    final opener = _closers[ch];
    if (opener != null) {
      final segment = url.substring(0, end);
      if (_count(segment, ch) > _count(segment, opener)) {
        end--;
        continue;
      }
    }
    break;
  }
  return url.substring(0, end);
}

/// URL phải có phần authority (host[:port]) không rỗng và không bắt đầu bằng ':'.
/// Chỉ kiểm cấu trúc; nội dung sai (cổng 99999, tên miền lạ...) để engine báo lỗi.
bool _isWellFormed(String url) {
  final index = url.indexOf('://');
  if (index < 0) {
    return false;
  }
  final rest = url.substring(index + 3);
  var end = rest.length;
  for (var i = 0; i < rest.length; i++) {
    final ch = rest[i];
    if (ch == '/' || ch == '?' || ch == '#') {
      end = i;
      break;
    }
  }
  final authority = rest.substring(0, end);
  return authority.isNotEmpty &&
      !authority.contains('@') &&
      !authority.contains('%') &&
      !url.contains(r'\') &&
      authority[0] != ':';
}

/// Tách một chuỗi liền (không có khoảng trắng) thành các phần, mỗi phần bắt đầu
/// tại một `scheme://` đứng ngay sau dấu phân cách (`,` `;` `|`...).
///
/// `https://a.com/x,https://b.org/y` -> hai phần. Dấu phẩy nằm trong path
/// (`/a,b`) hoặc scheme nằm trong tham số (`?u=https://b.com`) không bị tách.
List<String> _splitAtSeparatedSchemes(String token) {
  final cuts = <int>[0];
  for (final match in _anyScheme.allMatches(token)) {
    if (match.start > 0 && _separators.contains(token[match.start - 1])) {
      cuts.add(match.start);
    }
  }
  return <String>[
    for (var i = 0; i < cuts.length; i++)
      token.substring(
        cuts[i],
        i + 1 < cuts.length ? cuts[i + 1] : token.length,
      ),
  ];
}

/// Tách các URL http(s) từ [text].
///
/// Quy tắc (Issue #37): chỉ nhận chuỗi bắt đầu bằng `http://` hoặc `https://`
/// (không phân biệt hoa thường). Tên miền trần và URL thiếu scheme không được
/// tự động coi là URL, và không bao giờ được tự thêm scheme. Dấu câu thừa ở cuối
/// được cắt. Hàm không trim hay sửa nội dung URL ngoài việc cắt dấu câu cuối.
///
/// Nhiều URL dính liền bằng dấu phân cách (`,` `;` `|`) được tách riêng từng URL;
/// không bao giờ ghép nhiều URL thành một chuỗi.
SharedUrlExtraction extractHttpUrls(String? text) {
  if (text == null || text.isEmpty) {
    return const SharedUrlExtraction(urls: <String>[]);
  }

  final urls = <String>[];
  final ranges = <List<int>>[];
  var tooLong = 0;
  var malformed = 0;
  var unsupported = 0;

  for (final match in _httpUrl.allMatches(text)) {
    ranges.add(<int>[match.start, match.end]);
    if (match.start > 0 && _isSchemeChar(text.codeUnitAt(match.start - 1))) {
      continue;
    }
    for (final piece in _splitAtSeparatedSchemes(match.group(0)!)) {
      if (!_httpStart.hasMatch(piece)) {
        // Phần tách ra từ chuỗi liền, scheme khác http(s) (ví dụ ,ftp://...).
        unsupported++;
        continue;
      }
      final url = piece == text ? piece : _trimTrailing(piece);
      if (!_isWellFormed(url)) {
        malformed++;
        continue;
      }
      if (urlCodePointLength(url) > maxSharedUrlCodePoints) {
        tooLong++;
        continue;
      }
      if (!urls.contains(url)) {
        urls.add(url);
      }
    }
  }

  for (final match in _anyScheme.allMatches(text)) {
    final scheme = match.group(1)!.toLowerCase();
    if (scheme == 'http' || scheme == 'https') {
      continue;
    }
    final inside = ranges
        .any((range) => match.start >= range[0] && match.start < range[1]);
    if (!inside) {
      unsupported++;
    }
  }

  return SharedUrlExtraction(
    urls: List<String>.unmodifiable(urls),
    tooLongCount: tooLong,
    unsupportedSchemeCount: unsupported,
    malformedCount: malformed,
  );
}
