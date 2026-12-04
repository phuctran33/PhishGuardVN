import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'similar_cases.dart';

class ApiFailure implements Exception {
  const ApiFailure(this.code, this.message);
  final String code;
  final String message;
}

class Prediction {
  const Prediction({
    required this.label,
    required this.model,
    required this.score,
    required this.scoreKind,
    required this.scoreDefinition,
    required this.protocol,
    required this.decisionRule,
    this.threshold,
  });
  final String label;
  final String model;
  final double score;
  final String scoreKind;
  final String scoreDefinition;
  final String protocol;
  final String decisionRule;
  final double? threshold;

  factory Prediction.fromJson(Map<String, dynamic> json) {
    final label = json['label'];
    final kind = json['score_kind'];
    final value = json['score'];
    final rule = json['decision_rule'];
    final threshold = json['threshold'];
    if (!{'benign', 'phishing'}.contains(label) ||
        !{'probability', 'decision_function'}.contains(kind) ||
        value is! num ||
        !value.isFinite ||
        (kind == 'probability' && (value < 0 || value > 1)) ||
        json['model'] is! String ||
        json['score_definition'] is! String ||
        json['protocol'] is! String ||
        !{'estimator.predict', 'score >= threshold'}.contains(rule) ||
        (rule == 'score >= threshold' &&
            (kind != 'probability' ||
                threshold is! num ||
                !threshold.isFinite ||
                threshold < 0 ||
                threshold > 1.0000000000000002)) ||
        (rule == 'estimator.predict' && threshold != null)) {
      throw const FormatException('Unexpected prediction schema');
    }
    return Prediction(
      label: label as String,
      model: json['model'] as String,
      score: value.toDouble(),
      scoreKind: kind as String,
      scoreDefinition: json['score_definition'] as String,
      protocol: json['protocol'] as String,
      decisionRule: rule as String,
      threshold: (threshold as num?)?.toDouble(),
    );
  }
}

class PredictionApi {
  PredictionApi({
    required this.baseUrl,
    http.Client? client,
    this.timeout = const Duration(seconds: 10),
  }) : _client = client ?? http.Client();
  final String baseUrl;
  final Duration timeout;
  final http.Client _client;
  DateTime? _lastReady;
  bool _closed = false;

  bool get usesHttps => Uri.tryParse(baseUrl)?.scheme == 'https';
  bool get needsStartupCheck =>
      usesHttps &&
      (_lastReady == null ||
          DateTime.now().difference(_lastReady!) >=
              const Duration(minutes: 10));

  Uri _endpoint(String path) =>
      Uri.parse('${baseUrl.replaceAll(RegExp(r'/+$'), '')}$path');

  Future<bool> health({void Function()? onStarting}) async {
    if (!usesHttps) return _probeHealth(timeout);
    _lastReady = null;
    // Leave at least a minute between first and last probe even if the
    // provider serves its startup page immediately.
    for (final delay in [0, 2, 4, 8, 12, 16, 20]) {
      if (delay > 0) await Future<void>.delayed(Duration(seconds: delay));
      if (_closed) break;
      try {
        return await _probeHealth(const Duration(seconds: 5));
      } on ApiFailure {
        if (delay == 0) onStarting?.call();
      }
    }
    throw const ApiFailure(
      'BACKEND_UNREACHABLE',
      'Chưa kết nối được máy chủ. Nếu dịch vụ vừa khởi động, hãy thử lại.',
    );
  }

  Future<bool> _probeHealth(Duration limit) async {
    final abort = Completer<void>();
    final timer = Timer(limit, abort.complete);
    final http.Response response;
    try {
      response = await _request(() async {
        final reply = await _client.send(
          http.AbortableRequest(
            'GET',
            _endpoint('/health'),
            abortTrigger: abort.future,
          ),
        );
        return http.Response.fromStream(reply);
      });
    } finally {
      timer.cancel();
    }
    final body = _decode(response);
    if (response.statusCode != 200 || body['model_ready'] is! bool) {
      throw const ApiFailure(
        'INVALID_RESPONSE',
        'Phản hồi máy chủ chưa đúng API contract.',
      );
    }
    final ready = body['model_ready'] as bool;
    _lastReady = ready ? DateTime.now() : null;
    return ready;
  }

  Future<Prediction> predict(String url) async {
    final response = await _request(
      () => _client.post(
        _endpoint('/predict'),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode({'url': url}),
      ),
    );
    final body = _decode(response);
    if (response.statusCode != 200) {
      final error = body['error'];
      if (error is! Map ||
          error['code'] is! String ||
          error['message'] is! String) {
        throw const ApiFailure(
          'INVALID_RESPONSE',
          'Phản hồi máy chủ chưa đúng API contract.',
        );
      }
      final code = error['code'] as String;
      final message = switch (code) {
        'MODEL_UNAVAILABLE' =>
          'Máy chủ chưa sẵn sàng để phân tích. Vui lòng thử lại sau.',
        'INVALID_URL' =>
          'URL không hợp lệ. Hãy kiểm tra tên miền, ký tự và cổng kết nối.',
        'INVALID_REQUEST' => 'Vui lòng nhập URL từ 1 đến 4096 ký tự.',
        _ => 'Chưa thể phân tích đường dẫn lúc này. Vui lòng thử lại.',
      };
      throw ApiFailure(code, message);
    }
    try {
      final prediction = Prediction.fromJson(body);
      _lastReady = DateTime.now();
      return prediction;
    } on FormatException {
      throw const ApiFailure(
        'INVALID_RESPONSE',
        'Phản hồi máy chủ chưa đúng API contract.',
      );
    }
  }

  Future<Inspection> inspect(String url) async {
    final response = await _request(
      () => _client.post(
        _endpoint('/inspect'),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode({'url': url}),
      ),
    );
    final body = _decode(response);
    if (response.statusCode != 200) {
      throw ApiFailure(
        response.statusCode == 422 ? 'INVALID_URL' : 'INSPECTION_UNAVAILABLE',
        response.statusCode == 422
            ? 'URL không hợp lệ. Kiểm tra tên miền, ký tự và cổng.'
            : 'Chưa thể phân tích quy tắc URL. Vui lòng thử lại.',
      );
    }
    try {
      return Inspection.fromJson(body);
    } on FormatException {
      throw const ApiFailure(
        'INVALID_RESPONSE',
        'Phản hồi quy tắc chưa đúng API contract.',
      );
    }
  }

  Future<List<SimilarCase>> similarCases(String url) async {
    final response = await _request(
      () => _client.post(
        _endpoint('/similar-cases'),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode({'url': url}),
      ),
    );
    if (response.statusCode != 200) {
      throw ApiFailure(
        response.statusCode == 422 ? 'INVALID_URL' : 'SIMILAR_UNAVAILABLE',
        response.statusCode == 422
            ? 'URL không hợp lệ để tra cứu ca tương tự.'
            : 'Tra cứu lịch sử chưa sẵn sàng. Vui lòng thử lại.',
      );
    }
    try {
      return SimilarCase.decode(_decode(response));
    } on FormatException {
      throw const ApiFailure(
        'INVALID_RESPONSE',
        'Phản hồi ca tương tự chưa đúng API contract.',
      );
    }
  }

  Map<String, dynamic> _decode(http.Response response) {
    try {
      final value = jsonDecode(utf8.decode(response.bodyBytes));
      if (value is Map<String, dynamic>) return value;
    } on FormatException {
      /* Never render upstream HTML or exception text. */
    }
    throw const ApiFailure(
      'INVALID_RESPONSE',
      'Phản hồi máy chủ chưa đúng API contract.',
    );
  }

  Future<http.Response> _request(Future<http.Response> Function() send) async {
    try {
      return await send().timeout(timeout);
    } on TimeoutException {
      throw const ApiFailure(
        'TIMEOUT',
        'Máy chủ phản hồi chậm. Vui lòng thử lại.',
      );
    } on http.ClientException {
      throw const ApiFailure(
        'NETWORK_ERROR',
        'Không kết nối được máy chủ. Kiểm tra kết nối rồi thử lại.',
      );
    }
  }

  void close() {
    _closed = true;
    _client.close();
  }
}

class Inspection {
  const Inspection(
    this.hostname,
    this.domain,
    this.subdomain,
    this.path,
    this.isIp,
    this.referenceSha,
    this.officialBrands,
    this.features,
    this.matches, {
    required this.referenceBrands,
    required this.catalogVersion,
    required this.catalogStatus,
    required this.officialDetails,
    this.schemeWasAdded = false,
  });
  final String hostname, subdomain, path, referenceSha;
  final String? domain;
  final bool isIp, schemeWasAdded;
  final int referenceBrands;
  final String catalogVersion, catalogStatus;
  final List<String> officialBrands;
  final List<Map<String, dynamic>> officialDetails;
  final Map<String, num> features;
  final List<Map<String, dynamic>> matches;
  factory Inspection.fromJson(Map<String, dynamic> j) {
    if (j['scope'] != 'rule_based_url_inspection' ||
        j['hostname'] is! String ||
        (j['registrable_domain'] != null &&
            j['registrable_domain'] is! String) ||
        j['subdomain'] is! String ||
        j['path'] is! String ||
        j['is_ip'] is! bool ||
        j['reference_sha256'] is! String ||
        j['reference_brands'] is! int ||
        (j['reference_brands'] as int) <= 0 ||
        (j['catalog_version'] != null && j['catalog_version'] is! String) ||
        (j['catalog_status'] != null &&
            !{'expanded', 'fallback_v1'}.contains(j['catalog_status'])) ||
        (j['official_brands'] != null && j['official_brands'] is! List) ||
        j['official_brand_ids'] is! List ||
        j['features'] is! Map ||
        j['matches'] is! List) {
      throw const FormatException('Invalid inspection response');
    }
    final features = j['features'] as Map;
    final brands = j['official_brand_ids'] as List;
    final matches = j['matches'] as List;
    final officialDetails = (j['official_brands'] as List?) ?? [];
    bool validDomains(Object? domains) =>
        domains is List && domains.every((x) => x is String);

    if (!brands.every((x) => x is String) ||
        !features.values.every((v) => v is num && v.isFinite) ||
        !officialDetails.every(
          (m) =>
              m is Map<String, dynamic> &&
              m['brand_id'] is String &&
              brands.contains(m['brand_id']) &&
              m['brand_name'] is String &&
              validDomains(m['official_domains']),
        ) ||
        !matches.every(
          (m) =>
              m is Map<String, dynamic> &&
              [
                'rule',
                'brand_id',
                'brand_name',
                'key',
                'text',
              ].every((k) => m[k] is String) &&
              m['value'] is num &&
              (m['value'] as num).isFinite &&
              (m['official_domains'] == null ||
                  validDomains(m['official_domains'])) &&
              (m['zone'] == null ||
                  {'domain', 'subdomain', 'path', 'query'}.contains(m['zone'])),
        )) {
      throw const FormatException('Invalid inspection evidence');
    }
    return Inspection(
      j['hostname'] as String,
      j['registrable_domain'] as String?,
      j['subdomain'] as String,
      j['path'] as String,
      j['is_ip'] as bool,
      j['reference_sha256'] as String,
      brands.cast<String>(),
      features.cast<String, num>(),
      matches.cast<Map<String, dynamic>>(),
      referenceBrands: j['reference_brands'] as int,
      catalogVersion: (j['catalog_version'] as String?) ?? 'e2-brand-v1',
      catalogStatus: (j['catalog_status'] as String?) ?? 'legacy',
      officialDetails: officialDetails.cast<Map<String, dynamic>>(),
      schemeWasAdded: j['scheme_was_added'] == true,
    );
  }
}
