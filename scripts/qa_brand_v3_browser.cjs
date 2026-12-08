// Exercise the release Web against the real API using synthetic and reference URLs.
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { chromium } = require('playwright');
const { api, web, root, out, restrict, unexpectedNetwork, button, enterUrl,
  visible, clickControl, scrollToTop, setTheme, snapshot } = require('./qa_week8_browser.cjs');

const tab = (page, name) => page.getByRole('tab', { name, exact: true }).first();
const roles = (page, role, name) => page.getByRole(role, { name, exact: true }).first();
const catalog = 'brand-catalog-v3';
const benign = 'https://napas.com.vn/';
const review = 'https://napas.example.org/qa-private-path?session=qa-private-value#qa-private-fragment';
const checks = [];

function pass(check, extra = {}) {
  checks.push({ check, ...extra });
  console.log('PASS', check);
}

async function checkedDownload(page, label, filename) {
  const pending = page.waitForEvent('download');
  await clickControl(page, label);
  const download = await pending;
  assert.equal(download.suggestedFilename(), filename);
  const file = path.join(out, filename);
  await download.saveAs(file);
  return file;
}

async function writeField(page, name, value) {
  await clickControl(page, roles(page, 'textbox', name));
  await page.locator('input:focus, textarea:focus').first().waitFor();
  await page.waitForTimeout(180);
  await page.keyboard.press('ControlOrMeta+A');
  await page.keyboard.insertText(value);
  assert.equal(await page.locator('input:focus, textarea:focus').first().inputValue(), value);
}

async function toggleView(page, label) {
  await scrollToTop(page);
  await clickControl(page, 'Chế độ hiển thị');
  await clickControl(page, roles(page, 'menuitemcheckbox', label));
}

async function choose(page, name) {
  await scrollToTop(page);
  await clickControl(page, tab(page, name));
}

async function checkExtension(zip) {
  const temp = fs.mkdtempSync(path.join(os.tmpdir(), 'phishguard-v3-extension-'));
  try {
    const packageDir = path.join(temp, 'package');
    execFileSync('unzip', ['-q', zip, '-d', packageDir]);
    const files = execFileSync('git', ['ls-files', 'apps/extension'], { cwd: root, encoding: 'utf8' })
      .trim().split('\n').filter(file => !file.includes('/tests/') && !file.endsWith('/README.md'));
    const base = fs.existsSync(path.join(packageDir, 'manifest.json')) ? packageDir : path.join(packageDir, 'phishguard-chrome');
    for (const file of files) {
      assert.deepEqual(fs.readFileSync(path.join(base, file.slice('apps/extension/'.length))),
        fs.readFileSync(path.join(root, file)));
    }
    const context = await chromium.launchPersistentContext(path.join(temp, 'profile'), {
      headless: true, channel: 'chromium', args: [
        '--disable-extensions-except=' + base, '--load-extension=' + base,
      ],
    });
    try {
      const worker = context.serviceWorkers()[0] || await context.waitForEvent('serviceworker');
      const extensionOrigin = worker.url().split('/').slice(0, 3).join('/');
      const page = await context.newPage();
      await page.goto(extensionOrigin + '/options.html');
      const loopbackApi = 'http://127.0.0.1:18380';
      await page.locator('#backend').fill(loopbackApi);
      await page.getByRole('button', { name: /Lưu/ }).click();
      await visible(page, 'Đã lưu địa chỉ backend.');
      assert.deepEqual(await worker.evaluate(() => chrome.storage.local.get('backend')), { backend: loopbackApi });
      pass('Downloaded extension matches tracked runtime files and saves loopback settings in a clean Chromium profile');
    } finally {
      await context.close();
    }
  } finally {
    fs.rmSync(temp, { recursive: true, force: true });
  }
}

async function main() {
  assert.ok(process.env.PGVN_WEB_URL && process.env.PGVN_API_URL && process.env.PGVN_EVIDENCE_DIR);
  fs.mkdirSync(out, { recursive: true });
  const browser = await chromium.launch({ headless: true, channel: 'chromium' });
  const context = await browser.newContext({ viewport: { width: 1440, height: 1040 }, reducedMotion: 'reduce' });
  await restrict(context);
  const page = await context.newPage();
  const posts = [], assets = [], errors = [];
  page.on('pageerror', error => errors.push(error.message));
  context.on('request', request => {
    const url = new URL(request.url());
    if (url.origin === api && request.method() === 'POST') posts.push([url.pathname, request.postDataJSON()]);
    if (url.origin === web) assets.push(url.pathname);
  });
  const names = () => posts.map(([route]) => route);
  try {
    await page.goto(web);
    await visible(page, 'API sẵn sàng');
    assert.deepEqual(posts, []);
    assert.equal(assets.some(asset => /\/ocr\/|\.part\.js|quiz_vi\.json|phishguard-chrome\.zip/.test(asset)), false);
    await snapshot(page, 'v3-desktop-light');
    const invalid = 'https://example.org:65536/';
    await enterUrl(page, invalid);
    await clickControl(page, 'Kiểm tra URL');
    await visible(page, 'Cổng (port) không hợp lệ.');
    await visible(page, invalid);
    assert.deepEqual(posts, []);
    await enterUrl(page, review);
    await visible(page, 'Cổng (port) không hợp lệ.', false);
    assert.deepEqual(posts, []);
    pass('An invalid port preserves the displayed URL, accepts a correction and sends no request');

    await clickControl(page, roles(page, 'checkbox', 'Phân tích toàn diện'));
    await clickControl(page, roles(page, 'checkbox', 'Tra cứu thêm ca tương tự'));
    await clickControl(page, 'Kiểm tra URL');
    await visible(page, /Chưa phát hiện dấu hiệu rõ ràng|Nguy cơ cao/);
    await visible(page, /Thương hiệu và cấu trúc · Có kết quả/);
    await visible(page, /Ca tương tự · [0-9]+ ca/);
    assert.deepEqual(names().sort(), ['/inspect/v3', '/predict', '/similar-cases']);
    assert.ok(posts.every(([, payload]) => payload.url === review));
    await clickControl(page, page.getByRole('tab', { name: 'Thương hiệu', exact: true }).last());
    await visible(page, 'Tên thương hiệu trên domain khác');
    await visible(page, 'Domain tham chiếu · napas.com.vn');
    await snapshot(page, 'v3-brand-evidence');
    await clickControl(page, tab(page, 'URL X-Ray'));
    await visible(page, 'Domain đăng ký thực tế: example.org');
    await clickControl(page, page.getByRole('button', { name: /^Query · Có · đã ẩn/ }).first());
    await visible(page, 'Dữ liệu sau dấu ?');
    await visible(page, 'qa-private-value', true); // Only the editable input retains the original value.
    await snapshot(page, 'v3-url-anatomy');
    await toggleView(page, 'Chế độ riêng tư');
    await visible(page, 'Domain đăng ký thực tế: Đã ẩn');
    await visible(page, /qa-private-(?:value|path|fragment)/, false);
    await clickControl(page, 'Xem báo cáo');
    await visible(page, 'Xem trước báo cáo');
    const report = await checkedDownload(page, 'Tải Markdown', 'phishguard-report.md');
    const markdown = fs.readFileSync(report, 'utf8');
    assert.match(markdown, /teacher-stacking-v2|Teacher/);
    assert.doesNotMatch(markdown, /qa-private-|example\.org|napas\[\.\]example/);
    await page.keyboard.press('Escape');
    await page.getByRole('dialog').waitFor({ state: 'detached' });
    await toggleView(page, 'Chế độ riêng tư');
    assert.equal(posts.length, 3);
    pass('Comprehensive, per-brand evidence, redacted X-Ray and private Markdown produce three real requests');

    await choose(page, 'Nhiều URL');
    const failed = 'https://example.com/qa-batch?key=private-batch';
    await writeField(page, 'Danh sách URL', [benign, benign, 'ftp://example.org/', failed].join('\n'));
    await clickControl(page, 'Xem danh sách');
    await visible(page, '2 URL hợp lệ · bỏ 1 dòng trùng');
    await visible(page, 'Dòng cần sửa: 3');
    assert.equal(posts.length, 3);
    let injected = 0;
    await page.route(api + '/predict?assessment=v1', async route => {
      if (route.request().method() !== 'POST' || route.request().postDataJSON().url !== failed) return route.continue();
      injected++;
      return route.fulfill({ status: 503, headers: { 'Access-Control-Allow-Origin': web },
        json: { error: { code: 'MODEL_NOT_READY', reason: 'qa_fault' } } });
    });
    await clickControl(page, 'Xác nhận và kiểm tra');
    await visible(page, '2/2 đã có phản hồi');
    await visible(page, 'Thử lại ca lỗi');
    assert.deepEqual(posts.slice(3), [['/predict', { url: benign }], ['/predict', { url: failed }]]);
    assert.equal(injected, 1);
    await page.unroute(api + '/predict?assessment=v1');
    await clickControl(page, 'Thử lại ca lỗi');
    await visible(page, 'Thử lại ca lỗi', false);
    assert.deepEqual(posts.at(-1), ['/predict', { url: failed }]);
    const csv = fs.readFileSync(await checkedDownload(page, 'Tải CSV', 'phishguard-batch.csv'), 'utf8');
    assert.match(csv, /napas\[\.\]com\[\.\]vn/);
    assert.doesNotMatch(csv, /private-batch|qa-batch/);
    await snapshot(page, 'v3-batch');
    pass('Batch validates, deduplicates, confirms, retries only the failed URL and exports safe CSV', { injectedHttpStatus: 503 });

    const first = 'https://example.com/qa-first';
    const remaining = 'https://example.net/qa-remaining';
    await writeField(page, 'Danh sách URL', [first, remaining].join('\n'));
    await clickControl(page, 'Xem danh sách');
    let releaseFirst;
    const firstResponse = new Promise(resolve => { releaseFirst = resolve; });
    await page.route(api + '/predict?assessment=v1', async route => {
      if (route.request().method() === 'POST' && route.request().postDataJSON().url === first) {
        await firstResponse;
      }
      return route.continue();
    });
    const requestsBeforeStop = posts.length;
    try {
      await clickControl(page, 'Xác nhận và kiểm tra');
      await clickControl(page, 'Dừng các URL còn lại');
    } finally {
      releaseFirst();
    }
    await visible(page, '1/2 đã có phản hồi');
    assert.deepEqual(posts.slice(requestsBeforeStop), [['/predict', { url: first }]]);
    await page.unroute(api + '/predict?assessment=v1');
    pass('Batch stops the queued URL while completing the already submitted Teacher request');

    await choose(page, 'So sánh');
    await writeField(page, 'URL A', benign);
    await writeField(page, 'URL B', review);
    const compareAt = posts.length;
    await clickControl(page, 'Đối chiếu cấu trúc');
    await visible(page, 'Hostname · Khác nhau');
    await visible(page, 'Tên thương hiệu trên domain khác');
    assert.deepEqual(names().slice(compareAt), ['/inspect/v3', '/inspect/v3']);
    await clickControl(page, 'Chạy Teacher cho URL B');
    await visible(page, /Chưa phát hiện dấu hiệu rõ ràng|Nguy cơ cao/);
    assert.deepEqual(posts.at(-1), ['/predict', { url: review }]);
    await snapshot(page, 'v3-compare');
    pass('Compare shows structural differences and requests Teacher only for side B');

    await choose(page, 'Thương hiệu');
    await visible(page, '1976 thương hiệu · 1988 domain · ' + catalog);
    assert.ok(assets.some(asset => asset.endsWith('.part.js')));
    await writeField(page, 'Tên thương hiệu, domain hoặc alias', 'napas');
    await clickControl(page, 'Tìm thương hiệu');
    await visible(page, '1 mục phù hợp');
    await clickControl(page, page.getByRole('button', { name: /^NAPAS/ }).first());
    await visible(page, 'napas[.]com[.]vn · xác minh');
    await snapshot(page, 'v3-directory');
    await clickControl(page, 'Đưa vào ô kiểm tra');
    await visible(page, benign);
    assert.deepEqual(posts.at(-1), ['/brand-directory', { query: 'napas', category: '', vietnam_scope: '', page: 1 }]);
    pass('Directory fetches live catalog lazily and fills a confirmed reference without analysis');

    const learnAt = posts.length;
    await choose(page, 'Khám phá');
    await visible(page, 'Trước khi mở một liên kết');
    assert.equal(assets.some(asset => asset.endsWith('quiz_vi.json')), false);
    await clickControl(page, tab(page, 'Câu hỏi'));
    await visible(page, 'Đâu là tên miền đăng ký');
    await clickControl(page, 'example.com');
    await visible(page, 'Chính xác.');
    await clickControl(page, 'Câu tiếp theo');
    await visible(page, 'HTTPS cho biết');
    await snapshot(page, 'v3-quiz');
    await clickControl(page, tab(page, 'Mã QR mẫu'));
    await visible(page, 'https://example.com/guide');
    await checkedDownload(page, 'Tải PNG', 'phishguard-qr.png');
    await clickControl(page, 'Mở trong công cụ ảnh');
    await visible(page, 'Dùng URL từ QR');
    await snapshot(page, 'v3-qr');
    await clickControl(page, 'Dùng URL từ QR');
    await page.getByRole('dialog').waitFor({ state: 'detached' });
    assert.equal(await page.locator('input:focus, textarea:focus').first().inputValue(), 'https://example.com/guide');
    assert.equal(posts.length, learnAt);
    assert.ok(assets.some(asset => asset.endsWith('quiz_vi.json')));
    pass('Education, lazy quiz, feedback and generated QR decoded locally');

    await clickControl(page, 'Đối chiếu ảnh & QR');
    const chooser = page.waitForEvent('filechooser');
    await clickControl(page, 'Chọn ảnh');
    await (await chooser).setFiles(path.join(root, 'apps/web/test/fixtures/message_image_compare.png'));
    await visible(page, 'Hai địa chỉ máy chủ khác nhau');
    await visible(page, 'Vùng chữ trên ảnh');
    await visible(page, 'Vùng mã QR trên ảnh');
    await visible(page, 'example.org');
    await visible(page, 'example.com');
    assert.ok(assets.includes('/ocr/eng.traineddata.gz'));
    assert.ok(assets.includes('/ocr/vie.traineddata.gz'));
    await snapshot(page, 'v3-ocr');
    await page.keyboard.press('Escape');
    await page.getByRole('dialog').waitFor({ state: 'detached' });
    assert.equal(posts.length, learnAt);
    pass('Image text and QR reveal different hostnames without submitting the image or URL');

    await choose(page, 'Tiện ích Chrome');
    await visible(page, 'Load unpacked');
    const zip = await checkedDownload(page, 'Tải ZIP cài đặt', 'phishguard-chrome.zip');
    await snapshot(page, 'v3-chrome');
    await choose(page, 'Về dự án');
    await visible(page, 'Nguồn bằng chứng');
    await visible(page, 'Đánh giá Brand Detector');
    await snapshot(page, 'v3-research');
    pass('Research and Chrome installation pages expose sources and real artifacts');

    await choose(page, 'Kiểm tra');
    await clickControl(page, roles(page, 'checkbox', 'Kiểm tra nhanh'));
    await enterUrl(page, benign);
    let releaseFocusCheck;
    const delayFocusCheck = new Promise(resolve => { releaseFocusCheck = resolve; });
    await page.route(api + '/predict?assessment=v1', async route => {
      if (route.request().method() === 'POST') await delayFocusCheck;
      return route.continue();
    });
    try {
      await clickControl(page, 'Kiểm tra URL');
      await clickControl(page, page.getByRole('textbox', { name: /URL cần kiểm tra/ }).first());
      await page.locator('input:focus, textarea:focus').first().waitFor();
    } finally {
      releaseFocusCheck();
    }
    await visible(page, 'Chưa phát hiện dấu hiệu rõ ràng');
    assert.equal(await page.locator('input:focus, textarea:focus').first().inputValue(), benign);
    await page.unroute(api + '/predict?assessment=v1');
    pass('A delayed Teacher result preserves an input the user reopened');

    await page.setViewportSize({ width: 390, height: 844 });
    await choose(page, 'Kiểm tra');
    await setTheme(page, 'Tối');
    await toggleView(page, 'Chế độ trình chiếu');
    await visible(page, 'Chế độ trình chiếu đang dùng chữ lớn');
    await snapshot(page, 'v3-mobile-dark-presentation');
    await toggleView(page, 'Chế độ trình chiếu');
    await setTheme(page, 'Sáng');
    await snapshot(page, 'v3-mobile-light');
    assert.equal(await page.evaluate(() => document.documentElement.scrollWidth), 390);
    assert.deepEqual(errors, []);
    assert.equal(unexpectedNetwork.size, 0, [...unexpectedNetwork].join(', '));
    pass('Mobile presentation fits, theme changes preserve page results and no external destination was visited');
    await checkExtension(zip);
  } catch (error) {
    await snapshot(page, 'v3-failure').catch(() => {});
    throw error;
  } finally {
    await browser.close();
  }
  fs.writeFileSync(path.join(out, 'workspace-v3-browser.json'), JSON.stringify({
    web, api, staged_files: Boolean(process.env.PGVN_STAGED_FILES),
    browser: execFileSync(chromium.executablePath(), ['--version'], { encoding: 'utf8' }).trim(),
    checks, posts: names(), assets: [...new Set(assets)],
  }, null, 2) + '\n');
}

main().catch(error => { console.error(error); process.exitCode = 1; });
