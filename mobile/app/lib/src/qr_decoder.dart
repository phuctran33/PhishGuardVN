import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:image/image.dart' as img;
import 'package:zxing2/qrcode.dart';

/// Giới hạn QR từ ảnh, cùng giá trị với `apps/web/lib/qr_image.dart`.
const int qrMaxImageBytes = 8 * 1024 * 1024; // 8 MiB
const int qrMaxPixels = 4 * 1024 * 1024; // "4 megapixel" như Web

/// Lý do không đọc được QR từ ảnh. UI hiển thị thông báo tiếng Việt qua [describeQrFailure].
enum QrFailureCode {
  /// Byte rỗng hoặc lớn hơn [qrMaxImageBytes] (kiểm lúc giải mã).
  emptyOrTooLarge,

  /// Tệp lớn hơn [qrMaxImageBytes] (kiểm lúc chọn, trước khi đọc nội dung).
  fileTooLarge,
  unsupportedFormat,
  tooManyPixels,
  unreadableImage,
  noQrFound,
  multipleQr,
  pickerFailed,
}

class QrFailure implements Exception {
  const QrFailure(this.code);

  final QrFailureCode code;

  @override
  String toString() => 'QrFailure(${code.name})';
}

/// Kết quả giải mã: đúng một trong hai trường khác null. Chỉ chứa kiểu đơn giản để gửi qua isolate.
class QrDecodeResult {
  const QrDecodeResult.success(this.text) : failure = null;
  const QrDecodeResult.failure(this.failure) : text = null;

  /// Nội dung nguyên văn của mã QR (chưa cắt khoảng trắng, chưa kiểm là URL).
  final String? text;
  final QrFailureCode? failure;

  bool get isSuccess => text != null;
}

typedef QrDecode = Future<QrDecodeResult> Function(Uint8List bytes);

String describeQrFailure(QrFailureCode code) {
  switch (code) {
    case QrFailureCode.emptyOrTooLarge:
      return 'Ảnh rỗng hoặc quá 8 MiB. Hãy chọn ảnh khác.';
    case QrFailureCode.fileTooLarge:
      return 'Ảnh tối đa 8 MiB. Hãy chọn ảnh nhỏ hơn.';
    case QrFailureCode.unsupportedFormat:
      return 'Chỉ hỗ trợ ảnh PNG, JPEG hoặc WebP.';
    case QrFailureCode.tooManyPixels:
      return 'Ảnh tối đa 4 megapixel. Hãy thu nhỏ ảnh rồi thử lại.';
    case QrFailureCode.unreadableImage:
      return 'Không đọc được ảnh. Chọn ảnh PNG, JPEG hoặc WebP hợp lệ.';
    case QrFailureCode.noQrFound:
      return 'Không tìm thấy QR đọc được. Dùng ảnh rõ, chứa một mã QR.';
    case QrFailureCode.multipleQr:
      return 'Ảnh có nhiều hơn một mã QR khác nhau. Hãy cắt ảnh để chỉ còn một mã rồi thử lại.';
    case QrFailureCode.pickerFailed:
      return 'Không thể chọn hoặc đọc ảnh. Hãy chọn ảnh khác.';
  }
}

bool _isPng(Uint8List b) =>
    b.length >= 8 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47;

bool _isJpeg(Uint8List b) => b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF;

bool _isWebp(Uint8List b) =>
    b.length >= 12 &&
    b[0] == 0x52 && // R
    b[1] == 0x49 && // I
    b[2] == 0x46 && // F
    b[3] == 0x46 && // F
    b[8] == 0x57 && // W
    b[9] == 0x45 && // E
    b[10] == 0x42 && // B
    b[11] == 0x50; // P

/// Cửa sổ nhỏ hơn mức này không thể chứa một mã QR đọc được.
const int _minWindowSide = 64;

/// Đọc đúng một mã QR từ byte của ảnh PNG/JPEG/WebP, hoàn toàn cục bộ (không mạng).
///
/// Thuần Dart, đồng bộ, không ném lỗi: chạy trong isolate qua [decodeQrInIsolate]. Cùng giới hạn và
/// cùng cách gọi `image` + `zxing2` như Web. Khác Web: phân biệt "không có QR" và "nhiều QR".
///
/// Phát hiện nhiều QR là cố gắng tối đa, không đảm bảo: sau khi đọc cả ảnh, hàm quét thêm 9 cửa sổ
/// nửa kích thước chồng lấn nhau; nếu bất kỳ cửa sổ nào đọc ra nội dung KHÁC thì coi là nhiều mã.
/// Hai mã cùng nội dung được coi là một. Mã QR chiếm hơn nửa ảnh không bị cửa sổ đọc nhầm.
QrDecodeResult decodeQrBytes(Uint8List bytes) {
  if (bytes.isEmpty || bytes.length > qrMaxImageBytes) {
    return const QrDecodeResult.failure(QrFailureCode.emptyOrTooLarge);
  }
  if (!(_isPng(bytes) || _isJpeg(bytes) || _isWebp(bytes))) {
    return const QrDecodeResult.failure(QrFailureCode.unsupportedFormat);
  }

  img.Image? image;
  try {
    final decoder = img.findDecoderForData(bytes);
    final info = decoder?.startDecode(bytes);
    if (decoder == null || info == null) {
      return const QrDecodeResult.failure(QrFailureCode.unreadableImage);
    }
    if (info.width * info.height > qrMaxPixels) {
      return const QrDecodeResult.failure(QrFailureCode.tooManyPixels);
    }
    image = decoder.decodeFrame(0);
  } catch (_) {
    return const QrDecodeResult.failure(QrFailureCode.unreadableImage);
  }
  if (image == null) {
    return const QrDecodeResult.failure(QrFailureCode.unreadableImage);
  }

  final int width = image.width;
  final int height = image.height;
  Int32List? pixelsOrNull;
  try {
    final rgba = image
        .convert(format: img.Format.uint8, numChannels: 4)
        .getBytes(order: img.ChannelOrder.abgr);
    // Sao chép để chắc chắn bộ đệm bắt đầu ở offset 0 trước khi nhìn như Int32List.
    pixelsOrNull = Uint8List.fromList(rgba).buffer.asInt32List();
  } catch (_) {
    pixelsOrNull = null;
  }
  if (pixelsOrNull == null) {
    return const QrDecodeResult.failure(QrFailureCode.unreadableImage);
  }
  final Int32List pixels = pixelsOrNull;

  final found = <String>{};
  final whole = _tryDecode(pixels, width, height);
  if (whole != null) found.add(whole);
  found.addAll(_decodeWindows(pixels, width, height));

  if (found.isEmpty) return const QrDecodeResult.failure(QrFailureCode.noQrFound);
  if (found.length > 1) return const QrDecodeResult.failure(QrFailureCode.multipleQr);
  return QrDecodeResult.success(found.first);
}

String? _tryDecode(Int32List pixels, int width, int height) {
  try {
    final bitmap = BinaryBitmap(
      HybridBinarizer(RGBLuminanceSource(width, height, pixels)),
    );
    return QRCodeReader().decode(bitmap).text;
  } catch (_) {
    return null;
  }
}

/// Quét lưới 3x3 cửa sổ có cạnh bằng một nửa ảnh (bước nhảy một phần tư) để tìm mã thứ hai.
Set<String> _decodeWindows(Int32List pixels, int width, int height) {
  final found = <String>{};
  final ww = width ~/ 2;
  final wh = height ~/ 2;
  if (ww < _minWindowSide || wh < _minWindowSide) return found;
  final xs = <int>{0, (width - ww) ~/ 2, width - ww}.toList();
  final ys = <int>{0, (height - wh) ~/ 2, height - wh}.toList();
  for (final y0 in ys) {
    for (final x0 in xs) {
      final window = Int32List(ww * wh);
      for (var row = 0; row < wh; row++) {
        final src = (y0 + row) * width + x0;
        window.setRange(row * ww, row * ww + ww, pixels, src);
      }
      final text = _tryDecode(window, ww, wh);
      if (text != null) found.add(text);
    }
  }
  return found;
}

/// Giải mã trong isolate để không làm đứng giao diện với ảnh lớn.
Future<QrDecodeResult> decodeQrInIsolate(Uint8List bytes) => compute(decodeQrBytes, bytes);
