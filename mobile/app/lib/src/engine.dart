/// Engine phân loại mà người dùng có thể chọn trên màn hình chính.
///
/// Student là engine mặc định (Issue #37). Teacher v2 là lựa chọn riêng để đối
/// chiếu; không bao giờ là fallback ngầm.
enum AnalysisEngine {
  student('Student MLP KD int8'),
  teacher('Teacher v2');

  const AnalysisEngine(this.label);

  final String label;
}

/// Một engine không nạp được vì phụ thuộc vào thành phần khác đã lỗi
/// (ví dụ Teacher cần extractor E2).
class EngineDependencyError implements Exception {
  const EngineDependencyError(this.message);

  final String message;

  @override
  String toString() => 'EngineDependencyError: $message';
}
