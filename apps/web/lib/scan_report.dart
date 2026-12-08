import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api_client.dart';
import 'browser_files.dart';
import 'guard_theme.dart';
import 'similar_cases.dart';
import 'capture_urls.dart';
import 'workspace_widgets.dart';

String verdictTitle(Prediction prediction) => prediction.risk.level.title;

String scoreValue(Prediction prediction) =>
    prediction.scoreKind == 'probability'
    ? prediction.score.toStringAsFixed(6)
    : prediction.score.toStringAsFixed(4);

String defangHost(String? host) {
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

String defangedHostname(String input) => defangHost(captureHost(input));

class ScanSummary {
  ScanSummary(String input, this.prediction)
    : hostname = prediction.risk.hostname == null
          ? defangedHostname(input)
          : defangHost(prediction.risk.hostname),
      timestamp = DateTime.now();

  final String hostname;
  final DateTime timestamp;
  final Prediction prediction;

  String report({
    Inspection? inspection,
    List<SimilarCase>? cases,
    bool full = true,
    bool private = false,
    bool markdown = false,
  }) {
    final checked = inspection;
    final risk = prediction.risk;
    final officialNames = checked?.officialDetails
        .map((brand) => brand['brand_name'])
        .join(', ');
    final lines = [
      'PhishGuard VN • Báo cáo phân tích',
      'Thời điểm (UTC) — ${timestamp.toUtc().toIso8601String()}',
      'Mức cảnh báo — ${risk.level.title}',
      'Hostname đã che — ${private ? 'Đã ẩn' : hostname}',
      ...risk.reasonLabels,
      risk.level.action,
      risk.inspectionNote,
      'Chính sách — ${risk.policyVersion}',
      if (risk.inspectionEngineVersion case final version?)
        'Bộ kiểm tra — $version',
      if (full) 'Phạm vi — ${risk.capabilities.join(', ')}',
      if (full && risk.scopeLimits.isNotEmpty)
        'Giới hạn — ${risk.scopeLimits.join(', ')}',
      'Nhãn mô hình — ${prediction.label}',
      'Mô hình — ${prediction.model}',
      'Điểm — ${prediction.score} (${prediction.scoreKind})',
      if (prediction.threshold != null) 'Ngưỡng — ${prediction.threshold}',
      if (full) 'Quy tắc — ${prediction.decisionRule}',
      if (full) 'Protocol — ${prediction.protocol}',
      if (checked != null) ...[
        'URL X-Ray — domain đăng ký ${private ? 'đã ẩn' : defangHost(checked.domain)}'
            '${checked.isIp ? ' • địa chỉ IP' : ''}'
            '${checked.features['idna_flag'] == 1 ? ' • có IDNA' : ''}',
        'Brand Detector (${checked.catalogVersion}) — ${checked.engineVersion == null ? checked.matches.length : checked.findings.length} mục theo quy tắc',
        if (full)
          for (final group in checked.findings)
            '${group.name} — ${group.evidence.map((item) => item.kind.label).toSet().join(', ')}',
        if (checked.officialBrands.isNotEmpty)
          'Khớp danh mục — ${officialNames?.isNotEmpty == true ? officialNames : checked.officialBrands.join(', ')}',
      ],
      if (cases != null) ...[
        'Similar Cases — ${cases.length} ca lịch sử đủ tương tự',
        if (cases.isNotEmpty)
          'Cosine cao nhất — ${cases.map((item) => item.similarity).reduce((a, b) => a > b ? a : b)}',
      ],
    ];
    if (!markdown) return lines.join('\n');
    final escaped = lines
        .skip(1)
        .map(
          (line) => '- ${line.replaceAll('[', r'\[').replaceAll(']', r'\]')}',
        );
    return ['# ${lines.first}', '', ...escaped, ''].join('\n');
  }
}

class ReportPreview extends StatefulWidget {
  const ReportPreview({
    super.key,
    required this.summary,
    this.inspection,
    this.cases,
    this.private = false,
  });
  final ScanSummary summary;
  final Inspection? inspection;
  final List<SimilarCase>? cases;
  final bool private;

  @override
  State<ReportPreview> createState() => _ReportPreviewState();
}

class _ReportPreviewState extends State<ReportPreview> {
  bool _full = true, _copied = false;
  String? _feedback;
  Timer? _reset;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  String _report({bool markdown = false}) => widget.summary.report(
    inspection: widget.inspection,
    cases: widget.cases,
    private: widget.private,
    full: _full,
    markdown: markdown,
  );

  Future<void> _copy() async {
    bool copied;
    try {
      await Clipboard.setData(ClipboardData(text: _report()))
          .timeout(const Duration(seconds: 5));
      copied = true;
    } on Object {
      copied = false;
    }
    if (!mounted) return;
    _reset?.cancel();
    setState(() {
      _copied = copied;
      _feedback = copied
          ? 'Đã sao chép báo cáo.'
          : 'Clipboard chưa khả dụng. Hãy chọn văn bản bên dưới để sao chép.';
    });
    if (copied) {
      _reset = Timer(const Duration(seconds: 2), () {
        if (mounted) {
          setState(() {
            _copied = false;
            _feedback = null;
          });
        }
      });
    }
  }

  void _save(bool markdown) {
    final extension = markdown ? 'md' : 'txt';
    final type = markdown ? 'text/markdown' : 'text/plain';
    final ok = saveBrowserFile(
      'phishguard-report.$extension',
      '$type;charset=utf-8',
      Uint8List.fromList(utf8.encode(_report(markdown: markdown))),
    );
    setState(
      () => _feedback = ok
          ? 'Đã tạo tệp .$extension.'
          : 'Chưa tải được tệp. Hãy chọn và sao chép văn bản.',
    );
  }

  @override
  Widget build(BuildContext context) => WorkspaceDialog(
    title: 'Xem trước báo cáo',
    icon: Icons.description_outlined,
    maxWidth: 680,
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 7,
          children: [
            for (final (full, label) in const [
              (false, 'Tóm tắt'),
              (true, 'Chi tiết'),
            ])
              ChoiceChip(
                label: Text(label),
                selected: _full == full,
                onSelected: (_) => setState(() {
                  _full = full;
                  _copied = false;
                  _feedback = null;
                }),
              ),
          ],
        ),
        const SizedBox(height: 10),
        WorkspaceCard(
          background: GuardPalette.of(context).canvas,
          child: SelectableText(_report(), key: const Key('report-contents')),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 7,
          children: [
            FilledButton.icon(
              key: const Key('report-copy'),
              onPressed: _copy,
              icon: Icon(_copied ? Icons.check : Icons.copy_outlined),
              label: Text(_copied ? 'Đã sao chép' : 'Sao chép văn bản'),
            ),
            OutlinedButton(
              onPressed: () => _save(false),
              child: const Text('Tải TXT'),
            ),
            OutlinedButton(
              onPressed: () => _save(true),
              child: const Text('Tải Markdown'),
            ),
          ],
        ),
        if (_feedback case final text?)
          Semantics(
            liveRegion: true,
            child: Text(text, key: const Key('report-feedback')),
          ),
      ],
    ),
  );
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
                      for (final reason in record.prediction.risk.reasonLabels)
                        Text(reason),
                      Text(record.prediction.risk.level.action),
                      Text(record.prediction.risk.inspectionNote),
                      Text(
                        'Điểm ${scoreValue(record.prediction)} · ${record.prediction.model}',
                      ),
                      if (record.prediction.threshold case final threshold?)
                        Text('Ngưỡng $threshold'),
                      const SizedBox(height: 6),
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
