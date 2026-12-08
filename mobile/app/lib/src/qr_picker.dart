import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:image_picker/image_picker.dart' show ImagePicker, ImageSource;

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

/// Capture one photo through Android's camera app for the offline decoder.
class CameraQrImagePicker implements QrImagePicker {
  const CameraQrImagePicker();

  @override
  Future<Uint8List?> pick() async {
    final photo = await ImagePicker().pickImage(
      source: ImageSource.camera,
      maxWidth: 1920,
      maxHeight: 1920,
      requestFullMetadata: false,
    );
    return photo == null ? null : _readPhoto(photo);
  }

  Future<Uint8List?> recover() async {
    if (!Platform.isAndroid) return null;
    try {
      final result = await ImagePicker().retrieveLostData();
      final photos = result.files;
      return photos == null || photos.isEmpty
          ? null
          : await _readPhoto(photos.first);
    } on Exception {
      return null;
    }
  }

  Future<Uint8List> _readPhoto(XFile photo) async {
    try {
      if (await photo.length() > qrMaxImageBytes) {
        throw const QrFailure(QrFailureCode.fileTooLarge);
      }
      return await photo.readAsBytes();
    } finally {
      // ImagePicker only receives camera captures to its cache in this app.
      try {
        await File(photo.path).delete();
      } on FileSystemException {
        // Android can reclaim its cache independently.
      }
    }
  }
}
