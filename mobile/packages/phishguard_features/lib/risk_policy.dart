const riskPolicyVersion = 'url-risk-v1';

enum RiskLevel {
  high(
    'high_risk',
    'Nguy cơ cao',
    'Dừng trước khi mở. Xác minh người gửi qua một kênh chính thức.',
  ),
  caution(
    'caution',
    'Cần thận trọng',
    'Xác minh tên miền qua kênh chính thức trước khi đăng nhập hoặc thanh toán.',
  ),
  noClearSignal(
    'no_clear_signal',
    'Chưa phát hiện dấu hiệu rõ ràng',
    'Kiểm tra nguồn gửi trước khi mở, nhất là khi được yêu cầu đăng nhập.',
  ),
  inconclusive(
    'inconclusive',
    'Chưa thể đánh giá đầy đủ',
    'Kiểm tra lại liên kết hoặc xác minh qua kênh chính thức.',
  );

  const RiskLevel(this.wire, this.title, this.action);
  final String wire, title, action;
}

class ModelSignal {
  const ModelSignal(this.version, this.phishing, this.score, this.threshold);

  final String version;
  final bool phishing;
  final double score, threshold;

  bool get valid =>
      score.isFinite &&
      score >= 0 &&
      score <= 1 &&
      threshold.isFinite &&
      threshold >= 0 &&
      threshold <= 1 &&
      phishing == (score >= threshold);
}

class InspectionSignal {
  const InspectionSignal({
    required this.version,
    required this.complete,
    required this.capabilities,
    this.credentialBrandIds = const [],
    this.scopeLimits = const [],
  });

  final String version;
  final bool complete;
  final List<String> capabilities, credentialBrandIds, scopeLimits;
}

class RiskAssessment {
  const RiskAssessment({
    required this.level,
    required this.reasons,
    required this.inspectionComplete,
    required this.policyVersion,
    required this.capabilities,
    this.hostname,
    this.modelVersion,
    this.inspectionEngineVersion,
    this.scopeLimits = const [],
    this.brandIds = const [],
  });

  factory RiskAssessment.fromJson(Map<String, dynamic> json) {
    List<String> strings(String key) {
      final value = json[key];
      if (value is! List || value.any((item) => item is! String)) {
        throw const FormatException('Invalid risk evidence');
      }
      return List<String>.unmodifiable(value);
    }

    final level = RiskLevel.values.firstWhere(
      (level) => level.wire == json['risk_level'],
      orElse: () => throw const FormatException('Unknown risk level'),
    );
    final reasons = strings('risk_reasons');
    final complete = json['inspection_complete'];
    final policy = json['policy_version'];
    final hostname = json['hostname'];
    final model = json['model_version'];
    final engine = json['inspection_engine_version'];
    final capabilities = strings('capabilities');
    final limits = strings('scope_limits');
    final brands = strings('brand_ids');
    if (complete is! bool ||
        policy is! String ||
        policy.isEmpty ||
        (hostname != null && hostname is! String) ||
        (model != null && model is! String) ||
        (engine != null && engine is! String) ||
        reasons.isEmpty ||
        (complete && (engine == null || model == null || limits.isNotEmpty)) ||
        (level == RiskLevel.noClearSignal && !complete)) {
      throw const FormatException('Invalid risk assessment');
    }
    return RiskAssessment(
      level: level,
      reasons: reasons,
      hostname: hostname as String?,
      inspectionComplete: complete,
      policyVersion: policy,
      modelVersion: model as String?,
      inspectionEngineVersion: engine as String?,
      capabilities: capabilities,
      scopeLimits: limits,
      brandIds: brands,
    );
  }

  final RiskLevel level;
  final List<String> reasons, capabilities, scopeLimits, brandIds;
  final bool inspectionComplete;
  final String policyVersion;
  final String? hostname, modelVersion, inspectionEngineVersion;

  String get inspectionNote => inspectionComplete
      ? 'Đã kiểm tra cấu trúc URL và tín hiệu thương hiệu trong phạm vi hỗ trợ.'
      : 'Chưa hoàn thành mọi kiểm tra trong phạm vi hỗ trợ.';

  Iterable<String> get reasonLabels => reasons.map(riskReasonLabel);
}

String riskReasonLabel(String reason) => switch (reason) {
  'model_threshold' => 'Điểm mô hình đạt ngưỡng cảnh báo chính thức.',
  'brand_credential_cue' => 'Tên thương hiệu và dấu hiệu yêu cầu xác thực xuất hiện trên tên miền khác.',
  'model_caution_band' => 'Điểm mô hình nằm trong vùng cảnh báo bổ sung.',
  'no_evidence_in_scope' => 'Chưa thấy tín hiệu đủ mạnh trong URL.',
  'invalid_url' => 'URL nằm ngoài phạm vi hỗ trợ.',
  'model_unavailable' => 'Mô hình chưa trả được kết quả.',
  'model_result_invalid' => 'Kết quả mô hình không nhất quán.',
  'inspection_partial' => 'Một phần URL nằm ngoài giới hạn quét.',
  'inspection_unavailable' => 'Kiểm tra thương hiệu chưa khả dụng.',
  _ => 'Chưa xác minh được kết quả đánh giá.',
};

RiskAssessment assessRisk(
  ModelSignal? model,
  InspectionSignal? inspection, {
  String? hostname,
  bool invalidInput = false,
  bool experimentalBrand = false,
  double? researchThreshold,
}) {
  final version =
      riskPolicyVersion +
      (experimentalBrand ? '+brand-preview' : '') +
      (researchThreshold != null ? '+score-study' : '');
  final valid = model?.valid == true;
  final complete = inspection?.complete == true;
  final brands = inspection?.credentialBrandIds ?? const <String>[];
  final reasons = <String>[];
  final RiskLevel level;
  if (invalidInput) {
    level = RiskLevel.inconclusive;
    reasons.add('invalid_url');
  } else {
    if (valid && model!.phishing) {
      level = RiskLevel.high;
      reasons.add('model_threshold');
    } else if (!valid) {
      level = RiskLevel.inconclusive;
      reasons.add(model == null ? 'model_unavailable' : 'model_result_invalid');
    } else if (researchThreshold != null &&
        !(researchThreshold >= 0 && researchThreshold < model!.threshold)) {
      level = RiskLevel.inconclusive;
      reasons.add('assessment_unavailable');
    } else if (researchThreshold != null && model!.score >= researchThreshold) {
      level = RiskLevel.caution;
      reasons.add('model_caution_band');
    } else if (brands.isNotEmpty) {
      level = experimentalBrand ? RiskLevel.caution : RiskLevel.inconclusive;
    } else if (complete) {
      level = RiskLevel.noClearSignal;
      reasons.add('no_evidence_in_scope');
    } else {
      level = RiskLevel.inconclusive;
    }
    if (brands.isNotEmpty) reasons.add('brand_credential_cue');
    if (!complete) {
      reasons.add(
        inspection == null ? 'inspection_unavailable' : 'inspection_partial',
      );
    }
  }
  return RiskAssessment(
    level: level,
    reasons: List.unmodifiable(reasons),
    hostname: hostname,
    inspectionComplete: complete && valid && !invalidInput,
    policyVersion: version,
    modelVersion: valid ? model!.version : null,
    inspectionEngineVersion: inspection?.version,
    capabilities: [if (valid) 'model', ...?inspection?.capabilities],
    scopeLimits: inspection?.scopeLimits ?? const [],
    brandIds: brands,
  );
}
