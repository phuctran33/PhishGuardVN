import 'package:phishguard_features/phishguard_features.dart';

import 'engine.dart';
import 'extractor_loader.dart';
import 'load_error_text.dart';
import 'student_loader.dart';
import 'student_url_classifier.dart';
import 'teacher_loader.dart';
import 'teacher_url_classifier.dart';
import 'url_classifier.dart';

/// Teacher đã nạp: thông tin chạy và classifier sẵn sàng dùng.
class LoadedTeacherEngine {
  const LoadedTeacherEngine({required this.info, required this.classifier});

  final TeacherRuntimeInfo info;
  final UrlClassifier classifier;
}

/// Mọi thứ app cần sau khi khởi tạo. Ba thành phần nạp độc lập: extractor E2
/// (X-Ray, Brand), Student và Teacher. Mỗi thành phần hoặc đã nạp hoặc có lỗi
/// kèm nguyên nhân. App chỉ tồn tại khi có ít nhất một engine dùng được.
class AppRuntime {
  const AppRuntime({
    this.extractorInfo,
    this.extractorLoadError,
    this.studentInfo,
    this.studentClassifier,
    this.studentLoadError,
    this.teacherInfo,
    this.teacherClassifier,
    this.teacherLoadError,
  });

  final LoadedExtractor? extractorInfo;
  final Object? extractorLoadError;
  final StudentRuntimeInfo? studentInfo;
  final UrlClassifier? studentClassifier;
  final Object? studentLoadError;
  final TeacherRuntimeInfo? teacherInfo;
  final UrlClassifier? teacherClassifier;
  final Object? teacherLoadError;

  E2Extractor? get extractor => extractorInfo?.extractor;

  /// Classifier của [engine]; `null` nếu engine đó không nạp được.
  UrlClassifier? classifierFor(AnalysisEngine engine) => switch (engine) {
        AnalysisEngine.student => studentClassifier,
        AnalysisEngine.teacher => teacherClassifier,
      };

  /// Lỗi nạp của [engine]; `null` nếu đã nạp.
  Object? loadErrorFor(AnalysisEngine engine) => switch (engine) {
        AnalysisEngine.student => studentLoadError,
        AnalysisEngine.teacher => teacherLoadError,
      };

  bool isAvailable(AnalysisEngine engine) => classifierFor(engine) != null;
}

/// Khởi tạo thất bại vì không engine nào dùng được. [extractorInfo] khác null
/// nếu riêng extractor E2 đã nạp được (cho phép mở trang parity E2, không phải
/// dự đoán).
class BootstrapFailure implements Exception {
  const BootstrapFailure(
    this.error, {
    this.extractorInfo,
    this.extractorError,
    this.studentError,
    this.teacherError,
  });

  final Object error;
  final LoadedExtractor? extractorInfo;
  final Object? extractorError;
  final Object? studentError;
  final Object? teacherError;
}

typedef ExtractorLoader = Future<LoadedExtractor> Function();
typedef StudentLoader = Future<LoadedStudent> Function();
typedef TeacherEngineLoader = Future<LoadedTeacherEngine> Function(
    LoadedExtractor extractor);

Future<LoadedExtractor> _defaultLoadExtractor() => loadE2Extractor();

Future<LoadedStudent> _defaultLoadStudent() => loadStudentMlpV1();

Future<LoadedTeacherEngine> _defaultLoadTeacher(
    LoadedExtractor extractor) async {
  final teacher =
      await loadTeacherV2(extractorBrandSha256: extractor.brandSha256);
  return LoadedTeacherEngine(
    info: teacher.info,
    classifier: TeacherUrlClassifier(
      extractor: extractor.extractor,
      model: teacher.model,
    ),
  );
}

/// Nạp extractor, Student và Teacher độc lập với nhau. Student lỗi không chặn
/// Teacher và ngược lại; Teacher cần extractor nên không được nạp nếu extractor
/// lỗi. Chỉ ném [BootstrapFailure] khi cả hai engine đều không dùng được.
///
/// Các tham số `load*` cho phép thay thế trong test.
Future<AppRuntime> bootstrapApp({
  ExtractorLoader? loadExtractor,
  StudentLoader? loadStudent,
  TeacherEngineLoader? loadTeacher,
}) async {
  LoadedExtractor? extractorInfo;
  Object? extractorError;
  try {
    extractorInfo = await (loadExtractor ?? _defaultLoadExtractor)();
  } on Object catch (error) {
    extractorError = error;
  }

  LoadedStudent? student;
  Object? studentError;
  try {
    student = await (loadStudent ?? _defaultLoadStudent)();
  } on Object catch (error) {
    studentError = error;
  }

  LoadedTeacherEngine? teacher;
  Object? teacherError;
  if (extractorInfo == null) {
    teacherError = const EngineDependencyError(
      'Teacher cần extractor E2 (PSL và brand reference) nhưng extractor không nạp được.',
    );
  } else {
    try {
      teacher = await (loadTeacher ?? _defaultLoadTeacher)(extractorInfo);
    } on Object catch (error) {
      teacherError = error;
    }
  }

  if (student == null && teacher == null) {
    throw BootstrapFailure(
      studentError ??
          teacherError ??
          extractorError ??
          StateError('Không có engine nào khả dụng'),
      extractorInfo: extractorInfo,
      extractorError: extractorError,
      studentError: studentError,
      teacherError: teacherError,
    );
  }

  return AppRuntime(
    extractorInfo: extractorInfo,
    extractorLoadError: extractorError,
    studentInfo: student?.info,
    studentClassifier:
        student == null ? null : StudentUrlClassifier(student: student),
    studentLoadError: studentError,
    teacherInfo: teacher?.info,
    teacherClassifier: teacher?.classifier,
    teacherLoadError: teacherError,
  );
}

/// Mô tả lỗi khởi tạo cho màn hình lỗi. Với [BootstrapFailure] liệt kê từng
/// thành phần đã lỗi (Student, Teacher, extractor).
String describeBootError(Object error) {
  if (error is BootstrapFailure) {
    final sections = <String>[
      if (error.studentError != null)
        'Student: ${describeLoadError(error.studentError)}',
      if (error.teacherError != null)
        'Teacher v2: ${describeLoadError(error.teacherError)}',
      if (error.extractorError != null)
        'Extractor E2: ${describeLoadError(error.extractorError)}',
    ];
    if (sections.isNotEmpty) {
      return sections.join('\n\n');
    }
    return describeLoadError(error.error);
  }
  return describeLoadError(error);
}
