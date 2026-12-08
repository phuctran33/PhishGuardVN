import 'package:phishguard_features/url_input.dart';
import 'package:phishguard_features/risk_policy.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import 'api_client.dart';
import 'capture_dialog.dart';
import 'guard_theme.dart';
import 'qr_image.dart';
import 'scan_report.dart';
import 'scan_shield.dart';
import 'scan_tools.dart';
import 'similar_cases.dart';
import 'theme_preference.dart';
import 'url_xray.dart';
import 'workspace_help.dart';
import 'workspace_pages.dart' deferred as pages;
import 'workspace_widgets.dart';

void main() => runApp(
  PhishGuardApp(
    api: PredictionApi(
      useInspectionV3: true,
      baseUrl: const String.fromEnvironment(
        'API_BASE_URL',
        defaultValue: 'http://127.0.0.1:8000',
      ),
    ),
  ),
);

class PhishGuardApp extends StatefulWidget {
  const PhishGuardApp({super.key, required this.api, this.imagePicker});

  final PredictionApi api;
  final Future<Uint8List?> Function()? imagePicker;

  @override
  State<PhishGuardApp> createState() => _PhishGuardAppState();
}

class _PhishGuardAppState extends State<PhishGuardApp> {
  late ThemeMode _mode = ThemeMode.values.firstWhere(
    (mode) => mode.name == readThemePreference(),
    orElse: () => ThemeMode.system,
  );
  late final _light = GuardPalette.light.buildTheme();
  late final _dark = GuardPalette.dark.buildTheme();

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'PhishGuard VN — Kiểm tra URL',
    debugShowCheckedModeBanner: false,
    theme: _light,
    darkTheme: _dark,
    themeMode: _mode,
    themeAnimationDuration:
        MediaQuery.maybeOf(context)?.disableAnimations == true
        ? Duration.zero
        : const Duration(milliseconds: 180),
    home: UrlCheckPage(
      api: widget.api,
      imagePicker: widget.imagePicker,
      themeMode: _mode,
      onThemeChanged: (mode) {
        setState(() => _mode = mode);
        writeThemePreference(mode.name);
      },
    ),
  );
}

class UrlCheckPage extends StatefulWidget {
  const UrlCheckPage({
    super.key,
    required this.api,
    required this.themeMode,
    required this.onThemeChanged,
    this.imagePicker,
  });

  final PredictionApi api;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeChanged;
  final Future<Uint8List?> Function()? imagePicker;

  @override
  State<UrlCheckPage> createState() => _UrlCheckPageState();
}

enum _Destination { scan, directory, learn, chrome, research }

enum _InputPane { url, message, image, batch, compare }

enum _ResultPane { summary, brand, anatomy, similar, model }

enum _ViewSetting { privacy, presentation }

class _UrlCheckPageState extends State<UrlCheckPage> {
  static const _desktopBreakpoint = 880.0;
  final _form = GlobalKey<FormState>();
  final _feedback = GlobalKey();
  final _inspectionFeedback = GlobalKey();
  final _similarFeedback = GlobalKey();
  final _modelFeedback = GlobalKey();
  final _url = TextEditingController();
  final _urlFocus = FocusNode();
  late final SemanticsHandle _semantics;
  Prediction? _prediction;
  ApiFailure? _failure;
  int? _predictionRequestRevision;
  bool? _ready;
  bool _healthChecked = false;
  bool _warmingUp = false;
  int _healthRevision = 0;
  Future<bool?>? _healthRequest;
  int _revision = 0;
  int _urlInteractions = 0;
  String _inputText = '';
  Inspection? _inspection;
  ApiFailure? _inspectionFailure;
  int? _inspectionRequestRevision;
  List<SimilarCase>? _similarCases;
  ApiFailure? _similarFailure;
  int? _similarRequestRevision;
  bool _qrBusy = false;
  String? _qrCandidate, _qrFailure;
  bool _pasting = false;
  String? _pasteMessage;
  final _history = <ScanSummary>[];
  ScanSummary? _summary;
  bool _sending = false, _dragging = false, _dialogOpen = false;
  bool _showInspection = true, _showSimilar = true;
  String? _dropMessage, _intakeMessage;
  final _scroll = ScrollController();
  final _destinations = {_Destination.scan};
  final _inputPanes = {_InputPane.url};
  Future<void>? _productPages;
  _Destination _destination = _Destination.scan;
  _InputPane _inputPane = _InputPane.url;
  _ResultPane _resultPane = _ResultPane.summary;
  bool _private = false, _presentation = false;
  bool _comprehensive = false, _includeCases = false, _runningAll = false;
  bool _batchBusy = false;
  String? _batchSeed;
  (String, String)? _compareSeed;
  int _batchSeedVersion = 0, _compareSeedVersion = 0;
  var _analysis = RequestCancellation();

  bool get _busy => _predictionRequestRevision != null;
  bool get _inspecting => _inspectionRequestRevision != null;

  @override
  void initState() {
    super.initState();
    _semantics = SemanticsBinding.instance.ensureSemantics();
    _url.addListener(_inputChanged);
    HardwareKeyboard.instance.addHandler(_shortcut);
    _health();
  }

  @override
  void dispose() {
    _semantics.dispose();
    HardwareKeyboard.instance.removeHandler(_shortcut);
    _url.removeListener(_inputChanged);
    _url.dispose();
    _urlFocus.dispose();
    _scroll.dispose();
    _analysis.cancel();
    widget.api.close();
    super.dispose();
  }

  void _inputChanged() {
    // Controller notifications also include selection/focus changes. Those do
    // not invalidate a response for the same URL.
    if (_url.text == _inputText) return;
    _inputText = _url.text;
    _revision++;
    _analysis.cancel();
    _analysis = RequestCancellation();
    setState(() {
      _prediction = null;
      _summary = null;
      _failure = null;
      _sending = false;
      _resultPane = _ResultPane.summary;
      _runningAll = false;
      _predictionRequestRevision = null;
      _inspection = null;
      _inspectionFailure = null;
      _inspectionRequestRevision = null;
      _similarCases = null;
      _similarFailure = null;
      _similarRequestRevision = null;
      _qrCandidate = null;
      _qrFailure = null;
      _pasteMessage = null;
      _dropMessage = null;
      _intakeMessage = null;
    });
  }

  void _setUrl(String value) {
    _url.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }

  Future<void> _paste() async {
    if (_pasting) return;
    final revision = _revision;
    // Release the current editor while the browser handles clipboard access.
    _urlFocus.unfocus();
    setState(() {
      _pasting = true;
      _pasteMessage = null;
    });
    String? value;
    String? message;
    try {
      value = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
      if (value == null || value.trim().isEmpty) {
        message = 'Bộ nhớ tạm chưa có văn bản.';
      }
    } on PlatformException {
      message = 'Hãy dán trực tiếp vào ô URL.';
    }
    if (!mounted) return;
    setState(() => _pasting = false);
    if (revision != _revision) return;
    if (message != null) {
      setState(() => _pasteMessage = message);
      _notify(message);
      return;
    }
    _setUrl(value!);
    _urlFocus.requestFocus();
    _notify('Đã dán URL.');
  }

  bool _shortcut(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.slash ||
        _dialogOpen ||
        ModalRoute.of(context)?.isCurrent != true) {
      return false;
    }
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isMetaPressed ||
        keyboard.isAltPressed ||
        keyboard.isShiftPressed ||
        _urlFocus.hasFocus ||
        FocusManager.instance.primaryFocus?.context
                ?.findAncestorWidgetOfExactType<EditableText>() !=
            null) {
      return false;
    }
    _urlInteractions++;
    _selectInput(_InputPane.url);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _urlFocus.requestFocus();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
    return true;
  }

  void _notify(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.removeCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        width: MediaQuery.sizeOf(context).width >= 640 ? 465 : null,
        duration: const Duration(seconds: 3),
        showCloseIcon: true,
      ),
      snackBarAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : null,
    );
  }

  String? _validateInput() {
    if (!_form.currentState!.validate()) {
      _editUrl();
      return null;
    }
    _urlFocus.unfocus();
    return _url.text;
  }

  void _editUrl() {
    final revision = _revision;
    _urlFocus.unfocus();
    _url.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _url.text.length,
    );
    // Restore the editor after Flutter Web finishes the button's DOM focus event.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && revision == _revision) _urlFocus.requestFocus();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<T?> _modal<T>(WidgetBuilder builder) async {
    if (_dialogOpen) return null;
    setState(() {
      _dialogOpen = true;
      _dragging = false;
    });
    try {
      return await showWorkspaceDialog<T>(context: context, builder: builder);
    } finally {
      if (mounted) setState(() => _dialogOpen = false);
    }
  }

  Future<void> _capture(
    CaptureKind kind, {
    String? initialMessage,
    Future<Uint8List?> Function()? initialImage,
  }) async {
    final revision = _revision;
    final selection = await _modal<CaptureSelection>(
      (_) => CaptureDialog(
        kind: kind,
        imagePicker: widget.imagePicker ?? chooseQrImage,
        initialMessage: initialMessage,
        private: _private,
        initialImage: initialImage,
      ),
    );
    if (!mounted || selection == null || revision != _revision) return;
    _receiveUrl(selection.url, 'Đã dùng URL từ ${selection.source}.');
  }

  void _receiveUrl(String url, String message) {
    _selectInput(_InputPane.url);
    _setUrl(url);
    setState(() {
      _qrCandidate = null;
      _intakeMessage = '$message Chọn Kiểm tra URL để phân tích.';
    });
    _editUrl();
    _notify(message);
  }

  Future<Uint8List> _exampleImage(String asset) async {
    final data = await rootBundle.load(asset);
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  Future<void> _examples() async {
    final example = await _modal<ScanExample>((_) => const ExamplesDialog());
    if (!mounted || example == null) return;
    _notify('Đã chọn ca mẫu.');
    switch (example.kind) {
      case ExampleKind.url:
        _receiveUrl(example.value, 'Đã điền URL mẫu.');
      case ExampleKind.message:
        await _capture(CaptureKind.message, initialMessage: example.value);
      case ExampleKind.qr:
        _selectInput(_InputPane.url);
        await _pickQr(() => _exampleImage(example.value));
      case ExampleKind.batch:
        _seedBatch(example.value.split('\n'));
      case ExampleKind.compare:
        final values = example.value.split('\n');
        setState(() {
          _compareSeed = (values.first, values.last);
          _compareSeedVersion++;
        });
        _selectInput(_InputPane.compare);
      case ExampleKind.image:
        await _capture(
          CaptureKind.image,
          initialImage: () => _exampleImage(example.value),
        );
    }
  }

  Future<void> _pickQr([Future<Uint8List?> Function()? picker]) async {
    if (_qrBusy) return;
    final revision = _revision;
    setState(() {
      _qrBusy = true;
      _qrFailure = null;
      _qrCandidate = null;
    });
    try {
      final bytes = await (picker ?? widget.imagePicker ?? chooseQrImage)();
      if (bytes == null) return;
      final candidate = await compute(decodeQrImage, bytes);
      if (mounted && revision == _revision) {
        setState(() => _qrCandidate = candidate);
        _notify('Đã đọc ảnh QR. Hãy kiểm tra URL trích xuất.');
      }
    } on QrFailure catch (e) {
      if (mounted && revision == _revision) {
        setState(() => _qrFailure = e.message);
      }
    } catch (_) {
      if (mounted && revision == _revision) {
        setState(
          () => _qrFailure = 'Không thể chọn hoặc đọc ảnh. Hãy chọn ảnh khác.',
        );
      }
    } finally {
      if (mounted) setState(() => _qrBusy = false);
    }
  }

  void _drop(DropDoneDetails details) {
    setState(() => _dragging = false);
    if (_dialogOpen) return;
    if (details.files.length != 1) {
      const message = 'Hãy thả một ảnh PNG, JPEG hoặc WebP mỗi lần.';
      setState(() => _dropMessage = message);
      _notify(message);
      return;
    }
    setState(() => _dropMessage = null);
    _capture(
      CaptureKind.image,
      initialImage: () => readImageFile(details.files.single),
    );
  }

  Future<void> _inspect({bool open = true}) async {
    if (_inspecting) return;
    final url = _validateInput();
    if (url == null) return;
    final revision = _revision;
    final interaction = _urlInteractions;
    setState(() {
      _inspectionRequestRevision = revision;
      _inspection = null;
      _inspectionFailure = null;
      _showInspection = true;
      if (open && _resultPane != _ResultPane.anatomy) {
        _resultPane = _ResultPane.brand;
      }
    });
    try {
      final result = await widget.api.inspect(url, cancellation: _analysis);
      if (mounted && revision == _revision) {
        setState(() => _inspection = result);
      }
    } on ApiFailure catch (e) {
      if (mounted && revision == _revision) {
        setState(() => _inspectionFailure = e);
      }
    } finally {
      if (mounted && revision == _revision) {
        setState(() => _inspectionRequestRevision = null);
        if (open) {
          _reveal(_inspectionFeedback, revision, interaction: interaction);
        }
      }
    }
  }

  Future<void> _findSimilar({bool open = true}) async {
    if (_similarRequestRevision != null) return;
    final url = _validateInput();
    if (url == null) return;
    final revision = _revision;
    final interaction = _urlInteractions;
    setState(() {
      _similarRequestRevision = revision;
      _similarCases = null;
      _similarFailure = null;
      _showSimilar = true;
      if (open) _resultPane = _ResultPane.similar;
    });
    try {
      final cases = await widget.api.similarCases(url, cancellation: _analysis);
      if (mounted && revision == _revision) {
        setState(() => _similarCases = cases);
      }
    } on ApiFailure catch (e) {
      if (mounted && revision == _revision) {
        setState(() => _similarFailure = e);
      }
    } finally {
      if (mounted && revision == _revision) {
        setState(() => _similarRequestRevision = null);
        if (open) _reveal(_similarFeedback, revision, interaction: interaction);
      }
    }
  }

  Future<bool?> _health() => _healthRequest ??= _checkHealth().whenComplete(() {
    _healthRequest = null;
  });

  Future<bool?> _checkHealth() async {
    final revision = ++_healthRevision;
    bool? ready;
    try {
      ready = await widget.api.health(
        onStarting: () {
          if (mounted && revision == _healthRevision) {
            setState(() => _warmingUp = true);
          }
        },
      );
    } on ApiFailure {
      ready = null;
    }
    if (mounted && revision == _healthRevision) {
      final recovered = ready == true && _healthChecked && _ready == null;
      setState(() {
        _ready = ready;
        _healthChecked = true;
        _warmingUp = false;
      });
      if (recovered) _notify('Đã khôi phục kết nối.');
    }
    return ready;
  }

  Future<void> _submit() async {
    if (_busy) return;
    final url = _validateInput();
    if (url == null) return;
    final revision = _revision;
    final interaction = _urlInteractions;
    setState(() {
      _predictionRequestRevision = revision;
      _prediction = null;
      _summary = null;
      _failure = null;
      _sending = false;
      _resultPane = _ResultPane.summary;
    });
    try {
      if (widget.api.needsStartupCheck) {
        final ready = await _health();
        if (!mounted || revision != _revision) return;
        if (ready == null) {
          throw const ApiFailure(
            'BACKEND_UNREACHABLE',
            'Chưa kết nối được máy chủ. Vui lòng thử lại.',
          );
        }
      }
      setState(() => _sending = true);
      final result = await widget.api.predict(url, cancellation: _analysis);
      if (mounted && revision == _revision) {
        final recovered = _healthChecked && _ready == null;
        _healthRevision++;
        setState(() {
          _prediction = result;
          final record = ScanSummary(url, result);
          _summary = record;
          _history.insert(0, record);
          if (_history.length > 10) _history.removeLast();
          _ready = true;
          _healthChecked = true;
          _warmingUp = false;
        });
        if (recovered) _notify('Đã khôi phục kết nối.');
      }
    } on ApiFailure catch (e) {
      if (mounted && revision == _revision) {
        setState(() => _failure = e);
        if (!_inputFailure(e) && e.code != 'BACKEND_UNREACHABLE') _health();
      }
    } finally {
      if (mounted && revision == _revision) {
        setState(() {
          _predictionRequestRevision = null;
          _sending = false;
        });
        _reveal(_feedback, revision, interaction: interaction);
      }
    }
  }

  bool _inputFailure(ApiFailure failure) =>
      failure.code == 'INVALID_URL' || failure.code == 'INVALID_REQUEST';

  void _reveal(GlobalKey section, int revision, {int? interaction}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = section.currentContext;
      if (!mounted ||
          revision != _revision ||
          target == null ||
          (interaction != null && _urlInteractions != interaction) ||
          _dialogOpen ||
          _destination != _Destination.scan ||
          _inputPane != _InputPane.url) {
        return;
      }
      final box = target.findRenderObject();
      if (box is! RenderBox || !box.hasSize) return;
      final viewport = MediaQuery.of(context);
      final top = box.localToGlobal(Offset.zero).dy;
      final bottom =
          viewport.size.height -
          viewport.padding.bottom -
          viewport.viewInsets.bottom;
      if (top >= viewport.padding.top && top + box.size.height <= bottom) {
        return;
      }
      _urlFocus.unfocus();
      Scrollable.ensureVisible(
        target,
        duration: viewport.disableAnimations
            ? Duration.zero
            : const Duration(milliseconds: 220),
        alignment: .08,
        curve: Curves.easeOut,
      );
    });
  }

  void _help([HelpTopic? topic]) =>
      _modal<void>((_) => HelpDialog(topic: topic));

  Future<void> _openHistory() async {
    if (_private) {
      _notify('Lịch sử đang được che trong chế độ riêng tư.');
      return;
    }
    final revision = _revision;
    final repeatable = _summary;
    final repeat = await _modal<bool>(
      (_) => HistoryDialog(
        records: _history,
        onRemove: _history.remove,
        onClear: _history.clear,
        onCopy: _copy,
        repeatable: repeatable,
      ),
    );
    if (mounted &&
        repeat == true &&
        revision == _revision &&
        identical(_summary, repeatable)) {
      await _submit();
    }
  }

  Future<bool> _copy(String value) async {
    try {
      await Clipboard.setData(ClipboardData(text: value))
          .timeout(const Duration(seconds: 5));
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _copyReport() async {
    final summary = _summary;
    if (summary == null) return;
    await _modal<void>(
      (_) => ReportPreview(
        summary: summary,
        inspection: _inspection,
        cases: _similarCases,
        private: _private,
      ),
    );
  }

  void _selectDestination(_Destination value) {
    if (_destination == value) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _destination = value;
      _destinations.add(value);
      if (value != _Destination.scan) _productPages ??= pages.loadLibrary();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _selectInput(_InputPane pane) {
    _selectDestination(_Destination.scan);
    if (_inputPane == pane) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _inputPane = pane;
      _inputPanes.add(pane);
    });
  }

  void _seedBatch(List<String> urls) {
    if (_batchBusy) {
      _notify(
        'Danh sách đang chạy. Hãy chờ hoàn tất hoặc dừng các URL còn lại.',
      );
      return;
    }
    setState(() {
      _batchSeed = urls.join('\n');
      _batchSeedVersion++;
    });
    _selectInput(_InputPane.batch);
    _notify('Đã đưa các URL vào danh sách chờ xác nhận.');
  }

  void _useCapture(CaptureSelection choice) =>
      _receiveUrl(choice.url, 'Đã dùng URL từ ${choice.source}.');

  Future<void> _startScan() async {
    if (_busy || _runningAll) return;
    if (!_comprehensive) {
      await _submit();
      return;
    }
    if (_validateInput() == null) return;
    final revision = _revision;
    final request = _analysis;
    final includeCases = _includeCases;
    setState(() => _runningAll = true);
    Future<void> supplements() async {
      if (widget.api.needsStartupCheck && await _health() == null) return;
      if (request.cancelled || !mounted) return;
      if (_inspection == null) await _inspect(open: false);
      if (!request.cancelled &&
          mounted &&
          includeCases &&
          _similarCases == null) {
        await _findSimilar(open: false);
      }
    }

    try {
      await Future.wait([_submit(), supplements()]);
    } finally {
      if (mounted && revision == _revision) setState(() => _runningAll = false);
    }
  }

  void _stopScan() {
    _analysis.cancel();
    _analysis = RequestCancellation();
    _revision++;
    setState(() {
      _runningAll = false;
      _sending = false;
      _predictionRequestRevision = null;
      _inspectionRequestRevision = null;
      _similarRequestRevision = null;
    });
    _notify('Đã dừng các tác vụ đang chờ.');
  }

  ScanPhase get _phase {
    if (_sending) return ScanPhase.scanning;
    if (_warmingUp && (_busy || _failure == null)) return ScanPhase.waking;
    if (_busy || !_healthChecked) return ScanPhase.connecting;
    if (_prediction case final prediction?) {
      return switch (prediction.risk.level) {
        RiskLevel.high => ScanPhase.phishing,
        RiskLevel.caution || RiskLevel.inconclusive => ScanPhase.error,
        RiskLevel.noClearSignal => ScanPhase.benign,
      };
    }
    if (_failure != null || _ready == null) return ScanPhase.error;
    return _ready == true ? ScanPhase.ready : ScanPhase.idle;
  }

  @override
  Widget build(BuildContext context) {
    final palette = GuardPalette.of(context);
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          controller: _scroll,
          child: FocusTraversalGroup(
            child: Column(
              children: [
                _header(palette),
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1136),
                    child: LayoutBuilder(
                      builder: (context, bounds) {
                        final desktop = bounds.maxWidth >= _desktopBreakpoint;
                        final gutter = bounds.maxWidth >= 600 ? 32.0 : 14.0;
                        final content = Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: WorkspaceTabs(
                                    key: const Key('product-navigation'),
                                    labels: const [
                                      'Kiểm tra',
                                      'Thương hiệu',
                                      'Khám phá',
                                      'Tiện ích Chrome',
                                      'Về dự án',
                                    ],
                                    index: _destination.index,
                                    onSelect: (index) => _selectDestination(
                                      _Destination.values[index],
                                    ),
                                  ),
                                ),
                                _viewMenu(),
                              ],
                            ),
                            const SizedBox(height: 19),
                            if (_private || _presentation) ...[
                              WorkspaceNotice(
                                _private
                                    ? 'Chế độ riêng tư đang che dữ liệu trên màn hình. URL vẫn được gửi tới API khi bạn xác nhận.'
                                    : 'Chế độ trình chiếu đang dùng chữ lớn và bố cục gọn.',
                              ),
                              const SizedBox(height: 13),
                            ],
                            for (final page in _destinations)
                              Offstage(
                                key: ValueKey(page),
                                offstage: page != _destination,
                                child: ExcludeFocus(
                                  excluding: page != _destination,
                                  child: TickerMode(
                                    enabled: page == _destination,
                                    child: _destinationView(
                                      page,
                                      desktop,
                                      palette,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        );
                        return Padding(
                          padding: EdgeInsets.fromLTRB(gutter, 2, gutter, 24),
                          child: _presentation
                              ? MediaQuery(
                                  data: MediaQuery.of(context).copyWith(
                                    textScaler: TextScaler.linear(
                                      MediaQuery.textScalerOf(context)
                                              .scale(1) *
                                          1.17,
                                    ),
                                  ),
                                  child: content,
                                )
                              : content,
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _viewMenu() => PopupMenuButton<_ViewSetting>(
    tooltip: 'Chế độ hiển thị',
    icon: Icon(_private ? Icons.visibility_off_outlined : Icons.tune_rounded),
    onSelected: (setting) {
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() {
        switch (setting) {
          case _ViewSetting.privacy:
            _private = !_private;
          case _ViewSetting.presentation:
            _presentation = !_presentation;
        }
      });
    },
    itemBuilder: (_) => [
      CheckedPopupMenuItem(
        value: _ViewSetting.privacy,
        checked: _private,
        child: const Text('Chế độ riêng tư'),
      ),
      CheckedPopupMenuItem(
        value: _ViewSetting.presentation,
        checked: _presentation,
        child: const Text('Chế độ trình chiếu'),
      ),
    ],
  );

  Widget _destinationView(
    _Destination page,
    bool desktop,
    GuardPalette palette,
  ) {
    if (page == _Destination.scan) return _scanWorkspace(desktop, palette);
    return FutureBuilder<void>(
      future: _productPages,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return WorkspaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const WorkspaceNotice(
                  'Chưa tải được trang. Kiểm tra kết nối và thử lại.',
                ),
                TextButton(
                  onPressed: () =>
                      setState(() => _productPages = pages.loadLibrary()),
                  child: const Text('Tải lại trang này'),
                ),
              ],
            ),
          );
        }
        if (snapshot.connectionState != ConnectionState.done) {
          return const WorkspaceNotice('Đang tải trang…');
        }
        return _productPage(page);
      },
    );
  }

  Widget _productPage(_Destination page) => switch (page) {
    _Destination.directory => pages.BrandDirectory(
      api: widget.api,
      onNotice: _notify,
      onInspect: (url) => _receiveUrl(url, 'Đã điền domain tham chiếu.'),
    ),
    _Destination.learn => pages.LearningHub(
      onNotice: _notify,
      openDemo: _examples,
      useImage: (bytes) {
        _selectDestination(_Destination.scan);
        _capture(CaptureKind.image, initialImage: () async => bytes);
      },
    ),
    _Destination.chrome => pages.ChromeGuide(onNotice: _notify),
    _Destination.research => pages.ResearchPage(),
    _Destination.scan => const SizedBox.shrink(),
  };

  Widget _scanWorkspace(bool desktop, GuardPalette palette) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _intro(desktop && !_presentation, palette),
      const SizedBox(height: 15),
      WorkspaceTabs(
        key: const Key('input-tabs'),
        labels: const ['URL', 'Tin nhắn', 'Ảnh & QR', 'Nhiều URL', 'So sánh'],
        index: _inputPane.index,
        onSelect: (value) => _selectInput(_InputPane.values[value]),
      ),
      const SizedBox(height: 10),
      for (final pane in _inputPanes)
        Offstage(
          key: ValueKey(pane),
          offstage: pane != _inputPane,
          child: ExcludeFocus(
            excluding: pane != _inputPane,
            child: TickerMode(
              enabled: pane == _inputPane,
              child: _inputView(pane, palette),
            ),
          ),
        ),
      if (_inputPane == _InputPane.url) ...[
        _predictionFeedback(palette),
        const SizedBox(height: 14),
        _tools(palette),
        const SizedBox(height: 22),
        _privacy(palette),
      ],
    ],
  );

  Widget _inputView(_InputPane pane, GuardPalette palette) {
    if (pane == _InputPane.url) return _scanForm(palette);
    return WorkspaceCard(
      child: switch (pane) {
        _InputPane.message => MessageCapture(
          onSelect: _useCapture,
          private: _private,
          onBatch: _seedBatch,
        ),
        _InputPane.image => ImageCapture(
          imagePicker: widget.imagePicker ?? chooseQrImage,
          active:
              _destination == _Destination.scan &&
              _inputPane == _InputPane.image &&
              !_dialogOpen,
          private: _private,
          onSelect: _useCapture,
        ),
        _InputPane.batch => BatchTool(
          api: widget.api,
          ready: _health,
          private: _private,
          onNotice: _notify,
          onRunning: (value) => _batchBusy = value,
          seed: _batchSeed,
          seedVersion: _batchSeedVersion,
        ),
        _InputPane.compare => CompareTool(
          api: widget.api,
          ready: _health,
          private: _private,
          seed: _compareSeed,
          seedVersion: _compareSeedVersion,
        ),
        _InputPane.url => const SizedBox.shrink(),
      },
    );
  }

  Widget _header(GuardPalette palette) => DecoratedBox(
    decoration: BoxDecoration(
      color: palette.surface,
      border: Border(bottom: BorderSide(color: palette.line)),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1072),
          child: LayoutBuilder(
            builder: (context, bounds) {
              final labeled =
                  bounds.maxWidth >= 650 &&
                  MediaQuery.textScalerOf(context).scale(14) < 21;
              return Row(
                children: [
                  const SizedBox.square(
                    dimension: 34,
                    child: ScanShield(compact: true),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'PhishGuard VN',
                      style: TextStyle(
                        fontFamily: guardHeadingFont,
                        fontWeight: FontWeight.w700,
                        color: palette.ink,
                        fontSize: 16,
                        letterSpacing: -.35,
                      ),
                    ),
                  ),
                  _themePicker(labeled),
                  if (labeled) ...[
                    TextButton.icon(
                      key: const Key('open-history'),
                      onPressed: _openHistory,
                      icon: const Icon(Icons.history_rounded, size: 19),
                      label: const Text('Lịch sử'),
                    ),
                    TextButton.icon(
                      key: const Key('open-help'),
                      onPressed: _help,
                      icon: const Icon(Icons.help_outline, size: 19),
                      label: const Text('Trợ giúp'),
                    ),
                  ] else ...[
                    IconButton(
                      key: const Key('open-history'),
                      tooltip: 'Lịch sử',
                      onPressed: _openHistory,
                      icon: const Icon(Icons.history_rounded),
                    ),
                    IconButton(
                      key: const Key('open-help'),
                      tooltip: 'Trợ giúp',
                      onPressed: _help,
                      icon: const Icon(Icons.help_outline),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    ),
  );

  Widget _themePicker(bool labeled) {
    final icon = switch (widget.themeMode) {
      ThemeMode.system => Icons.brightness_auto_outlined,
      ThemeMode.light => Icons.light_mode_outlined,
      ThemeMode.dark => Icons.dark_mode_outlined,
    };
    return PopupMenuButton<ThemeMode>(
      key: const Key('theme-menu'),
      tooltip: 'Đổi giao diện',
      constraints: const BoxConstraints(minWidth: 175, maxWidth: 240),
      padding: const EdgeInsets.all(12),
      onSelected: widget.onThemeChanged,
      itemBuilder: (_) => [
        for (final (mode, label) in const [
          (ThemeMode.system, 'Theo hệ thống'),
          (ThemeMode.light, 'Sáng'),
          (ThemeMode.dark, 'Tối'),
        ])
          CheckedPopupMenuItem(
            value: mode,
            checked: widget.themeMode == mode,
            child: Text(label),
          ),
      ],
      icon: labeled ? null : Icon(icon, size: 21),
      child: labeled
          ? SizedBox(
              height: 48,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 19),
                    const SizedBox(width: 7),
                    const Text('Giao diện'),
                    const Icon(Icons.expand_more, size: 17),
                  ],
                ),
              ),
            )
          : null,
    );
  }

  Widget _intro(bool desktop, GuardPalette palette) {
    final copy = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          headingLevel: 1,
          child: Text.rich(
            TextSpan(
              text: desktop ? 'Kiểm tra liên kết\n' : 'Kiểm tra liên kết ',
              children: [
                TextSpan(
                  text: 'trước khi mở.',
                  style: TextStyle(color: palette.primary),
                ),
              ],
            ),
            style: TextStyle(
              fontFamily: guardHeadingFont,
              color: palette.ink,
              fontSize: desktop ? 51 : 30,
              height: 1.17,
              fontWeight: FontWeight.w700,
              letterSpacing: desktop ? -1.8 : -.9,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Dán một URL để nhận diện dấu hiệu lừa đảo và xem tên miền đích.',
          style: TextStyle(
            color: palette.muted,
            fontSize: desktop ? 17 : 15,
            height: 1.5,
          ),
        ),
      ],
    );
    if (!desktop) return copy;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(child: copy),
        const SizedBox(width: 24),
        SizedBox(
          width: 344,
          height: 204,
          child: ScanShield(key: const Key('desktop-mascot'), phase: _phase),
        ),
      ],
    );
  }

  Widget _status(GuardPalette palette) {
    final (icon, text, color, surface) = switch (_phase) {
      ScanPhase.ready || ScanPhase.benign || ScanPhase.phishing => (
        Icons.cloud_done_outlined,
        'API sẵn sàng',
        palette.signal,
        palette.signalSurface,
      ),
      ScanPhase.connecting => (
        Icons.cloud_outlined,
        'Đang kết nối máy chủ…',
        palette.info,
        palette.infoSurface,
      ),
      ScanPhase.waking => (
        Icons.hourglass_empty,
        'Đang chờ máy chủ khởi động',
        palette.info,
        palette.infoSurface,
      ),
      ScanPhase.scanning => (
        Icons.radar_outlined,
        'Yêu cầu đã gửi tới Teacher',
        palette.info,
        palette.infoSurface,
      ),
      ScanPhase.error when _ready == true => (
        Icons.cloud_done_outlined,
        'API sẵn sàng',
        palette.signal,
        palette.signalSurface,
      ),
      ScanPhase.error => (
        Icons.cloud_off_outlined,
        'Chưa kết nối được API',
        palette.warning,
        palette.warningSurface,
      ),
      ScanPhase.idle => (
        Icons.cloud_outlined,
        'API chờ model',
        palette.warning,
        palette.warningSurface,
      ),
    };
    return Semantics(
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  text,
                  style: TextStyle(
                    color: color,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _scanForm(GuardPalette palette) => DropTarget(
    enable:
        !_dialogOpen &&
        _destination == _Destination.scan &&
        _inputPane == _InputPane.url,
    onDragEntered: (_) => setState(() => _dragging = true),
    onDragExited: (_) {
      if (_dragging) setState(() => _dragging = false);
    },
    onDragDone: _drop,
    child: WorkspaceCard(
      key: const Key('main-drop-target'),
      padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 14 : 24),
      background: _dragging ? palette.signalSurface : palette.surface,
      border: _dragging ? palette.primary : palette.line,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [const SectionTitle('Quét đường dẫn'), _status(palette)],
          ),
          SizedBox(height: MediaQuery.sizeOf(context).width < 600 ? 15 : 18),
          Form(
            key: _form,
            child: TextFormField(
              key: const Key('url-input'),
              controller: _url,
              focusNode: _urlFocus,
              keyboardType: TextInputType.url,
              obscureText: _private,
              autocorrect: false,
              onTap: () => _urlInteractions++,
              enableSuggestions: false,
              autofillHints: const [],
              autovalidateMode: AutovalidateMode.onUserInteractionIfError,
              textInputAction: TextInputAction.go,
              decoration: InputDecoration(
                labelText: 'URL cần kiểm tra',
                hintText: 'https://example.com',
                floatingLabelBehavior: FloatingLabelBehavior.always,
                suffixIcon: ValueListenableBuilder(
                  valueListenable: _url,
                  builder: (context, value, _) => value.text.isEmpty
                      ? const SizedBox.shrink()
                      : IconButton(
                          key: const Key('clear-url'),
                          tooltip: 'Xóa URL',
                          onPressed: () {
                            _url.clear();
                            _urlFocus.requestFocus();
                          },
                          icon: const Icon(Icons.close_rounded, size: 20),
                        ),
                ),
              ),
              style: const TextStyle(fontSize: 16),
              validator: (text) {
                final issue = checkUrlInput(text ?? '').error;
                return issue == null ? null : describeUrlInputError(issue);
              },
              onFieldSubmitted: (_) => _startScan(),
            ),
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (_, bounds) {
              final scan = _scanButton(palette);
              final paste = OutlinedButton.icon(
                key: const Key('paste-url'),
                onPressed: _pasting ? null : _paste,
                icon: const Icon(Icons.content_paste_rounded, size: 18),
                label: Text(
                  _pasting ? 'Đang dán…' : 'Dán URL',
                  textAlign: TextAlign.center,
                ),
              );
              if (bounds.maxWidth >= 510 &&
                  MediaQuery.textScalerOf(context).scale(15) < 23) {
                return Row(
                  children: [
                    SizedBox(width: 242, child: scan),
                    const SizedBox(width: 10),
                    paste,
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  scan,
                  const SizedBox(height: 3),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: paste,
                  ),
                ],
              );
            },
          ),
          _scanModeControls(),
          if (_phase == ScanPhase.waking) ...[
            const SizedBox(height: 8),
            Text(
              'Máy chủ có thể cần hơn một phút. Bạn vẫn có thể chuẩn bị dữ liệu trong lúc chờ.',
              style: TextStyle(color: palette.muted),
            ),
          ],
          if (_pasteMessage != null)
            _inlineMessage(_pasteMessage!, palette.warning),
          if (_intakeMessage != null)
            _inlineMessage(_intakeMessage!, palette.signal),
          if (_qrFailure != null) ...[
            _inlineMessage(
              _qrFailure!,
              palette.danger,
              key: const Key('qr-error'),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: _pickQr,
                child: const Text('Chọn ảnh khác'),
              ),
            ),
          ],
          if (_qrCandidate case final url?) ...[
            const SizedBox(height: 10),
            _qrPreview(url, palette),
          ],
          const Divider(height: 23),
          Wrap(
            spacing: 2,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton.icon(
                key: const Key('open-examples'),
                onPressed: _examples,
                icon: const Icon(Icons.science_outlined, size: 19),
                label: const Text('Thử ca mẫu'),
              ),
              TextButton.icon(
                key: const Key('qr-upload'),
                onPressed: _qrBusy ? null : _pickQr,
                icon: const Icon(Icons.qr_code_rounded, size: 19),
                label: Text(_qrBusy ? 'Đang đọc ảnh QR…' : 'Chọn ảnh QR'),
              ),
              TextButton.icon(
                key: const Key('capture-message'),
                onPressed: () => _capture(CaptureKind.message),
                icon: const Icon(Icons.chat_bubble_outline, size: 17),
                label: const Text('Tin nhắn'),
              ),
              TextButton.icon(
                key: const Key('capture-image'),
                onPressed: () => _capture(CaptureKind.image),
                icon: const Icon(Icons.document_scanner_outlined, size: 18),
                label: const Text('Đối chiếu ảnh & QR'),
              ),
            ],
          ),
          if (_dragging)
            _inlineMessage(
              'Thả ảnh ở đây để đọc chữ hoặc mã QR.',
              palette.primary,
            )
          else if (_dropMessage case final message?)
            _inlineMessage(message, palette.danger)
          else if (MediaQuery.sizeOf(context).width >= 600)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 12),
              child: Text(
                'Có thể kéo thả ảnh vào vùng quét.',
                style: TextStyle(fontSize: 13, color: palette.muted),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _scanModeControls() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 7),
      Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          ChoiceChip(
            label: const Text('Kiểm tra nhanh'),
            selected: !_comprehensive,
            onSelected: _runningAll || _busy
                ? null
                : (_) => setState(() => _comprehensive = false),
          ),
          ChoiceChip(
            label: const Text('Phân tích toàn diện'),
            selected: _comprehensive,
            onSelected: _runningAll || _busy
                ? null
                : (_) => setState(() => _comprehensive = true),
          ),
          if (_runningAll || _busy)
            TextButton.icon(
              onPressed: _stopScan,
              icon: const Icon(Icons.stop_rounded),
              label: const Text('Dừng'),
            ),
        ],
      ),
      if (_comprehensive)
        CheckboxListTile(
          key: const Key('include-cases'),
          contentPadding: EdgeInsets.zero,
          value: _includeCases,
          onChanged: _runningAll
              ? null
              : (value) => setState(() => _includeCases = value ?? false),
          title: const Text('Tra cứu thêm ca tương tự'),
          controlAffinity: ListTileControlAffinity.leading,
        ),
    ],
  );

  Widget _inlineMessage(String message, Color color, {Key? key}) => Padding(
    padding: const EdgeInsets.only(top: 7),
    child: Semantics(
      liveRegion: true,
      child: Text(
        message,
        key: key,
        style: TextStyle(color: color),
      ),
    ),
  );

  Widget _scanButton(GuardPalette palette) => FilledButton(
    key: const Key('check-button'),
    onPressed: _busy || _runningAll ? null : _startScan,
    style: FilledButton.styleFrom(
      minimumSize: const Size(48, 52),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      disabledBackgroundColor: palette.signalSurface,
      disabledForegroundColor: palette.signal,
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox.square(
          dimension: 19,
          child:
              _sending &&
                  !MediaQuery.disableAnimationsOf(context) &&
                  MediaQuery.sizeOf(context).width < _desktopBreakpoint
              ? CircularProgressIndicator(color: palette.signal, strokeWidth: 2)
              : Icon(
                  _busy ? Icons.hourglass_empty : Icons.radar_outlined,
                  size: 19,
                ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Semantics(
            liveRegion: _sending,
            child: Text(
              _sending
                  ? 'Đang phân tích…'
                  : _busy
                  ? 'Đang chuẩn bị…'
                  : 'Kiểm tra URL',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _qrPreview(String url, GuardPalette palette) => Semantics(
    liveRegion: true,
    child: WorkspaceCard(
      key: const Key('qr-preview'),
      background: palette.infoSurface,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'URL đọc từ QR — chưa gửi phân tích',
            style: TextStyle(color: palette.info, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 5),
          Text(_private ? 'Địa chỉ đã che' : url),
          Wrap(
            children: [
              TextButton(
                key: const Key('qr-confirm'),
                onPressed: _busy
                    ? null
                    : () {
                        _setUrl(url);
                        setState(() => _qrCandidate = null);
                        _notify('Đã dùng URL từ QR.');
                        _startScan();
                      },
                child: const Text('Xác nhận và phân tích'),
              ),
              TextButton(
                onPressed: () => setState(() => _qrCandidate = null),
                child: const Text('Hủy'),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _predictionFeedback(GuardPalette palette) => WorkspaceTransition(
    child: Column(
      key: _feedback,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_prediction case final prediction?) ...[
          const SizedBox(height: 14),
          _result(prediction, palette),
        ] else if (_failure case final failure?) ...[
          const SizedBox(height: 14),
          _error(failure, palette),
        ],
      ],
    ),
  );

  Widget _result(Prediction prediction, GuardPalette palette) {
    final risk = prediction.risk;
    final (color, surface, icon) = switch (risk.level) {
      RiskLevel.high => (
        palette.danger,
        palette.dangerSurface,
        Icons.warning_amber_rounded,
      ),
      RiskLevel.caution => (
        palette.warning,
        palette.warningSurface,
        Icons.report_problem_outlined,
      ),
      RiskLevel.inconclusive => (
        palette.info,
        palette.infoSurface,
        Icons.info_outline_rounded,
      ),
      RiskLevel.noClearSignal => (
        palette.signal,
        palette.signalSurface,
        Icons.manage_search_rounded,
      ),
    };
    return WorkspaceCard(
      key: const Key('prediction-result'),
      background: surface,
      border: color.withValues(alpha: .5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: color, size: 26),
                const SizedBox(width: 10),
                Expanded(
                  child: SectionTitle(
                    verdictTitle(prediction),
                    style: TextStyle(
                      color: color,
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                      height: 1.25,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 9),
          if (_summary case final summary?)
            Text(
              _private
                  ? 'Hostname đã ẩn'
                  : 'Đã phân tích · ${summary.hostname}',
            ),
          for (final reason in risk.reasonLabels) Text(reason),
          const SizedBox(height: 6),
          Text(risk.level.action),
          const SizedBox(height: 6),
          Text(risk.inspectionNote, style: TextStyle(color: palette.muted)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 5,
            children: [
              OutlinedButton.icon(
                key: const Key('copy-report'),
                onPressed: _copyReport,
                icon: const Icon(Icons.description_outlined, size: 19),
                label: const Text('Xem báo cáo'),
              ),
              TextButton.icon(
                key: const Key('tech-details'),
                onPressed: () => _selectResult(
                  _resultPane == _ResultPane.model
                      ? _ResultPane.summary
                      : _ResultPane.model,
                ),
                icon: const Icon(Icons.model_training_outlined, size: 19),
                label: Text(
                  _resultPane == _ResultPane.model
                      ? 'Ẩn chi tiết kỹ thuật'
                      : 'Chi tiết kỹ thuật',
                ),
              ),
              TextButton(
                onPressed: () {
                  _url.clear();
                  _editUrl();
                },
                child: const Text('Kiểm tra URL khác'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _technical(Prediction p, GuardPalette palette) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Nhãn mô hình: ${p.label}'),
      const SizedBox(height: 8),
      Text(
        p.scoreKind == 'probability' ? 'Điểm phishing' : 'Biên quyết định',
        style: TextStyle(color: palette.muted),
      ),
      Text(
        scoreValue(p),
        key: const Key('score-value'),
        style: TextStyle(
          fontSize: 27,
          fontWeight: FontWeight.w700,
          color: palette.ink,
        ),
      ),
      if (p.scoreKind == 'probability')
        const Text(
          'Điểm mô hình chưa được hiệu chuẩn thành xác suất lừa đảo ngoài thực tế.',
        )
      else
        const Text('Decision margin · không phải xác suất'),
      if (p.threshold != null) Text('Quy tắc backend: score ≥ ${p.threshold}'),
      Text('Quy trình · ${p.protocol}'),
      Text('Chính sách · ${p.risk.policyVersion}'),
      if (p.risk.inspectionEngineVersion case final version?)
        Text('Bộ kiểm tra · $version'),
      Text('Phạm vi · ${p.risk.capabilities.join(', ')}'),
      if (p.risk.scopeLimits.isNotEmpty)
        Text('Giới hạn · ${p.risk.scopeLimits.join(', ')}'),
      const SizedBox(height: 8),
      Wrap(
        spacing: 9,
        children: [
          Text('Mô hình', style: TextStyle(color: palette.muted)),
          Text(p.model, style: const TextStyle(fontWeight: FontWeight.w700)),
        ],
      ),
      if (p.protocol == 'week5_e1_audit')
        const Text('E1 lexical · mô hình đối chiếu'),
      TextButton.icon(
        onPressed: () => _help(HelpTopic.model),
        icon: const Icon(Icons.help_outline, size: 19),
        label: const Text('Hiểu điểm và ngưỡng'),
      ),
    ],
  );

  Widget _error(ApiFailure failure, GuardPalette palette) => Semantics(
    liveRegion: true,
    child: WorkspaceCard(
      key: const Key('prediction-error'),
      background: palette.infoSurface,
      border: palette.info.withValues(alpha: .5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline, color: palette.info, size: 24),
              const SizedBox(width: 8),
              Expanded(
                child: SectionTitle(
                  RiskLevel.inconclusive.title,
                  style: TextStyle(
                    color: palette.info,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(failure.message),
          const SizedBox(height: 6),
          if (_inputFailure(failure))
            TextButton.icon(
              key: const Key('edit-url-button'),
              onPressed: _editUrl,
              icon: const Icon(Icons.edit_outlined, size: 19),
              label: const Text('Chỉnh URL'),
            )
          else
            TextButton.icon(
              key: const Key('retry-button'),
              onPressed: _submit,
              icon: const Icon(Icons.refresh_rounded, size: 19),
              label: const Text('Thử lại'),
            ),
        ],
      ),
    ),
  );

  void _selectResult(_ResultPane value) {
    setState(() {
      _resultPane = value;
      if (value == _ResultPane.brand || value == _ResultPane.anatomy) {
        _showInspection = true;
      }
      if (value == _ResultPane.similar) _showSimilar = true;
    });
    if (value == _ResultPane.model) _reveal(_modelFeedback, _revision);
  }

  bool get _hasAnalysis =>
      _prediction != null ||
      _inspection != null ||
      _inspectionFailure != null ||
      _similarCases != null ||
      _similarFailure != null ||
      _inspecting ||
      _similarRequestRevision != null ||
      _runningAll;

  Widget _tools(GuardPalette palette) => WorkspaceCard(
    padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 14 : 22),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Phân tích bổ sung'),
        const SizedBox(height: 5),
        Text(
          'Đọc cấu trúc liên kết, đối chiếu thương hiệu hoặc tra cứu các ca lịch sử.',
          style: TextStyle(color: palette.muted),
        ),
        const SizedBox(height: 11),
        if (_hasAnalysis) ...[
          WorkspaceTabs(
            key: const Key('result-tabs'),
            labels: const [
              'Tổng quan',
              'Thương hiệu',
              'URL X-Ray',
              'Ca tương tự',
              'Chi tiết ML',
            ],
            index: _resultPane.index,
            onSelect: (index) => _selectResult(_ResultPane.values[index]),
          ),
          const SizedBox(height: 9),
          if (_resultPane == _ResultPane.summary)
            Text(
              'Thương hiệu và cấu trúc · ${_inspecting
                  ? 'Đang phân tích'
                  : _inspection != null
                  ? 'Có kết quả'
                  : _inspectionFailure != null
                  ? 'Có lỗi, có thể thử lại'
                  : 'Chưa chạy'}'
              '\nCa tương tự · ${_similarRequestRevision != null
                  ? 'Đang tra cứu'
                  : _similarCases != null
                  ? '${_similarCases!.length} ca'
                  : _similarFailure != null
                  ? 'Có lỗi, có thể thử lại'
                  : 'Chưa chạy'}',
            ),
        ],
        Wrap(
          spacing: 10,
          runSpacing: 7,
          children: [
            OutlinedButton.icon(
              key: const Key('inspect-button'),
              onPressed: _inspecting ? null : _inspect,
              icon: const Icon(Icons.account_tree_outlined, size: 19),
              label: Text(
                _inspecting
                    ? 'Đang đọc cấu trúc URL…'
                    : 'Brand Detector & URL X-Ray',
              ),
            ),
            OutlinedButton.icon(
              key: const Key('similar-button'),
              onPressed: _similarRequestRevision != null ? null : _findSimilar,
              icon: const Icon(Icons.manage_search_rounded, size: 20),
              label: Text(
                _similarRequestRevision != null
                    ? 'Đang tra cứu…'
                    : 'Tìm ca phishing tương tự',
              ),
            ),
          ],
        ),
        if ((_resultPane == _ResultPane.brand ||
                _resultPane == _ResultPane.anatomy) &&
            (_inspection != null || _inspectionFailure != null || _inspecting))
          Padding(
            key: _inspectionFeedback,
            padding: const EdgeInsets.only(top: 14),
            child: _panel(
              key: _inspection == null ? null : const Key('inspection-result'),
              title: 'Cấu trúc URL và thương hiệu',
              isOpen: _showInspection,
              toggle: () => setState(() => _showInspection = !_showInspection),
              failure: _inspectionFailure,
              retry: _inspect,
              loading: _inspecting,
              body: _inspection == null
                  ? null
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_prediction == null && _failure == null)
                          const Text(
                            'Chưa thể đánh giá đầy đủ. Hãy chạy kiểm tra URL để xem mức cảnh báo.',
                          ),
                        if (_inspection!.inspectionComplete == false)
                          const Text(
                            'Mới quét một phần URL do giới hạn phân tích.',
                          ),
                        if (_resultPane == _ResultPane.anatomy ||
                            _inspection!.engineVersion == null)
                          UrlXray(
                            inspection: _inspection!,
                            input: _inputText,
                            private: _private,
                          ),
                        if (_inspection!.engineVersion == null)
                          const Divider(height: 32),
                        if (_resultPane == _ResultPane.brand ||
                            _inspection!.engineVersion == null)
                          BrandFindings(
                            inspection: _inspection!,
                            private: _private,
                          ),
                        _detailHelp(
                          HelpTopic.links,
                          'Hiểu URL X-Ray và thương hiệu',
                        ),
                      ],
                    ),
            ),
          ),
        if (_resultPane == _ResultPane.similar &&
            (_similarRequestRevision != null ||
                _similarCases != null ||
                _similarFailure != null))
          Padding(
            key: _similarFeedback,
            padding: const EdgeInsets.only(top: 14),
            child: _panel(
              key: const Key('similar-result'),
              title: 'Ca phishing tương tự',
              isOpen: _showSimilar,
              toggle: () => setState(() => _showSimilar = !_showSimilar),
              failure: _similarFailure,
              retry: _findSimilar,
              retryKey: const Key('similar-retry'),
              loading: _similarRequestRevision != null,
              body: _similarCases == null
                  ? null
                  : _similarView(_similarCases!, palette),
            ),
          ),
        if (_resultPane == _ResultPane.model)
          Padding(
            key: _modelFeedback,
            padding: const EdgeInsets.only(top: 14),
            child: switch (_prediction) {
              final prediction? => _technical(prediction, palette),
              null => const WorkspaceNotice(
                'Hãy kiểm tra URL để xem điểm và ngưỡng.',
              ),
            },
          ),
      ],
    ),
  );

  Widget _panel({
    required Key? key,
    required String title,
    required bool isOpen,
    required VoidCallback toggle,
    required ApiFailure? failure,
    required VoidCallback retry,
    required Widget? body,
    Key? retryKey,
    bool loading = false,
  }) {
    final palette = GuardPalette.of(context);
    return WorkspaceCard(
      key: key,
      padding: const EdgeInsets.all(12),
      background: palette.canvas,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: SectionTitle(title, level: 3)),
              IconButton(
                tooltip: isOpen ? 'Thu gọn $title' : 'Mở $title',
                onPressed: toggle,
                icon: Icon(isOpen ? Icons.expand_less : Icons.expand_more),
              ),
            ],
          ),
          WorkspaceTransition(
            child: isOpen
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Divider(height: 16),
                      if (loading)
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            retryKey == null
                                ? 'Đang đọc cấu trúc và thương hiệu…'
                                : 'Đang tra cứu ca lịch sử…',
                          ),
                        )
                      else if (failure != null) ...[
                        _inlineMessage(failure.message, palette.danger),
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton(
                            key: retryKey,
                            onPressed: retry,
                            child: Text(
                              retryKey != null
                                  ? 'Thử lại tra cứu'
                                  : 'Thử phân tích lại',
                            ),
                          ),
                        ),
                      ] else
                        ?body,
                    ],
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  Widget _detailHelp(HelpTopic topic, String label) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: TextButton.icon(
      onPressed: () => _help(topic),
      icon: const Icon(Icons.help_outline, size: 19),
      label: Text(label),
    ),
  );

  Widget _similarView(List<SimilarCase> cases, GuardPalette palette) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (cases.isEmpty) ...[
        const WorkspaceNotice(
          'Chưa tìm thấy ca lịch sử đủ tương tự. Hãy xem kết quả Teacher và xác minh nguồn gửi.',
        ),
      ] else ...[
        Text(
          'Độ gần giữa chuỗi URL và ca lịch sử. Nhãn của URL đang kiểm tra đến từ Teacher.',
          style: TextStyle(color: palette.muted),
        ),
        for (final item in cases) ...[
          const Divider(height: 22),
          if (!_private)
            Text.rich(
              TextSpan(
                children: [
                  for (final segment in item.segments)
                    TextSpan(
                      text: segment.text,
                      style: segment.highlighted
                          ? TextStyle(
                              color: palette.signal,
                              backgroundColor: palette.signalSurface,
                              fontWeight: FontWeight.w700,
                            )
                          : null,
                    ),
                ],
              ),
              key: ValueKey('historical-${item.id}'),
            ),
          const SizedBox(height: 5),
          Text(
            'Nguồn: ${item.source} · Cosine: ${item.similarity}',
            style: TextStyle(color: palette.muted),
          ),
        ],
      ],
      _detailHelp(HelpTopic.history, 'Hiểu điểm cosine'),
    ],
  );

  Widget _privacy(GuardPalette palette) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.lock_outline, color: palette.muted, size: 17),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'Ảnh được đọc trong trình duyệt. Máy chủ chỉ nhận URL khi bạn yêu cầu phân tích. Hãy tránh gửi liên kết có mật khẩu hoặc mã riêng tư.',
            style: TextStyle(fontSize: 13, color: palette.muted),
          ),
        ),
      ],
    ),
  );
}
