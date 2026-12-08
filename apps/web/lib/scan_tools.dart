import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phishguard_features/risk_policy.dart';

import 'api_client.dart';
import 'browser_files.dart';
import 'capture_urls.dart';
import 'guard_theme.dart';
import 'scan_report.dart';
import 'url_display.dart';
import 'url_xray.dart';
import 'workspace_widgets.dart';

const batchLimit = 12;

typedef BatchReview = ({
  List<String> urls,
  List<int> invalid,
  int duplicates,
  int overflow,
});

BatchReview reviewBatch(String source) {
  final urls = <String>{};
  final invalid = <int>[];
  var duplicates = 0;
  final lines = source.split(RegExp(r'\r?\n'));
  for (var i = 0; i < lines.length; i++) {
    final url = lines[i];
    if (url.trim().isEmpty) continue;
    if (captureHost(url) == null) {
      invalid.add(i + 1);
    } else if (!urls.add(url)) {
      duplicates++;
    }
  }
  return (
    urls: urls.take(batchLimit).toList(growable: false),
    invalid: invalid,
    duplicates: duplicates,
    overflow: (urls.length - batchLimit).clamp(0, urls.length).toInt(),
  );
}

class BatchTool extends StatefulWidget {
  const BatchTool({
    super.key,
    required this.api,
    required this.ready,
    required this.private,
    required this.onNotice,
    required this.onRunning,
    this.seed,
    this.seedVersion = 0,
  });
  final PredictionApi api;
  final Future<bool?> Function() ready;
  final ValueChanged<String> onNotice;
  final ValueChanged<bool> onRunning;
  final bool private;
  final String? seed;
  final int seedVersion;

  @override
  State<BatchTool> createState() => _BatchToolState();
}

class _BatchRow {
  _BatchRow(this.url);
  final String url;
  Prediction? prediction;
  ApiFailure? error;
  bool running = false;
}

enum _BatchFilter { all, flagged, failed }

class _BatchToolState extends State<BatchTool> {
  final _input = TextEditingController();
  final _active = RequestCancellation();
  List<_BatchRow> _rows = [];
  BatchReview? _review;
  _BatchFilter _filter = _BatchFilter.all;
  bool _running = false;
  bool _stop = false;

  @override
  void initState() {
    super.initState();
    _input.text = widget.seed ?? '';
  }

  @override
  void didUpdateWidget(BatchTool old) {
    super.didUpdateWidget(old);
    if (old.seedVersion != widget.seedVersion && !_running) {
      _input.text = widget.seed ?? '';
      _review = null;
      _rows = [];
    }
  }

  @override
  void dispose() {
    _active.cancel();
    _input.dispose();
    super.dispose();
  }

  void _prepare() {
    final review = reviewBatch(_input.text);
    setState(() {
      _review = review;
      _rows = [for (final url in review.urls) _BatchRow(url)];
      _filter = _BatchFilter.all;
    });
  }

  Future<void> _run({bool retryOnly = false}) async {
    if (_running) return;
    final queue = _rows
        .where((row) => retryOnly ? row.error != null : row.prediction == null)
        .toList();
    if (queue.isEmpty) return;
    setState(() {
      _running = true;
      _stop = false;
    });
    widget.onRunning(true);
    try {
      if (widget.api.needsStartupCheck && await widget.ready() == null) {
        if (mounted) {
          widget.onNotice('Chưa kết nối được máy chủ. Hãy thử lại danh sách.');
        }
        return;
      }
      for (final row in queue) {
        if (!mounted || _stop) break;
        setState(() {
          row.running = true;
          row.error = null;
        });
        try {
          final answer = await widget.api.predict(
            row.url,
            cancellation: _active,
          );
          if (mounted) setState(() => row.prediction = answer);
        } on ApiFailure catch (error) {
          if (mounted) setState(() => row.error = error);
        } finally {
          if (mounted) setState(() => row.running = false);
        }
      }
    } finally {
      if (mounted) {
        setState(() => _running = false);
        widget.onRunning(false);
      }
    }
  }

  bool _show(_BatchRow row) => switch (_filter) {
    _BatchFilter.all => true,
    _BatchFilter.flagged => switch (row.prediction?.risk.level) {
      RiskLevel.high || RiskLevel.caution => true,
      _ => false,
    },
    _BatchFilter.failed =>
      row.error != null || row.prediction?.risk.level == RiskLevel.inconclusive,
  };

  String _hostname(_BatchRow row) => row.prediction?.risk.hostname == null
      ? defangedHostname(row.url)
      : defangHost(row.prediction!.risk.hostname);

  List<List<String>> get _safeRows => [
    for (final (i, row) in _rows.indexed)
      [
        widget.private ? 'Liên kết ${i + 1}' : _hostname(row),
        row.prediction?.label ?? (row.error == null ? 'pending' : 'error'),
        row.prediction?.model ?? '',
        row.prediction?.score.toString() ?? '',
        row.prediction?.threshold?.toString() ?? '',
        row.prediction?.risk.level.wire ??
            (row.error == null ? 'pending' : 'inconclusive'),
        row.prediction?.risk.reasons.join('|') ?? row.error?.code ?? '',
        row.prediction?.risk.inspectionComplete.toString() ?? '',
        row.prediction?.risk.policyVersion ?? '',
      ],
  ];

  Future<void> _copy() async {
    try {
      await Clipboard.setData(
        ClipboardData(text: _safeRows.map((row) => row.join(' · ')).join('\n')),
      );
      if (mounted) widget.onNotice('Đã sao chép tóm tắt.');
    } on Object {
      if (mounted) {
        widget.onNotice('Clipboard chưa khả dụng. Có thể tải tệp CSV.');
      }
    }
  }

  void _export() {
    String quote(String value) {
      final safe = RegExp(r'^[=+@\-\t\r]').hasMatch(value) ? "'$value" : value;
      return '"${safe.replaceAll('"', '""')}"';
    }

    final csv = [
      [
        'hostname',
        'label',
        'model',
        'score',
        'threshold',
        'risk_level',
        'risk_reasons',
        'inspection_complete',
        'policy_version',
      ],
      ..._safeRows,
    ].map((row) => row.map(quote).join(',')).join('\r\n');
    final ok = saveBrowserFile(
      'phishguard-batch.csv',
      'text/csv;charset=utf-8',
      Uint8List.fromList(utf8.encode(csv)),
    );
    widget.onNotice(ok ? 'Đã tạo tệp CSV.' : 'Chưa tải được tệp CSV.');
  }

  @override
  Widget build(BuildContext context) {
    final finished = _rows
        .where((row) => row.prediction != null || row.error != null)
        .length;
    final review = _review;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Kiểm tra nhiều URL', level: 3),
        const SizedBox(height: 6),
        const Text(
          'Mỗi dòng một URL. Teacher kiểm tra từng liên kết theo thứ tự, tối đa 12 URL mỗi lượt.',
        ),
        const SizedBox(height: 14),
        if (widget.private)
          const WorkspaceNotice(
            'Danh sách gốc đang được che. Bạn có thể xem lại danh sách đã nhập khi tắt chế độ riêng tư.',
          )
        else
          TextField(
            key: const Key('batch-input'),
            controller: _input,
            minLines: 3,
            maxLines: 6,
            maxLength: 24000,
            enabled: !_running,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: 'Danh sách URL',
              hintText: 'Dán URL hoặc văn bản có liên kết',
            ),
            onChanged: (_) => setState(() {
              _review = null;
              _rows = [];
            }),
          ),
        Wrap(
          spacing: 8,
          children: [
            TextButton.icon(
              onPressed: _running || widget.private
                  ? null
                  : () {
                      _input.text = captureUrls(_input.text)
                          .map((link) => link.url)
                          .toSet()
                          .join('\n');
                      setState(() {
                        _review = null;
                        _rows = [];
                      });
                      widget.onNotice(
                        _input.text.isEmpty
                            ? 'Chưa tìm thấy URL.'
                            : 'Đã trích các URL. Hãy xem lại danh sách.',
                      );
                    },
              icon: const Icon(Icons.text_snippet_outlined),
              label: const Text('Trích URL từ văn bản'),
            ),
            OutlinedButton(
              key: const Key('batch-review'),
              onPressed: _running ? null : _prepare,
              child: const Text('Xem danh sách'),
            ),
          ],
        ),
        if (review != null) ...[
          const SizedBox(height: 10),
          Semantics(
            liveRegion: true,
            child: Text(
              '${review.urls.length} URL hợp lệ'
              '${review.duplicates == 0 ? '' : ' · bỏ ${review.duplicates} dòng trùng'}'
              '${review.overflow == 0 ? '' : ' · còn ${review.overflow} URL ngoài giới hạn'}',
            ),
          ),
          if (review.invalid.isNotEmpty) ...[
            const SizedBox(height: 6),
            WorkspaceNotice(
              'Dòng cần sửa: ${review.invalid.take(20).join(', ')}',
              warning: true,
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 7,
            children: [
              FilledButton.icon(
                key: const Key('batch-run'),
                onPressed:
                    _running || _rows.every((row) => row.prediction != null)
                    ? null
                    : _run,
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Xác nhận và kiểm tra'),
              ),
              if (_running)
                OutlinedButton(
                  onPressed: _stop ? null : () => setState(() => _stop = true),
                  child: const Text('Dừng các URL còn lại'),
                ),
              if (!_running && _rows.any((row) => row.error != null))
                OutlinedButton(
                  onPressed: () => _run(retryOnly: true),
                  child: const Text('Thử lại ca lỗi'),
                ),
              if (finished > 0) ...[
                TextButton(
                  onPressed: _copy,
                  child: const Text('Sao chép tóm tắt'),
                ),
                TextButton(onPressed: _export, child: const Text('Tải CSV')),
              ],
            ],
          ),
          if (_rows.isNotEmpty) ...[
            const SizedBox(height: 8),
            Semantics(
              liveRegion: true,
              child: Text('$finished/${_rows.length} đã có phản hồi'),
            ),
            LinearProgressIndicator(value: finished / _rows.length),
            if (_stop && !_running)
              const Text('Đã dừng. Có thể tiếp tục các URL đang chờ.'),
            if (finished > 0)
              Wrap(
                spacing: 8,
                children: [
                  for (final (filter, label) in const [
                    (_BatchFilter.all, 'Tất cả'),
                    (_BatchFilter.flagged, 'Có cảnh báo'),
                    (_BatchFilter.failed, 'Có lỗi'),
                  ])
                    ChoiceChip(
                      label: Text(label),
                      selected: _filter == filter,
                      onSelected: (_) => setState(() => _filter = filter),
                    ),
                ],
              ),
            for (final (i, row) in _rows.indexed)
              if (_show(row))
                ExpansionTile(
                  title: Text(
                    widget.private ? 'Liên kết ${i + 1}' : _hostname(row),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    row.running
                        ? 'Đang kiểm tra'
                        : row.prediction != null
                        ? verdictTitle(row.prediction!)
                        : row.error != null
                        ? RiskLevel.inconclusive.title
                        : 'Đang chờ',
                  ),
                  children: [
                    if (row.prediction case final prediction?)
                      ListTile(
                        title: Text(prediction.risk.level.action),
                        subtitle: Text(
                          [
                            ...prediction.risk.reasonLabels,
                            prediction.risk.inspectionNote,
                          ].join('\n'),
                        ),
                      ),
                    if (row.error case final error?)
                      ListTile(title: Text(error.message)),
                    if (row.prediction == null && row.error == null)
                      const ListTile(
                        title: Text(
                          'Kết quả sẽ xuất hiện khi Teacher phản hồi.',
                        ),
                      ),
                  ],
                ),
          ],
        ],
      ],
    );
  }
}

class CompareTool extends StatefulWidget {
  const CompareTool({
    super.key,
    required this.api,
    required this.ready,
    required this.private,
    this.seed,
    this.seedVersion = 0,
  });
  final PredictionApi api;
  final Future<bool?> Function() ready;
  final bool private;
  final (String, String)? seed;
  final int seedVersion;

  @override
  State<CompareTool> createState() => _CompareToolState();
}

class _CompareSide {
  final input = TextEditingController();
  Inspection? inspection;
  Prediction? prediction;
  String? inspectionFailure, predictionFailure;
  bool inspecting = false, predicting = false;
}

class _CompareToolState extends State<CompareTool> {
  final _left = _CompareSide(), _right = _CompareSide();
  var _request = RequestCancellation();
  String? _error;

  @override
  void initState() {
    super.initState();
    _fill();
  }

  @override
  void didUpdateWidget(CompareTool old) {
    super.didUpdateWidget(old);
    if (old.seedVersion != widget.seedVersion) {
      _invalidate();
      _fill();
    }
  }

  void _fill() {
    if (widget.seed case (final a, final b)) {
      _left.input.text = a;
      _right.input.text = b;
    }
  }

  void _invalidate([_CompareSide? changed]) {
    _request.cancel();
    _request = RequestCancellation();
    for (final side in [_left, _right]) {
      side.inspecting = false;
      side.predicting = false;
      if (changed == null || identical(side, changed)) {
        side.inspection = null;
        side.prediction = null;
        side.inspectionFailure = null;
        side.predictionFailure = null;
      }
    }
    _error = null;
  }

  @override
  void dispose() {
    _request.cancel();
    _left.input.dispose();
    _right.input.dispose();
    super.dispose();
  }

  bool _valid(_CompareSide side) => captureHost(side.input.text) != null;

  Future<void> _inspect() async {
    if (!_valid(_left) || !_valid(_right)) {
      setState(() => _error = 'Nhập hai URL web hợp lệ để đối chiếu.');
      return;
    }
    if (_left.inspecting || _right.inspecting) return;
    final request = _request;
    final pending = [
      _left,
      _right,
    ].where((side) => side.inspection == null).toList();
    if (pending.isEmpty) return;
    setState(() {
      _error = null;
      for (final side in pending) {
        side.inspecting = true;
        side.inspectionFailure = null;
      }
    });
    await Future.wait(
      pending.map((side) async {
        try {
          final data = await widget.api.inspect(
            side.input.text,
            cancellation: request,
          );
          if (mounted && !request.cancelled) {
            setState(() => side.inspection = data);
          }
        } on ApiFailure catch (error) {
          if (mounted && !request.cancelled) {
            setState(() => side.inspectionFailure = error.message);
          }
        } finally {
          if (mounted && !request.cancelled) {
            setState(() => side.inspecting = false);
          }
        }
      }),
    );
  }

  Future<void> _predict(_CompareSide side) async {
    if (!_valid(side) || side.predicting || side.prediction != null) return;
    final request = _request;
    final url = side.input.text;
    setState(() {
      side.predicting = true;
      side.predictionFailure = null;
    });
    try {
      if (widget.api.needsStartupCheck && await widget.ready() == null) {
        throw const ApiFailure('NETWORK_ERROR', 'Chưa kết nối được máy chủ.');
      }
      if (request.cancelled) return;
      final prediction = await widget.api.predict(url, cancellation: request);
      if (mounted && !request.cancelled) {
        setState(() => side.prediction = prediction);
      }
    } on ApiFailure catch (error) {
      if (mounted && !request.cancelled) {
        setState(() => side.predictionFailure = error.message);
      }
    } finally {
      if (mounted && !request.cancelled) {
        setState(() => side.predicting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final left = _left.inspection;
    final right = _right.inspection;
    final waiting = _left.inspecting || _right.inspecting;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('So sánh hai URL', level: 3),
        const SizedBox(height: 6),
        const Text(
          'Đọc tên miền đích và các phần khác nhau, sau đó chọn URL cần kiểm tra với Teacher.',
        ),
        const SizedBox(height: 14),
        _compareColumns(_input(_left, 'A'), _input(_right, 'B')),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
            key: const Key('compare-run'),
            onPressed: waiting ? null : _inspect,
            child: Text(waiting ? 'Đang đối chiếu…' : 'Đối chiếu cấu trúc'),
          ),
        ),
        if (_error case final message?) WorkspaceNotice(message, warning: true),
        if (left != null && right != null) ...[
          const SizedBox(height: 12),
          WorkspaceNotice(
            _left.input.text == _right.input.text
                ? 'Hai URL nhập vào giống hệt nhau.'
                : left.domain != null && left.domain == right.domain
                ? 'Hai URL có cùng domain đăng ký. Hãy đọc hostname và đường dẫn của mỗi bên.'
                : 'Hai URL có domain đăng ký khác nhau hoặc sử dụng địa chỉ IP.',
          ),
          const SizedBox(height: 8),
          for (final (title, a, b) in [
            ('Hostname', left.hostname, right.hostname),
            ('Domain đăng ký', left.domain ?? '—', right.domain ?? '—'),
            ('Tên miền con', left.subdomain, right.subdomain),
            (
              'Giao thức',
              left.anatomy?.scheme ?? '',
              right.anatomy?.scheme ?? '',
            ),
            (
              'Cổng',
              left.anatomy?.port?.toString() ?? '',
              right.anatomy?.port?.toString() ?? '',
            ),
            (
              'Đường dẫn',
              Uri.tryParse(urlForDisplay(_left.input.text))?.path ?? '',
              Uri.tryParse(urlForDisplay(_right.input.text))?.path ?? '',
            ),
            (
              'Unicode',
              left.anatomy?.unicodeHostname ?? '',
              right.anatomy?.unicodeHostname ?? '',
            ),
            (
              'Tham số URL',
              left.anatomy?.queryPresent == true ? 'Có · đã ẩn' : 'Không có',
              right.anatomy?.queryPresent == true ? 'Có · đã ẩn' : 'Không có',
            ),
            (
              'Site trên nền tảng chung',
              left.anatomy?.tenant ?? '',
              right.anatomy?.tenant ?? '',
            ),
          ])
            _difference(title, a, b),
        ],
        if (left != null ||
            right != null ||
            _left.inspectionFailure != null ||
            _right.inspectionFailure != null) ...[
          const SizedBox(height: 12),
          _compareColumns(_evidence(_left, 'A'), _evidence(_right, 'B')),
        ],
      ],
    );
  }

  Widget _input(_CompareSide side, String label) => TextField(
    key: ValueKey('compare-$label'),
    controller: side.input,
    keyboardType: TextInputType.url,
    obscureText: widget.private,
    enableSuggestions: false,
    autocorrect: false,
    onChanged: (_) => setState(() => _invalidate(side)),
    decoration: InputDecoration(labelText: 'URL $label'),
  );

  Widget _compareColumns(Widget a, Widget b) => LayoutBuilder(
    builder: (context, bounds) => bounds.maxWidth >= 700
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: a),
              const SizedBox(width: 12),
              Expanded(child: b),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [a, const SizedBox(height: 10), b],
          ),
  );

  Widget _difference(String title, String a, String b) {
    if (a.isEmpty && b.isEmpty) return const SizedBox.shrink();
    final different = a != b;
    final palette = GuardPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(9),
      color: different ? palette.infoSurface : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '$title · ${different ? 'Khác nhau' : 'Giống nhau'}',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          if (!widget.private)
            _compareColumns(
              Text('A  ${a.isEmpty ? '—' : a}'),
              Text('B  ${b.isEmpty ? '—' : b}'),
            ),
        ],
      ),
    );
  }

  Widget _evidence(_CompareSide side, String label) => WorkspaceCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle('URL $label', level: 4),
        if (side.inspectionFailure case final message?)
          WorkspaceNotice(message, warning: true),
        if (side.inspection != null || side.inspectionFailure != null) ...[
          if (side.prediction case final prediction?) ...[
            Text(verdictTitle(prediction)),
            if (!widget.private)
              Text(
                defangHost(
                  prediction.risk.hostname ??
                      side.inspection?.hostname ??
                      captureHost(side.input.text),
                ),
              ),
            if (prediction.risk.reasons.isNotEmpty)
              Text(prediction.risk.reasonLabels.first),
            Text(prediction.risk.level.action),
            Text(prediction.risk.inspectionNote),
            ExpansionTile(
              title: const Text('Chi tiết mô hình'),
              children: [
                Text(
                  '${prediction.model} · ${prediction.label} · ${scoreValue(prediction)}',
                ),
              ],
            ),
          ] else
            TextButton(
              onPressed: side.predicting ? null : () => _predict(side),
              child: Text(
                side.predicting
                    ? 'Đang kiểm tra…'
                    : 'Chạy Teacher cho URL $label',
              ),
            ),
          if (side.predictionFailure case final message?) ...[
            Text(RiskLevel.inconclusive.title),
            WorkspaceNotice(message, warning: true),
          ],
          if (side.inspection case final inspection?)
            BrandFindings(inspection: inspection, private: widget.private),
        ],
      ],
    ),
  );
}
