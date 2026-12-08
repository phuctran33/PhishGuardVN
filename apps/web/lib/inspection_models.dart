class InspectionAnatomy {
  InspectionAnatomy.fromJson(Map<String, dynamic> json)
    : hostname = json['hostname'] as String,
      unicodeHostname = json['unicode_hostname'] as String,
      domain = json['registrable_domain'] as String?,
      subdomain = json['subdomain'] as String,
      suffix = json['public_suffix'] as String?,
      site = json['site_domain'] as String?,
      tenant = json['tenant_domain'] as String?,
      provider = json['provider_suffix'] as String?,
      isIp = json['is_ip'] as bool,
      scheme = json['scheme'] as String,
      schemeWasAdded = json['scheme_was_added'] as bool,
      port = json['port'] as int?,
      pathPresent = json['path_present'] as bool,
      queryPresent = json['query_present'] as bool,
      fragmentPresent = json['fragment_present'] as bool,
      userinfoPresent = json['userinfo_present'] as bool,
      scriptGroups = List<String>.from(json['script_groups'] as List);

  final String hostname, unicodeHostname, subdomain, scheme;
  final String? domain, suffix, site, tenant, provider;
  final bool isIp,
      schemeWasAdded,
      pathPresent,
      queryPresent,
      fragmentPresent,
      userinfoPresent;
  final int? port;
  final List<String> scriptGroups;
}

enum EvidenceKind {
  referenceDomainMatch('reference_domain_match', 'Khớp miền tham chiếu'),
  hostnameBrandMismatch(
    'hostname_brand_mismatch',
    'Tên thương hiệu trên domain khác',
  ),
  possibleLookalike('possible_lookalike', 'Tên nhìn gần giống'),
  contextualMention('contextual_mention', 'Nhắc tên trong nội dung'),
  ambiguousMatch('ambiguous_match', 'Tên có thể trùng nghĩa');

  const EvidenceKind(this.wire, this.label);
  final String wire, label;

  bool get review => this == hostnameBrandMismatch || this == possibleLookalike;
}

class BrandEvidence {
  BrandEvidence.fromJson(Map<String, dynamic> json)
    : kind = EvidenceKind.values.firstWhere(
        (kind) => kind.wire == json['type'],
      ),
      zone = json['zone'] as String,
      rule = json['rule_id'] as String,
      explanation = json['explanation'] as String,
      alias = json['alias'] as String?,
      observed = json['observed'] as String?,
      distance = json['distance'] as int?,
      relationshipSource = json['relationship_source'] as String?,
      scripts = List<String>.from(json['scripts'] as List? ?? const []);

  final EvidenceKind kind;
  final String zone, rule, explanation;
  final String? alias, observed, relationshipSource;
  final int? distance;
  final List<String> scripts;

  String get location => switch (zone) {
    'domain' => 'Domain đăng ký',
    'subdomain' => 'Tên miền con',
    'tenant' => 'Tên site trên nền tảng dùng chung',
    'path' => 'Đường dẫn',
    'query' => 'Tham số URL',
    _ => zone,
  };
}

class BrandFinding {
  BrandFinding.fromJson(Map<String, dynamic> json)
    : id = json['brand_id'] as String,
      name = json['name'] as String,
      domains = List<String>.from(json['reference_domains'] as List),
      evidence = (json['evidence'] as List)
          .map((item) => BrandEvidence.fromJson(item as Map<String, dynamic>))
          .toList(growable: false) {
    if (evidence.isEmpty || evidence.length > 5) {
      throw const FormatException('Unexpected evidence count');
    }
  }

  final String id, name;
  final List<String> domains;
  final List<BrandEvidence> evidence;
}

class CatalogEntry {
  CatalogEntry.fromJson(Map<String, dynamic> json)
    : name = json['name'] as String,
      category = json['category'] as String,
      scope = json['vietnam_scope'] as String,
      domains = List<String>.from(json['domains'] as List),
      approximate = json['approximate'] as bool,
      aliases = (json['aliases'] as List)
          .map(
            (item) => (
              label: item['label'] as String,
              specific: item['specific'] as bool,
            ),
          )
          .toList(growable: false),
      sources = (json['sources'] as List)
          .map(
            (item) => (
              domain: item['domain'] as String,
              url: item['source_url'] as String,
              verifiedAt: item['verified_at'] as String,
            ),
          )
          .toList(growable: false);

  final String name, category, scope;
  final List<String> domains;
  final bool approximate;
  final List<({String label, bool specific})> aliases;
  final List<({String domain, String url, String verifiedAt})> sources;
}

class CatalogPage {
  CatalogPage.fromJson(Map<String, dynamic> json)
    : version = json['catalog_version'] as String,
      reviewedAt = json['reviewed_at'] as String,
      page = json['page'] as int,
      pageSize = json['page_size'] as int,
      total = json['total'] as int,
      stats = json['stats'] as Map<String, dynamic>,
      entries = (json['entries'] as List)
          .map((item) => CatalogEntry.fromJson(item as Map<String, dynamic>))
          .toList(growable: false) {
    if (pageSize < 1 ||
        pageSize > 18 ||
        entries.length > pageSize ||
        total < 0) {
      throw const FormatException('Invalid catalog pagination');
    }
  }

  final String version, reviewedAt;
  final int page, pageSize, total;
  final Map<String, dynamic> stats;
  final List<CatalogEntry> entries;
}
