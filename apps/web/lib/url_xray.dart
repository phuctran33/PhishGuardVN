import 'package:flutter/material.dart';

import 'api_client.dart';
import 'guard_theme.dart';
import 'inspection_models.dart';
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
  const UrlXray({
    super.key,
    required this.inspection,
    required this.input,
    this.private = false,
  });

  final Inspection inspection;
  final String input;
  final bool private;

  @override
  State<UrlXray> createState() => _UrlXrayState();
}

class _UrlXrayState extends State<UrlXray> {
  int _selected = 0;
  int? _hovered;

  String get _path {
    final uri = Uri.tryParse(urlForDisplay(widget.input.trim()));
    final value = uri?.path ?? widget.inspection.path;
    if (value.isEmpty) return '/';
    return widget.private && value != '/' ? '/…' : value;
  }

  List<_Part> get _parts {
    final inspected = widget.inspection;
    final anatomy = inspected.anatomy;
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
    final port =
        anatomy?.port?.toString() ??
        (uri?.hasPort == true
            ? uri!.port.toString()
            : RegExp(r'^(?:\[[^\]]+\]|[^:]+):([0-9]+)$')
                  .firstMatch(authority ?? '')
                  ?.group(1));
    final domain = inspected.domain;
    final suffixStart = domain?.indexOf('.') ?? -1;
    return [
      _part(
        'Domain đăng ký',
        widget.private && domain != null ? 'Đã ẩn' : domain ?? 'Không có',
        'Đọc phần này để nhận diện tên miền thật. Tên thương hiệu ở subdomain hoặc path dễ làm bạn đọc nhầm.',
        'Trong mail.example.com, domain đăng ký là example.com.',
      ),
      _part(
        'Scheme',
        inferredScheme
            ? 'http (API bổ sung)'
            : (anatomy?.scheme ?? uri?.scheme ?? 'Không xác định'),
        'Giao thức quy định cách kết nối. HTTPS mã hóa kết nối tới hostname.',
        'https',
      ),
      _part(
        'Subdomain',
        inspected.subdomain.isEmpty
            ? 'Không có'
            : (widget.private ? 'Đã ẩn' : inspected.subdomain),
        'Phần đứng trước domain đăng ký, thường dùng để đặt tên cho một dịch vụ.',
        'mail trong mail.example.com',
      ),
      _part(
        'Hostname',
        widget.private ? 'Đã ẩn' : inspected.hostname,
        'Tên máy chủ mà URL trỏ tới, hoặc địa chỉ IP.',
        'mail.example.com',
      ),
      _part(
        'Public suffix',
        anatomy?.suffix ??
            (suffixStart < 0 ? 'Không có' : domain!.substring(suffixStart + 1)),
        'Phần hậu tố dưới đó có thể đăng ký tên miền. Hậu tố có thể gồm nhiều cấp.',
        'com.vn',
      ),
      if (port != null)
        _part('Port', port, 'Số cổng nối tới dịch vụ trên máy chủ.', '8443'),
      _part(
        'Path',
        _path,
        'Vị trí tài nguyên hoặc trang trên máy chủ. Tên thương hiệu trong path có thể do người tạo URL đặt.',
        '/account/help',
      ),
      _part(
        'Query',
        (anatomy?.queryPresent ?? uri?.hasQuery ?? false)
            ? 'Có · đã ẩn'
            : 'Không có',
        'Dữ liệu sau dấu ?. Tham số đôi khi chứa mã phiên hoặc thông tin cá nhân.',
        '?q=…',
      ),
      _part(
        'Fragment',
        (anatomy?.fragmentPresent ?? uri?.hasFragment ?? false)
            ? 'Có · đã ẩn'
            : 'Không có',
        'Phần sau dấu #, thường trỏ đến nội dung cụ thể trong trang.',
        '#huong-dan',
      ),
      if (anatomy?.userinfoPresent ?? (uri?.userInfo.isNotEmpty == true))
        _part(
          'Thông tin đăng nhập',
          'Đã ẩn',
          'Đoạn đứng trước dấu @ trong authority. Đọc hostname sau dấu @ để biết máy chủ đích.',
          'https://…@example.com',
        ),
    ];
  }

  Widget _anatomy(List<_Part> parts, GuardPalette palette) {
    final checked = widget.inspection;
    final uri = Uri.tryParse(urlForDisplay(widget.input.trim()));
    final v3 = checked.anatomy;
    final domain = checked.domain;
    final domainLabel = domain?.split('.').first;
    final suffix = v3?.suffix ?? (domain?.split('.').skip(1).join('.'));
    final port = parts.where((part) => part.name == 'Port').firstOrNull?.value;
    final chunks = <(String, String)>[
      ('Scheme', '${v3?.scheme ?? uri?.scheme ?? 'http'}://'),
      if (v3?.userinfoPresent ?? (uri?.userInfo.isNotEmpty == true))
        ('Thông tin đăng nhập', '…@'),
      if (checked.isIp)
        (
          'Hostname',
          widget.private
              ? '…'
              : (checked.hostname.contains(':')
                    ? '[${checked.hostname}]'
                    : checked.hostname),
        )
      else ...[
        if (checked.subdomain.isNotEmpty)
          ('Subdomain', widget.private ? '….' : '${checked.subdomain}.'),
        (
          'Domain đăng ký',
          widget.private ? '…' : domainLabel ?? checked.hostname,
        ),
        if (suffix?.isNotEmpty == true) ('Public suffix', '.$suffix'),
      ],
      if (port != null) ('Port', ':$port'),
      ('Path', _path),
      if (v3?.queryPresent ?? (uri?.hasQuery == true)) ('Query', '?…'),
      if (v3?.fragmentPresent ?? (uri?.hasFragment == true)) ('Fragment', '#…'),
    ];
    return WorkspaceCard(
      background: palette.panel,
      padding: const EdgeInsets.all(10),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final (name, value) in chunks)
            Builder(
              builder: (_) {
                final index = parts.indexWhere((part) => part.name == name);
                final selected = index == _selected || index == _hovered;
                final color = switch (name) {
                  'Domain đăng ký' => palette.primary,
                  'Public suffix' || 'Scheme' => palette.info,
                  _ => palette.ink,
                };
                return TextButton(
                  onHover: (active) =>
                      setState(() => _hovered = active ? index : null),
                  onPressed: () => setState(() => _selected = index),
                  style: TextButton.styleFrom(
                    foregroundColor: color,
                    backgroundColor: selected
                        ? palette.surface
                        : Colors.transparent,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 6,
                    ),
                  ),
                  child: Semantics(
                    label: '$name $value',
                    excludeSemantics: true,
                    child: Text(
                      value,
                      style: TextStyle(
                        fontWeight: name == 'Domain đăng ký'
                            ? FontWeight.w700
                            : FontWeight.w400,
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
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
          'Domain đăng ký thực tế: ${widget.private && inspected.domain != null ? 'Đã ẩn' : inspected.domain ?? 'Không có'}',
          style: TextStyle(fontWeight: FontWeight.w700, color: palette.primary),
        ),
        const SizedBox(height: 5),
        Text(
          'Chọn một thành phần để xem ý nghĩa.',
          style: TextStyle(color: palette.muted),
        ),
        const SizedBox(height: 12),
        _anatomy(parts, palette),
        const SizedBox(height: 10),
        if (inspected.anatomy?.provider case final provider?) ...[
          WorkspaceNotice(
            'Hậu tố dùng chung · $provider\nSite · ${widget.private ? 'Đã ẩn' : inspected.anatomy?.tenant ?? 'Không có tenant'}',
          ),
          const SizedBox(height: 10),
        ],
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var i = 0; i < parts.length; i++)
              Semantics(
                selected: _selected == i,
                child: OutlinedButton(
                  key: ValueKey('xray-part-$i'),
                  onHover: (active) =>
                      setState(() => _hovered = active ? i : null),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: i == _selected || i == _hovered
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
          if (inspected.anatomy case final anatomy? when !widget.private)
            Text(
              'Unicode · ${anatomy.unicodeHostname}\nASCII/Punycode · ${anatomy.hostname}',
            ),
        ],
      ],
    );
  }
}

class BrandFindings extends StatelessWidget {
  const BrandFindings({
    super.key,
    required this.inspection,
    this.private = false,
  });

  final Inspection inspection;
  final bool private;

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
    if (inspection.engineVersion != null) return _grouped(context);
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
            private || match['zone'] == 'query'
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

  Widget _grouped(BuildContext context) {
    final palette = GuardPalette.of(context);
    final actual = inspection.anatomy?.site ?? inspection.domain;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Brand Detector'),
        Text(
          '${inspection.catalogVersion} · ${inspection.referenceBrands} thương hiệu',
        ),
        const SizedBox(height: 12),
        if (actual != null && !private) Text('Domain đang kiểm tra · $actual'),
        if (inspection.findings.isEmpty)
          const WorkspaceNotice(
            'Chưa nhận diện được thương hiệu trong URL. Hãy đọc tên miền đích và kết quả Teacher.',
          ),
        for (final finding in inspection.findings) ...[
          const SizedBox(height: 9),
          WorkspaceCard(
            padding: const EdgeInsets.all(13),
            background: palette.surface,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionTitle(finding.name, level: 3),
                const SizedBox(height: 6),
                for (final (index, item) in finding.evidence.indexed)
                  if (index == 0)
                    _evidence(context, item)
                  else
                    ExpansionTile(
                      title: Text(item.kind.label),
                      childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                      children: [_evidence(context, item, showTitle: false)],
                    ),
                const SizedBox(height: 6),
                Text(
                  'Domain tham chiếu · ${finding.domains.join(', ')}',
                  style: TextStyle(color: palette.muted),
                ),
              ],
            ),
          ),
        ],
        if (inspection.truncated)
          const Text('Đang hiển thị các nhóm bằng chứng ưu tiên.'),
        const SizedBox(height: 10),
        const WorkspaceNotice(
          'Brand Detector đối chiếu URL theo quy tắc danh mục. Nhãn phân loại URL đến từ Teacher.',
        ),
        ExpansionTile(
          title: const Text('Phiên bản và dấu vân tay catalog'),
          children: [
            ListTile(
              title: Text(inspection.engineVersion!),
              subtitle: Text('SHA-256 ${inspection.referenceSha}'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _evidence(
    BuildContext context,
    BrandEvidence item, {
    bool showTitle = true,
  }) {
    final palette = GuardPalette.of(context);
    final color = item.kind.review ? palette.warning : palette.info;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showTitle)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                item.kind.review
                    ? Icons.find_in_page_outlined
                    : Icons.info_outline,
                size: 19,
                color: color,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  item.kind.label,
                  style: TextStyle(color: color, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        const SizedBox(height: 4),
        Text('${item.location} · ${item.explanation}'),
        if (item.alias case final alias?) Text('Đối chiếu · $alias'),
        if (!private &&
            item.kind == EvidenceKind.possibleLookalike &&
            item.observed != null)
          _characters(item.observed!, item.alias ?? '', palette),
        if (item.distance case final distance?)
          Text('Khoảng cách chỉnh sửa · $distance'),
        if (item.scripts.length > 1)
          Text('Hệ chữ trong nhãn · ${item.scripts.join(', ')}'),
        if (item.relationshipSource case final source?)
          SelectableText('Nguồn xác minh ngữ cảnh · $source'),
        Text(item.rule, style: TextStyle(fontSize: 12, color: palette.muted)),
      ],
    );
  }

  Widget _characters(String actual, String reference, GuardPalette palette) {
    final expected = reference.toLowerCase().runes.toList();
    return Text.rich(
      TextSpan(
        text: 'Nhãn hostname · ',
        children: [
          for (final (i, point) in actual.runes.indexed)
            TextSpan(
              text: String.fromCharCode(point),
              style: TextStyle(
                backgroundColor: i >= expected.length || expected[i] != point
                    ? palette.warningSurface
                    : null,
                fontWeight: i >= expected.length || expected[i] != point
                    ? FontWeight.w700
                    : FontWeight.w400,
              ),
            ),
        ],
      ),
    );
  }
}
