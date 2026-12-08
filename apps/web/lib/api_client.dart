import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:phishguard_features/risk_policy.dart';

import 'inspection_models.dart';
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
    this.assessment,
  });
  final String label;
  final String model;
  final double score;
  final String scoreKind;
  final String scoreDefinition;
  final String protocol;
  final String decisionRule;
  final double? threshold;
  final RiskAssessment? assessment;

  // Older backends can still provide a confirmed Teacher warning.
  RiskAssessment get risk =>
      assessment ??
      assessRisk(
        model == 'teacher-stacking-v2' && threshold != null
            ? ModelSignal(model, label == 'phishing', score, threshold!)
            : null,
        null,
      );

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
    final risk = json['risk'];
    if (risk != null && risk is! Map<String, dynamic>) {
      throw const FormatException('Unexpected risk schema');
    }
    final assessment = risk == null
        ? null
        : RiskAssessment.fromJson(risk as Map<String, dynamic>);
    if (assessment != null &&
        ((assessment.modelVersion != null &&
                assessment.modelVersion != json['model']) ||
            (assessment.level == RiskLevel.high && label != 'phishing') ||
            (assessment.modelVersion != null &&
                label == 'phishing' &&
                assessment.level != RiskLevel.high))) {
      throw const FormatException('Prediction and risk assessment disagree');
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
      assessment: assessment,
    );
  }
}

class RequestCancellation {
  final _signal = Completer<void>();
  bool get cancelled => _signal.isCompleted;
  void cancel() {
    if (!_signal.isCompleted) _signal.complete();
  }
}

class PredictionApi {
  PredictionApi({
    required this.baseUrl,
    http.Client? client,
    this.timeout = const Duration(seconds: 10),
    this.useInspectionV3 = false,
  }) : _client = client ?? http.Client();
  final String baseUrl;
  final Duration timeout;
  final bool useInspectionV3;
  final _waiters = Queue<Completer<void>>();
  int _posts = 0;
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
    // The final probe starts after 85 seconds even if the provider responds
    // immediately with a startup page.
    for (final delay in [0, 2, 4, 8, 12, 16, 20, 23]) {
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

  Future<Prediction> predict(
    String url, {
    RequestCancellation? cancellation,
  }) async {
    final response = await _post('/predict?assessment=v1', {
      'url': url,
    }, cancellation);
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

  Future<Inspection> inspect(
    String url, {
    RequestCancellation? cancellation,
  }) async {
    var response = await _post(useInspectionV3 ? '/inspect/v3' : '/inspect', {
      'url': url,
    }, cancellation);
    if (useInspectionV3 &&
        (response.statusCode == 404 || response.statusCode == 405)) {
      response = await _post('/inspect', {'url': url}, cancellation);
    }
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
      return body['scope'] == 'rule_based_url_inspection_v3'
          ? Inspection.fromV3(body)
          : Inspection.fromJson(body);
    } on Object {
      throw const ApiFailure(
        'INVALID_RESPONSE',
        'Phản hồi quy tắc chưa đúng API contract.',
      );
    }
  }

  Future<List<SimilarCase>> similarCases(
    String url, {
    RequestCancellation? cancellation,
  }) async {
    final response = await _post('/similar-cases', {'url': url}, cancellation);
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

  Future<CatalogPage> brandDirectory({
    String query = '',
    String category = '',
    String scope = '',
    int page = 1,
    RequestCancellation? cancellation,
  }) async {
    final response = await _post('/brand-directory', {
      'query': query,
      'category': category,
      'vietnam_scope': scope,
      'page': page,
    }, cancellation);
    if (response.statusCode != 200) {
      throw const ApiFailure(
        'DIRECTORY_UNAVAILABLE',
        'Chưa tải được danh mục. Hãy thử lại.',
      );
    }
    try {
      return CatalogPage.fromJson(_decode(response));
    } on Object {
      throw const ApiFailure(
        'INVALID_RESPONSE',
        'Phản hồi danh mục chưa đúng định dạng.',
      );
    }
  }

  Future<http.Response> _post(
    String path,
    Map<String, Object> body,
    RequestCancellation? cancellation,
  ) async {
    if (_posts < 2) {
      _posts++;
    } else {
      final slot = Completer<void>();
      _waiters.addLast(slot);
      await slot.future;
    }
    try {
      const cancelled = ApiFailure('CANCELLED', 'Đã dừng phân tích.');
      if (_closed || cancellation?.cancelled == true) throw cancelled;
      final abort = Completer<void>();
      void stop() {
        if (!abort.isCompleted) abort.complete();
      }

      final timer = Timer(timeout, stop);
      if (cancellation != null) {
        unawaited(cancellation._signal.future.then((_) => stop()));
      }
      try {
        final response = await _request(() async {
          final request =
              http.AbortableRequest(
                  'POST',
                  _endpoint(path),
                  abortTrigger: abort.future,
                )
                ..headers.addAll({
                  'Content-Type': 'application/json',
                  'Accept': 'application/json',
                })
                ..body = jsonEncode(body);
          return http.Response.fromStream(await _client.send(request));
        });
        if (response.statusCode == 429) {
          throw const ApiFailure(
            'SERVICE_BUSY',
            'Máy chủ đang xử lý yêu cầu khác. Hãy thử lại.',
          );
        }
        return response;
      } on ApiFailure {
        if (cancellation?.cancelled == true) throw cancelled;
        if (abort.isCompleted) {
          throw const ApiFailure(
            'TIMEOUT',
            'Máy chủ phản hồi chậm. Vui lòng thử lại.',
          );
        }
        rethrow;
      } finally {
        timer.cancel();
      }
    } finally {
      if (_waiters.isEmpty) {
        _posts--;
      } else {
        _waiters.removeFirst().complete();
      }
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
    this.anatomy,
    this.engineVersion,
    this.findings = const [],
    this.truncated = false,
    this.inspectionComplete,
    this.scopeLimits = const [],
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
  final InspectionAnatomy? anatomy;
  final String? engineVersion;
  final List<BrandFinding> findings;
  final bool truncated;
  final bool? inspectionComplete;
  final List<String> scopeLimits;

  factory Inspection.fromV3(Map<String, dynamic> json) {
    final anatomy = InspectionAnatomy.fromJson(
      json['anatomy'] as Map<String, dynamic>,
    );
    final groups = (json['findings'] as List)
        .map((item) => BrandFinding.fromJson(item as Map<String, dynamic>))
        .toList(growable: false);
    final official = List<String>.from(json['official_brand_ids'] as List);
    if (groups.length > 16) {
      throw const FormatException('Unexpected group count');
    }
    return Inspection(
      anatomy.hostname,
      anatomy.domain,
      anatomy.subdomain,
      '',
      anatomy.isIp,
      json['catalog_sha256'] as String,
      official,
      {'idna_flag': anatomy.unicodeHostname == anatomy.hostname ? 0 : 1},
      const [],
      referenceBrands: json['reference_brands'] as int,
      catalogVersion: json['catalog_version'] as String,
      catalogStatus: 'expanded',
      officialDetails: [
        for (final group in groups.where(
          (group) => official.contains(group.id),
        ))
          {
            'brand_id': group.id,
            'brand_name': group.name,
            'official_domains': group.domains,
          },
      ],
      schemeWasAdded: anatomy.schemeWasAdded,
      anatomy: anatomy,
      engineVersion: json['inspection_engine_version'] as String,
      findings: groups,
      truncated: json['findings_truncated'] as bool,
      inspectionComplete: json['inspection_complete'] as bool?,
      scopeLimits: List<String>.from(json['scope_limits'] as List? ?? const []),
    );
  }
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
