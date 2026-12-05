import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:phishguard_features/phishguard_features.dart';

import 'app_theme.dart';
import 'bootstrap.dart';
import 'brand_panel.dart';
import 'candidate_banner.dart';
import 'engine.dart';
import 'feature_info.dart';
import 'input_validation.dart';
import 'load_error_text.dart';
import 'parity_page.dart';
import 'qr_decoder.dart';
import 'qr_panel.dart';
import 'qr_picker.dart';
import 'result_card.dart';
import 'share_channel.dart';
import 'shared_url_extractor.dart';
import 'url_classifier.dart';
import 'xray_panel.dart';

/// URL mẫu: gồm cả trường hợp lỗi để thấy app không bịa nhãn.
const List<String> sampleUrls = [
  'https://www.vietcombank.com.vn/',
  'https://vietcombank.com.vn.example.com/login',
  'http://127.0.0.1/login',
  'https://example.com:99999/',
];

class _Banner {
  const _Banner(this.title, this.message, {required this.isError});

  final String title;
  final String message;
  final bool isError;
}

/// Màn hình chính. Student MLP KD int8 là engine mặc định mỗi lần mở app;
/// Teacher v2 là lựa chọn riêng để đối chiếu, không bao giờ là fallback ngầm.
class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.runtime,
    this.shareSource,
    this.qrPicker,
    this.qrDecode,
  });

  final AppRuntime runtime;

  /// Chọn ảnh QR; `null` dùng hộp chọn tệp hệ thống. Test truyền bản giả.
  final QrImagePicker? qrPicker;

  /// Giải mã ảnh QR; `null` dùng bản chạy trong isolate. Test truyền bản giả.
  final Future<QrDecodeResult> Function(Uint8List bytes)? qrDecode;

  /// Nguồn nội dung chia sẻ từ Android; `null` nếu không dùng (ví dụ trong test).
  final ShareSource? shareSource;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final TextEditingController _controller = TextEditingController();

  AnalysisEngine _engine = AnalysisEngine.student;
  ClassificationOutcome? _outcome;
  FeatureResult? _features;
  FeatureResult? _brandFor;
  UrlInspection? _brand;
  bool _brandFailed = false;
  InputIssue? _xrayIssue;
  String _submitted = '';
  String _lastText = '';
  _Banner? _banner;
  int _lastShareSequence = 0;
  void Function()? _cancelShareListener;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onTextChanged);
    final source = widget.shareSource;
    if (source != null) {
      _cancelShareListener = source.listen(_pullShared);
      _pullShared();
    }
  }

  @override
  void dispose() {
    _cancelShareListener?.call();
    _controller.removeListener(_onTextChanged);
    _controller.dispose();
    super.dispose();
  }

  /// Văn bản đổi -> kết quả, X-Ray và banner cũ không còn đúng với ô nhập.
  void _onTextChanged() {
    final text = _controller.text;
    if (text == _lastText) return;
    _lastText = text;
    if (_outcome == null &&
        _features == null &&
        _xrayIssue == null &&
        _banner == null) {
      return;
    }
    setState(() {
      _outcome = null;
      _features = null;
      _xrayIssue = null;
      _banner = null;
    });
  }

  bool get _canAnalyze => widget.runtime.isAvailable(_engine);

  void _selectEngine(AnalysisEngine engine) {
    if (engine == _engine) return;
    setState(() {
      _engine = engine;
      _outcome = null;
    });
  }

  FeatureResult? _extract(String text) {
    final extractor = widget.runtime.extractor;
    if (extractor == null) return null;
    try {
      return extractor.extract(text);
    } on Object {
      return null;
    }
  }

  void _analyze() {
    FocusScope.of(context).unfocus();
    final classifier = widget.runtime.classifierFor(_engine);
    if (classifier == null) return;
    final text = _controller.text;
    ClassificationOutcome outcome;
    try {
      outcome = classifier.classify(text);
    } on Object catch (error) {
      outcome = InferenceFailure(error.runtimeType.toString());
    }
    setState(() {
      _submitted = text;
      _outcome = outcome;
      _xrayIssue = null;
      _features = outcome is InvalidInput ? null : _extract(text);
    });
  }

  /// X-Ray độc lập với engine: chỉ chạy extractor, không phân loại.
  void _showXRay() {
    FocusScope.of(context).unfocus();
    final text = _controller.text;
    final issue = validateUrlInput(text);
    setState(() {
      _submitted = text;
      if (issue != null) {
        _features = null;
        _xrayIssue = issue;
      } else {
        _xrayIssue = null;
        _features = _extract(text);
      }
    });
  }

  /// Người dùng đã xem trước và xác nhận một URL đọc từ QR: điền vào ô nhập rồi phân tích bằng
  /// engine đang chọn. Không bao giờ được gọi trước khi người dùng xác nhận.
  void _confirmQrUrl(String url) {
    _controller.text = url;
    if (_canAnalyze) _analyze();
  }

  /// Kết quả Brand Detector cho đúng [features] đang hiển thị (tính một lần cho mỗi lần phân tích).
  /// Chỉ dùng brand reference và parser đã có, tách biệt với kết quả của engine.
  UrlInspection? _brandInspection(FeatureResult? features) {
    if (features == null) return null;
    if (!identical(_brandFor, features)) {
      _brandFor = features;
      _brand = null;
      _brandFailed = false;
      final extractor = widget.runtime.extractor;
      if (extractor != null && features.parsed.isValid) {
        try {
          _brand = inspectParsedUrl(features.parsed, extractor.reference);
        } catch (_) {
          _brandFailed = true;
        }
      }
    }
    return _brand;
  }

  void _useSample(String url) {
    _controller.text = url;
    if (_canAnalyze) {
      _analyze();
    } else {
      _showXRay();
    }
  }

  // ---- Share Intent -------------------------------------------------------

  Future<void> _pullShared() async {
    final source = widget.shareSource;
    if (source == null) return;
    final payload = await source.takePending();
    if (!mounted || payload == null) return;
    if (payload.sequence <= _lastShareSequence) return;
    _lastShareSequence = payload.sequence;
    await _handleSharedText(payload.text);
  }

  Future<void> _handleSharedText(String text) async {
    final extraction = extractHttpUrls(text);
    if (extraction.urls.isEmpty) {
      setState(() {
        _banner = _Banner(
          'Không tìm thấy URL http(s) trong nội dung chia sẻ',
          _noUrlDetail(extraction),
          isError: true,
        );
      });
      return;
    }
    final String? chosen;
    if (extraction.urls.length == 1) {
      chosen = extraction.urls.first;
    } else {
      chosen = await _chooseUrl(extraction.urls);
    }
    if (!mounted) return;
    if (chosen == null) {
      setState(() {
        _banner = const _Banner(
          'Chưa chọn URL',
          'Bạn đã đóng danh sách. Ô nhập không bị thay đổi.',
          isError: true,
        );
      });
      return;
    }
    _applySharedUrl(chosen, extraction);
  }

  Future<String?> _chooseUrl(List<String> urls) {
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        key: const Key('shared_url_chooser'),
        backgroundColor: PgColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: PgColors.line),
        ),
        titleTextStyle: const TextStyle(
          color: PgColors.ink,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
        title: const Text('Chọn URL để đưa vào ô nhập'),
        children: [
          for (var i = 0; i < urls.length; i++)
            SimpleDialogOption(
              key: Key('shared_url_option_$i'),
              onPressed: () => Navigator.of(dialogContext).pop(urls[i]),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    urls[i],
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: PgColors.ink,
                      fontSize: 14,
                      height: 1.4,
                    ),
                  ),
                  if (_parseProblem(urls[i]) case final problem?)
                    Text(
                      'Không hợp lệ: $problem',
                      key: Key('shared_url_problem_$i'),
                      style: const TextStyle(
                        color: PgColors.warning,
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Lý do parser E2 không phân tích được [url]; `null` nếu phân tích được hoặc
  /// extractor không khả dụng. Chỉ dùng để chú thích, không chặn việc chọn.
  String? _parseProblem(String url) {
    final features = _extract(url);
    if (features == null || features.parsed.isValid) return null;
    return describeError(features.errorReason);
  }

  /// Chỉ điền URL vào ô nhập; không tự phân tích. Người dùng xác nhận bằng cách
  /// bấm "Phân tích URL".
  void _applySharedUrl(String url, SharedUrlExtraction extraction) {
    final replaced =
        _controller.text.trim().isNotEmpty && _controller.text != url;
    _controller.text = url;
    _controller.selection = TextSelection.collapsed(offset: url.length);
    setState(() {
      _banner = _Banner(
        'Đã nhận URL từ chia sẻ',
        _sharedDetail(
          extraction,
          replaced: replaced,
          problem: _parseProblem(url),
        ),
        isError: false,
      );
    });
  }

  String _skippedNote(SharedUrlExtraction extraction) {
    final parts = <String>[
      if (extraction.tooLongCount > 0)
        'Đã bỏ qua ${extraction.tooLongCount} URL dài hơn $maxSharedUrlCodePoints ký tự.',
      if (extraction.unsupportedSchemeCount > 0)
        'Đã bỏ qua ${extraction.unsupportedSchemeCount} liên kết không phải http(s).',
      if (extraction.malformedCount > 0)
        'Đã bỏ qua ${extraction.malformedCount} URL sai định dạng.',
    ];
    return parts.join(' ');
  }

  String _sharedDetail(
    SharedUrlExtraction extraction, {
    required bool replaced,
    String? problem,
  }) {
    final parts = <String>[
      'Kiểm tra URL trong ô nhập rồi bấm "Phân tích URL". Ứng dụng không tự phân tích.',
      if (replaced) 'Nội dung cũ trong ô đã được thay thế.',
      if (problem != null) 'Lưu ý: URL này không hợp lệ ($problem)',
      _skippedNote(extraction),
    ];
    return parts.where((part) => part.isNotEmpty).join(' ');
  }

  String _noUrlDetail(SharedUrlExtraction extraction) {
    final parts = <String>[
      'Chỉ nhận URL bắt đầu bằng http:// hoặc https://. Tên miền trần không được tự động coi là URL.',
      _skippedNote(extraction),
    ];
    return parts.where((part) => part.isNotEmpty).join(' ');
  }

  // ---- Giao diện ----------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final outcome = _outcome;
    final features = _features;
    final xrayIssue = _xrayIssue;
    final banner = _banner;
    final extractor = widget.runtime.extractor;
    final canXRay = extractor != null;
    final brand = _brandInspection(features);
    final brandStatus = extractor == null
        ? BrandPanelStatus.unavailable
        : features == null
            ? BrandPanelStatus.idle
            : !features.parsed.isValid
                ? BrandPanelStatus.invalidUrl
                : _brandFailed || brand == null
                    ? BrandPanelStatus.error
                    : BrandPanelStatus.ready;
    return DecoratedBox(
      decoration: pgBackdrop,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: pgAppBar(
          title: const PgBrandMark(),
          actions: [
            if (extractor != null)
              IconButton(
                key: const Key('parity_button'),
                tooltip: 'Kiểm tra parity E2 (không phải dự đoán)',
                icon: const Icon(Icons.fact_check_outlined),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ParityPage(extractor: extractor),
                  ),
                ),
              ),
          ],
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (banner != null)
                      CandidateBanner(
                        key: const Key('candidate_banner'),
                        title: banner.title,
                        message: banner.message,
                        isError: banner.isError,
                        onDismiss: () => setState(() => _banner = null),
                      ),
                    const _Hero(),
                    _inputCard(canXRay),
                    const SizedBox(height: 12),
                    QrPanel(
                      engineLabel: _engine.label,
                      canAnalyze: _canAnalyze,
                      onConfirmUrl: _confirmQrUrl,
                      picker: widget.qrPicker ?? const FileSelectorQrImagePicker(),
                      decode: widget.qrDecode ?? decodeQrInIsolate,
                    ),
                    const SizedBox(height: 16),
                    if (outcome != null) ...[
                      EngineResultView(
                        engine: _engine,
                        outcome: outcome,
                        parserReason: features?.errorReason,
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (xrayIssue != null) ...[
                      PgPanel(
                        key: const Key('xray_issue'),
                        color: PgColors.dangerSurface,
                        borderColor: PgColors.dangerBorder,
                        radius: 14,
                        padding: const EdgeInsets.all(18),
                        child: Row(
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
                                describeInputIssue(xrayIssue),
                                style: const TextStyle(
                                  color: PgColors.ink,
                                  fontSize: 14,
                                  height: 1.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (features != null) ...[
                      XRayPanel(result: features, submittedUrl: _submitted),
                      const SizedBox(height: 16),
                    ],
                    if (!canXRay)
                      const Padding(
                        key: Key('xray_unavailable'),
                        padding: EdgeInsets.only(bottom: 16),
                        child: Text(
                          'URL X-Ray không khả dụng: extractor E2 chưa nạp được.',
                          style: TextStyle(
                            color: PgColors.warning,
                            fontSize: 13,
                            height: 1.5,
                          ),
                        ),
                      ),
                    BrandPanel(status: brandStatus, inspection: brand),
                    const SizedBox(height: 20),
                    _Footer(runtime: widget.runtime),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Thẻ "Quét đường dẫn": ô nhập, hành động chính, chọn engine và URL mẫu.
  /// Nút Phân tích và X-Ray nằm ngay dưới ô nhập để luôn trong tầm một tay.
  Widget _inputCard(bool canXRay) {
    return PgPanel(
      radius: 22,
      padding: const EdgeInsets.all(18),
      shadow: true,
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [PgColors.glassTop, PgColors.surface],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              PgIconTile(icon: Icons.link_rounded),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Quét đường dẫn',
                  style: TextStyle(
                    color: PgColors.ink,
                    fontWeight: FontWeight.w700,
                    fontSize: 22,
                    height: 1.25,
                    letterSpacing: -.4,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          TextField(
            key: const Key('url_field'),
            controller: _controller,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.done,
            autocorrect: false,
            minLines: 1,
            maxLines: 4,
            style: const TextStyle(color: PgColors.ink, fontSize: 16),
            cursorColor: PgColors.teal,
            decoration: pgInputDecoration(
              labelText: 'URL cần kiểm tra',
              hintText: 'https://example.com',
            ),
            onSubmitted: (_) {
              if (_canAnalyze) {
                _analyze();
              } else {
                _showXRay();
              }
            },
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('analyze_button'),
            onPressed: _canAnalyze ? _analyze : null,
            style: pgPrimaryButtonStyle(),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text('Phân tích URL', textAlign: TextAlign.center),
                ),
                SizedBox(width: 10),
                Icon(Icons.arrow_forward_rounded, size: 18),
              ],
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const Key('xray_button'),
            onPressed: canXRay ? _showXRay : null,
            style: pgSecondaryButtonStyle(),
            icon: const Icon(Icons.travel_explore_rounded, size: 20),
            label: const Text('Xem X-Ray'),
          ),
          const Divider(color: PgColors.line, height: 32),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final engine in AnalysisEngine.values)
                ChoiceChip(
                  key: Key('engine_${engine.name}'),
                  label: Text(engine.label),
                  selected: _engine == engine,
                  onSelected: (_) => _selectEngine(engine),
                  backgroundColor: PgColors.navy,
                  selectedColor: PgColors.benignSurface,
                  checkmarkColor: PgColors.teal,
                  shape: const StadiumBorder(),
                  side: BorderSide(
                    color: _engine == engine
                        ? PgColors.tealBorder
                        : PgColors.line,
                  ),
                  labelStyle: TextStyle(
                    color: _engine == engine ? PgColors.teal : PgColors.muted,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          _engineStatus(context),
          const Divider(color: PgColors.line, height: 32),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final u in sampleUrls)
                ActionChip(
                  label: Text(u, overflow: TextOverflow.ellipsis),
                  onPressed: () => _useSample(u),
                  backgroundColor: PgColors.navy,
                  shape: const StadiumBorder(),
                  side: const BorderSide(color: PgColors.line),
                  labelStyle:
                      const TextStyle(color: PgColors.muted, fontSize: 12),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// Trạng thái engine đang chọn: thông tin mô hình hoặc lỗi nạp rõ ràng.
  Widget _engineStatus(BuildContext context) {
    final runtime = widget.runtime;
    if (!runtime.isAvailable(_engine)) {
      return PgPanel(
        key: const Key('engine_error'),
        color: PgColors.dangerSurface,
        borderColor: PgColors.dangerBorder,
        radius: 14,
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 1),
              child: Icon(
                Icons.error_outline_rounded,
                color: PgColors.danger,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${_engine.label} không khả dụng',
                    style: const TextStyle(
                      color: PgColors.danger,
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    describeLoadError(runtime.loadErrorFor(_engine)),
                    style: const TextStyle(
                      color: PgColors.ink,
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Ứng dụng không tự chuyển sang engine khác. Hãy chọn engine khác nếu muốn.',
                    style: TextStyle(
                      color: PgColors.muted,
                      fontSize: 12,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    final detail = switch (_engine) {
      AnalysisEngine.student => runtime.studentInfo == null
          ? ''
          : ' · ${runtime.studentInfo!.modelVersion} · ngưỡng ${runtime.studentInfo!.threshold}',
      AnalysisEngine.teacher => runtime.teacherInfo == null
          ? ''
          : ' · ${runtime.teacherInfo!.modelVersion} · ngưỡng ${runtime.teacherInfo!.threshold}',
    };
    final isDefault = _engine == AnalysisEngine.student ? ' · mặc định' : '';
    return Text(
      'Đang dùng: ${_engine.label}$detail$isDefault',
      key: const Key('engine_status'),
      style: const TextStyle(color: PgColors.muted, fontSize: 12, height: 1.45),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({required this.runtime});

  final AppRuntime runtime;

  @override
  Widget build(BuildContext context) {
    final i = runtime.extractorInfo;
    final t = runtime.teacherInfo;
    final s = runtime.studentInfo;
    final extractorLine = 'Schema $featureSchemaVersion'
        '${i == null ? '' : ' · ${i.nBrands} brand · ref ${i.brandSha256.substring(0, 12)}… · ${i.pslRules} quy tắc PSL'}';
    final studentLine = s == null
        ? ''
        : '\nStudent ${s.modelVersion} · nạp ${s.timings.total.inMilliseconds} ms · '
            '${s.modelBytes + s.pslBytes} byte';
    final teacherLine = t == null
        ? ''
        : '\nTeacher ${t.modelVersion} · nạp ${t.timings.total.inMilliseconds} ms '
            '(đọc ${t.timings.read.inMilliseconds}, băm ${t.timings.hash.inMilliseconds}, '
            'parse ${t.timings.parse.inMilliseconds}, dựng ${t.timings.build.inMilliseconds}) · '
            '${t.svmBytes + t.modelBytes} byte JSON';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 2),
          child: Icon(Icons.lock_outline_rounded,
              size: 16, color: PgColors.teal),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            '$extractorLine$studentLine$teacherLine\nChỉ phân tích chuỗi URL, không truy cập website.',
            style: const TextStyle(
              color: PgColors.muted,
              fontSize: 12,
              height: 1.5,
            ),
          ),
        ),
      ],
    );
  }
}

/// Tiêu đề thương hiệu giống Web ("Kiểm tra link / trước khi mở."), thu gọn cho
/// màn hình điện thoại để ô nhập và nút hành động vẫn nằm gần đầu trang.
class _Hero extends StatelessWidget {
  const _Hero();

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.only(bottom: 16),
        child: Text.rich(
          TextSpan(
            text: 'Kiểm tra link\n',
            children: [
              TextSpan(
                text: 'trước khi mở.',
                style: TextStyle(color: PgColors.teal),
              ),
            ],
          ),
          style: TextStyle(
            color: PgColors.ink,
            fontSize: 28,
            height: 1.1,
            letterSpacing: -.9,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
}
