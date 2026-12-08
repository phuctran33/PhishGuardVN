export const DEFAULT_BACKEND = 'http://127.0.0.1:8000';

export class CheckError extends Error {
  constructor(code, message, retryable = false) {
    super(message);
    this.code = code;
    this.retryable = retryable;
  }
}

export function backendOrigin(value) {
  try {
    const url = new URL(value.trim());
    if (url.username || url.password || url.pathname !== '/' ||
        url.search || url.hash || !/^https?:\/\//i.test(value.trim()) ||
        (url.protocol !== 'https:' &&
         !(url.protocol === 'http:' && ['127.0.0.1', 'localhost'].includes(url.hostname)))) {
      throw new Error();
    }
    return url.origin;
  } catch {
    throw new CheckError('BACKEND_ORIGIN', 'Nhập địa chỉ gốc HTTPS hoặc HTTP trên localhost/127.0.0.1.');
  }
}

export function hostPermission(origin) {
  const url = new URL(origin);
  // Chrome match patterns cover the host on all ports.
  return url.protocol + '//' + url.hostname + '/*';
}

export function selectedHostname(raw) {
  const invalid = () => new CheckError('INVALID_URL', 'Kiểm tra tên miền, ký tự và cổng của URL.');
  if (typeof raw !== 'string' || !raw ||
      (raw.length > 4096 && [...raw].length > 4096) ||
      /[\p{White_Space}\p{Cc}\p{Cf}\p{Cs}\\]/u.test(raw)) {
    throw invalid();
  }
  const scheme = /^https?:\/\//i.exec(raw);
  if (!scheme) {
    throw new CheckError('UNSUPPORTED_SCHEME', 'Chỉ kiểm tra liên kết HTTP hoặc HTTPS.');
  }
  const authority = raw.slice(scheme[0].length).split(/[/?#]/, 1)[0];
  if (!authority || /[@%\u034f\u180b-\u180f\u3002\ufe00-\ufe0f\uff0e\uff61\u{e0100}-\u{e01ef}]/u.test(authority)) throw invalid();
  const parts = /^(\[[0-9a-f:.]+\]|[^:\[\]]+)(?::([0-9]{1,5}))?$/i.exec(authority);
  if (!parts || Number(parts[2]) > 65535) throw invalid();

  let hostname;
  try {
    hostname = new URL(raw).hostname;
  } catch {
    throw invalid();
  }
  if (hostname.startsWith('[')) return hostname.slice(1, -1);
  const labels = hostname.split('.');
  if (hostname.length > 253 || labels.length < 2 ||
      parts[1].split('.').length !== labels.length ||
      labels.some(label => !/^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/u.test(label) ||
        (label.slice(2, 4) === '--' && !label.startsWith('xn--'))) ||
      (/^\d+$/u.test(labels.at(-1)) && hostname !== parts[1])) {
    throw invalid();
  }
  return hostname;
}

function invalidResponse() {
  return new CheckError('INVALID_RESPONSE', 'Phản hồi không đúng API contract.', true);
}

const riskLevels = ['high_risk', 'caution', 'no_clear_signal', 'inconclusive'];

function parseAssessment(risk, prediction) {
  if (!risk || !riskLevels.includes(risk.risk_level) ||
      typeof risk.inspection_complete !== 'boolean' ||
      typeof risk.policy_version !== 'string' || !risk.policy_version ||
      (risk.hostname != null && typeof risk.hostname !== 'string') ||
      (risk.model_version != null && risk.model_version !== prediction.model) ||
      !['risk_reasons', 'scope_limits', 'capabilities', 'brand_ids'].every(
        key => Array.isArray(risk[key]) && risk[key].every(item => typeof item === 'string')
      ) || !risk.risk_reasons.length ||
      (risk.inspection_complete &&
        (!risk.inspection_engine_version || !risk.model_version || risk.scope_limits.length)) ||
      (risk.risk_level === 'no_clear_signal' && !risk.inspection_complete) ||
      (risk.risk_level === 'high_risk' && prediction.label !== 'phishing') ||
      (risk.model_version && prediction.label === 'phishing' && risk.risk_level !== 'high_risk')) {
    throw invalidResponse();
  }
  return risk;
}

export function parsePrediction(body) {
  if (!body || !['benign', 'phishing'].includes(body.label) ||
      !['probability', 'decision_function'].includes(body.score_kind) ||
      !Number.isFinite(body.score) ||
      (body.score_kind === 'probability' && (body.score < 0 || body.score > 1)) ||
      !['model', 'protocol', 'score_definition'].every(
        key => typeof body[key] === 'string' && body[key].trim().length > 0
      ) || !['estimator.predict', 'score >= threshold'].includes(body.decision_rule) ||
      (body.decision_rule === 'score >= threshold' &&
       (body.score_kind !== 'probability' || !Number.isFinite(body.threshold) ||
        body.threshold < 0 || body.threshold > 1 + Number.EPSILON)) ||
      (body.decision_rule === 'estimator.predict' && body.threshold != null)) {
    throw invalidResponse();
  }
  const prediction = {
    label: body.label,
    model: body.model,
    score: body.score,
    score_kind: body.score_kind,
    threshold: body.threshold ?? null,
  };
  if (body.risk != null) prediction.risk = parseAssessment(body.risk, prediction);
  return prediction;
}

export function riskForPrediction(prediction) {
  if (prediction.risk) return prediction.risk;
  const high = prediction.model === 'teacher-stacking-v2' && prediction.label === 'phishing' &&
    prediction.threshold !== null && prediction.score >= prediction.threshold;
  return {
    risk_level: high ? 'high_risk' : 'inconclusive',
    risk_reasons: high ? ['model_threshold', 'inspection_unavailable'] : ['inspection_unavailable'],
    inspection_complete: false,
  };
}

export async function waitForBackend(backend, {
  onStarting,
  send = fetch,
  pause = (ms) => new Promise(resolve => setTimeout(resolve, ms)),
} = {}) {
  const origin = backendOrigin(backend);
  if (!origin.startsWith('https://')) return;
  for (const delay of [0, 2000, 4000, 8000, 12000, 16000, 20000]) {
    if (delay) await pause(delay);
    let ready;
    try {
      const response = await send(origin + '/health', {
        headers: { Accept: 'application/json' },
        signal: AbortSignal.timeout(5000),
        credentials: 'omit',
        cache: 'no-store',
        redirect: 'error',
        referrerPolicy: 'no-referrer',
      });
      if (response.ok) ready = (await response.json())?.model_ready;
    } catch {
      // Render can return an HTML startup page or drop the initial connection.
    }
    if (ready === true) return;
    if (ready === false) {
      throw new CheckError('MODEL_UNAVAILABLE', 'Teacher chưa sẵn sàng. Hãy thử lại sau.', true);
    }
    if (delay === 0) onStarting?.();
  }
  throw new CheckError('BACKEND_UNREACHABLE', 'Chưa kết nối được backend. Kiểm tra cấu hình hoặc thử lại.', true);
}

export async function predict(raw, backend, { timeoutMs = 8000, send = fetch } = {}) {
  const hostname = selectedHostname(raw);
  const endpoint = backendOrigin(backend) + '/predict?assessment=v1';
  const signal = AbortSignal.timeout(timeoutMs);
  let response;
  let json;
  try {
    response = await send(endpoint, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
      body: JSON.stringify({ url: raw }),
      signal,
      credentials: 'omit',
      cache: 'no-store',
      redirect: 'error',
      referrerPolicy: 'no-referrer',
    });
    // Only a successful response is expected to contain predictions. Error
    // bodies may be proxy pages, which should never be rendered as text.
    if (response.status === 200) json = await response.json();
  } catch (error) {
    if (signal.aborted) {
      throw new CheckError('TIMEOUT', 'Máy chủ phản hồi quá chậm. Hãy thử lại.', true);
    }
    if (response) throw invalidResponse();
    throw new CheckError('NETWORK_ERROR', 'Không kết nối được backend. Kiểm tra cấu hình hoặc thử lại.', true);
  }
  switch (response.status) {
    case 200: {
      const result = parsePrediction(json);
      if (result.risk && result.risk.hostname !== hostname) throw invalidResponse();
      return result;
    }
    case 408:
      throw new CheckError('TIMEOUT', 'Máy chủ phản hồi quá chậm. Hãy thử lại.', true);
    case 429:
      throw new CheckError('SERVICE_BUSY', 'Máy chủ đang xử lý yêu cầu khác. Hãy thử lại.', true);
    case 422:
      throw new CheckError('INVALID_URL', 'Máy chủ từ chối URL. Kiểm tra tên miền và cổng.');
    case 503:
      throw new CheckError('MODEL_UNAVAILABLE', 'Teacher chưa sẵn sàng. Hãy thử lại sau.', true);
    case 500:
      throw new CheckError('INFERENCE_FAILED', 'Máy chủ gặp lỗi khi phân tích. Hãy thử lại.', true);
    default:
      throw invalidResponse();
  }
}
