import 'package:flutter/material.dart';

import 'api_client.dart';
import 'guard_theme.dart';
import 'similar_cases.dart';
import 'url_display.dart';
import 'workspace_widgets.dart';

const benignReminder =
    'Nhãn benign không bảo đảm website an toàn. Hãy xác minh nguồn gửi trước khi mở.';
const phishingAction =
    'Cân nhắc dừng truy cập và xác minh người gửi qua một kênh chính thức.';

String verdictTitle(Prediction prediction) => prediction.label == 'phishing'
    ? 'Có dấu hiệu phishing'
    : 'Chưa phát hiện dấu hiệu phishing';

String scoreValue(Prediction prediction) =>
    prediction.scoreKind == 'probability'
    ? prediction.threshold == null
          ? '${(prediction.score * 100).toStringAsFixed(2)}%'
          : prediction.score.toStringAsFixed(6)
    : prediction.score.toStringAsFixed(4);

String _maskedHost(String? host) {
  if (host == null ||
      host.isEmpty ||
      !RegExp(
        r'^(?:[a-z0-9._:\[\]-]|%[0-9a-f]{2})+$',
        caseSensitive: false,
      ).hasMatch(host)) {
    return 'Không hiển thị';
  }
  return host.replaceAll('.', '[.]').replaceAll(':', '[:]');
}

class ScanSummary {
  ScanSummary(String input, this.prediction)
    : hostname = _maskedHost(Uri.tryParse(urlForDisplay(input))?.host),
      timestamp = DateTime.now();

  final String hostname;
  final DateTime timestamp;
  final Prediction prediction;

  String report({Inspection? inspection, List<SimilarCase>? cases}) {
    final checked = inspection;
    final officialNames = checked?.officialDetails
        .map((brand) => brand['brand_name'])
        .join(', ');
    return [
      'PhishGuard VN • Báo cáo phân tích',
      'Thời điểm (UTC) — ${timestamp.toUtc().toIso8601String()}',
      'Hostname đã che — $hostname',
      'Teacher — ${verdictTitle(prediction)} (${prediction.label})',
      'Mô hình — ${prediction.model}',
      'Điểm — ${prediction.score} (${prediction.scoreKind})',
      if (prediction.threshold != null) 'Ngưỡng — ${prediction.threshold}',
      'Quy tắc — ${prediction.decisionRule}',
      if (checked != null) ...[
        'URL X-Ray — domain đăng ký ${_maskedHost(checked.domain)}'
            '${checked.isIp ? ' • địa chỉ IP' : ''}'
            '${checked.features['idna_flag'] == 1 ? ' • có IDNA' : ''}',
        'Brand Detector (${checked.catalogVersion}) — ${checked.matches.length} tín hiệu theo quy tắc',
        if (checked.officialBrands.isNotEmpty)
          'Khớp danh mục — ${officialNames?.isNotEmpty == true ? officialNames : checked.officialBrands.join(', ')}',
      ],
      if (cases != null) ...[
        'Similar Cases — ${cases.length} ca lịch sử đủ tương tự',
        if (cases.isNotEmpty)
          'Cosine cao nhất — ${cases.map((item) => item.similarity).reduce((a, b) => a > b ? a : b)}',
      ],
      if (prediction.label == 'phishing') phishingAction,
      benignReminder,
    ].join('\n');
  }
}

class HistoryDialog extends StatefulWidget {
  const HistoryDialog({
    super.key,
    required this.records,
    required this.onRemove,
    required this.onClear,
    required this.onCopy,
    this.repeatable,
  });

  final List<ScanSummary> records;
  final ValueChanged<ScanSummary> onRemove;
  final VoidCallback onClear;
  final Future<bool> Function(String) onCopy;
  final ScanSummary? repeatable;

  @override
  State<HistoryDialog> createState() => _HistoryDialogState();
}

class _HistoryDialogState extends State<HistoryDialog> {
  final _expanded = <ScanSummary>{};
  String? _message;

  @override
  Widget build(BuildContext context) {
    final palette = GuardPalette.of(context);
    final format = MaterialLocalizations.of(context);
    return WorkspaceDialog(
      title: 'Lịch sử phiên',
      icon: Icons.history_rounded,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Tối đa 10 kết quả gần nhất trong tab này. Lịch sử tự xóa khi tải lại trang.',
            style: TextStyle(color: palette.muted),
          ),
          if (_message != null) ...[
            const SizedBox(height: 8),
            Semantics(
              liveRegion: true,
              child: Text(_message!, key: const Key('history-feedback')),
            ),
          ],
          if (widget.records.isEmpty) ...[
            const SizedBox(height: 18),
            const WorkspaceNotice('Chưa có kết quả trong phiên này.'),
          ] else ...[
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                key: const Key('clear-history'),
                onPressed: () {
                  widget.onClear();
                  setState(() {
                    _expanded.clear();
                    _message = 'Đã xóa lịch sử phiên.';
                  });
                },
                icon: const Icon(Icons.delete_sweep_outlined),
                label: const Text('Xóa toàn bộ'),
              ),
            ),
            for (final record in widget.records) ...[
              WorkspaceCard(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      record.hostname,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 3),
                    Text(verdictTitle(record.prediction)),
                    Text(
                      '${format.formatShortDate(record.timestamp)} · ${format.formatTimeOfDay(TimeOfDay.fromDateTime(record.timestamp))}',
                      style: TextStyle(color: palette.muted),
                    ),
                    Wrap(
                      children: [
                        TextButton(
                          onPressed: () => setState(() {
                            if (!_expanded.remove(record)) {
                              _expanded.add(record);
                            }
                          }),
                          child: Text(
                            _expanded.contains(record)
                                ? 'Thu gọn'
                                : 'Xem tóm tắt',
                          ),
                        ),
                        IconButton(
                          tooltip: 'Sao chép tóm tắt',
                          onPressed: () async {
                            final copied = await widget.onCopy(record.report());
                            if (!mounted) return;
                            setState(
                              () => _message = copied ? 'Đã sao chép tóm tắt.' : 'Không thể sao chép. Kiểm tra quyền truy cập bộ nhớ tạm rồi thử lại.',
                            );
                          },
                          icon: const Icon(Icons.copy_rounded, size: 19),
                        ),
                        IconButton(
                          tooltip: 'Xóa kết quả này',
                          onPressed: () {
                            widget.onRemove(record);
                            setState(() {
                              _expanded.remove(record);
                              _message = 'Đã xóa kết quả khỏi lịch sử.';
                            });
                          },
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            size: 20,
                          ),
                        ),
                      ],
                    ),
                    if (_expanded.contains(record)) ...[
                      const Divider(),
                      Text(
                        'Điểm ${scoreValue(record.prediction)} · ${record.prediction.model}',
                      ),
                      if (record.prediction.threshold case final threshold?)
                        Text('Ngưỡng $threshold'),
                      const SizedBox(height: 6),
                      Text(
                        record.prediction.label == 'phishing'
                            ? phishingAction
                            : benignReminder,
                      ),
                      if (identical(widget.repeatable, record))
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton.icon(
                            onPressed: () => Navigator.of(context).pop(true),
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('Phân tích lại URL đang nhập'),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
          ],
        ],
      ),
    );
  }
}
