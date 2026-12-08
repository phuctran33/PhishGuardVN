import 'dart:convert';
import 'dart:io';

import 'package:phishguard_features/url_input.dart';
import 'package:test/test.dart';

void main() {
  final rows = jsonDecode(
    File('../../../tests/fixtures/url_input_cases.json').readAsStringSync(),
  ) as List<dynamic>;
  for (final row in rows.cast<Map<String, dynamic>>()) {
    test(row['id'] as String, () {
      final url = (row['url'] as String) + 'a' * (row['append_a'] as int? ?? 0);
      final result = checkUrlInput(url);
      expect(result.hostname, row['hostname']);
      if (row['hostname'] == null) {
        expect(result.error, isNotNull);
      } else {
        expect(result.error, isNull);
      }
    });
  }
}
