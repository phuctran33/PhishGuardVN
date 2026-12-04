import 'package:flutter/material.dart';

import 'api_client.dart';
import 'guard_theme.dart';
import 'url_display.dart';
import 'workspace_widgets.dart';

typedef _Part = ({
  String name,
  String value,
  String explanation,
  String example,
});

_Part _part(String name, String value, String explanation, String example) =>
    (name: name, value: value, explanation: explanation, example: example);

class UrlXray extends StatefulWidget {
  const UrlXray({super.key, required this.inspection, required this.input});

  final Inspection inspection;
  final String input;

  @override
  State<UrlXray> createState() => _UrlXrayState();
}

class _UrlXrayState extends State<UrlXray> {
  int _selected = 0;

  List<_Part> get _parts {
    final inspected = widget.inspection;
    final input = widget.input.trim();
    final normalized = urlForDisplay(input);
    final inferredScheme = inspected.schemeWasAdded || normalized != input;
    final uri = Uri.tryParse(normalized);
    // Uri can omit an explicit default port when normalizing. Read only that
    // literal from authority, after discarding any userinfo.
    final authority = RegExp(r'^[^:/?#]+://([^/?#]*)')
        .firstMatch(normalized)
        ?.group(1)
        ?.split('@')
        .last;
    final port = uri?.hasPort == true
        ? uri!.port.toString()
        : RegExp(r'^(?:\[[^\]]+\]|[^:]+):([0-9]+)$')
              .firstMatch(authority ?? '')
              ?.group(1);
    final domain = inspected.domain;
    final suffixStart = domain?.indexOf('.') ?? -1;
    return [
      _part(
        'Domain đăng ký',
        domain ?? 'Không có',
        'Đọc phần này để nhận diện tên miền thật. Tên thương hiệu ở subdomain hoặc path dễ làm bạn đọc nhầm.',
        'Trong mail.example.com, domain đăng ký là example.com.',
      ),
      _part(
        'Scheme',
        inferredScheme
            ? 'http (API bổ sung)'
            : (uri?.scheme ?? 'Không xác định'),
        'Giao thức quy định cách kết nối. HTTPS mã hóa kết nối tới hostname.',
        'https',
      ),
      _part(
        'Subdomain',
        inspected.subdomain.isEmpty ? 'Không có' : inspected.subdomain,
        'Phần đứng trước domain đăng ký, thường dùng để đặt tên cho một dịch vụ.',
        'mail trong mail.example.com',
      ),
      _part(
        'Hostname',
        inspected.hostname,
        'Tên máy chủ mà URL trỏ tới, hoặc địa chỉ IP.',
        'mail.example.com',
      ),
      _part(
        'Public suffix',
        suffixStart < 0 ? 'Không có' : domain!.substring(suffixStart + 1),
        'Phần hậu tố dưới đó có thể đăng ký tên miền. Hậu tố có thể gồm nhiều cấp.',
        'com.vn',
      ),
      if (port != null)
        _part('Port', port, 'Số cổng nối tới dịch vụ trên máy chủ.', '8443'),
      _part(
        'Path',
        inspected.path.isEmpty ? '/' : inspected.path,
        'Vị trí tài nguyên hoặc trang trên máy chủ. Tên thương hiệu trong path có thể do người tạo URL đặt.',
        '/account/help',
      ),
      _part(
        'Query',
        uri?.hasQuery == true ? 'Có · đã ẩn' : 'Không có',
        'Dữ liệu sau dấu ?. Tham số đôi khi chứa mã phiên hoặc thông tin cá nhân.',
        '?q=…',
      ),
      _part(
        'Fragment',
        uri?.hasFragment == true ? 'Có · đã ẩn' : 'Không có',
        'Phần sau dấu #, thường trỏ đến nội dung cụ thể trong trang.',
        '#huong-dan',
      ),
      if (uri?.userInfo.isNotEmpty == true)
        _part(
          'Thông tin đăng nhập',
          'Đã ẩn',
          'Đoạn đứng trước dấu @ trong authority. Đọc hostname sau dấu @ để biết máy chủ đích.',
          'https://…@example.com',
        ),
    ];
  }

  @override
  void didUpdateWidget(UrlXray oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.input != widget.input) _selected = 0;
  }

  @override
  Widget build(BuildContext context) {
    final inspected = widget.inspection;
    final palette = GuardPalette.of(context);
    final parts = _parts;
    final detail = parts[_selected];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('URL X-Ray'),
        const SizedBox(height: 6),
        Text(
          'Domain đăng ký thực tế: ${inspected.domain ?? 'Không có'}',
          style: TextStyle(fontWeight: FontWeight.w700, color: palette.primary),
        ),
        const SizedBox(height: 5),
        Text(
          'Chọn một thành phần để xem ý nghĩa.',
          style: TextStyle(color: palette.muted),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var i = 0; i < parts.length; i++)
              Semantics(
                selected: _selected == i,
                child: OutlinedButton(
                  key: ValueKey('xray-part-$i'),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: i == _selected
                        ? palette.signalSurface
                        : palette.surface,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                  onPressed: () => setState(() => _selected = i),
                  child: Text(
                    '${parts[i].name} · ${parts[i].value}',
                    style: TextStyle(
                      fontWeight: i == 0 ? FontWeight.w700 : FontWeight.w400,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Semantics(
          liveRegion: true,
          child: WorkspaceCard(
            padding: const EdgeInsets.all(14),
            background: palette.panel,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${detail.name} · ${detail.value}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 5),
                Text(detail.explanation),
                const SizedBox(height: 4),
                Text(
                  'Ví dụ ${detail.example}',
                  style: TextStyle(color: palette.muted),
                ),
              ],
            ),
          ),
        ),
        if (inspected.isIp) ...[
          const SizedBox(height: 10),
          const WorkspaceNotice(
            'URL trỏ tới địa chỉ IP. Hãy xác minh máy chủ đích trước khi mở.',
          ),
        ],
        if (inspected.features['idna_flag'] == 1) ...[
          const SizedBox(height: 10),
          const WorkspaceNotice(
            'Có tên miền Unicode hoặc Punycode. So sánh kỹ các ký tự nếu tên nhìn quen thuộc.',
          ),
        ],
      ],
    );
  }
}

class BrandFindings extends StatelessWidget {
  const BrandFindings({super.key, required this.inspection});

  final Inspection inspection;

  static const _ruleNames = {
    'brand_in_domain': 'Thương hiệu trong domain',
    'brand_in_subdomain': 'Thương hiệu trong subdomain',
    'brand_in_path': 'Thương hiệu trong path',
    'brand_domain_mismatch': 'Tên thương hiệu khác domain tham chiếu',
    'brand_typo_score': 'Chuỗi gần giống thương hiệu',
    'homoglyph_brand_hit': 'Ký tự có thể gây nhầm lẫn',
    'susp_token': 'Từ khóa theo quy tắc',
  };

  @override
  Widget build(BuildContext context) {
    final i = inspection;
    final palette = GuardPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Brand Detector'),
        const SizedBox(height: 6),
        Text(
          '${i.catalogVersion} · ${i.referenceBrands} thương hiệu',
          style: TextStyle(color: palette.muted),
        ),
        if (i.catalogStatus == 'expanded')
          Text(
            'Danh mục cho người dùng Việt Nam',
            style: TextStyle(color: palette.muted),
          ),
        if (i.catalogStatus == 'fallback_v1')
          const WorkspaceNotice(
            'Danh mục mở rộng chưa sẵn sàng. Đang dùng danh mục tham chiếu gốc.',
            warning: true,
          ),
        const SizedBox(height: 10),
        if (i.officialBrands.isEmpty)
          const Text('Không khớp domain chính thức trong danh mục.')
        else if (i.officialDetails.isEmpty)
          Text('Khớp domain tham chiếu: ${i.officialBrands.join(', ')}')
        else
          for (final brand in i.officialDetails)
            Text(
              'Khớp domain chính thức · ${brand['brand_name']} (${(brand['official_domains'] as List).join(', ')})',
            ),
        if (i.matches.isEmpty && i.officialBrands.isEmpty)
          Text(
            'Chưa nhận diện được tín hiệu thương hiệu.',
            style: TextStyle(color: palette.muted),
          ),
        for (final match in i.matches) ...[
          const Divider(height: 18),
          Text(
            '${match['zone'] == 'query' && match['rule'] == 'brand_in_path' ? 'Thương hiệu trong query' : _ruleNames[match['rule']] ?? match['rule']}'
            ' · ${match['brand_name'] == '' ? match['key'] : match['brand_name']}',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          Text(
            match['zone'] == 'query'
                ? 'Chuỗi đối chiếu đã ẩn.'
                : 'Chuỗi đối chiếu: ${match['text']}',
          ),
          if (match['distance'] != null)
            Text('Khoảng cách chỉnh sửa: ${match['distance']}'),
          if (match['rule'] == 'brand_domain_mismatch' &&
              (match['official_domains'] as List?)?.isNotEmpty == true)
            Text(
              'Domain tham chiếu: ${(match['official_domains'] as List).join(', ')}',
            ),
        ],
        const SizedBox(height: 14),
        const WorkspaceNotice(
          'Brand Detector đối chiếu URL theo quy tắc danh mục. Nhãn phân loại URL đến từ Teacher.',
        ),
        const SizedBox(height: 10),
        Text(
          'SHA-256 danh mục · ${i.referenceSha}',
          style: TextStyle(color: palette.muted, fontSize: 13),
        ),
      ],
    );
  }
}
