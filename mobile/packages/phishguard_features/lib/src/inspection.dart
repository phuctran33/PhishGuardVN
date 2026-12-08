/// Port của url_inspection.inspect_url (phần quy tắc, không có mô hình ML, không mạng).
///
/// Kết quả này là bằng chứng theo quy tắc từ brand reference đóng gói sẵn. Nó KHÔNG phải nhãn
/// phishing/benign và không được trộn với kết quả của Student hoặc Teacher.
import 'brand.dart';
import 'url_parser.dart';

/// Một tín hiệu thương hiệu: sự kiện của `_scan` kèm tên brand và domain chính thức tham chiếu.
class BrandMatch {
  const BrandMatch({
    required this.rule,
    required this.brandId,
    required this.brandName,
    required this.key,
    required this.text,
    required this.value,
    required this.zone,
    this.distance,
    this.officialDomains = const [],
  });

  final String rule;
  final String brandId;

  /// Rỗng với susp_token (không gắn với brand nào).
  final String brandName;
  final String key;
  final String text;
  final double value;

  /// domain | subdomain | path (xem [BrandEvent.zone]).
  final String zone;

  /// Chỉ có với brand_typo_score.
  final int? distance;

  /// Domain chính thức của brand theo reference (đã sắp xếp), rỗng với susp_token.
  final List<String> officialDomains;
}

class UrlInspection {
  const UrlInspection({
    required this.parsed,
    required this.brandFeatures,
    required this.matches,
    required this.officialBrands,
    required this.referenceSha256,
    required this.referenceBrands,
  });

  final ParsedUrl parsed;

  /// 8 brand feature, đúng giá trị của extractor E2 (cùng một lần quét).
  final Map<String, double> brandFeatures;
  final List<BrandMatch> matches;

  /// Các brand mà domain đăng ký của URL nằm trong danh sách domain chính thức.
  final List<Brand> officialBrands;
  final String referenceSha256;
  final int referenceBrands;
}

/// Kiểm tra theo quy tắc cho một URL đã parse. Trả null nếu URL không hợp lệ
/// (Python ném ValueError("Invalid URL")).
UrlInspection? inspectParsedUrl(ParsedUrl parsed, BrandReference reference) {
  if (!parsed.isValid) return null;
  final events = <BrandEvent>[];
  final vector = scanBrandFeatures(parsed, reference, events: events);
  final byId = {for (final b in reference.brands) b.brandId: b};
  final reg = parsed.registrableDomain;
  return UrlInspection(
    parsed: parsed,
    brandFeatures: {
      for (var i = 0; i < brandFeatureOrder.length; i++) brandFeatureOrder[i]: vector[i]
    },
    matches: [
      for (final e in events)
        BrandMatch(
          rule: e.rule,
          brandId: e.brandId,
          brandName: byId[e.brandId]?.canonicalName ?? '',
          key: e.key,
          text: e.text,
          value: e.value,
          zone: e.zone,
          distance: e.distance,
          officialDomains: byId[e.brandId] == null
              ? const <String>[]
              : (byId[e.brandId]!.officialDomains.toList()..sort()),
        ),
    ],
    officialBrands: [
      if (reg != null)
        for (final b in reference.brands)
          if (b.officialDomains.contains(reg)) b
    ],
    referenceSha256: reference.sha256Hex,
    referenceBrands: reference.nBrands,
  );
}
