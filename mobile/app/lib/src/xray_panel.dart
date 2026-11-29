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
          const Row(
            children: [
              PgIconTile(icon: Icons.travel_explore_rounded, size: 36),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'URL X-Ray',
                  style: TextStyle(
                    color: PgColors.teal,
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
            const Text(
              'Không phân tích được cấu trúc URL.',
              style: TextStyle(
                color: PgColors.ink,
                fontWeight: FontWeight.w700,
                fontSize: 14,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              describeError(p.errorReason),
              style: const TextStyle(
                color: PgColors.muted,
                fontSize: 13,
                height: 1.5,
              ),
            ),
          ] else ...[
            SelectableText(
              'Domain đăng ký thực tế: ${p.registrableDomain ?? 'Không có (URL là địa chỉ IP)'}',
              style: const TextStyle(
                color: PgColors.ink,
                fontWeight: FontWeight.w700,
                fontSize: 15,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 8),
            SelectableText('Hostname: ${p.hostname}', style: _detailStyle),
            SelectableText(
              'Subdomain: ${p.subdomain.isEmpty ? '(rỗng)' : p.subdomain}',
              style: _detailStyle,
            ),
            SelectableText(
              'Path: ${p.path.isEmpty ? '/' : p.path}',
              style: _detailStyle,
            ),
            if (p.isIp)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'URL dùng địa chỉ IP, không có domain đăng ký để so sánh.',
                  style: _noteStyle,
                ),
              ),
            if (map != null && map['idna_flag'] == 1)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'Hostname có nhãn IDNA/Punycode (xn--); kiểm tra ký tự giả mạo.',
                  style: _noteStyle,
                ),
              ),
          ],
          if (map != null) _e2Details(context, map),
        ],
      ),
    );
  }

  static const TextStyle _detailStyle =
      TextStyle(color: PgColors.muted, fontSize: 13, height: 1.6);
  static const TextStyle _noteStyle =
      TextStyle(color: PgColors.warning, fontSize: 13, height: 1.5);

  Widget _e2Details(BuildContext context, Map<String, double> map) {
    final p = result.parsed;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Divider(color: PgColors.line, height: 16),
          ExpansionTile(
            key: const Key('e2_details_tile'),
            title: const Text(
              'Chi tiết đặc trưng E2 (20)',
              style: TextStyle(
                color: PgColors.ink,
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
            ),
            tilePadding: EdgeInsets.zero,
            iconColor: PgColors.teal,
            collapsedIconColor: PgColors.muted,
            shape: const Border(),
            collapsedShape: const Border(),
            childrenPadding: const EdgeInsets.only(bottom: 4),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(
                key: const Key('result_ok'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SelectableText('Host: ${p.hostname}', style: _detailStyle),
                  SelectableText(
                    p.registrableDomain != null
                        ? 'Tên miền đăng ký: ${p.registrableDomain}'
                        : 'Tên miền đăng ký: (không có, URL là địa chỉ IP)',
                    style: _detailStyle,
                  ),
                  SelectableText(
                    'Subdomain: ${p.subdomain.isEmpty ? '(rỗng)' : p.subdomain}',
                    style: _detailStyle,
                  ),
                  if (p.schemeWasAdded)
                    const Text(
                      'Đã tự thêm http:// để phân tích.',
                      style: _noteStyle,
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
                style: pgSecondaryButtonStyle(),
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
          style: const TextStyle(
            color: PgColors.teal,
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
            style: const TextStyle(
              fontFamily: 'monospace',
              color: PgColors.ink,
              fontSize: 13,
            ),
          ),
          subtitle: Text(
            featureDescriptions[name] ?? '',
            style: const TextStyle(
              color: PgColors.muted,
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
                  ? PgColors.teal
                  : PgColors.ink,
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
    messenger.showSnackBar(
      SnackBar(
        content: const Text(
          'Đã sao chép JSON đặc trưng E2',
          style: TextStyle(color: PgColors.ink),
        ),
        backgroundColor: PgColors.surface,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: PgColors.line),
        ),
      ),
    );
  }
}
