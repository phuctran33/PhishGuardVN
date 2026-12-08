// Offline URL benchmark adapter. Reads JSON lines on stdin, emits scores and
// scope metadata only. The release inference code and artifacts are reused.
import 'dart:convert';
import 'dart:io';

import 'package:phishguard_android/src/student_mlp_v1.dart';
import 'package:phishguard_android/src/student_url_canonicalizer.dart';
import 'package:phishguard_android/src/teacher_contract.dart';
import 'package:phishguard_features/offline_brand.dart';
import 'package:phishguard_features/phishguard_features.dart';
import 'package:phishguard_features/risk_policy.dart';
import 'package:phishguard_features/url_input.dart';

void main(List<String> args) {
  if (args.length != 1) throw ArgumentError('Pass the synced asset directory');
  final assets = args.single;
  File asset(String name) => File('$assets/$name');
  Map<String, dynamic> object(String text) =>
      jsonDecode(text) as Map<String, dynamic>;
  final psl = PublicSuffixList.fromText(
    asset('psl_icann_tldextract_5.4.0.txt').readAsStringSync(),
  );
  final extractor = E2Extractor(
    psl,
    BrandReference.fromBytes(asset('brand_reference_v1.csv').readAsBytesSync()),
  );
  final canonicalizer = StudentUrlCanonicalizer(extractor.parser);
  final student = StudentMlpV1.fromJson(
    object(utf8
        .decode(gzip.decode(asset('student_mlp.json.gz').readAsBytesSync()))),
  );
  final teacher = TeacherV2OfflineModel.fromJson(
    svmJson: object(asset('dart_svm_model.json').readAsStringSync()),
    teacherJson: object(asset('dart_teacher_v2_model.json').readAsStringSync()),
  );
  final catalog = OfflineBrandCatalog.fromJson(
    asset('brand_catalog_offline.json').readAsStringSync(),
  );
  for (var line = stdin.readLineSync(encoding: utf8);
      line != null;
      line = stdin.readLineSync(encoding: utf8)) {
    final request = object(line);
    final url = request['url'] as String;
    final valid = checkUrlInput(url).error == null;
    final output = <String, dynamic>{'id': request['id'], 'valid': valid};
    if (valid) {
      final timer = Stopwatch()..start();
      final parsed = extractor.parser.parse(url);
      InspectionSignal? scope;
      if (parsed.isValid) {
        try {
          scope = catalog.inspect(parsed).scope;
        } on Object {
          output['inspection_failed'] = true;
        }
      }
      output['inspection_us'] = timer.elapsedMicroseconds;
      output['scope_complete'] = scope?.complete == true;
      output['scope_limits'] = scope?.scopeLimits;
      output['brand_ids'] = scope?.credentialBrandIds;
      timer.reset();
      try {
        final row =
            student.predictCanonicalText(canonicalizer.studentText(url));
        final score = row['score'] as double;
        final signal = ModelSignal(
          student.modelVersion,
          row['class_id'] == 1,
          score,
          student.threshold,
        );
        output['student'] = score;
        output['student_policy'] = assessRisk(signal, scope).level.wire;
        output['student_brand_policy'] =
            assessRisk(signal, scope, experimentalBrand: true).level.wire;
      } on Object {
        output['student_failed'] = true;
      }
      output['student_us'] = timer.elapsedMicroseconds;
      timer.reset();
      try {
        final row = teacher.predict(url, extractor);
        if (row.classifiable) {
          final score = row.finalScore!;
          final signal = ModelSignal(
            teacherModelVersion,
            row.classId == 1,
            score,
            row.threshold!,
          );
          output['teacher'] = score;
          output['teacher_policy'] = assessRisk(signal, scope).level.wire;
          output['teacher_brand_policy'] =
              assessRisk(signal, scope, experimentalBrand: true).level.wire;
        }
      } on Object {
        output['teacher_failed'] = true;
      }
      output['teacher_us'] = timer.elapsedMicroseconds;
    }
    stdout.writeln(jsonEncode(output));
  }
}
