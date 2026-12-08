import 'package:flutter/material.dart';

import 'guard_theme.dart';
import 'workspace_widgets.dart';

enum HelpTopic { start, model, links, history, capture }

const _glossary = {
  HelpTopic.start: {
    'Phishing': 'Thủ đoạn mạo danh để lấy mật khẩu, mã xác thực, tiền hoặc dữ liệu cá nhân.',
    'Benign': 'Mô hình chưa phát hiện phishing theo quy tắc hiện tại. Hãy kiểm tra nguồn gửi trước khi mở.',
  },
  HelpTopic.model: {
    'Model': 'Phiên bản mô hình đọc các đặc trưng của URL và trả về nhãn.',
    'Teacher stacking v2': 'Mô hình kết hợp nhiều bộ phân loại URL rồi dùng điểm tổng hợp để ra quyết định.',
    'Score': 'Điểm mô hình dùng để ra quyết định. Điểm Teacher chưa được hiệu chuẩn thành xác suất lừa đảo ngoài thực tế.',
    'Threshold': 'Ngưỡng phân loại API trả về cho phiên bản mô hình đang chạy.',
    'Decision rule': 'Quy tắc chuyển điểm thành nhãn. Với Teacher hiện tại, điểm từ ngưỡng trở lên nhận nhãn phishing.',
  },
  HelpTopic.links: {
    'URL X-Ray': 'Tách các phần của URL để bạn đọc đúng địa chỉ, kể cả khi tên thương hiệu xuất hiện ở chỗ khác.',
    'Domain': 'Tên miền nhận diện một địa chỉ trên Internet.',
    'Subdomain':
        'Phần đứng trước tên miền đăng ký, thường dùng để chia dịch vụ.',
    'Registrable domain':
        'Tên miền có thể đăng ký. Trong mail.example.com, đó là example.com.',
    'Unicode': 'Bộ ký tự gồm chữ có dấu và các hệ chữ quốc tế.',
    'Punycode': 'Cách biểu diễn tên miền Unicode bằng ASCII, thường bắt đầu bằng xn--. Định dạng này cũng có ứng dụng hợp lệ.',
    'Brand Detector': 'Đối chiếu chuỗi URL với danh mục tham chiếu và nêu dấu hiệu theo quy tắc. Nhãn phân loại do Teacher trả về.',
  },
  HelpTopic.history: {
    'Similar Cases': 'Tra cứu các ca phishing lịch sử gần giống chuỗi URL. Kết quả trống nghĩa là chưa tìm thấy ca đủ gần trong tập dữ liệu.',
    'Cosine similarity': 'Thang độ gần từ 0 đến 1 của các đặc trưng chuỗi. Điểm này dùng để xếp thứ tự ca tham chiếu.',
  },
  HelpTopic.capture: {
    'OCR': 'Nhận dạng ký tự trong ảnh. Kiểm tra lại ký tự, dấu chấm và tên miền trước khi dùng URL.',
    'QR Code': 'Mã hình vuông có thể chứa URL hoặc nội dung khác. Hãy xem trước địa chỉ được giải mã.',
  },
};

class HelpDialog extends StatelessWidget {
  const HelpDialog({super.key, required this.topic});

  final HelpTopic? topic;

  @override
  Widget build(BuildContext context) {
    final palette = GuardPalette.of(context);
    final groups = topic == null ? _glossary.values : [_glossary[topic]!];
    return WorkspaceDialog(
      title: topic == null ? 'Trợ giúp và thuật ngữ' : 'Giải thích thuật ngữ',
      icon: Icons.help_outline,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (topic == null) ...[
            const SectionTitle('Phím tắt', level: 3),
            const SizedBox(height: 8),
            const Text('/  Đưa con trỏ vào ô URL từ ngoài vùng nhập'),
            const Text('Enter  Kiểm tra URL khi đang ở ô nhập'),
            const Text('Esc  Đóng hộp thoại đang mở'),
            const Divider(height: 30),
          ],
          for (final group in groups)
            for (final entry in group.entries) ...[
              Text(
                entry.key,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: palette.primary,
                ),
              ),
              const SizedBox(height: 3),
              Text(entry.value),
              const SizedBox(height: 14),
            ],
        ],
      ),
    );
  }
}

enum ExampleKind { url, message, qr, image, batch, compare }

class ScanExample {
  const ScanExample(
    this.title,
    this.description,
    this.value, [
    this.kind = ExampleKind.url,
  ]);

  final String title, description, value;
  final ExampleKind kind;
}

const _linkExamples = [
  ScanExample(
    'URL thông thường',
    'Bắt đầu với tên miền dành cho tài liệu minh họa.',
    'https://example.com',
  ),
  ScanExample(
    'Tên thương hiệu trong domain',
    'Quan sát cách Brand Detector đối chiếu tên tương tự.',
    'https://vietcombank-verify.example.net/login',
  ),
  ScanExample(
    'Subdomain dễ đọc nhầm',
    'Tìm tên miền đăng ký trong chuỗi có nhiều phần.',
    'https://vietcombank.com.vn.example.com/login',
  ),
  ScanExample(
    'Tên miền Unicode',
    'Quan sát tên miền có dấu và dạng Punycode.',
    'https://bücher.de',
  ),
  ScanExample(
    'Khớp Brand Detector',
    'Đối chiếu tên miền NAPAS với danh mục tham chiếu.',
    'https://napas.com.vn/',
  ),
  ScanExample(
    'Có thể tìm ca tương tự',
    'Mở Ca tương tự để xem đoạn chuỗi và điểm cosine.',
    'https://my.exness.example.org/',
  ),
  ScanExample(
    'Minh họa kết quả tra cứu trống',
    'Xem cách đọc trạng thái khi kho ca lịch sử trả về trống.',
    'https://qzjxkvw.com/',
  ),
];

const _captureExamples = [
  ScanExample(
    'Ảnh QR mẫu',
    'Giải mã và xem URL trước khi dùng.',
    'test/fixtures/qr_url.png',
    ExampleKind.qr,
  ),
  ScanExample(
    'Tin nhắn mẫu',
    'Tách hai URL và tự chọn đường dẫn cần kiểm tra.',
    'Đây là tin nhắn minh họa. Xem đơn hàng tại https://example.org/ và hướng dẫn tại https://example.com/help.',
    ExampleKind.message,
  ),
  ScanExample(
    'Ảnh có chữ',
    'Dùng OCR để tìm một URL trong ảnh.',
    'assets/examples/printed_url.png',
    ExampleKind.image,
  ),
  ScanExample(
    'URL trong chữ và QR khác nhau',
    'Đọc cả hai vùng và đối chiếu địa chỉ.',
    'test/fixtures/message_image_compare.png',
    ExampleKind.image,
  ),
];

const _toolExamples = [
  ScanExample(
    'Đối chiếu hai URL',
    'Xem subdomain và domain đăng ký bên cạnh nhau.',
    'https://portal.example.com/account\nhttps://portal.example.org/help',
    ExampleKind.compare,
  ),
  ScanExample(
    'Kiểm tra ba URL',
    'Xem danh sách, bản trùng và tiến độ từng liên kết.',
    'https://example.com/\nhttps://example.net/guide\nhttps://example.org/\nhttps://example.com/',
    ExampleKind.batch,
  ),
];

class ExamplesDialog extends StatelessWidget {
  const ExamplesDialog({super.key});

  @override
  Widget build(BuildContext context) => WorkspaceDialog(
    title: 'Thử ca mẫu',
    icon: Icons.science_outlined,
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Ca mẫu điền dữ liệu hoặc mở công cụ. Chọn Kiểm tra URL để gửi tới Teacher.',
        ),
        const SizedBox(height: 18),
        const SectionTitle('URL mẫu', level: 3),
        const SizedBox(height: 6),
        for (final example in _linkExamples) _example(context, example),
        const SizedBox(height: 20),
        const SectionTitle('Ảnh và tin nhắn mẫu', level: 3),
        const SizedBox(height: 6),
        for (final example in _captureExamples) _example(context, example),
        const SizedBox(height: 20),
        const SectionTitle('Công cụ nâng cao', level: 3),
        for (final example in _toolExamples) _example(context, example),
      ],
    ),
  );

  Widget _example(BuildContext context, ScanExample example) {
    final icon = switch (example.kind) {
      ExampleKind.url => Icons.link_rounded,
      ExampleKind.message => Icons.chat_bubble_outline,
      ExampleKind.qr => Icons.qr_code_rounded,
      ExampleKind.image => Icons.image_outlined,
      ExampleKind.batch => Icons.playlist_add_check_rounded,
      ExampleKind.compare => Icons.compare_arrows_rounded,
    };
    return Padding(
      padding: const EdgeInsets.only(top: 7),
      child: OutlinedButton(
        onPressed: () => Navigator.of(context).pop(example),
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.all(12),
          alignment: AlignmentDirectional.centerStart,
        ),
        child: Row(
          children: [
            Icon(icon, size: 20),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    example.title,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    example.description,
                    style: TextStyle(color: GuardPalette.of(context).muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 9),
            const Icon(Icons.chevron_right, size: 18),
          ],
        ),
      ),
    );
  }
}
