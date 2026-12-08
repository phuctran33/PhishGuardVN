import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:qr/qr.dart' as qr;

import 'api_client.dart';
import 'browser_files.dart';
import 'guard_theme.dart';
import 'inspection_models.dart';
import 'scan_report.dart';
import 'workspace_widgets.dart';

class ProductTitle extends StatelessWidget {
  const ProductTitle(this.title, this.subtitle, {super.key});
  final String title, subtitle;

  @override
  Widget build(BuildContext context) {
    final palette = GuardPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(
          title,
          level: 1,
          style: TextStyle(
            fontFamily: guardHeadingFont,
            fontSize: MediaQuery.sizeOf(context).width < 600 ? 28 : 40,
            height: 1.18,
            fontWeight: FontWeight.w700,
            color: palette.ink,
          ),
        ),
        const SizedBox(height: 9),
        Text(subtitle, style: TextStyle(color: palette.muted)),
        const SizedBox(height: 19),
      ],
    );
  }
}

const _scopeNames = {
  'vietnamese': 'Việt Nam',
  'international_operating_in_vietnam': 'Quốc tế có hoạt động tại Việt Nam',
  'international_popular_in_vietnam': 'Quốc tế phổ biến tại Việt Nam',
};
const _categoryNames = {
  'bank': 'Ngân hàng',
  'ewallet': 'Ví điện tử',
  'payments': 'Thanh toán',
  'financial_services': 'Tài chính',
  'securities': 'Chứng khoán',
  'insurance': 'Bảo hiểm',
  'gov': 'Cơ quan nhà nước',
  'gov_local': 'Chính quyền địa phương',
  'telecom': 'Viễn thông',
  'ecommerce': 'Thương mại điện tử',
  'delivery': 'Giao hàng',
  'retail': 'Bán lẻ',
  'media': 'Truyền thông',
  'healthcare': 'Y tế',
  'software': 'Phần mềm',
  'technology': 'Công nghệ',
  'aviation': 'Hàng không',
  'travel': 'Du lịch',
  'transport': 'Giao thông',
  'employment': 'Tuyển dụng',
  'automotive': 'Ô tô',
  'construction': 'Xây dựng',
  'consumer_goods': 'Hàng tiêu dùng',
  'cosmetics': 'Mỹ phẩm',
  'education': 'Giáo dục',
  'entertainment': 'Giải trí',
  'fashion': 'Thời trang',
  'food': 'Thực phẩm',
  'hospitality': 'Lưu trú',
  'investment': 'Đầu tư',
  'pharmacy': 'Dược phẩm',
  'real_estate': 'Bất động sản',
  'social': 'Mạng xã hội',
  'utility': 'Tiện ích công cộng',
};

class BrandDirectory extends StatefulWidget {
  const BrandDirectory({
    super.key,
    required this.api,
    required this.onInspect,
    required this.onNotice,
  });
  final PredictionApi api;
  final ValueChanged<String> onInspect, onNotice;

  @override
  State<BrandDirectory> createState() => _BrandDirectoryState();
}

class _BrandDirectoryState extends State<BrandDirectory> {
  final _query = TextEditingController();
  String _category = '', _scope = '';
  CatalogPage? _page;
  String? _error;
  RequestCancellation? _request;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _request?.cancel();
    _query.dispose();
    super.dispose();
  }

  Future<void> _load([int page = 1]) async {
    _request?.cancel();
    final request = RequestCancellation();
    _request = request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.api.brandDirectory(
        query: _query.text.trim(),
        category: _category,
        scope: _scope,
        page: page,
        cancellation: request,
      );
      if (mounted && !request.cancelled) setState(() => _page = result);
    } on ApiFailure catch (error) {
      if (mounted && !request.cancelled) setState(() => _error = error.message);
    } finally {
      if (mounted && !request.cancelled) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = _page;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ProductTitle(
          'Danh mục thương hiệu',
          'Tìm theo tên, tên viết tắt hoặc domain để đối chiếu nguồn và phạm vi nhận diện.',
        ),
        WorkspaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (result != null) ...[
                Text(
                  '${result.stats['brands']} thương hiệu · ${result.stats['domains']} domain · ${result.version}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  '${result.stats['brands_with_aliases']} thương hiệu có alias · Rà soát ngày ${result.reviewedAt}',
                ),
                const SizedBox(height: 14),
              ],
              TextField(
                key: const Key('directory-search'),
                controller: _query,
                maxLength: 120,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _load(),
                decoration: const InputDecoration(
                  labelText: 'Tên thương hiệu, domain hoặc alias',
                  counterText: '',
                ),
              ),
              const SizedBox(height: 9),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _filter(
                    'Ngành',
                    _category,
                    result?.stats['categories'] as List? ?? const [],
                    _categoryNames,
                    (value) {
                      _category = value;
                      _load();
                    },
                  ),
                  _filter(
                    'Phạm vi',
                    _scope,
                    result?.stats['vietnam_scopes'] as List? ?? const [],
                    _scopeNames,
                    (value) {
                      _scope = value;
                      _load();
                    },
                  ),
                  FilledButton.icon(
                    onPressed: _loading ? null : () => _load(),
                    icon: const Icon(Icons.search_rounded),
                    label: const Text('Tìm thương hiệu'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (_loading)
          const WorkspaceNotice('Đang đọc danh mục tham chiếu…')
        else if (_error case final error?) ...[
          WorkspaceNotice(error, warning: true),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => _load(result?.page ?? 1),
              child: const Text('Thử tải lại'),
            ),
          ),
        ] else if (result != null) ...[
          Semantics(
            liveRegion: true,
            child: Text('${result.total} mục phù hợp'),
          ),
          if (result.entries.isEmpty)
            const WorkspaceNotice('Hãy thử tên rút gọn hoặc đổi bộ lọc.'),
          for (final entry in result.entries) _entry(entry),
          if (result.total > result.pageSize)
            Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton(
                  onPressed: result.page <= 1
                      ? null
                      : () => _load(result.page - 1),
                  child: const Text('Trang trước'),
                ),
                Text(
                  'Trang ${result.page} / ${(result.total / result.pageSize).ceil()}',
                ),
                OutlinedButton(
                  onPressed: result.page * result.pageSize >= result.total
                      ? null
                      : () => _load(result.page + 1),
                  child: const Text('Trang tiếp'),
                ),
              ],
            ),
        ],
        const SizedBox(height: 14),
        const WorkspaceNotice(
          'Danh mục ghi lại domain tham chiếu theo nguồn và thời điểm xác minh. Hãy kiểm tra từng URL và nguồn gửi.',
        ),
      ],
    );
  }

  Widget _filter(
    String label,
    String selected,
    List available,
    Map<String, String> names,
    ValueChanged<String> change,
  ) => PopupMenuButton<String>(
    tooltip: 'Lọc theo $label',
    enabled: available.isNotEmpty && !_loading,
    onSelected: change,
    itemBuilder: (_) => [
      CheckedPopupMenuItem(
        value: '',
        checked: selected.isEmpty,
        child: const Text('Tất cả'),
      ),
      for (final value in available.cast<String>())
        CheckedPopupMenuItem(
          value: value,
          checked: selected == value,
          child: Text(names[value] ?? value),
        ),
    ],
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 14),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              '$label · ${selected.isEmpty ? 'Tất cả' : names[selected] ?? selected}',
            ),
          ),
          const SizedBox(width: 4),
          const Icon(Icons.expand_more, size: 16),
        ],
      ),
    ),
  );

  Widget _entry(CatalogEntry entry) => ExpansionTile(
    title: Text(entry.name),
    subtitle: Text(
      '${_categoryNames[entry.category] ?? entry.category} · ${entry.domains.join(', ')}',
    ),
    childrenPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
    children: [
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          '${_scopeNames[entry.scope] ?? entry.scope} · ${entry.approximate ? 'Có nhận diện gần đúng' : 'Đối chiếu trực tiếp'}',
        ),
      ),
      const SizedBox(height: 8),
      if (entry.aliases.isNotEmpty)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            'Aliases · ${entry.aliases.map((item) => item.specific ? item.label : '${item.label} (theo ngữ cảnh)').join(', ')}',
          ),
        ),
      for (final item in entry.sources)
        Padding(
          padding: const EdgeInsets.only(top: 9),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('${defangHost(item.domain)} · xác minh ${item.verifiedAt}'),
              SelectableText(
                item.url,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Wrap(
                spacing: 7,
                children: [
                  TextButton(
                    onPressed: () =>
                        widget.onInspect('https://${item.domain}/'),
                    child: const Text('Đưa vào ô kiểm tra'),
                  ),
                  TextButton(
                    onPressed: () async {
                      try {
                        await Clipboard.setData(
                          ClipboardData(text: defangHost(item.domain)),
                        );
                        if (mounted) {
                          widget.onNotice('Đã chép domain dạng văn bản.');
                        }
                      } on Object {
                        if (mounted) {
                          widget.onNotice('Clipboard chưa khả dụng.');
                        }
                      }
                    },
                    child: const Text('Sao chép domain đã che'),
                  ),
                ],
              ),
            ],
          ),
        ),
    ],
  );
}

typedef _Question = ({
  String prompt,
  List<String> answers,
  int correct,
  String detail,
});

class LearningHub extends StatefulWidget {
  const LearningHub({
    super.key,
    required this.useImage,
    required this.onNotice,
    required this.openDemo,
  });
  final ValueChanged<Uint8List> useImage;
  final ValueChanged<String> onNotice;
  final VoidCallback openDemo;

  @override
  State<LearningHub> createState() => _LearningHubState();
}

const demoQrTexts = [
  ('URL mẫu', 'https://example.com/guide'),
  ('Văn bản', 'PhishGuard VN demo'),
  ('URL khác phần chữ', 'https://example.net/guide'),
];

Uint8List makeDemoQr(int option) {
  final matrix = qr.QrImage(
    qr.QrCode.fromData(
      data: demoQrTexts[option].$2,
      errorCorrectLevel: qr.QrErrorCorrectLevel.M,
    ),
  );
  const scale = 7, quiet = 4;
  final size = (matrix.moduleCount + 2 * quiet) * scale;
  final picture = img.Image(width: size, height: size);
  img.fill(picture, color: img.ColorRgb8(255, 255, 255));
  for (var y = 0; y < matrix.moduleCount; y++) {
    for (var x = 0; x < matrix.moduleCount; x++) {
      if (matrix.isDark(y, x)) {
        img.fillRect(
          picture,
          x1: (x + quiet) * scale,
          y1: (y + quiet) * scale,
          x2: (x + quiet + 1) * scale - 1,
          y2: (y + quiet + 1) * scale - 1,
          color: img.ColorRgb8(0, 0, 0),
        );
      }
    }
  }
  return img.encodePng(picture);
}

class _LearningHubState extends State<LearningHub> {
  int _tab = 0, _at = 0, _score = 0, _qr = 0;
  int? _answer;
  Future<List<_Question>>? _questions;
  Uint8List? _qrBytes;

  Future<List<_Question>> _readQuiz() async {
    final raw = jsonDecode(
      await rootBundle.loadString('assets/demos/quiz_vi.json'),
    ) as List;
    return [
      for (final item in raw)
        (
          prompt: item['prompt'] as String,
          answers: List<String>.from(item['answers'] as List),
          correct: item['correct'] as int,
          detail: item['detail'] as String,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const ProductTitle(
        'Khám phá',
        'Học cách đọc địa chỉ đích, đối chiếu bằng chứng và nhận diện liên kết đáng ngờ.',
      ),
      WorkspaceTabs(
        labels: const ['Hướng dẫn', 'Câu hỏi', 'Mã QR mẫu'],
        index: _tab,
        onSelect: (index) => setState(() {
          _tab = index;
          if (index == 1) _questions ??= _readQuiz();
          if (index == 2) _qrBytes ??= makeDemoQr(_qr);
        }),
      ),
      const SizedBox(height: 12),
      WorkspaceCard(
        child: switch (_tab) {
          1 => _quiz(),
          2 => _qrTool(_qrBytes!),
          _ => _education(),
        },
      ),
    ],
  );

  Widget _education() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SectionTitle('Trước khi mở một liên kết', level: 2),
      const SizedBox(height: 10),
      for (final (title, description) in const [
        (
          'Kiểm tra tên miền đích',
          'Trong portal.example.com, tên miền đăng ký là example.com. Phần portal đứng trước và có thể do người quản trị site đặt.',
        ),
        (
          'Đọc sẵn địa chỉ trong mã QR',
          'So sánh địa chỉ in trên giấy với URL trích xuất, nhất là khi QR yêu cầu thanh toán.',
        ),
        (
          'Đọc đúng kết quả phân tích',
          'Teacher trả nhãn dựa trên URL và ngưỡng phát hành. Điểm cosine mô tả sự tương đồng với một ca lịch sử. Đối chiếu thương hiệu là bằng chứng theo quy tắc.',
        ),
        (
          'Xử lý tin nhắn đáng ngờ',
          'Giữ kín mật khẩu và OTP. Kiểm tra lại qua ứng dụng hoặc kênh chính thức của bên gửi. Có thể phản ánh cuộc gọi nghi lừa đảo qua đầu số 156.',
        ),
        (
          'Bảo vệ dữ liệu riêng tư',
          'Ảnh và tin nhắn được đọc trong trình duyệt. Khi bạn xác nhận kiểm tra, máy chủ nhận URL đã chọn để phân tích.',
        ),
      ])
        ExpansionTile(
          title: Text(title),
          childrenPadding: const EdgeInsets.fromLTRB(15, 0, 15, 12),
          children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(description),
            ),
          ],
        ),
      const SizedBox(height: 8),
      _referenceLink(
        'Nguồn hướng dẫn đầu số 156',
        'https://mst.gov.vn/bo-tttt-va-bo-cong-an-se-xu-ly-nghiem-cac-doi-tuong-lua-dao-qua-cuoc-goi-va-tin-nhac-rac-197160283.htm',
      ),
      const SizedBox(height: 12),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton(
          onPressed: widget.openDemo,
          child: const Text('Mở ca mẫu giảng viên'),
        ),
      ),
    ],
  );

  Widget _quiz() => FutureBuilder<List<_Question>>(
    future: _questions,
    builder: (context, snapshot) {
      final list = snapshot.data;
      if (list == null) {
        if (snapshot.hasError) {
          return TextButton(
            onPressed: () => setState(() => _questions = _readQuiz()),
            child: const Text('Thử tải câu hỏi lại'),
          );
        }
        return const WorkspaceNotice('Đang tải câu hỏi…');
      }
      if (_at >= list.length) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionTitle('Hoàn thành bài tập'),
            Text('Bạn trả lời đúng $_score/${list.length} câu.'),
            TextButton(
              onPressed: () => setState(() {
                _at = 0;
                _score = 0;
                _answer = null;
              }),
              child: const Text('Chơi lại'),
            ),
          ],
        );
      }
      final item = list[_at];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Câu ${_at + 1}/${list.length}'),
          const SizedBox(height: 5),
          LinearProgressIndicator(
            value: (_at + (_answer == null ? 0 : 1)) / list.length,
          ),
          const SizedBox(height: 12),
          SectionTitle(item.prompt),
          const SizedBox(height: 8),
          for (final (index, label) in item.answers.indexed)
            Padding(
              padding: const EdgeInsets.only(top: 7),
              child: OutlinedButton(
                onPressed: _answer == null
                    ? () => setState(() {
                        _answer = index;
                        if (item.correct == index) _score++;
                      })
                    : null,
                child: Text(label),
              ),
            ),
          if (_answer != null) ...[
            const SizedBox(height: 10),
            Semantics(
              liveRegion: true,
              child: WorkspaceNotice(
                '${_answer == item.correct ? 'Chính xác.' : 'Đáp án đúng: ${item.answers[item.correct]}.'} ${item.detail}',
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton(
                onPressed: () => setState(() {
                  _at++;
                  _answer = null;
                }),
                child: Text(
                  _at + 1 == list.length ? 'Xem kết quả' : 'Câu tiếp theo',
                ),
              ),
            ),
          ],
        ],
      );
    },
  );

  Widget _qrTool(Uint8List image) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SectionTitle('Tạo mã QR từ ca mẫu'),
      const Text('Chọn dữ liệu minh họa. Mã được tạo ngay trong trình duyệt.'),
      const SizedBox(height: 9),
      Wrap(
        spacing: 8,
        runSpacing: 5,
        children: [
          for (final (index, entry) in demoQrTexts.indexed)
            ChoiceChip(
              label: Text(entry.$1),
              selected: _qr == index,
              onSelected: (_) => setState(() {
                _qr = index;
                _qrBytes = makeDemoQr(index);
              }),
            ),
        ],
      ),
      const SizedBox(height: 10),
      Image.memory(
        image,
        width: 174,
        height: 174,
        semanticLabel: 'Mã QR của ca mẫu đang chọn',
      ),
      if (_qr == 2) const Text('Dòng in minh họa: example.com'),
      const SizedBox(height: 6),
      Text('Dữ liệu mã QR · ${demoQrTexts[_qr].$2}'),
      const SizedBox(height: 9),
      Wrap(
        spacing: 8,
        children: [
          FilledButton(
            onPressed: () => widget.useImage(image),
            child: const Text('Mở trong công cụ ảnh'),
          ),
          OutlinedButton(
            onPressed: () => widget.onNotice(
              saveBrowserFile('phishguard-qr.png', 'image/png', image)
                  ? 'Đã tạo ảnh QR.'
                  : 'Chưa tải được ảnh QR.',
            ),
            child: const Text('Tải PNG'),
          ),
        ],
      ),
    ],
  );
}

class ChromeGuide extends StatelessWidget {
  const ChromeGuide({super.key, required this.onNotice});
  final ValueChanged<String> onNotice;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const ProductTitle(
        'Tiện ích Chrome',
        'Kiểm tra đường dẫn đã chọn ngay từ menu chuột phải.',
      ),
      WorkspaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionTitle('Cài bản dùng thử 1.0.0'),
            const SizedBox(height: 8),
            const Text(
              '1. Tải ZIP và giải nén.\n2. Mở chrome://extensions, bật Chế độ dành cho nhà phát triển và chọn Load unpacked.\n3. Chọn thư mục chứa manifest.json.',
            ),
            const SizedBox(height: 9),
            FilledButton.icon(
              icon: const Icon(Icons.download_outlined),
              label: const Text('Tải ZIP cài đặt'),
              onPressed: () async {
                try {
                  final asset = await rootBundle.load(
                    'assets/demos/phishguard-chrome.zip',
                  );
                  if (context.mounted) {
                    onNotice(
                      saveBrowserFile(
                            'phishguard-chrome.zip',
                            'application/zip',
                            asset.buffer.asUint8List(
                              asset.offsetInBytes,
                              asset.lengthInBytes,
                            ),
                          )
                          ? 'Đã tạo tệp ZIP.'
                          : 'Chưa tải được ZIP.',
                    );
                  }
                } on Object {
                  if (context.mounted) onNotice('Chưa tải được ZIP.');
                }
              },
            ),
            const SizedBox(height: 14),
            const Text(
              'Trong Options, lưu https://phishguardvn-api.onrender.com rồi cấp quyền kết nối khi Chrome hỏi. Nhấp chuột phải vào một liên kết và chọn mục PhishGuardVN.',
            ),
            const SizedBox(height: 14),
            Image.asset(
              'assets/demos/extension-result.png',
              width: 500,
              semanticLabel: 'Kết quả Teacher trong tiện ích Chrome',
            ),
            const SizedBox(height: 14),
            const Text(
              'contextMenus tạo mục chuột phải, storage lưu địa chỉ API, quyền host cho phép gửi URL đã chọn tới API. Chọn Gỡ bỏ tại chrome://extensions để xóa tiện ích.',
            ),
          ],
        ),
      ),
    ],
  );
}

class ResearchPage extends StatelessWidget {
  const ResearchPage({super.key});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const ProductTitle(
        'Về PhishGuard VN',
        'Đồ án nhận diện dấu hiệu phishing cho người dùng Việt Nam.',
      ),
      WorkspaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionTitle('Kiến trúc hệ thống'),
            const SizedBox(height: 13),
            const _ArchitectureFlow(
              label: 'Web và Chrome gửi URL đã chọn tới FastAPI để phân tích.',
              steps: [
                ('Web và Chrome', 'URL người dùng đã chọn', Icons.devices),
                (
                  'FastAPI',
                  'Kiểm tra đầu vào và gọi endpoint',
                  Icons.swap_horiz,
                ),
                (
                  'Phân tích',
                  'Teacher, Brand Detector và ca tương tự',
                  Icons.model_training_outlined,
                ),
              ],
            ),
            const SizedBox(height: 8),
            const _ArchitectureFlow(
              label: 'Teacher truyền tri thức cho Student int8, được đóng gói để chạy trên Android.',
              steps: [
                (
                  'Teacher stacking v2',
                  'Tín hiệu ký tự và đặc trưng E1/E2',
                  Icons.model_training_outlined,
                ),
                (
                  'Student MLP',
                  'Knowledge distillation và quantization int8',
                  Icons.compress,
                ),
                (
                  'Android',
                  'Gói Student cho hướng chạy offline',
                  Icons.android_outlined,
                ),
              ],
            ),
            const SizedBox(height: 14),
            const Text(
              'Teacher kết hợp tín hiệu ký tự và đặc trưng URL. E1 là nhóm đặc trưng cơ sở, E2 bổ sung đặc trưng thương hiệu đã đóng băng. Student học từ Teacher qua knowledge distillation và đóng gói quantization int8 cho hướng chạy offline trên Android.',
            ),
            const Divider(height: 28),
            const SectionTitle('Nguồn bằng chứng'),
            const SizedBox(height: 8),
            const Text(
              'Brand Detector v3 đối chiếu domain và cách viết theo danh mục riêng. Ca tương tự so sánh chuỗi của các ca lịch sử theo cosine. Hai kết quả này bổ sung bằng chứng để đọc cùng nhãn Teacher.',
            ),
            const SizedBox(height: 10),
            const Text(
              'Báo cáo tách Group CV, Validation, External, Official Test và benchmark quy tắc. Đọc biên bản từng phép đo để hiểu phạm vi và giới hạn.',
            ),
            const SizedBox(height: 9),
            Wrap(
              spacing: 8,
              children: [
                _referenceLink(
                  'Kho GitHub',
                  'https://github.com/phuctran33/PhishGuardVN',
                ),
                _referenceLink(
                  'Quy trình Teacher',
                  'https://github.com/phuctran33/PhishGuardVN/blob/feat/w8-w9-hung-vietnam/docs/teacher_v2_release.md',
                ),
                _referenceLink(
                  'Đánh giá Brand Detector',
                  'https://github.com/phuctran33/PhishGuardVN/blob/feat/w8-w9-hung-vietnam/reports/brand_inspection_v3.md',
                ),
              ],
            ),
            const SizedBox(height: 9),
            const Text('Nhóm PhishGuardVN · Phúc, Hưng, Hy và Khiêm'),
          ],
        ),
      ),
    ],
  );
}

class _ArchitectureFlow extends StatelessWidget {
  const _ArchitectureFlow({required this.label, required this.steps});

  final String label;
  final List<(String, String, IconData)> steps;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    excludeSemantics: true,
    child: LayoutBuilder(
      builder: (context, bounds) {
        final horizontal = bounds.maxWidth >= 650;
        final palette = GuardPalette.of(context);
        final nodes = <Widget>[];
        for (final (index, (title, description, icon)) in steps.indexed) {
          final node = WorkspaceCard(
            background: palette.panel,
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: palette.primary, size: 20),
                const SizedBox(height: 4),
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(description, style: TextStyle(color: palette.muted)),
              ],
            ),
          );
          if (index > 0) {
            nodes.add(
              Padding(
                padding: const EdgeInsets.all(5),
                child: Icon(
                  horizontal ? Icons.arrow_forward : Icons.arrow_downward,
                  size: 17,
                  color: palette.primary,
                ),
              ),
            );
          }
          nodes.add(horizontal ? Expanded(child: node) : node);
        }
        return horizontal ? Row(children: nodes) : Column(children: nodes);
      },
    ),
  );
}

Widget _referenceLink(String title, String url) => Align(
  widthFactor: 1,
  alignment: AlignmentDirectional.centerStart,
  child: TextButton.icon(
    onPressed: () => openDocumentation(url),
    icon: const Icon(Icons.open_in_new, size: 16),
    label: Text(title),
  ),
);
