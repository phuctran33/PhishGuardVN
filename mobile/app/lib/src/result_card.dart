import 'package:flutter/material.dart';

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
  });

  final AnalysisEngine engine;
  final ClassificationOutcome outcome;
  final String? hostname, parserReason;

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
    final flagged = result.phishing;
    final accent = flagged ? colors.danger : colors.teal;
    final title =
        flagged ? 'Có dấu hiệu lừa đảo' : 'Chưa phát hiện dấu hiệu lừa đảo';
    return PgPanel(
      key: Key(engine == AnalysisEngine.teacher
          ? 'result_teacher'
          : 'result_student'),
      color: flagged ? colors.dangerSurface : colors.benignSurface,
      borderColor: flagged ? colors.dangerBorder : colors.tealBorder,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: true,
            header: true,
            child: Row(
              children: [
                PgIconTile(
                  icon: flagged
                      ? Icons.warning_amber_rounded
                      : Icons.manage_search_rounded,
                  color: accent,
                  background: flagged ? colors.dangerTile : colors.tealTile,
                  borderColor: Colors.transparent,
                ),
                const SizedBox(width: 12),
                Expanded(
                    child: Text(title,
                        style: TextStyle(
                          color: accent,
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                        ))),
              ],
            ),
          ),
          if (hostname case final host? when host.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Text('Hostname đã kiểm tra'),
            SelectableText(host,
                style: Theme.of(context).textTheme.titleMedium),
          ],
          const SizedBox(height: 12),
          Text(
            flagged
                ? 'Dừng trước khi mở. Xác minh người gửi qua một kênh chính thức.'
                : 'Kết quả này không bảo đảm website an toàn. Hãy xác minh nguồn gửi trước khi mở.',
          ),
          ExpansionTile(
            key: const Key('decision_details'),
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(top: 4, bottom: 8),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            title: const Text('Chi tiết kết quả'),
            children: [
              SelectableText('${engine.label} · ${result.modelVersion}'),
              SelectableText(
                  'Điểm mô hình · ${result.score.toStringAsFixed(6)}'),
              SelectableText('Ngưỡng · ${result.threshold}'),
              SelectableText('Quy tắc · ${result.decisionRule}'),
              const Text(
                  'Điểm mô hình chưa được hiệu chuẩn thành xác suất an toàn.'),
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
          color: colors.dangerSurface,
          borderColor: colors.dangerBorder,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: TextStyle(
                      color: colors.danger, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text(message),
            ],
          ),
        ),
      );
}
