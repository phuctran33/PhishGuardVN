import 'package:flutter/material.dart';
import 'package:phishguard_features/phishguard_features.dart';

import 'app_theme.dart';
import 'offline_brand_catalog.dart';

/// Trạng thái hiển thị của khối Brand Detector.
enum BrandPanelStatus {
  /// Extractor E2 / brand reference chưa nạp được.
  unavailable,

  /// Chưa có URL nào được phân tích hoặc xem X-Ray.
  idle,

  /// URL không phân tích được cấu trúc nên không có gì để quét.
  invalidUrl,

  /// Quét xong, xem `inspection`.
  ready,

  /// Quét ném lỗi bất thường.
  error,
}

/// Brand Detector offline: tín hiệu thương hiệu theo quy tắc từ brand reference đóng gói sẵn.
///
/// Bằng chứng từ các vùng URL và miền tham chiếu trong danh mục offline.
class BrandPanel extends StatelessWidget {
  const BrandPanel({
    super.key,
    this.status = BrandPanelStatus.idle,
    this.inspection,
    this.catalog,
    this.catalogInspection,
  }) : assert(status != BrandPanelStatus.ready || inspection != null);

  final BrandPanelStatus status;
  final UrlInspection? inspection;
  final OfflineBrandCatalog? catalog;
  final CatalogInspection? catalogInspection;

  @override
  Widget build(BuildContext context) {
    final colors = PgColors.of(context);
    return PgPanel(
      key: const Key('brand_panel'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const PgIconTile(icon: Icons.verified_user_outlined, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Brand Detector · quy tắc',
                  style: TextStyle(
                    color: colors.ink,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (catalog != null && catalogInspection != null)
            ..._catalogBody(context, catalog!, catalogInspection!)
          else
            ..._body(colors),
        ],
      ),
    );
  }

  List<Widget> _catalogBody(
    BuildContext context,
    OfflineBrandCatalog catalog,
    CatalogInspection inspection,
  ) {
    final evidence = inspection.signals;
    return [
      if (!inspection.scope.complete)
        const Text('Mới quét một phần URL do giới hạn phân tích.'),
      if (evidence.isEmpty && inspection.scope.complete)
        const Text('Chưa nhận diện được tín hiệu thương hiệu.'),
      for (final entry in evidence)
        Padding(
          key: Key('brand_catalog_${entry.id}_${entry.kind}_${entry.zone}'),
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                entry.brand.name,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              Text('${entry.kind} · ${entry.zone}'),
              Text(
                entry.brand.domains.join(', '),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      if (inspection.findingsTruncated)
        const Text('Một số mục bằng chứng vượt giới hạn hiển thị.'),
      ExpansionTile(
        key: const Key('brand_catalog_details'),
        tilePadding: EdgeInsets.zero,
        title: const Text('Chi tiết danh mục'),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${catalog.version} · ${catalog.brands.length} thương hiệu · offline',
          ),
          SelectableText('SHA-256 danh mục · ${catalog.sha256}'),
          const Text(
            'Đối chiếu tên, từ ghép, lỗi gõ và ký tự dễ nhầm trong URL.',
          ),
        ],
      ),
    ];
  }

  List<Widget> _body(PgColors colors) {
    switch (status) {
      case BrandPanelStatus.unavailable:
        return [
          _line(
            'Brand Detector không khả dụng: extractor E2 hoặc brand reference chưa nạp được.',
            color: colors.warning,
          ),
        ];
      case BrandPanelStatus.idle:
        return [
          _line(
            'Phân tích URL hoặc bấm Xem X-Ray để xem tín hiệu thương hiệu theo quy tắc, chạy offline.',
            color: colors.ink,
            size: 14,
          ),
          const SizedBox(height: 6),
          _line(_separationNote),
        ];
      case BrandPanelStatus.invalidUrl:
        return [
          _line(
            'Không kiểm tra được thương hiệu vì URL không phân tích được cấu trúc.',
            color: colors.ink,
            size: 14,
          ),
          const SizedBox(height: 6),
          _line(_separationNote),
        ];
      case BrandPanelStatus.error:
        return [
          _line(
            'Brand Detector gặp lỗi bất thường khi kiểm tra URL này. Kết quả của engine không bị ảnh hưởng.',
            color: colors.warning,
          ),
        ];
      case BrandPanelStatus.ready:
        return _ready(colors, inspection!);
    }
  }

  List<Widget> _ready(PgColors colors, UrlInspection r) {
    final official = r.officialBrands;
    return [
      _line('brand-reference-v1 · ${r.referenceBrands} thương hiệu · offline'),
      const SizedBox(height: 10),
      ..._officialLines(colors, official),
      if (r.matches.isEmpty && official.isEmpty)
        _line(
          'Chưa nhận diện được tín hiệu thương hiệu.',
          color: colors.ink,
          size: 14,
        ),
      for (var i = 0; i < r.matches.length; i++)
        _match(colors, i, r.matches[i]),
      const SizedBox(height: 10),
      _line(
        'Các tín hiệu quy tắc không phải dự đoán hay giải thích nội tại ML. '
        'Tên xuất hiện trong path hoặc query có thể không liên quan đến chủ domain.',
        color: colors.warning,
      ),
      const SizedBox(height: 6),
      _line(
        'Khớp domain trong danh mục không chứng nhận website an toàn hay quyền sở hữu hiện tại.',
      ),
      const SizedBox(height: 6),
      _line(_separationNote),
      const SizedBox(height: 8),
      SelectableText(
        'SHA-256 danh mục · ${r.referenceSha256}',
        style: TextStyle(color: colors.muted, fontSize: 11, height: 1.5),
      ),
    ];
  }

  List<Widget> _officialLines(PgColors colors, List<Brand> official) {
    if (official.isEmpty) {
      return [
        Padding(
          key: const Key('brand_not_official'),
          padding: const EdgeInsets.only(bottom: 4),
          child: _line(
            'Không khớp domain chính thức trong danh mục.',
            color: colors.ink,
            size: 14,
          ),
        ),
      ];
    }
    return [
      for (final b in official)
        Padding(
          key: Key('brand_official_${b.brandId}'),
          padding: const EdgeInsets.only(bottom: 4),
          child: _line(
            'Khớp domain chính thức · ${b.canonicalName} (${(b.officialDomains.toList()..sort()).join(', ')})',
            color: colors.teal,
            size: 14,
            bold: true,
          ),
        ),
    ];
  }

  Widget _match(PgColors colors, int index, BrandMatch m) {
    final title =
        '${_ruleLabel(m.rule)} · ${m.brandName.isEmpty ? m.key : m.brandName}';
    return Padding(
      key: Key('brand_match_$index'),
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: colors.ink,
              fontWeight: FontWeight.w700,
              fontSize: 14,
              height: 1.4,
            ),
          ),
          _detail(colors, 'Vị trí: ${_zoneLabel(m.zone)}'),
          _detail(colors, 'Chuỗi đối chiếu: ${m.text}'),
          if (m.distance != null)
            _detail(colors, 'Khoảng cách chỉnh sửa: ${m.distance}'),
          if (m.rule == 'brand_domain_mismatch' && m.officialDomains.isNotEmpty)
            _detail(
              colors,
              'Domain tham chiếu: ${m.officialDomains.join(', ')}',
            ),
        ],
      ),
    );
  }

  static const String _separationNote =
      'Khối này tách biệt với nhãn của Student hoặc Teacher.';

  static Widget _line(
    String text, {
    Color? color,
    double size = 12,
    bool bold = false,
  }) => Text(
    text,
    style: TextStyle(
      color: color,
      fontSize: size,
      height: 1.5,
      fontWeight: bold ? FontWeight.w700 : FontWeight.normal,
    ),
  );

  static Widget _detail(PgColors colors, String text) => Text(
    text,
    style: TextStyle(color: colors.muted, fontSize: 13, height: 1.5),
  );

  /// Tên hiển thị của quy tắc, cùng thuật ngữ với Web.
  static String _ruleLabel(String rule) {
    switch (rule) {
      case 'brand_in_domain':
        return 'Thương hiệu trong domain';
      case 'brand_in_subdomain':
        return 'Thương hiệu trong subdomain';
      case 'brand_in_path':
        return 'Thương hiệu trong path hoặc query';
      case 'brand_domain_mismatch':
        return 'Tên thương hiệu khác domain tham chiếu';
      case 'brand_typo_score':
        return 'Chuỗi gần giống thương hiệu';
      case 'homoglyph_brand_hit':
        return 'Ký tự có thể gây nhầm lẫn';
      case 'susp_token':
        return 'Từ khóa theo quy tắc';
      default:
        return rule;
    }
  }

  static String _zoneLabel(String zone) {
    switch (zone) {
      case 'domain':
        return 'Nhãn domain đăng ký';
      case 'subdomain':
        return 'Subdomain';
      case 'path':
        return 'Path hoặc query';
      default:
        return zone;
    }
  }
}
