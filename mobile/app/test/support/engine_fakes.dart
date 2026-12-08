import 'dart:convert';
import 'dart:typed_data';

import 'package:phishguard_android/src/bootstrap.dart';
import 'package:phishguard_android/src/extractor_loader.dart';
import 'package:phishguard_android/src/input_validation.dart';
import 'package:phishguard_android/src/share_channel.dart';
import 'package:phishguard_android/src/student_contract.dart';
import 'package:phishguard_android/src/student_loader.dart';
import 'package:phishguard_android/src/teacher_contract.dart';
import 'package:phishguard_android/src/teacher_loader.dart';
import 'package:phishguard_android/src/url_classifier.dart';
import 'package:phishguard_features/phishguard_features.dart';

/// Extractor E2 nhỏ với PSL tối thiểu (`de` để thử IDNA, `org` cho URL mẫu Share).
E2Extractor fakeExtractor() {
  final psl = PublicSuffixList.fromRules(['com', 'vn', 'com.vn', 'top', 'de', 'org']);
  const csv =
      'brand_id,canonical_name,aliases,official_domains,official_suffixes,typo_ignore_tokens\n'
      'vcb,Vietcombank,VCB,vietcombank.com.vn,,\n';
  return E2Extractor(
      psl, BrandReference.fromBytes(Uint8List.fromList(utf8.encode(csv))));
}

/// Teacher giả đi qua đúng đoạn bảo vệ của GuardedClassifier; chỉ [infer] là giả.
class FakeTeacherClassifier extends GuardedClassifier {
  FakeTeacherClassifier(super.extractor, {this.phishing = true, this.failWith});

  final bool phishing;
  final Object? failWith;
  int inferCalls = 0;

  @override
  Classified infer(String url) {
    inferCalls++;
    final error = failWith;
    if (error != null) throw error;
    return Classified(
      phishing: phishing,
      score: phishing ? 0.91 : 0.12,
      threshold: teacherThreshold,
      decisionRule: teacherDecisionRule,
      modelVersion: teacherModelVersion,
    );
  }
}

/// Student giả: kiểm đầu vào giống thật, sau đó trả kết quả cố định.
class FakeStudentClassifier implements UrlClassifier {
  FakeStudentClassifier({this.phishing = false});

  final bool phishing;
  int classifyCalls = 0;

  /// URL gần nhất thực sự được đưa vào mô hình (sau khi qua kiểm đầu vào).
  String? lastUrl;

  @override
  ClassificationOutcome classify(String url) {
    final issue = validateUrlInput(url);
    if (issue != null) return InvalidInput(issue);
    classifyCalls++;
    lastUrl = url;
    return Classified(
      phishing: phishing,
      score: phishing ? 0.91 : 0.12,
      threshold: studentThreshold,
      decisionRule: studentDecisionRule,
      modelVersion: studentModelVersion,
    );
  }
}

const fakeTeacherInfo = TeacherRuntimeInfo(
  modelVersion: teacherModelVersion,
  threshold: teacherThreshold,
  decisionRule: teacherDecisionRule,
  sourceBundleSha256: teacherSourceBundleSha256,
  svmBytes: 10,
  modelBytes: 20,
  timings: TeacherLoadTimings(
    read: Duration(milliseconds: 1),
    hash: Duration(milliseconds: 2),
    parse: Duration(milliseconds: 3),
    build: Duration(milliseconds: 4),
  ),
);

const fakeStudentInfo = StudentRuntimeInfo(
  modelVersion: studentModelVersion,
  threshold: studentThreshold,
  decisionRule: studentDecisionRule,
  modelBytes: 10,
  pslBytes: 20,
  modelSha256: 'a',
  pslSha256: 'b',
  timings: StudentLoadTimings(
    read: Duration(milliseconds: 1),
    hash: Duration(milliseconds: 2),
    decompress: Duration(milliseconds: 3),
    parse: Duration(milliseconds: 4),
    build: Duration(milliseconds: 5),
  ),
);

/// Dựng [AppRuntime] giả. Cờ `false` nghĩa là thành phần đó không nạp được.
AppRuntime buildRuntime({
  bool extractor = true,
  bool student = true,
  bool teacher = true,
  FakeStudentClassifier? studentClassifier,
  FakeTeacherClassifier? teacherClassifier,
}) {
  final e2 = fakeExtractor();
  return AppRuntime(
    extractorInfo: extractor ? LoadedExtractor(e2, 4, 1, 'a' * 64) : null,
    extractorLoadError: extractor ? null : StateError('extractor thử nghiệm'),
    studentInfo: student ? fakeStudentInfo : null,
    studentClassifier:
        student ? (studentClassifier ?? FakeStudentClassifier()) : null,
    studentLoadError: student
        ? null
        : const StudentLoadException(
            StudentLoadFailure.hashMismatch, 'lệch thử nghiệm'),
    teacherInfo: teacher ? fakeTeacherInfo : null,
    teacherClassifier:
        teacher ? (teacherClassifier ?? FakeTeacherClassifier(e2)) : null,
    teacherLoadError: teacher
        ? null
        : const TeacherLoadException(
            TeacherLoadFailure.missingAsset, 'thiếu asset thử nghiệm'),
  );
}

/// Nguồn chia sẻ giả: cho phép đặt nội dung chờ sẵn hoặc phát nội dung mới.
class FakeShareSource implements ShareSource {
  FakeShareSource({this.pending});

  SharedTextPayload? pending;
  int takeCalls = 0;
  int _sequence = 0;
  void Function()? _onAvailable;

  @override
  Future<SharedTextPayload?> takePending() async {
    takeCalls++;
    final payload = pending;
    pending = null;
    return payload;
  }

  @override
  void Function() listen(void Function() onAvailable) {
    _onAvailable = onAvailable;
    return () {
      _onAvailable = null;
    };
  }

  /// Mô phỏng một intent mới tới khi app đang chạy (warm start).
  void emit(String text, {int? sequence}) {
    _sequence++;
    pending = SharedTextPayload(sequence: sequence ?? _sequence, text: text);
    _onAvailable?.call();
  }
}
