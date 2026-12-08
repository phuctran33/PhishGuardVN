import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phishguard_features/phishguard_features.dart';

import 'app_theme.dart';
import 'feature_info.dart';

/// URL X-Ray offline: cấu trúc URL theo parser E2 của app, không phụ thuộc
/// engine phân loại đang chọn và không đưa ra nhãn phishing/benign.
///
/// Hiển thị cùng các trường với X-Ray trên Web (domain đăng ký thực tế,
/// hostname, subdomain, path, ghi chú IP và IDNA). Chi tiết 20 đặc trưng E2 nằm
/// trong một mục có thể mở rộng.
class XRayPanel extends StatelessWidget {
  const XRayPanel({
    super.key,
    required this.result,
    required this.submittedUrl,
  });

  final FeatureResult result;
  final String submittedUrl;

  @override
  Widget build(BuildContext context) {
    final p = result.parsed;
    final map = result.toMap();
    return PgPanel(
      key: const Key('xray_panel'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const PgIconTile(icon: Icons.travel_explore_rounded, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'URL X-Ray',
                  style: TextStyle(
                    color: PgColors.of(context).teal,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    letterSpacing: .6,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (!p.isValid) ...[
            Text(
              'Không phân tích được cấu trúc URL.',
              style: TextStyle(
                color: PgColors.of(context).ink,
                fontWeight: FontWeight.w700,
                fontSize: 14,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              describeError(p.errorReason),
              style: TextStyle(
                color: PgColors.of(context).muted,
                fontSize: 13,
                height: 1.5,
              ),
            ),
          ] else ...[
            SelectableText(
              'Domain đăng ký thực tế: ${p.registrableDomain ?? 'Không có (URL là địa chỉ IP)'}',
              style: TextStyle(
                color: PgColors.of(context).ink,
                fontWeight: FontWeight.w700,
                fontSize: 15,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 8),
            SelectableText('Hostname: ${p.hostname}',
                style: _detailStyle(context)),
            SelectableText(
              'Subdomain: ${p.subdomain.isEmpty ? '—' : p.subdomain}',
              style: _detailStyle(context),
            ),
            SelectableText(
              'Path: ${p.path.isEmpty ? '/' : p.path}',
              style: _detailStyle(context),
            ),
            if (submittedUrl.split('#').first.contains('?'))
              Text('Query có tham số · đã ẩn', style: _detailStyle(context)),
            if (submittedUrl.contains('#'))
              Text('Fragment · đã ẩn', style: _detailStyle(context)),
            if (p.port case final port?)
              Text('Cổng: $port', style: _detailStyle(context)),
            if (p.schemeWasAdded)
              Text('Phân tích tên miền với HTTP mặc định.',
                  style: _noteStyle(context)),
            if (p.isIp)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'URL dùng địa chỉ IP, không có domain đăng ký để so sánh.',
                  style: _noteStyle(context),
                ),
              ),
            if (map != null && map['idna_flag'] == 1)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Hostname có nhãn IDNA/Punycode (xn--); kiểm tra ký tự giả mạo.',
                  style: _noteStyle(context),
                ),
              ),
          ],
          if (map != null) _e2Details(context, map),
        ],
      ),
    );
  }

  TextStyle _detailStyle(BuildContext context) =>
      TextStyle(color: PgColors.of(context).muted, fontSize: 13, height: 1.6);
  TextStyle _noteStyle(BuildContext context) =>
      TextStyle(color: PgColors.of(context).warning, fontSize: 13, height: 1.5);

  Widget _e2Details(BuildContext context, Map<String, double> map) {
    final p = result.parsed;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Divider(color: PgColors.of(context).line, height: 16),
          ExpansionTile(
            key: const Key('e2_details_tile'),
            title: Text(
              'Chi tiết đặc trưng E2 (20)',
              style: TextStyle(
                color: PgColors.of(context).ink,
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
            ),
            tilePadding: EdgeInsets.zero,
            iconColor: PgColors.of(context).teal,
            collapsedIconColor: PgColors.of(context).muted,
            shape: const Border(),
            collapsedShape: const Border(),
            childrenPadding: const EdgeInsets.only(bottom: 4),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(
                key: const Key('result_ok'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SelectableText('Host: ${p.hostname}',
                      style: _detailStyle(context)),
                  SelectableText(
                    p.registrableDomain != null
                        ? 'Tên miền đăng ký: ${p.registrableDomain}'
                        : 'Tên miền đăng ký: (không có, URL là địa chỉ IP)',
                    style: _detailStyle(context),
                  ),
                  SelectableText(
                    'Subdomain: ${p.subdomain.isEmpty ? '—' : p.subdomain}',
                    style: _detailStyle(context),
                  ),
                  if (p.schemeWasAdded)
                    Text(
                      'Đã tự thêm http:// để phân tích.',
                      style: _noteStyle(context),
                    ),
                ],
              ),
              ..._featureRows(context, 'Lexical (12 đặc trưng E1)',
                  lexicalFeatureOrder, map, false),
              ..._featureRows(context, 'Brand (8 đặc trưng E2)',
                  brandFeatureOrder, map, true),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const Key('copy_json_button'),
                onPressed: () => _copyJson(context, map),
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: const Text('Sao chép JSON'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _featureRows(
    BuildContext context,
    String title,
    List<String> names,
    Map<String, double> map,
    bool highlightNonZero,
  ) {
    return [
      Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 4),
        child: Text(
          title,
          style: TextStyle(
            color: PgColors.of(context).teal,
            fontWeight: FontWeight.w700,
            fontSize: 13,
            letterSpacing: .3,
          ),
        ),
      ),
      for (final name in names)
        ListTile(
          key: Key('feature_row_$name'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(
            name,
            style: TextStyle(
              fontFamily: 'monospace',
              color: PgColors.of(context).ink,
              fontSize: 13,
            ),
          ),
          subtitle: Text(
            featureDescriptions[name] ?? '',
            style: TextStyle(
              color: PgColors.of(context).muted,
              fontSize: 12,
              height: 1.4,
            ),
          ),
          trailing: Text(
            formatFeature(name, map[name]!),
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 13,
              color: highlightNonZero && map[name] != 0
                  ? PgColors.of(context).teal
                  : PgColors.of(context).ink,
              fontWeight: highlightNonZero && map[name] != 0
                  ? FontWeight.bold
                  : FontWeight.normal,
            ),
          ),
        ),
    ];
  }

  Future<void> _copyJson(BuildContext context, Map<String, double> map) async {
    final messenger = ScaffoldMessenger.of(context);
    final text = const JsonEncoder.withIndent('  ').convert({
      'url': submittedUrl,
      'features': map,
    });
    await Clipboard.setData(ClipboardData(text: text));
    if (!context.mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Đã sao chép JSON đặc trưng E2',
          style: TextStyle(color: PgColors.of(context).ink),
        ),
        backgroundColor: PgColors.of(context).surface,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: PgColors.of(context).line),
        ),
      ),
    );
  }
}
