import 'package:flutter/material.dart';
import 'package:phishguard_features/risk_policy.dart';

import 'app_theme.dart';
import 'engine.dart';
import 'feature_info.dart';
import 'input_validation.dart';
import 'url_classifier.dart';

class EngineResultView extends StatelessWidget {
  const EngineResultView({
    super.key,
    required this.engine,
    required this.outcome,
    this.hostname,
    this.parserReason,
    this.inspection,
  });

  final AnalysisEngine engine;
  final ClassificationOutcome outcome;
  final String? hostname, parserReason;
  final InspectionSignal? inspection;

  @override
  Widget build(BuildContext context) {
    final colors = PgColors.of(context);
    return switch (outcome) {
      Classified result => _classified(context, colors, result),
      InvalidInput(:final issue) => _error(
        colors,
        'result_invalid',
        'Đầu vào không hợp lệ',
        describeInputIssue(issue),
      ),
      Unclassifiable(:final reasonCode, :final message) => _error(
        colors,
        'result_invalid',
        'Không phân loại được',
        message ?? describeError(parserReason ?? reasonCode),
      ),
      InferenceFailure() => _error(
        colors,
        'result_error',
        'Lỗi khi chạy mô hình',
        'Hãy thử lại hoặc chọn mô hình khác trong ô phân tích.',
      ),
    };
  }

  Widget _classified(BuildContext context, PgColors colors, Classified result) {
    final risk = assessRisk(
      ModelSignal(
        result.modelVersion,
        result.phishing,
        result.score,
        result.threshold,
      ),
      inspection,
      hostname: hostname,
      experimentalBrand: const bool.fromEnvironment(
        'PHISHGUARD_EXPERIMENTAL_BRAND_WARNING',
      ),
    );
    final (accent, surface, border, icon) = switch (risk.level) {
      RiskLevel.high => (
        colors.danger,
        colors.dangerSurface,
        colors.dangerBorder,
        Icons.warning_amber_rounded,
      ),
      RiskLevel.caution => (
        colors.warning,
        colors.warningSurface,
        colors.warning,
        Icons.report_problem_outlined,
      ),
      RiskLevel.noClearSignal => (
        colors.teal,
        colors.benignSurface,
        colors.tealBorder,
        Icons.manage_search_rounded,
      ),
      RiskLevel.inconclusive => (
        colors.info,
        colors.infoSurface,
        colors.info,
        Icons.info_outline_rounded,
      ),
    };
    return PgPanel(
      key: Key(
        engine == AnalysisEngine.teacher ? 'result_teacher' : 'result_student',
      ),
      color: surface,
      borderColor: border,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: true,
            header: true,
            child: Row(
              children: [
                PgIconTile(
                  icon: icon,
                  color: accent,
                  background: surface,
                  borderColor: Colors.transparent,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    risk.level.title,
                    style: TextStyle(
                      color: accent,
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (hostname case final host? when host.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Text('Hostname đã kiểm tra'),
            SelectableText(
              host,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ],
          const SizedBox(height: 12),
          if (risk.reasons.isNotEmpty) Text(risk.reasonLabels.first),
          const SizedBox(height: 6),
          Text(risk.level.action),
          const SizedBox(height: 6),
          Text(risk.inspectionNote),
          ExpansionTile(
            key: const Key('decision_details'),
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(top: 4, bottom: 8),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            title: const Text('Chi tiết kết quả'),
            children: [
              SelectableText('${engine.label} · ${result.modelVersion}'),
              SelectableText(
                'Điểm mô hình · ${result.score.toStringAsFixed(6)}',
              ),
              SelectableText('Ngưỡng · ${result.threshold}'),
              SelectableText('Quy tắc · ${result.decisionRule}'),
              Text('Nhãn mô hình · ${result.phishing ? 'phishing' : 'benign'}'),
              Text('Chính sách · ${risk.policyVersion}'),
              if (risk.inspectionEngineVersion case final version?)
                Text('Bộ kiểm tra · $version'),
              Text('Phạm vi · ${risk.capabilities.join(', ')}'),
              if (risk.scopeLimits.isNotEmpty)
                Text('Giới hạn · ${risk.scopeLimits.join(', ')}'),
              const Text(
                'Điểm mô hình chưa được hiệu chuẩn thành xác suất an toàn.',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _error(PgColors colors, String key, String title, String message) =>
      Semantics(
        liveRegion: true,
        child: PgPanel(
          key: Key(key),
          color: colors.infoSurface,
          borderColor: colors.info,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                RiskLevel.inconclusive.title,
                style: TextStyle(
                  color: colors.info,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(title),
              Text(message),
            ],
          ),
        ),
      );
}
