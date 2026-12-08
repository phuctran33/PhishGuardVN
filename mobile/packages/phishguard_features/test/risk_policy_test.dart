import 'dart:convert';
import 'dart:io';

import 'package:phishguard_features/risk_policy.dart';
import 'package:test/test.dart';

void main() {
  final fixture = jsonDecode(
    File('../../../tests/fixtures/risk_policy_v1.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final models = fixture['models'] as Map<String, dynamic>;
  for (final row in (fixture['cases'] as List).cast<Map<String, dynamic>>()) {
    test(row['id'] as String, () {
      final registered = models[row['model']] as Map<String, dynamic>?;
      final model = registered == null
          ? null
          : ModelSignal(
              registered['version'] as String,
              row['phishing'] as bool,
              (row['score'] as num).toDouble(),
              (registered['threshold'] as num).toDouble(),
            );
      final inspection = row['inspection'] == 'unavailable'
          ? null
          : InspectionSignal(
              version: 'fixture',
              complete: row['inspection'] == 'complete',
              capabilities: const ['url_structure', 'brand_direct'],
              credentialBrandIds:
                  List<String>.from(row['brand_ids'] as List? ?? const []),
              scopeLimits:
                  row['inspection'] == 'partial' ? ['query_fields'] : [],
            );
      final risk = assessRisk(
        model,
        inspection,
        hostname: 'example.org',
        invalidInput: row['invalid'] == true,
        experimentalBrand: row['preview'] == true,
        researchThreshold: (row['study_threshold'] as num?)?.toDouble(),
      );
      expect(risk.level.wire, row['expected_level']);
      expect(risk.reasons, row['expected_reasons']);
      expect(risk.inspectionComplete, row['expected_complete']);
      expect(risk.brandIds, row['brand_ids'] ?? const []);
      expect(risk.hostname, 'example.org');
      expect(risk.policyVersion, startsWith(riskPolicyVersion));
    });
  }
}
