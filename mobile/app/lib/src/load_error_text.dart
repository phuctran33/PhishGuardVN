import 'engine.dart';
import 'student_loader.dart';
import 'teacher_loader.dart';

const String _syncHint =
    '\nChạy `bash mobile/tool/sync_assets.sh` rồi build lại ứng dụng.';

/// Mô tả tiếng Việt cho từng loại lỗi nạp Student.
String describeStudentLoadFailure(StudentLoadFailure kind) {
  switch (kind) {
    case StudentLoadFailure.missingAsset:
      return 'Thiếu file mô hình hoặc manifest của Student trong ứng dụng.';
    case StudentLoadFailure.invalidJson:
      return 'Manifest hoặc mô hình Student không phải JSON hợp lệ.';
    case StudentLoadFailure.schemaMismatch:
      return 'Schema của mô hình Student không đúng bản đã đóng băng.';
    case StudentLoadFailure.hashMismatch:
      return 'SHA-256 của mô hình hoặc PSL Student không khớp manifest.';
    case StudentLoadFailure.contractMismatch:
      return 'Phiên bản, ngưỡng hoặc quy tắc của Student không khớp hợp đồng.';
    case StudentLoadFailure.modelInit:
      return 'Không khởi tạo được mô hình Student.';
  }
}

/// Mô tả lỗi nạp của một thành phần (Student, Teacher hoặc extractor).
String describeLoadError(Object? error) {
  if (error == null) {
    return 'Thành phần này chưa được nạp.';
  }
  if (error is EngineDependencyError) {
    return error.message;
  }
  if (error is StudentLoadException) {
    final needsSync = error.kind == StudentLoadFailure.missingAsset ||
        error.kind == StudentLoadFailure.hashMismatch;
    return '${describeStudentLoadFailure(error.kind)}\n'
        '(${error.kind.name}) ${error.message}${needsSync ? _syncHint : ''}';
  }
  if (error is TeacherLoadException) {
    final needsSync = error.kind == TeacherLoadFailure.missingAsset;
    return '${describeLoadFailure(error.kind)}\n'
        '(${error.kind.name}) ${error.message}${needsSync ? _syncHint : ''}';
  }
  return 'Lỗi khởi tạo: ${error.runtimeType}';
}
