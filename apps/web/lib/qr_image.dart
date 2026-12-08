import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:image/image.dart' as img;
import 'package:phishguard_features/url_input.dart';
import 'package:zxing2/qrcode.dart';

class QrFailure implements Exception {
  const QrFailure(this.message);
  final String message;
}

Future<Uint8List?> chooseQrImage() async {
  final file = await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: 'Ảnh',
        extensions: ['png', 'jpg', 'jpeg', 'webp'],
        mimeTypes: ['image/png', 'image/jpeg', 'image/webp'],
      ),
    ],
  );
  if (file == null) return null;
  return readImageFile(file);
}

Future<Uint8List> readImageFile(XFile file) async {
  if (await file.length() > 8 * 1024 * 1024) {
    throw const QrFailure('Ảnh tối đa 8 MB. Hãy chọn ảnh nhỏ hơn.');
  }
  return file.readAsBytes();
}

img.Image decodeQrRaster(Uint8List bytes) {
  if (bytes.isEmpty || bytes.length > 8 * 1024 * 1024) {
    throw const QrFailure('Ảnh rỗng hoặc quá 8 MB. Hãy chọn ảnh khác.');
  }
  img.Image? image;
  try {
    final decoder = img.findDecoderForData(bytes);
    if (decoder is! img.PngDecoder &&
        decoder is! img.JpegDecoder &&
        decoder is! img.WebPDecoder) {
      throw const FormatException();
    }
    final info = decoder!.startDecode(bytes);
    if (info == null) throw const FormatException();
    if (info.width * info.height > 4 * 1024 * 1024) {
      throw const QrFailure(
        'Ảnh tối đa 4 megapixel. Hãy thu nhỏ ảnh rồi thử lại.',
      );
    }
    image = decoder.decodeFrame(0);
  } on QrFailure {
    rethrow;
  } catch (_) {
    throw const QrFailure(
      'Không đọc được ảnh. Chọn ảnh PNG, JPEG hoặc WebP hợp lệ.',
    );
  }
  if (image == null) {
    throw const QrFailure('Không đọc được ảnh. Hãy chọn ảnh khác.');
  }
  return image;
}

Result? detectQr(img.Image image) {
  try {
    final pixels = image
        .convert(format: img.Format.uint8, numChannels: 4)
        .getBytes(order: img.ChannelOrder.abgr);
    final bitmap = BinaryBitmap(
      HybridBinarizer(
        RGBLuminanceSource(
          image.width,
          image.height,
          pixels.buffer.asInt32List(),
        ),
      ),
    );
    return QRCodeReader().decode(bitmap);
  } catch (_) {
    return null;
  }
}

String decodeQrImage(Uint8List bytes) {
  final decoded = detectQr(decodeQrRaster(bytes));
  if (decoded == null) {
    throw const QrFailure(
      'Không tìm thấy QR đọc được. Dùng ảnh rõ, chứa một mã QR.',
    );
  }
  final text = decoded.text;
  if (!looksLikeWebUrl(text)) {
    throw const QrFailure(
      'QR không chứa URL web hợp lệ. Chỉ hỗ trợ http(s) hoặc tên miền.',
    );
  }
  return text;
}

bool looksLikeWebUrl(String text) => checkUrlInput(text).error == null;
