import 'package:flutter/material.dart';

import 'app_theme.dart';
import 'engine.dart';
import 'feature_info.dart';
import 'input_validation.dart';
import 'url_classifier.dart';

/// Thẻ kết quả dùng chung cho Student và Teacher, để cả hai engine đi qua cùng
/// một cách trình bày và cùng câu cảnh báo (không có nhãn "an toàn" tuyệt đối).
class EngineResultView extends StatelessWidget {
  const EngineResultView({
    super.key,
    required this.engine,
    required this.outcome,
    this.parserReason,
  });

  final AnalysisEngine engine;
  final ClassificationOutcome outcome;

  /// Lý do chi tiết từ parser E2 (nếu có), dùng khi Student chỉ trả
  /// `invalid_url`.
  final String? parserReason;

  @override
  Widget build(BuildContext context) {
    switch (outcome) {
      case Classified c:
        return _classifiedCard(context, c);
      case Unclassifiable u:
        final reason = parserReason;
        return _messageCard(
          context,
          cardKey: const Key('result_invalid'),
          title: 'Không phân loại được',
          lines: [
            describeError(u.reasonCode),
            'mã lỗi: ${u.reasonCode}',
            if (reason != null && u.reasonCode == 'invalid_url')
              'Chi tiết từ parser: ${describeError(reason)}',
            'Không có nhãn và không có điểm số; ứng dụng không trả số giả.',
          ],
        );
      case InvalidInput i:
        return _messageCard(
          context,
          cardKey: const Key('result_invalid'),
          title: 'Đầu vào không hợp lệ',
          lines: [describeInputIssue(i.issue)],
        );
      case InferenceFailure f:
        return _messageCard(
          context,
          cardKey: const Key('result_error'),
          title: 'Lỗi khi chạy mô hình',
          lines: [
            'Mô hình gặp lỗi bất thường (${f.errorType}) nên không có kết quả phân loại.',
            'Đây không phải nhãn benign hoặc phishing.',
          ],
        );
    }
  }

  Widget _classifiedCard(BuildContext context, Classified c) {
    final flagged = c.phishing;
    final accent = flagged ? PgColors.danger : PgColors.teal;
    return PgPanel(
      key: Key(engine == AnalysisEngine.teacher
          ? 'result_teacher'
          : 'result_student'),
      color: flagged ? PgColors.dangerSurface : PgColors.benignSurface,
      borderColor: flagged ? PgColors.dangerBorder : PgColors.tealBorder,
      radius: 14,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              PgIconTile(
                icon: flagged
                    ? Icons.warning_amber_rounded
                    : Icons.manage_search_rounded,
                color: accent,
                background: flagged ? PgColors.dangerTile : PgColors.tealTile,
                borderColor: Colors.transparent,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  flagged
                      ? 'Có dấu hiệu lừa đảo'
                      : 'Chưa phát hiện dấu hiệu lừa đảo',
                  style: TextStyle(
                    color: accent,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              const Text(
                'Engine',
                style: TextStyle(color: PgColors.muted, fontSize: 13),
              ),
              Text(
                engine.label,
                style: const TextStyle(
                  color: PgColors.ink,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const Divider(color: PgColors.line, height: 26),
          const Text(
            'Điểm phishing',
            style: TextStyle(color: PgColors.muted, fontSize: 13),
          ),
          const SizedBox(height: 4),
          SelectableText(
            c.score.toStringAsFixed(6),
            style: TextStyle(
              color: accent,
              fontSize: 30,
              fontWeight: FontWeight.w700,
              letterSpacing: -.7,
            ),
          ),
          const SizedBox(height: 4),
          SelectableText(
            'Ngưỡng: ${c.threshold} · quy tắc: ${c.decisionRule}',
            style: const TextStyle(
              color: PgColors.muted,
              fontSize: 12,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              const Text(
                'Mô hình',
                style: TextStyle(color: PgColors.muted, fontSize: 12),
              ),
              Text(
                c.modelVersion,
                style: const TextStyle(
                  color: PgColors.ink,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const Divider(color: PgColors.line, height: 26),
          const Text(
            'Điểm này chưa được hiệu chuẩn; không được hiểu là phần trăm an toàn hay phần trăm lừa đảo.',
            style: TextStyle(color: PgColors.muted, fontSize: 12, height: 1.5),
          ),
          const SizedBox(height: 6),
          const Text(
            'Chưa phát hiện dấu hiệu không có nghĩa là website chắc chắn an toàn.',
            style: TextStyle(color: PgColors.ink, fontSize: 14, height: 1.5),
          ),
          const SizedBox(height: 6),
          const Text(
            'Phân tích chỉ dùng mô hình có sẵn trong ứng dụng; URL không bị gửi đi và website không được truy cập.',
            style: TextStyle(color: PgColors.muted, fontSize: 12, height: 1.5),
          ),
          if (engine == AnalysisEngine.student) ...[
            const SizedBox(height: 6),
            const Text(
              'Student là mô hình nhẹ chạy offline; kết quả có thể khác Teacher v2.',
              style:
                  TextStyle(color: PgColors.muted, fontSize: 12, height: 1.5),
            ),
          ],
        ],
      ),
    );
  }

  Widget _messageCard(
    BuildContext context, {
    required Key cardKey,
    required String title,
    required List<String> lines,
  }) {
    return PgPanel(
      key: cardKey,
      color: PgColors.dangerSurface,
      borderColor: PgColors.dangerBorder,
      radius: 14,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: Icon(
                  Icons.error_outline_rounded,
                  color: PgColors.danger,
                  size: 22,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: PgColors.danger,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
              ),
            ],
          ),
          for (final line in lines) ...[
            const SizedBox(height: 6),
            Text(
              line,
              style: const TextStyle(
                color: PgColors.ink,
                fontSize: 14,
                height: 1.5,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
