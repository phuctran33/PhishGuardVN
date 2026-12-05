import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:phishguard_android/src/bootstrap.dart';
import 'package:phishguard_android/src/engine.dart';
import 'package:phishguard_android/src/extractor_loader.dart';
import 'package:phishguard_android/src/student_contract.dart';
import 'package:phishguard_android/src/student_loader.dart';
import 'package:phishguard_android/src/teacher_loader.dart';
import 'package:phishguard_android/src/url_classifier.dart';

import 'support/engine_fakes.dart';
import 'support/map_bundle.dart';

Uint8List _readFixture(String path) => File(path).readAsBytesSync();

/// Asset Student hợp lệ lấy từ fixture đã commit (cùng cách `student_loader_test`).
Map<String, Uint8List> _validStudentAssets() => {
      studentManifestAsset:
          _readFixture('test/fixtures/student_mlp_manifest.json'),
      studentModelAsset: _readFixture('test/fixtures/student_mlp.json.gz'),
      studentPslAsset: _readFixture(
        '../packages/phishguard_features/assets/'
        'psl_icann_tldextract_5.4.0.txt',
      ),
    };

Future<LoadedStudent> _loadValidStudent() =>
    loadStudentMlpV1(bundle: MapBundle(_validStudentAssets()));

Future<LoadedExtractor> _okExtractor() async =>
    LoadedExtractor(fakeExtractor(), 4, 1, 'a' * 64);

Future<LoadedTeacherEngine> _okTeacher(LoadedExtractor extractor) async =>
    LoadedTeacherEngine(
      info: fakeTeacherInfo,
      classifier: FakeTeacherClassifier(extractor.extractor),
    );

Future<LoadedStudent> _failStudent() async => throw const StudentLoadException(
      StudentLoadFailure.hashMismatch,
      'lệch thử nghiệm',
    );

Future<LoadedTeacherEngine> _failTeacher(LoadedExtractor extractor) async =>
    throw const TeacherLoadException(
      TeacherLoadFailure.missingAsset,
      'thiếu asset thử nghiệm',
    );

Future<LoadedExtractor> _failExtractor() async =>
    throw StateError('extractor thử nghiệm');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('bootstrapApp', () {
    test('mọi thành phần nạp được: cả hai engine khả dụng', () async {
      final runtime = await bootstrapApp(
        loadExtractor: _okExtractor,
        loadStudent: _loadValidStudent,
        loadTeacher: _okTeacher,
      );

      expect(runtime.isAvailable(AnalysisEngine.student), isTrue);
      expect(runtime.isAvailable(AnalysisEngine.teacher), isTrue);
      expect(runtime.studentInfo?.modelVersion, studentModelVersion);
      expect(runtime.studentLoadError, isNull);
      expect(runtime.teacherLoadError, isNull);
      expect(runtime.extractor, isNotNull);
    });

    test('Student lỗi nhưng Teacher nạp được: vẫn có runtime, lỗi Student được giữ',
        () async {
      final runtime = await bootstrapApp(
        loadExtractor: _okExtractor,
        loadStudent: _failStudent,
        loadTeacher: _okTeacher,
      );

      expect(runtime.isAvailable(AnalysisEngine.student), isFalse);
      expect(runtime.studentClassifier, isNull);
      expect(runtime.studentLoadError, isA<StudentLoadException>());
      expect(runtime.isAvailable(AnalysisEngine.teacher), isTrue);
    });

    test('Teacher lỗi nhưng Student nạp được: vẫn có runtime, Student hoạt động',
        () async {
      final runtime = await bootstrapApp(
        loadExtractor: _okExtractor,
        loadStudent: _loadValidStudent,
        loadTeacher: _failTeacher,
      );

      expect(runtime.isAvailable(AnalysisEngine.student), isTrue);
      expect(runtime.isAvailable(AnalysisEngine.teacher), isFalse);
      expect(runtime.teacherLoadError, isA<TeacherLoadException>());

      final outcome = runtime
          .classifierFor(AnalysisEngine.student)!
          .classify('https://example.com/');
      expect(outcome, isA<Classified>());
    });

    test('extractor lỗi: Teacher không được nạp, Student vẫn dùng được', () async {
      var teacherCalls = 0;
      final runtime = await bootstrapApp(
        loadExtractor: _failExtractor,
        loadStudent: _loadValidStudent,
        loadTeacher: (extractor) {
          teacherCalls++;
          return _okTeacher(extractor);
        },
      );

      expect(teacherCalls, 0);
      expect(runtime.extractor, isNull);
      expect(runtime.extractorLoadError, isA<StateError>());
      expect(runtime.teacherLoadError, isA<EngineDependencyError>());
      expect(runtime.isAvailable(AnalysisEngine.student), isTrue);
      expect(runtime.isAvailable(AnalysisEngine.teacher), isFalse);
    });

    test('Student lỗi không chặn việc nạp Teacher (thứ tự độc lập)', () async {
      var teacherCalls = 0;
      await bootstrapApp(
        loadExtractor: _okExtractor,
        loadStudent: _failStudent,
        loadTeacher: (extractor) {
          teacherCalls++;
          return _okTeacher(extractor);
        },
      );

      expect(teacherCalls, 1);
    });

    test('cả hai engine lỗi: ném BootstrapFailure mang đủ lỗi từng thành phần',
        () async {
      Object? caught;
      try {
        await bootstrapApp(
          loadExtractor: _okExtractor,
          loadStudent: _failStudent,
          loadTeacher: _failTeacher,
        );
      } on Object catch (error) {
        caught = error;
      }

      expect(caught, isA<BootstrapFailure>());
      final failure = caught! as BootstrapFailure;
      expect(failure.studentError, isA<StudentLoadException>());
      expect(failure.teacherError, isA<TeacherLoadException>());
      expect(failure.extractorInfo, isNotNull);

      final text = describeBootError(failure);
      expect(text, contains('Student:'));
      expect(text, contains('Teacher v2:'));
      expect(text, contains('SHA-256'));
      expect(text, contains('sync_assets.sh'));
    });

    test('extractor và Student cùng lỗi: Teacher phụ thuộc extractor nên cũng lỗi',
        () async {
      Object? caught;
      try {
        await bootstrapApp(
          loadExtractor: _failExtractor,
          loadStudent: _failStudent,
          loadTeacher: _okTeacher,
        );
      } on Object catch (error) {
        caught = error;
      }

      final failure = caught! as BootstrapFailure;
      expect(failure.extractorInfo, isNull);
      expect(failure.extractorError, isA<StateError>());
      expect(failure.teacherError, isA<EngineDependencyError>());
      expect(describeBootError(failure), contains('Extractor E2:'));
    });
  });
}
