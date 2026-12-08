/* Real Teacher smoke from a release build. See reports/week8_9_hung_verification.md. */
const assert = require('node:assert/strict');
const { execFileSync, spawn } = require('node:child_process');
const { once } = require('node:events');
const fs = require('node:fs');
const path = require('node:path');
const { chromium } = require('playwright');

const root = path.resolve(__dirname, '..');
const out = process.env.PGVN_EVIDENCE_DIR || path.join(root, 'reports/figures/week8_9');
const python = process.env.PGVN_PYTHON || 'python3.11';
const api = process.env.PGVN_API_URL || 'http://127.0.0.1:18380';
const web = process.env.PGVN_WEB_URL || 'http://127.0.0.1:3308';
const deployed = Boolean(process.env.PGVN_WEB_URL && process.env.PGVN_API_URL);
const stagedFiles = process.env.PGVN_STAGED_FILES && path.resolve(process.env.PGVN_STAGED_FILES);
const v3Web = process.env.PGVN_INSPECTION_V3 === '1';
const inspectEndpoint = v3Web ? '/inspect/v3' : '/inspect';
const good = 'https://www.vietcombank.com.vn/';
const demoBrand = 'https://napas.com.vn/';
const flagged = 'https://vietcombank-verify.example.net/login/secure?mode=demo';
const similarDemo = 'https://my.exness.example.org/';
const release = JSON.parse(fs.readFileSync(path.join(root, 'configs/teacher_lock.json')));
const stagedHeaders = JSON.parse(fs.readFileSync(path.join(root, 'deploy/vercel-output.json'))).routes[0].headers;
let temp;
const results = [];
const unexpectedNetwork = new Set();
const children = new Set();

function server(args, env = {}) {
  const child = spawn(python, args, {
    cwd: root,
    stdio: ['ignore', 'ignore', 'inherit'],
    env: { ...process.env, ...env },
  });
  children.add(child);
  child.once('exit', () => children.delete(child));
  return child;
}

async function stop(child) {
  if (child.exitCode !== null || child.signalCode !== null) return;
  const exited = once(child, 'exit');
  child.kill('SIGTERM');
  await exited;
}

async function poll(url, accepted) {
  for (let i = 0; i < 80; i++) {
    try {
      const response = await fetch(url);
      if (response.ok && await accepted(response)) return;
    } catch {
      // Startup may be waiting to bind the port.
    }
    await new Promise(resolve => setTimeout(resolve, 250));
  }
  throw new Error('Service did not reach expected state: ' + url);
}

async function startBackend(ready = true) {
  const child = server(['-m', 'uvicorn', 'phishguard_vn.api:app', '--host', '127.0.0.1',
    '--port', '18380', '--no-access-log'], {
    PHISHGUARD_BUNDLE_FORMAT: 'teacher',
    PHISHGUARD_TEACHER_ROOT: ready ? root : temp,
    PHISHGUARD_CORS_ORIGINS: web,
    PHISHGUARD_MODEL_BUNDLE: '',
    PHISHGUARD_MODEL_NAME: '',
    PHISHGUARD_MODEL_SHA256: '',
    OMP_NUM_THREADS: '1',
  });
  await poll(api + '/health', async r => {
    const h = await r.json();
    if (h.model_ready !== ready) return false;
    if (ready) {
      assert.equal(h.model, release.model_version);
      assert.equal(h.artifact_sha256, release.bundle.sha256);
    }
    return true;
  });
  return child;
}

function record(name, detail = {}) {
  results.push({ check: name, result: 'pass', ...detail });
  console.log('PASS', name);
}

async function snapshot(page, basename) {
  if (/result-|web-phishing|web-mobile$|mobile-details/.test(basename)) {
    // Capture the final geometry after the short panel transition.
    await page.waitForTimeout(240);
  }
  const location = path.join(out, basename + '.png');
  await page.screenshot({ path: location });
}

async function restrict(context) {
  await context.route('**/*', async route => {
    const url = new URL(route.request().url());
    if (url.origin === web && stagedFiles) {
      const relative = url.pathname === '/' ? 'index.html' : decodeURIComponent(url.pathname.slice(1));
      const asset = path.resolve(stagedFiles, relative);
      assert.ok(asset.startsWith(stagedFiles + path.sep));
      // Only files retrieved byte-for-byte from the protected stage are served
      // at the existing production origin. Render and its CORS stay live.
      assert.ok(fs.existsSync(asset), 'Missing staged asset ' + relative);
      return route.fulfill({ path: asset, headers: stagedHeaders,
        ...(asset.endsWith('.gz') ? { contentType: 'application/gzip' } : {}),
      });
    }
    if (!['http:', 'https:'].includes(url.protocol) || [api, web].includes(url.origin)) {
      return route.continue();
    }
    unexpectedNetwork.add(url.origin);
    return route.abort();
  });
}

function button(page, name) {
  return page.getByRole('button', { name, exact: true }).first();
}

async function enterUrl(page, value) {
  await scrollToTop(page);
  const field = page.getByRole('textbox', { name: /URL cần kiểm tra/ }).first();
  await scrollToControl(page, field);
  await field.click();
  const editor = page.locator('input:focus, textarea:focus').first();
  if (!await editor.waitFor({ timeout: 800 }).then(() => true, () => false)) {
    await page.keyboard.press('/');
  }
  await editor.waitFor({ timeout: 3500 });
  await page.waitForTimeout(180);
  if (!(await editor.inputValue()) && value) {
    await page.keyboard.insertText(value);
  } else {
    await editor.fill(value);
  }
  if (value) await visible(page, value);
}

async function post(endpoint, url) {
  const response = await fetch(api + endpoint, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ url }),
  });
  return { status: response.status, body: await response.json() };
}

async function visible(page, text, present = true) {
  // CanvasKit can combine adjacent Text widgets in a single accessible name.
  // Inspect the live accessibility tree rather than assume DOM text nodes.
  const deadline = Date.now() + 13000;
  let snapshot;
  do {
    snapshot = await page.locator('body').ariaSnapshot();
    const found = text instanceof RegExp ? text.test(snapshot) : snapshot.includes(text);
    if (found === present) return;
    await page.waitForTimeout(100);
  } while (Date.now() < deadline);
  throw new Error('Unexpected accessibility state for ' + text + '\n' + snapshot);
}

async function inViewport(locator, height) {
  const deadline = Date.now() + 1800;
  let box;
  do {
    box = await locator.boundingBox({ timeout: 700 });
    if (box && box.y >= 0 && box.y + box.height <= height) return box;
    await new Promise(resolve => setTimeout(resolve, 60));
  } while (Date.now() < deadline);
  assert.fail('App did not reveal its result in the viewport: ' + JSON.stringify(box));
}

async function scrollToControl(page, control) {
  const { width, height } = page.viewportSize();
  for (let attempt = 0; attempt < 3; attempt++) {
    const box = await control.boundingBox({ timeout: 3000 });
    if (!box || (box.y >= 0 && box.y + box.height <= height)) return;
    // Flutter scrolls its own canvas rather than the HTML document.
    await page.mouse.move(width / 2, height / 2);
    await page.mouse.wheel(0, box.y - height / 3);
    await page.waitForTimeout(160);
  }
  await inViewport(control, height);
}


async function clickControl(page, name) {
  const control = typeof name === 'string' ? button(page, name) : name;
  await scrollToControl(page, control);
  await control.click();
}

async function resultTab(page, name) {
  if (!v3Web) return;
  const tabs = page.getByRole('tab', { name: new RegExp('^' + name + '(?:,|$)') });
  await clickControl(page, tabs.last());
}

async function touchLandscape(browser) {
  const context = await browser.newContext({
    viewport: { width: 844, height: 390 },
    deviceScaleFactor: 2,
    isMobile: true,
    hasTouch: true,
    reducedMotion: 'reduce',
  });
  await restrict(context);
  try {
    const page = await context.newPage();
    const desktopArtRequests = [];
    page.on('request', req => {
      if (req.url().endsWith('/scan-shield.webp')) desktopArtRequests.push(req.url());
    });
    await page.goto(web);
    await visible(page, 'API sẵn sàng');
    await enterUrl(page, good);
    await scrollToControl(page, button(page, 'Kiểm tra URL'));
    await button(page, 'Kiểm tra URL').tap();
    await visible(page, 'Chưa phát hiện dấu hiệu rõ ràng');
    const layout = await page.evaluate(() => [window.innerWidth, document.documentElement.scrollWidth]);
    assert.deepEqual(layout, [844, 844]);
    assert.deepEqual(desktopArtRequests, []);
    record('Web landscape touch viewport 844×390 uses the real Teacher');
  } finally {
    await context.close();
  }
}

async function touchPortrait(browser) {
  const context = await browser.newContext({
    viewport: { width: 390, height: 844 }, deviceScaleFactor: 2,
    isMobile: true, hasTouch: true, reducedMotion: 'reduce',
  });
  await restrict(context);
  await context.addInitScript(() => {
    Object.defineProperty(navigator, 'clipboard', {
      configurable: true, value: { writeText: async text => { window.touchReport = text; } },
    });
  });
  const page = await context.newPage();
  const requests = [];
  page.on('request', request => {
    if (request.method() === 'POST' && request.url() === api + '/predict?assessment=v1') requests.push(request.postDataJSON());
  });
  async function tap(control) {
    const locator = typeof control === 'string' ? button(page, control) : control;
    await scrollToControl(page, locator);
    await locator.tap();
  }
  try {
    await page.goto(web);
    await visible(page, 'API sẵn sàng');
    const chooser = page.waitForEvent('filechooser');
    await tap('Chọn ảnh QR');
    await (await chooser).setFiles(path.join(root, 'apps/web/test/fixtures/qr_url.png'));
    await visible(page, 'URL đọc từ QR — chưa gửi phân tích');
    assert.deepEqual(requests, []);
    await tap('Xác nhận và phân tích');
    await visible(page, /(?:Chưa phát hiện dấu hiệu rõ ràng|Nguy cơ cao)/);
    assert.equal(requests.length, 1);
    await tap('Chi tiết kỹ thuật');
    await visible(page, 'Quy tắc backend: score ≥ ' + release.threshold);
    await tap(v3Web ? 'Xem báo cáo' : 'Sao chép báo cáo');
    if (v3Web) await tap('Sao chép văn bản');
    await visible(page, v3Web ? 'Đã sao chép' : 'Đã sao chép báo cáo.');
    assert.match(await page.evaluate(() => window.touchReport), /example\[\.\]com/);
    if (v3Web) {
      const dialog = page.getByRole('dialog');
      await tap(dialog.getByRole('button', { name: 'Đóng', exact: true }));
      await dialog.waitFor({ state: 'detached' });
    }
    await scrollToTop(page);
    await tap(page.getByRole('button', { name: /Đổi giao diện/ }).first());
    await tap(page.getByRole('menuitemcheckbox', { name: 'Tối', exact: true }));
    assert.equal(await page.evaluate(() => localStorage.getItem('phishguard.theme')), 'dark');
    await snapshot(page, 'portrait-touch-dark');
    record('Portrait touch phone picks a QR, confirms, checks the threshold, copies and changes theme');
  } finally {
    await context.close();
  }
}

async function captureSmoke(browser) {
  const context = await browser.newContext({ viewport: { width: 1440, height: 960 } });
  await restrict(context);
  const page = await context.newPage();
  const writes = [];
  const ocrAssets = new Set();
  const errors = [];
  page.on('pageerror', error => errors.push(error.name));
  context.on('request', request => {
    const url = new URL(request.url());
    if (url.origin === api && request.method() === 'POST') {
      writes.push({ path: url.pathname, body: request.postDataJSON() });
    }
    if (url.origin === web && url.pathname.startsWith('/ocr/')) ocrAssets.add(url.pathname);
  });
  const fixture = path.join(root, 'apps/web/test/fixtures/message_image_compare.png');
  const qrUrl = 'https://example.com/Login?Q=A';
  try {
    await page.goto(web);
    await visible(page, 'API sẵn sàng');
    await button(page, 'Tin nhắn').click();
    const message = page.getByRole('textbox', { name: /Nội dung tin nhắn/ });
    await message.click();
    await page.keyboard.insertText('Thông báo minh họa. Địa chỉ https://napas.com.vn/ hoặc example.org.');
    await visible(page, 'Địa chỉ tìm được (2)');
    assert.deepEqual(writes, []);
    assert.deepEqual([...ocrAssets], []);
    await snapshot(page, 'capture-message');
    await page.getByRole('button', { name: /napas\.com\.vn/ }).click();
    await visible(page, demoBrand);
    await page.getByRole('dialog').waitFor({ state: 'detached' });
    assert.deepEqual(writes, []);
    await clickControl(page, 'Kiểm tra URL');
    await visible(page, 'Chưa phát hiện dấu hiệu rõ ràng');
    assert.deepEqual(writes, [{ path: '/predict', body: { url: demoBrand } }]);
    record('Web message highlights candidate links and submits only the selected URL');

    await clickControl(page, 'Đối chiếu ảnh & QR');
    const drop = page.getByText('Chọn hoặc thả ảnh chụp', { exact: true });
    const box = await drop.boundingBox();
    assert.ok(box);
    const input = await context.newCDPSession(page);
    const position = { x: Math.round(box.x + box.width / 2), y: Math.round(box.y + box.height / 2) };
    const data = { items: [], files: [fixture], dragOperationsMask: 1 };
    const started = Date.now();
    for (const type of ['dragEnter', 'dragOver', 'drop']) {
      await input.send('Input.dispatchDragEvent', { type, ...position, data });
    }
    await input.detach();
    await visible(page, 'Hai địa chỉ máy chủ khác nhau');
    await visible(page, 'Vùng chữ trên ảnh');
    await visible(page, 'Vùng mã QR trên ảnh');
    await visible(page, 'example.org');
    await visible(page, 'example.com');
    assert.equal(writes.length, 1);
    assert.ok(ocrAssets.has('/ocr/tesseract.min.js'));
    assert.ok(ocrAssets.has('/ocr/eng.traineddata.gz'));
    assert.ok(ocrAssets.has('/ocr/vie.traineddata.gz'));
    await snapshot(page, 'capture-image-desktop');
    record('Web reads a dropped image locally and compares real OCR and QR regions', {
      printed_host: 'example.org', qr_host: 'example.com', initial_read_ms: Date.now() - started,
    });

    await button(page, 'Sửa URL đọc được').click();
    await page.getByRole('textbox', { name: /Địa chỉ đọc từ ảnh/ }).click();
    const editor = page.locator('input:focus, textarea:focus').first();
    await page.waitForFunction(expected => {
      let field = document.activeElement;
      while (field?.shadowRoot?.activeElement) field = field.shadowRoot.activeElement;
      return field?.value === expected;
    }, 'example.org', { timeout: 3500 });
    await editor.fill('EXAMPLE.com');
    await visible(page, 'Cùng địa chỉ máy chủ');
    assert.equal(writes.length, 1);
    record('Web updates the comparison when the printed URL is corrected');

    await button(page, 'Dùng URL từ QR').click();
    await visible(page, qrUrl);
    await page.getByRole('dialog').waitFor({ state: 'detached' });
    assert.equal(writes.length, 1);
    const expected = await post('/predict', qrUrl);
    await clickControl(page, 'Kiểm tra URL');
    await visible(page, expected.body.label === 'phishing' ? 'Nguy cơ cao' : 'Chưa phát hiện dấu hiệu rõ ràng');
    await clickControl(page, 'Brand Detector & URL X-Ray');
    await visible(page, 'Brand Detector đối chiếu URL theo quy tắc danh mục.');
    await resultTab(page, 'URL X-Ray');
    await visible(page, 'Domain đăng ký thực tế: example.com');
    assert.deepEqual(writes.slice(1), [
      { path: '/predict', body: { url: qrUrl } },
      { path: inspectEndpoint, body: { url: qrUrl } },
    ]);
    record('Web confirmed QR selection reaches Teacher and X-Ray with the original URL');

    await page.setViewportSize({ width: 375, height: 820 });
    await page.reload();
    await visible(page, 'API sẵn sàng');
    await scrollToControl(page, button(page, 'Đối chiếu ảnh & QR'));
    await clickControl(page, 'Đối chiếu ảnh & QR');
    const chooser = page.waitForEvent('filechooser');
    await button(page, 'Chọn ảnh').click();
    await (await chooser).setFiles(fixture);
    await visible(page, 'Hai địa chỉ máy chủ khác nhau');
    await inViewport(page.getByText(/Ảnh · example\.org/).first(), 820);
    await inViewport(page.getByText(/QR · example\.com/).first(), 820);
    assert.equal(await page.evaluate(() => document.documentElement.scrollWidth), 375);
    assert.equal(writes.length, 3);
    await snapshot(page, 'capture-image-mobile');
    assert.deepEqual(errors, []);
    record('Web image comparison works with the file picker at 375px', { width: 375 });
  } finally {
    await context.close();
  }
}

function pageHeading(page, name) {
  return page.getByRole('heading', { name, exact: true }).first();
}

async function scrollToTop(page) {
  const { width, height } = page.viewportSize();
  await page.mouse.move(width / 2, height / 2);
  await page.mouse.wheel(0, -6000);
  await page.waitForTimeout(300);
}

async function setTheme(page, label) {
  await scrollToTop(page);
  await clickControl(page, page.getByRole('button', { name: /Đổi giao diện|Giao diện/ }).first());
  await clickControl(page, page.getByRole('menuitemcheckbox', { name: label, exact: true }));
  await page.waitForTimeout(250);
}

async function sample(page, label) {
  await clickControl(page, 'Thử ca mẫu');
  await clickControl(page, page.getByRole('button', {
    name: new RegExp('^' + label),
  }).first());
}

async function dragFiles(context, page, paths, position) {
  const input = await context.newCDPSession(page);
  const data = { items: [], files: paths, dragOperationsMask: 1 };
  try {
    for (const type of ['dragEnter', 'dragOver', 'drop']) {
      await input.send('Input.dispatchDragEvent', { type, ...position, data });
    }
  } finally {
    await input.detach();
  }
}

async function uxSmoke(browser) {
  const context = await browser.newContext({
    viewport: { width: 1440, height: 960 }, colorScheme: 'light',
  });
  await restrict(context);
  // Keep clipboard tests inside the disposable browser context.
  await context.addInitScript(() => {
    Object.defineProperty(navigator, 'clipboard', {
      configurable: true,
      value: {
        writeText: async value => {
          if (window.qaCopyDenied) throw new DOMException('Denied for QA', 'NotAllowedError');
          window.qaClipboardText = value;
        },
        readText: async () => window.qaClipboardText ?? '',
      },
    });
  });
  const page = await context.newPage();
  const errors = [];
  const writes = [];
  page.on('pageerror', error => errors.push(error.message));
  page.on('request', request => {
    if (request.method() === 'POST' && new URL(request.url()).origin === api) {
      writes.push({ path: new URL(request.url()).pathname, value: request.postDataJSON() });
    }
  });
  try {
    await page.goto(web);
    await visible(page, 'API sẵn sàng');
    await snapshot(page, 'desktop-light');

    await page.keyboard.press('/');
    await page.locator('input:focus, textarea:focus').first().waitFor();
    await page.keyboard.insertText('example.com');
    await page.keyboard.press('/');
    assert.equal(await page.locator('input:focus').inputValue(), 'example.com/');
    await page.keyboard.press('Tab');
    await visible(page, 'Quét đường dẫn');
    await clickControl(page, 'Trợ giúp');
    await visible(page, 'Teacher stacking v2');
    await visible(page, 'Cosine similarity');
    await snapshot(page, 'glossary');
    await page.keyboard.press('Escape');
    await page.getByRole('dialog').waitFor({ state: 'detached' });
    assert.deepEqual(writes, []);
    record('Slash focuses URL; native typing, Tab and Escape remain available');

    await clickControl(page, 'Thử ca mẫu');
    await visible(page, 'Ca mẫu điền dữ liệu hoặc mở công cụ.');
    await snapshot(page, 'quick-examples');
    await clickControl(page, page.getByRole('button', { name: /^URL thông thường/ }));
    await visible(page, 'https://example.com');
    await page.getByRole('dialog').waitFor({ state: 'detached' });
    assert.deepEqual(writes, []);

    let resumePrediction;
    const gate = new Promise(resolve => { resumePrediction = resolve; });
    await page.route(api + '/predict?assessment=v1', async route => {
      if (route.request().method() === 'POST') await gate;
      return route.continue().catch(error => {
        if (!String(error).includes('Target page, context or browser has been closed')) throw error;
      });
    });
    try {
      await clickControl(page, 'Kiểm tra URL');
      await visible(page, 'Yêu cầu đã gửi tới Teacher');
      await snapshot(page, 'loading');
      await setTheme(page, 'Tối');
      assert.equal(await page.evaluate(() => localStorage.getItem('phishguard.theme')), 'dark');
      await visible(page, 'Yêu cầu đã gửi tới Teacher');
      assert.equal(writes.filter(write => write.path === '/predict').length, 1);
    } finally {
      resumePrediction();
    }
    await visible(page, 'Chưa phát hiện dấu hiệu rõ ràng');
    await page.unroute(api + '/predict?assessment=v1');
    assert.equal(writes.filter(write => write.path === '/predict').length, 1);
    assert.deepEqual(writes[0].value, { url: 'https://example.com' });
    await snapshot(page, 'result-benign-dark');
    await setTheme(page, 'Sáng');
    await snapshot(page, 'result-benign');
    record('Demo prefill requires confirmation; one actual Teacher request survives a theme change');

    const privateUrl = 'https://sub.example.com:443/private-path?token=demo-token#demo-fragment';
    await enterUrl(page, privateUrl);
    await clickControl(page, 'Kiểm tra URL');
    await visible(page, /Chưa phát hiện dấu hiệu rõ ràng|Nguy cơ cao/);
    await clickControl(page, 'Brand Detector & URL X-Ray');
    await resultTab(page, 'URL X-Ray');
    await visible(page, 'Domain đăng ký thực tế: example.com');
    const query = page.getByRole('button', { name: /^Query · Có · đã ẩn/ });
    await clickControl(page, query);
    await visible(page, 'Dữ liệu sau dấu ?');
    await visible(page, /Port · 443/);
    await visible(page, /Fragment · Có · đã ẩn/);
    await visible(page, /Thông tin đăng nhập · Đã ẩn/, false);
    assert.equal(await page.getByRole('link').count(), 0);
    await snapshot(page, 'interactive-xray');
    await clickControl(page, 'Thu gọn Cấu trúc URL và thương hiệu');
    await visible(page, 'Dữ liệu sau dấu ?', false);
    await clickControl(page, 'Mở Cấu trúc URL và thương hiệu');
    await visible(page, 'Domain đăng ký thực tế: example.com');

    await Promise.all([
      page.waitForResponse(response => response.url() === api + '/similar-cases' && response.status() === 200),
      clickControl(page, 'Tìm ca phishing tương tự'),
    ]);
    await visible(page, 'Hiểu điểm cosine');
    await page.evaluate(() => { window.qaCopyDenied = true; });
    await clickControl(page, v3Web ? 'Xem báo cáo' : 'Sao chép báo cáo');
    if (v3Web) await clickControl(page, 'Sao chép văn bản');
    await visible(page, v3Web ? 'Clipboard chưa khả dụng.' : 'Không thể sao chép.');
    assert.equal(await page.evaluate(() => window.qaClipboardText), undefined);
    await page.evaluate(() => { window.qaCopyDenied = false; });
    await clickControl(page, v3Web ? 'Sao chép văn bản' : 'Sao chép báo cáo');
    await visible(page, v3Web ? 'Đã sao chép' : 'Đã sao chép báo cáo.');
    const report = await page.evaluate(() => window.qaClipboardText);
    for (const fragment of ['sub[.]example[.]com', 'teacher-stacking-v2',
      String(release.threshold), 'URL X-Ray', 'Brand Detector', 'Similar Cases']) {
      assert.ok(report.includes(fragment), fragment);
    }
    assert.doesNotMatch(report, /demo-(?:user|pass|token|fragment)|private-path|https?:\/\//);
    await snapshot(page, 'copy-report');
    if (v3Web) await page.keyboard.press('Escape');
    record('Interactive X-Ray masks optional URL fields; clipboard handles errors and copies completed analyses only');

    await scrollToTop(page);
    await clickControl(page, 'Lịch sử');
    await visible(page, 'sub[.]example[.]com');
    await visible(page, 'example[.]com');
    await clickControl(page, page.getByRole('button', { name: 'Xem tóm tắt' }).first());
    await visible(page, release.model_version);
    await snapshot(page, 'session-history');
    await clickControl(page, page.getByRole('button', { name: 'Xóa kết quả này' }).first());
    await visible(page, 'sub[.]example[.]com', false);
    await clickControl(page, 'Xóa toàn bộ');
    await visible(page, 'Chưa có kết quả trong phiên này.');
    await page.keyboard.press('Escape');
    await page.getByRole('dialog').waitFor({ state: 'detached' });
    await enterUrl(page, 'https://example.com');
    await clickControl(page, 'Kiểm tra URL');
    await visible(page, 'Chưa phát hiện dấu hiệu rõ ràng');
    await page.reload();
    await visible(page, 'API sẵn sàng');
    await clickControl(page, 'Lịch sử');
    await visible(page, 'Chưa có kết quả trong phiên này.');
    assert.deepEqual(await page.evaluate(() => Object.keys(localStorage)), ['phishguard.theme']);
    await page.keyboard.press('Escape');
    await page.getByRole('dialog').waitFor({ state: 'detached' });
    record('Session history supports review, individual deletion, clearing and expiration on reload');

    const writesBeforeSamples = writes.length;
    await sample(page, 'Ảnh QR mẫu');
    await visible(page, 'URL đọc từ QR — chưa gửi phân tích');
    await snapshot(page, 'qr-demo');
    await clickControl(page, 'Hủy');
    await sample(page, 'Tin nhắn mẫu');
    await visible(page, 'Địa chỉ tìm được (2)');
    await page.keyboard.press('Escape');
    await page.getByRole('dialog').waitFor({ state: 'detached' });

    const started = Date.now();
    await sample(page, 'Ảnh có chữ');
    await visible(page, 'Chữ tìm được');
    assert.ok(await page.getByRole('button', { name: 'Dùng URL trong ảnh' }).count());
    await snapshot(page, 'ocr-demo');
    const ocrMs = Date.now() - started;
    await page.keyboard.press('Escape');
    await page.getByRole('dialog').waitFor({ state: 'detached' });
    await sample(page, 'URL trong chữ và QR khác nhau');
    await visible(page, 'Hai địa chỉ máy chủ khác nhau');
    await snapshot(page, 'compare-demo');
    await page.keyboard.press('Escape');
    await page.getByRole('dialog').waitFor({ state: 'detached' });
    assert.equal(writes.length, writesBeforeSamples);
    record('Quick QR, SMS and both OCR examples decode real fixtures before any report request', { first_ocr_scenario_ms: ocrMs });

    for (const [label, verdict] of [['Subdomain dễ đọc nhầm', 'example.com'], ['Tên miền Unicode', 'xn--bcher-kva.de']]) {
      await sample(page, label);
      await clickControl(page, 'Brand Detector & URL X-Ray');
      await resultTab(page, 'URL X-Ray');
      await visible(page, 'Domain đăng ký thực tế: ' + verdict);
    }
    await sample(page, 'Có thể tìm ca tương tự');
    await clickControl(page, 'Tìm ca phishing tương tự');
    await visible(page, /Cosine: [0-9]/);
    await sample(page, 'Minh họa kết quả tra cứu trống');
    await clickControl(page, 'Tìm ca phishing tương tự');
    await visible(page, 'Chưa tìm thấy ca lịch sử đủ tương tự.');
    record('Instructor examples cover IDNA, misleading subdomain and both historical outcomes');

    await scrollToTop(page);
    const fixture = path.join(root, 'apps/web/test/fixtures/message_image_compare.png');
    const field = page.getByRole('textbox', { name: /URL cần kiểm tra/ });
    const box = await field.boundingBox();
    assert.ok(box);
    const target = { x: Math.round(box.x + box.width / 2), y: Math.round(box.y + box.height / 2) };
    const writesBeforeDrop = writes.length;
    await dragFiles(context, page, [fixture], { x: 5, y: 10 });
    assert.equal(page.url(), web + '/');
    assert.equal(await page.getByRole('dialog').count(), 0);
    await dragFiles(context, page, [fixture, path.join(root, 'apps/web/test/fixtures/qr_url.png')], target);
    await visible(page, 'Hãy thả một ảnh PNG, JPEG hoặc WebP mỗi lần.');
    await dragFiles(context, page, [fixture], target);
    await visible(page, 'Hai địa chỉ máy chủ khác nhau');
    await snapshot(page, 'main-drop');
    assert.equal(writes.length, writesBeforeDrop);
    await page.keyboard.press('Escape');
    await page.getByRole('dialog').waitFor({ state: 'detached' });
    record('Main drop zone opens local comparison; multiple files and out-of-zone drops keep the app in place');

    await page.reload();
    await visible(page, 'API sẵn sàng');
    for (const theme of ['Sáng', 'Tối']) {
      await page.setViewportSize({ width: 1440, height: 960 });
      await setTheme(page, theme);
      for (const width of [320, 360, 375, 390, 430, 768, 1024, 1280, 1440, 1920, 2560]) {
        const height = width >= 1024 ? 960 : 820;
        await page.setViewportSize({ width, height });
        await page.waitForFunction(expected => innerWidth === expected, width);
        await page.evaluate(() => new Promise(resolve => requestAnimationFrame(
          () => requestAnimationFrame(resolve),
        )));
        const action = await inViewport(button(page, 'Kiểm tra URL'), height);
        assert.ok(action.height >= 44 && action.x >= 0 && action.x + action.width <= width);
        assert.equal(await page.evaluate(() => document.documentElement.scrollWidth), width);
        if (width === 375 || width === 1440) await snapshot(page,
          (width === 375 ? 'mobile-' : 'desktop-') + (theme === 'Tối' ? 'dark' : 'light'));
      }
    }
    await setTheme(page, 'Theo hệ thống');
    await page.emulateMedia({ colorScheme: 'dark', reducedMotion: 'reduce' });
    assert.equal(await page.evaluate(() => localStorage.getItem('phishguard.theme')), 'system');
    await page.reload();
    await visible(page, 'API sẵn sàng');
    await snapshot(page, 'system-dark');
    await page.setViewportSize({ width: 375, height: 820 });
    await scrollToTop(page);
    await enterUrl(page, demoBrand);
    await clickControl(page, 'Kiểm tra URL');
    await visible(page, 'Chưa phát hiện dấu hiệu rõ ràng');
    await clickControl(page, 'Chi tiết kỹ thuật');
    await visible(page, String(release.threshold));
    await snapshot(page, 'mobile-details-dark');
    assert.deepEqual(errors, []);
    record('Both themes fit 11 widths from 320 to 2560px; system and reduced motion remain usable');
  } catch (error) {
    await snapshot(page, 'qa-ux-failure').catch(() => {});
    throw error;
  } finally {
    await context.close();
  }
}

async function startupSmoke(browser) {
  if (!deployed) return;
  const context = await browser.newContext({ viewport: { width: 1440, height: 960 } });
  await restrict(context);
  const page = await context.newPage();
  let healthProbes = 0;
  let posts = 0;
  let resumeProbe;
  const cold = new Promise(resolve => { resumeProbe = resolve; });
  await page.route(api + '/health', async route => {
    if (++healthProbes === 1) {
      return route.fulfill({ status: 503, headers: { 'Access-Control-Allow-Origin': web }, body: 'QA startup' });
    }
    await cold;
    return route.continue().catch(() => {});
  });
  page.on('request', request => {
    if (request.method() === 'POST' && request.url() === api + '/predict?assessment=v1') posts++;
  });
  try {
    await page.goto(web);
    await visible(page, 'Đang chờ máy chủ khởi động');
    await enterUrl(page, good);
    await page.keyboard.press('Enter');
    await visible(page, 'Đang chờ máy chủ khởi động');
    assert.equal(posts, 0);
    await snapshot(page, 'startup-fault-injection');
    resumeProbe();
    await visible(page, 'Chưa phát hiện dấu hiệu rõ ràng');
    assert.equal(posts, 1);
    assert.ok(healthProbes >= 2);
    record('Startup fault injection displays waiting and resumes with one real Teacher request');
  } finally {
    resumeProbe();
    await context.close();
  }
}

async function webSmoke(backend) {
  const browser = await chromium.launch({ channel: 'chromium', headless: true });
  const context = await browser.newContext({ viewport: { width: 1440, height: 960 } });
  // Exercise the UI's clipboard boundary without reading/writing the host clipboard.
  await context.addInitScript(value => {
    Object.defineProperty(navigator, 'clipboard', {
      configurable: true,
      value: {
        readText: async () => {
          if (window.qaDenyClipboard) throw new DOMException('Denied for QA', 'NotAllowedError');
          return value;
        },
      },
    });
  }, demoBrand);
  const errors = [];
  const page = await context.newPage();
  page.on('pageerror', error => errors.push(error.name));
  await restrict(context);
  const assetFailures = [];
  page.on('response', response => {
    if (response.request().method() === 'GET' && response.url().startsWith(web + '/') && response.status() >= 400) {
      assetFailures.push({ url: response.url(), status: response.status() });
    }
  });
  page.on('requestfailed', request => {
    if (request.method() === 'GET' && request.url().startsWith(web + '/')) {
      assetFailures.push({ url: request.url(), error: request.failure()?.errorText });
    }
  });
  try {
    if (process.env.PGVN_BROWSER_SUITE === 'ux') {
      await uxSmoke(browser);
      if (new URL(api).protocol === 'https:') await startupSmoke(browser);
      return backend;
    }
    await page.goto(web);
    await button(page, 'Kiểm tra URL').waitFor();
    record('Initial Web interaction available', await page.evaluate(() => ({
      interactive_ms: Math.round(performance.now()),
      transferred_bytes: [...performance.getEntriesByType('navigation'), ...performance.getEntriesByType('resource')]
        .reduce((total, entry) => total + entry.transferSize, 0),
    })));
    await visible(page, 'API sẵn sàng');
    assert.ok(!await page.evaluate(() => performance.getEntriesByType('resource')
      .some(entry => entry.name.endsWith('/scan-shield.webp'))));
    await snapshot(page, 'web-input');
    const initialAction = await button(page, 'Kiểm tra URL').boundingBox();

    const submitted = [];
    page.on('request', req => {
      if (req.method() === 'POST' && req.url() === api + '/predict?assessment=v1') submitted.push(req.postDataJSON());
    });
    await button(page, 'Dán URL').click();
    await visible(page, demoBrand);
    assert.deepEqual(submitted, []);
    await page.keyboard.press('Enter');
    await visible(page, 'Chưa phát hiện dấu hiệu rõ ràng');
    assert.deepEqual(submitted, [{ url: demoBrand }]);
    const actionAfterScan = await button(page, 'Kiểm tra URL').boundingBox();
    assert.ok(initialAction && actionAfterScan && Math.abs(initialAction.y - actionAfterScan.y) <= 1);
    await button(page, 'Xóa URL').click();
    await visible(page, 'Chưa phát hiện dấu hiệu rõ ràng', false);
    assert.equal(await page.locator('input:focus, textarea:focus').first().inputValue(), '');
    record('Web paste fills URL, Enter submits once and clear removes prior result', { clipboard: 'browser test stub' });

    await page.evaluate(() => { window.qaDenyClipboard = true; });
    await button(page, 'Dán URL').click();
    await visible(page, 'Hãy dán trực tiếp vào ô URL.');
    assert.deepEqual(submitted, [{ url: demoBrand }]);
    record('Web clipboard permission denied leaves direct entry available', { clipboard: 'browser test stub' });

    await enterUrl(page, demoBrand);
    await visible(page, 'Hãy dán trực tiếp vào ô URL.', false);
    await clickControl(page, 'Kiểm tra URL');
    await visible(page, 'Chưa phát hiện dấu hiệu rõ ràng');
    const prediction = await post('/predict', demoBrand);
    assert.equal(prediction.body.threshold, release.threshold);
    await clickControl(page, 'Chi tiết kỹ thuật');
    await visible(page, 'Nhãn mô hình: benign');
    await visible(page, 'Quy tắc backend: score ≥ ' + release.threshold);
    await clickControl(page, 'Brand Detector & URL X-Ray');
    const inspection = await post(inspectEndpoint, demoBrand);
    if (!v3Web) assert.equal(inspection.body.catalog_status, 'expanded');
    assert.deepEqual(inspection.body.official_brand_ids, ['napas']);
    await visible(page, inspection.body.catalog_version + ' · ' + inspection.body.reference_brands + ' thương hiệu');
    await visible(page, v3Web ? 'Khớp miền tham chiếu' : /Khớp domain chính thức · NAPAS/);
    await resultTab(page, 'URL X-Ray');
    await visible(page, /Domain đăng ký thực tế: napas\.com\.vn/);
    await page.mouse.move(1020, 780);
    await page.mouse.wheel(0, 560);
    await page.waitForTimeout(280);
    await snapshot(page, 'web-brand-xray');
    record('Web real released Teacher + expanded Brand Detector and X-Ray');

    await clickControl(page, 'Tìm ca phishing tương tự');
    await visible(page, 'Chưa tìm thấy ca lịch sử đủ tương tự.');
    assert.deepEqual(await post('/similar-cases', demoBrand), { status: 200, body: { status: 'empty', cases: [] } });
    record('Web real Similar Cases empty response displays no cases');

    await page.route(api + '/similar-cases', async route => {
      if (route.request().method() !== 'POST') return route.continue();
      return route.fulfill({ status: 503, headers: { 'Access-Control-Allow-Origin': web },
        json: { error: { code: 'SIMILAR_CASES_UNAVAILABLE', reason: 'catalogue_unavailable' } } });
    });
    const search = button(page, 'Tìm ca phishing tương tự');
    await scrollToControl(page, search);
    await Promise.all([
      page.waitForResponse(r => r.url() === api + '/similar-cases' && r.status() === 503),
      search.click(),
    ]);
    await visible(page, 'Tra cứu lịch sử chưa sẵn sàng. Vui lòng thử lại.');
    await visible(page, 'Chưa phát hiện dấu hiệu rõ ràng');
    await resultTab(page, 'Thương hiệu');
    await visible(page, 'Brand Detector đối chiếu URL theo quy tắc danh mục.');
    await resultTab(page, 'Ca tương tự');
    await page.unroute(api + '/similar-cases');
    await clickControl(page, 'Thử lại tra cứu');
    await visible(page, 'Chưa tìm thấy ca lịch sử đủ tương tự.');
    record('Web Similar Cases 503 preserves Teacher and inspection; retry reaches real API', { fault_injection: true });

    await enterUrl(page, similarDemo);
    const similar = await post('/similar-cases', similarDemo);
    assert.equal(similar.status, 200);
    assert.equal(similar.body.status, 'ok');
    assert.ok(similar.body.cases.length > 0 && similar.body.cases.length <= 5);
    await clickControl(page, 'Tìm ca phishing tương tự');
    for (const row of similar.body.cases) {
      await visible(page, row.display_url);
      await visible(page, 'Nguồn: ' + row.source);
      assert.equal(await page.getByRole('link', { name: row.display_url }).count(), 0);
      assert.ok(row.highlights.every(range => range.start < range.end && range.end <= [...row.display_url].length));
    }
    await snapshot(page, 'web-similar');
    record('Web real Similar Cases renders defanged text and sources', {
      case_ids: similar.body.cases.map(row => row.case_id),
    });

    await enterUrl(page, flagged);
    await visible(page, 'Brand Detector đối chiếu URL theo quy tắc danh mục.', false);
    await clickControl(page, 'Kiểm tra URL');
    await visible(page, 'Nguy cơ cao');
    await snapshot(page, 'web-phishing');
    record('Web valid phishing response with changed input');

    for (const [file, text] of [
      ['broken.png', 'Không đọc được ảnh.'],
      ['no_qr.png', 'Không tìm thấy QR đọc được.'],
      ['qr_text.png', 'QR không chứa URL web hợp lệ.'],
      ['qr_bad_scheme.png', 'QR không chứa URL web hợp lệ.'],
    ]) {
      const choose = page.waitForEvent('filechooser');
      await clickControl(page, 'Chọn ảnh QR');
      await (await choose).setFiles(path.join(root, 'apps/web/test/fixtures', file));
      await visible(page, text);
      await button(page, 'Chọn ảnh khác').waitFor();
      record('Web QR error · ' + file);
    }
    const requests = [];
    page.on('request', req => { if (req.method() === 'POST' && req.url() === api + '/predict?assessment=v1') requests.push(req); });
    const choose = page.waitForEvent('filechooser');
    await clickControl(page, 'Chọn ảnh QR');
    await (await choose).setFiles(path.join(root, 'apps/web/test/fixtures/qr_url.png'));
    await visible(page, 'URL đọc từ QR — chưa gửi phân tích');
    assert.equal(requests.length, 0);
    await snapshot(page, 'web-qr-preview');
    await Promise.all([
      page.waitForResponse(r => r.url() === api + '/predict?assessment=v1' && r.status() === 200),
      clickControl(page, 'Xác nhận và phân tích'),
    ]);
    assert.equal(requests.length, 1);
    record('Web QR file decodes locally and submits only after confirmation');

    for (const width of [768, 375, 320]) {
      const height = width === 768 ? 880 : 720;
      await page.setViewportSize({ width, height });
      await page.emulateMedia({ reducedMotion: 'reduce' });
      await page.waitForLoadState('networkidle');
      await page.reload();
      await visible(page, 'API sẵn sàng');
      const action = await button(page, 'Kiểm tra URL').boundingBox();
      assert.ok(action && action.y >= 0 && action.height >= 44 && action.y + action.height <= height);
      if (width === 375) await snapshot(page, 'web-mobile-start');
      await enterUrl(page, demoBrand);
      await clickControl(page, 'Kiểm tra URL');
      await visible(page, 'Chưa phát hiện dấu hiệu rõ ràng');
      const heading = page.getByRole('heading', { name: 'Chưa phát hiện dấu hiệu rõ ràng' });
      await inViewport(heading, height);
      await clickControl(page, 'Chi tiết kỹ thuật');
      await visible(page, 'Nhãn mô hình: benign');
      await scrollToControl(page, page.getByText(/Quy tắc backend: score ≥/).first());
      await inViewport(page.getByText(/Quy tắc backend: score ≥/).first(), height);
      const overflow = await page.evaluate(() =>
        document.documentElement.scrollWidth > window.innerWidth);
      assert.equal(overflow, false);
      if (width === 375) await snapshot(page, 'web-mobile');
      const inspect = button(page, 'Brand Detector & URL X-Ray');
      await scrollToControl(page, inspect);
      await inspect.click();
      await visible(page, 'Brand Detector đối chiếu URL theo quy tắc danh mục.');
      await visible(page, 'Chưa phát hiện dấu hiệu rõ ràng');
      record('Web viewport ' + width + 'px responds without horizontal overflow');
    }

    await page.setViewportSize({ width: 960, height: 960 });
    await page.waitForLoadState('networkidle');
    await page.reload();
    await visible(page, 'API sẵn sàng');
    await clickControl(page, 'Kiểm tra URL');
    await visible(page, 'Vui lòng nhập một URL.');
    await page.waitForLoadState('networkidle');
    await page.reload();
    await visible(page, 'API sẵn sàng');
    const beforeInvalid = submitted.length;
    await enterUrl(page, 'https://example.com:bad/path');
    await clickControl(page, 'Kiểm tra URL');
    await visible(page, 'Kiểm tra tên miền, địa chỉ IP và cổng của URL.');
    await snapshot(page, 'web-invalid-url');
    await visible(page, 'https://example.com:bad/path');
    assert.equal(submitted.length, beforeInvalid);
    record('Web empty and invalid-port errors');

    await page.route(api + '/predict?assessment=v1', async route => {
      if (route.request().method() !== 'POST') return route.continue();
      return route.fulfill({ response: await route.fetch(), body: 'test-only invalid JSON' });
    });
    await enterUrl(page, good);
    await clickControl(page, 'Kiểm tra URL');
    await visible(page, 'Phản hồi máy chủ chưa đúng API contract.');
    await snapshot(page, 'web-response-error');
    await page.unroute(api + '/predict?assessment=v1');
    record('Web malformed response (HTTP fault injection)');

    if (backend) {
      await stop(backend);
      await clickControl(page, 'Thử lại');
      await visible(page, 'Không kết nối được máy chủ. Kiểm tra kết nối rồi thử lại.');
      await snapshot(page, 'web-offline');
      backend = await startBackend(false);
      await clickControl(page, 'Thử lại');
      await visible(page, 'Máy chủ chưa sẵn sàng để phân tích. Vui lòng thử lại sau.');
      await clickControl(page, 'Brand Detector & URL X-Ray');
      await visible(page, 'Brand Detector đối chiếu URL theo quy tắc danh mục.');
      record('Web degraded Teacher 503 with inspection available');
      await stop(backend);
      backend = await startBackend();
    }
    await clickControl(page, 'Thử lại');
    await visible(page, 'Chưa phát hiện dấu hiệu rõ ràng');
    record(backend ? 'Web real shutdown, restart and retry in the same tab' : 'Web recovers after retry against the configured API');
    assert.deepEqual(errors, []);
    assert.deepEqual(assetFailures, []);
    record('Web release without JavaScript errors or failed static resources');
    await touchLandscape(browser);
    await captureSmoke(browser);
    if (process.env.PGVN_BROWSER_SUITE !== 'legacy') {
      await uxSmoke(browser);
      if (new URL(api).protocol === 'https:') await startupSmoke(browser);
      await touchPortrait(browser);
    }
    return backend;
  } finally {
    await browser.close();
  }
}

// Use a test-only worker entry point to feed selected hyperlinks to the
// installed extension without desktop input. The production worker, UI and
// backend requests run as-is, including Chrome's actual popup window API.
async function extensionSmoke(backend) {
  const extension = path.join(temp, 'extension');
  fs.cpSync(path.join(root, 'apps/extension'), extension, { recursive: true });
  const manifestPath = path.join(extension, 'manifest.json');
  const manifest = JSON.parse(fs.readFileSync(manifestPath, 'utf8'));
  manifest.background.service_worker = 'smoke-input.mjs';
  fs.writeFileSync(manifestPath, JSON.stringify(manifest));
  fs.writeFileSync(path.join(extension, 'smoke-input.mjs'),
    "import './smoke-capture.mjs';\nimport './background.mjs';\n");
  fs.writeFileSync(path.join(extension, 'smoke-capture.mjs'), `
const clicked = chrome.contextMenus.onClicked;
const addListener = clicked.addListener.bind(clicked);
clicked.addListener = listener => {
  addListener(listener);
  globalThis.selectTestLink = linkUrl => listener({
    linkUrl,
    menuItemId: 'phishguard-check-link',
  });
};
`);

  const context = await chromium.launchPersistentContext(path.join(temp, 'profile'), {
    channel: 'chromium', headless: true,
    args: ['--disable-extensions-except=' + extension, '--load-extension=' + extension],
  });
  try {
    await restrict(context);
    const worker = context.serviceWorkers()[0] || await context.waitForEvent('serviceworker');
    const origin = worker.url().split('/').slice(0, 3).join('/');
    const { manifest, origins } = await worker.evaluate(async () => ({
      manifest: chrome.runtime.getManifest(), origins: (await chrome.permissions.getAll()).origins,
    }));
    assert.equal(manifest.manifest_version, 3);
    assert.deepEqual(origins, ['http://127.0.0.1/*']);
    const page = context.pages()[0];
    await page.goto(origin + '/options.html');
    await page.locator('#backend').fill(api);
    await page.locator('#save').click();
    await visible(page, 'Đã lưu địa chỉ backend.');
    await snapshot(page, 'extension-settings');
    record('Chromium headless loaded unpacked MV3 and saved backend in options');

    await context.route(web + '/extension-link', route => route.fulfill({
      contentType: 'text/html',
      body: '<title>PhishGuardVN local link fixture</title><body style="margin:60px">' +
        '<a id="fixture" style="display:block;width:380px;font:24px system-ui">Liên kết kiểm thử</a>',
    }));
    await page.goto(web + '/extension-link');
    async function selectLink(url) {
      await page.locator('#fixture').evaluate((a, href) => { a.href = href; }, url);
      const selected = await page.locator('#fixture').evaluate(a => a.href);
      const [result] = await Promise.all([
        context.waitForEvent('page', { timeout: 10000 }),
        worker.evaluate(value => globalThis.selectTestLink(value), selected),
      ]);
      await result.waitForURL(origin + '/result.html', { timeout: 6000 });
      assert.equal(page.url(), web + '/extension-link');
      return { result, selected };
    }

    const requests = [];
    context.on('request', req => {
      if (req.method() === 'POST' && req.url() === api + '/predict?assessment=v1') requests.push(req.postDataJSON());
    });
    for (const [url, label] of [[good, 'benign'], [flagged, 'phishing']]) {
      const before = requests.length;
      const { result, selected } = await selectLink(url);
      await result.locator('#label').waitFor({ state: 'visible' });
      const expected = await post('/predict?assessment=v1', selected);
      assert.equal(expected.body.label, label);
      assert.equal(expected.body.threshold, release.threshold);
      assert.equal(await result.locator('#status').textContent(), label === 'phishing'
        ? 'Nguy cơ cao' : 'Chưa phát hiện dấu hiệu rõ ràng');
      assert.equal(await result.locator('#policy').textContent(), expected.body.risk.policy_version);
      assert.equal(await result.locator('#label').textContent(), expected.body.label);
      assert.equal(await result.locator('#model').textContent(), expected.body.model);
      assert.equal(Number(await result.locator('#score').textContent()), expected.body.score);
      assert.equal(Number(await result.locator('#threshold').textContent()), expected.body.threshold);
      assert.equal(await result.locator('#hostname').textContent(), 'Hostname: ' + new URL(selected).hostname);
      assert.deepEqual(requests.slice(before), [{ url: selected }]);
      assert.equal((await result.locator('body').textContent()).includes('?mode=demo'), false);
      const stored = await worker.evaluate(() => chrome.storage.local.get(null));
      assert.deepEqual(stored, { backend: api });
      await snapshot(result, 'extension-' + label);
      record('Chromium headless · ' + label + ' · exact selected URL, API label, score and threshold',
        { label, score: expected.body.score, threshold: expected.body.threshold });
      await result.close();
    }

    const rejects = [
      ['ftp://example.com/archive', 'Chỉ kiểm tra liên kết HTTP hoặc HTTPS.', false],
      ['https://no-domain.invalid/', 'Máy chủ từ chối URL. Kiểm tra tên miền và cổng.', true],
    ];
    for (const [url, message, sends] of rejects) {
      const before = requests.length;
      const { result, selected } = await selectLink(url);
      await visible(result, message);
      assert.equal(await result.locator('#status').textContent(), 'Chưa thể đánh giá đầy đủ');
      assert.deepEqual(requests.slice(before), sends ? [{ url: selected }] : []);
      await result.close();
      record(sends ? 'Chrome real API 422' : 'Chrome unsupported scheme does not call backend');
    }

    await stop(backend);
    const { result } = await selectLink(good);
    await visible(result, 'Không kết nối được backend. Kiểm tra cấu hình hoặc thử lại.');
    await snapshot(result, 'extension-offline');
    backend = await startBackend(false);
    await result.locator('#retry').click();
    await visible(result, 'Teacher chưa sẵn sàng. Hãy thử lại sau.');
    await stop(backend);
    backend = await startBackend();
    for (const [status, message] of [
      [500, 'Máy chủ gặp lỗi khi phân tích. Hãy thử lại.'],
      [200, 'Phản hồi không đúng API contract.'],
    ]) {
      await context.route(api + '/predict?assessment=v1', route => route.fulfill({
        status, body: 'test-only invalid prediction response',
      }));
      await result.locator('#retry').click();
      await visible(result, message);
      assert.equal(await result.locator('#label').isVisible(), false);
      await context.unroute(api + '/predict?assessment=v1');
      record('Chrome HTTP fault injection · ' + status);
    }

    await context.route(api + '/predict?assessment=v1', async route => {
      await new Promise(resolve => setTimeout(resolve, 8500));
      await route.abort().catch(() => {});
    });
    await result.locator('#retry').click();
    await visible(result, 'Máy chủ phản hồi quá chậm. Hãy thử lại.');
    assert.equal(await result.locator('#label').isVisible(), false);
    await context.unroute(api + '/predict?assessment=v1');
    record('Chrome timeout (delayed transport)');
    await result.locator('#retry').click();
    await result.locator('#label').waitFor({ state: 'visible' });
    assert.equal(await result.locator('#label').textContent(), 'benign');
    record('Chrome real backend offline, degraded Teacher 503, restart and retry');
    return backend;
  } finally {
    await context.close();
  }
}

async function main() {
  temp = fs.mkdtempSync('/tmp/pgvn-w89-browser-');
  fs.mkdirSync(out, { recursive: true });
  assert.equal(Boolean(process.env.PGVN_WEB_URL), Boolean(process.env.PGVN_API_URL), 'Provide both deployment URLs');
  const extensionOnly = process.env.PGVN_BROWSER_SUITE === 'extension';
  assert.ok(!extensionOnly || !deployed, 'Extension mode uses a real local Teacher');
  const backend = deployed ? null : await startBackend();
  let live = backend;
  if (!extensionOnly) {
    if (!deployed) {
      server(['-m', 'http.server', '3308', '--bind', '127.0.0.1', '--directory',
        process.env.PGVN_WEB_DIR || 'apps/web/build/web']);
    }
    await poll(web, r => r.ok);
    live = await webSmoke(backend);
  }
  if (live) live = await extensionSmoke(live);
  assert.equal(unexpectedNetwork.size, 0, [...unexpectedNetwork].join(', '));
  record('No browser requests to inspected links or external origins');
  const version = execFileSync(chromium.executablePath(), ['--version'], { encoding: 'utf8' }).trim();
  const report = {
    revision: execFileSync('git', ['rev-parse', 'HEAD'], { cwd: root, encoding: 'utf8' }).trim(),
    browser: version,
    execution: stagedFiles ? 'Headless Chromium with verified staged Web bytes' :
      extensionOnly ? 'Headless Chromium; extension input provided to the production handler by a test worker' :
      'Headless Chromium against the configured Web and API',
    web,
    api,
    platform: process.platform + ' ' + process.arch,
    model: release.model_version,
    artifact_sha256: release.bundle.sha256,
    threshold: release.threshold,
    checks: results,
    live_similar_results: !extensionOnly,
  };
  fs.writeFileSync(path.join(out, 'browser_smoke.json'), JSON.stringify(report, null, 2) + '\n');
  if (live) await stop(live);
}

if (require.main === module) {
  main().catch(error => {
    console.error(error);
    process.exitCode = 1;
  }).finally(async () => {
    await Promise.all([...children].map(stop));
    if (temp) fs.rmSync(temp, { recursive: true, force: true });
  });
}

module.exports = { api, web, restrict, unexpectedNetwork, button, enterUrl, visible,
  clickControl, scrollToTop, setTheme, snapshot, out, root };
