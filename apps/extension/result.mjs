import { backendOrigin, CheckError, DEFAULT_BACKEND, predict, riskForPrediction, selectedHostname, waitForBackend } from './prediction.mjs';

const get = (id) => document.getElementById(id);
const card = get('card');
let selected;

const levels = {
  high_risk: ['Nguy cơ cao', 'Dừng trước khi mở. Xác minh người gửi qua một kênh chính thức.'],
  caution: ['Cần thận trọng', 'Xác minh tên miền qua kênh chính thức trước khi đăng nhập hoặc thanh toán.'],
  no_clear_signal: ['Chưa phát hiện dấu hiệu rõ ràng', 'Kiểm tra nguồn gửi trước khi mở, nhất là khi được yêu cầu đăng nhập.'],
  inconclusive: ['Chưa thể đánh giá đầy đủ', 'Kiểm tra lại liên kết hoặc xác minh qua kênh chính thức.'],
};
const reasons = {
  model_threshold: 'Điểm mô hình đạt ngưỡng cảnh báo chính thức.',
  brand_credential_cue: 'Tên thương hiệu và dấu hiệu yêu cầu xác thực xuất hiện trên tên miền khác.',
  model_caution_band: 'Điểm mô hình nằm trong vùng cảnh báo bổ sung.',
  no_evidence_in_scope: 'Chưa thấy tín hiệu đủ mạnh trong URL.',
  model_unavailable: 'Mô hình chưa trả được kết quả.',
  model_result_invalid: 'Kết quả mô hình không nhất quán.',
  inspection_partial: 'Một phần URL nằm ngoài giới hạn quét.',
  inspection_unavailable: 'Kiểm tra thương hiệu chưa khả dụng.',
};

function show(status, tone = '', note = '', retryable = false) {
  get('status').textContent = status;
  card.dataset.tone = tone;
  card.setAttribute('aria-busy', String(tone === 'loading'));
  get('note').textContent = note;
  get('note').hidden = !note;
  get('retry').hidden = !retryable;
}

async function check() {
  get('details').hidden = true;
  get('hostname').hidden = true;
  get('scope').hidden = true;
  get('reasons').replaceChildren();
  show('Đang kiểm tra…', 'loading');
  try {
    const hostname = selectedHostname(selected);
    get('hostname').textContent = 'Hostname: ' + hostname;
    get('hostname').hidden = false;
    const { backend } = await chrome.storage.local.get({ backend: DEFAULT_BACKEND });
    get('endpoint').textContent = 'Backend: ' + backendOrigin(backend);
    get('endpoint').hidden = false;
    await waitForBackend(backend, {
      onStarting: () => show('Đang chờ máy chủ khởi động…', 'loading'),
    });
    show('Đang kiểm tra…', 'loading');
    const prediction = await predict(selected, backend);
    const risk = riskForPrediction(prediction);
    const [title, action] = levels[risk.risk_level];
    show(title, risk.risk_level, action);
    for (const reason of risk.risk_reasons) {
      const line = document.createElement('li');
      line.textContent = Object.hasOwn(reasons, reason)
        ? reasons[reason]
        : 'Chưa xác minh được kết quả đánh giá.';
      get('reasons').append(line);
    }
    get('scope').textContent = risk.inspection_complete
      ? 'Đã kiểm tra cấu trúc URL và tín hiệu thương hiệu trong phạm vi hỗ trợ.'
      : 'Chưa hoàn thành mọi kiểm tra trong phạm vi hỗ trợ.';
    get('scope').hidden = false;
    get('label').textContent = prediction.label;
    get('model').textContent = prediction.model;
    get('score-label').textContent = prediction.score_kind === 'probability' ? 'Điểm mô hình' : 'Biên quyết định';
    get('score').textContent = String(prediction.score);
    const hasThreshold = prediction.threshold !== null;
    get('threshold-label').hidden = get('threshold').hidden = !hasThreshold;
    get('threshold').textContent = hasThreshold ? String(prediction.threshold) : '';
    get('policy').textContent = risk.policy_version ?? 'Chưa có thông tin từ backend';
    get('inspection-engine').textContent = risk.inspection_engine_version ?? 'Chưa có thông tin từ backend';
    get('details').hidden = false;
  } catch (error) {
    show(levels.inconclusive[0], 'inconclusive',
      error instanceof CheckError ? error.message : 'Không đọc được cấu hình backend.',
      error instanceof CheckError && error.retryable);
  }
}

get('retry').addEventListener('click', check);
get('options').addEventListener('click', () => chrome.runtime.openOptionsPage());
try {
  selected = await chrome.runtime.sendMessage({ type: 'take-link', id: location.hash.slice(1) });
  history.replaceState(null, '', location.pathname);
} catch {
  selected = null;
}
if (selected === null || selected === undefined) {
  show('Chưa chọn đường dẫn', 'error', 'Nhấn chuột phải vào link và chọn Kiểm tra bằng PhishGuardVN.');
} else {
  await check();
}
