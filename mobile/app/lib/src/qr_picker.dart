import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';

import 'qr_decoder.dart';

/// Chọn ảnh chứa QR. Tách thành giao diện để test thay bằng bản giả (không cần plugin nền tảng).
abstract interface class QrImagePicker {
  /// Byte của ảnh đã chọn; `null` nếu người dùng đóng hộp chọn tệp.
  /// Ném [QrFailure] nếu tệp lớn hơn [qrMaxImageBytes].
  Future<Uint8List?> pick();
}

/// Hộp chọn tệp hệ thống (Storage Access Framework trên Android). Không cần quyền đọc bộ nhớ.
class FileSelectorQrImagePicker implements QrImagePicker {
  const FileSelectorQrImagePicker();

  @override
  Future<Uint8List?> pick() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: 'Ảnh QR',
          extensions: ['png', 'jpg', 'jpeg', 'webp'],
          mimeTypes: ['image/png', 'image/jpeg', 'image/webp'],
        ),
      ],
    );
    if (file == null) return null;
    if (await file.length() > qrMaxImageBytes) {
      throw const QrFailure(QrFailureCode.fileTooLarge);
    }
    return file.readAsBytes();
  }
}
