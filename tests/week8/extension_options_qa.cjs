// Chrome MV3 options UI in a temporary headless profile, original extension files.
// A headless run cannot accept the native optional-permission prompt.
const { chromium } = require('../week7/node_modules/playwright');
const { execFileSync } = require('node:child_process');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const opts = Object.fromEntries(process.argv.slice(2).map(value => {
  const i = value.indexOf('='); return [value.slice(0, i), value.slice(i + 1)];
}));
if (!opts['--handoff-root'] || !opts['--output']) throw Error('Specify --handoff-root and --output');
const root = path.resolve(opts['--handoff-root']);
const extension = path.join(root, 'apps/extension');
const expected = '3bce3726bc800b840713d543beb6b7824d77e7c4';
const revision = execFileSync('git', ['-c', `safe.directory=${root.replaceAll('\\', '/')}`, '-C', root, 'rev-parse', 'HEAD'], { encoding: 'utf8' }).trim();
assert.equal(revision, expected, 'Wrong source revision; inspect the new handoff before testing');
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'pgvn-w9-options-'));
function removeProfile() {
  const root = fs.realpathSync(os.tmpdir());
  const target = fs.realpathSync(dir);
  const relative = path.relative(root, target);
  assert(relative && !relative.startsWith('..' + path.sep) && !path.isAbsolute(relative));
  assert(path.basename(target).startsWith('pgvn-w9-options-'));
  fs.rmSync(target, { recursive: true, force: true });
}
const report = { started_at_utc: new Date().toISOString(), revision, scope: 'original unpacked extension; Chromium headless with temporary profile; native prompts and context menu are not automated', checks: [] };
let context;
async function check(name, fn) {
  try { await fn(); report.checks.push({ name, status: 'pass' }); console.log('PASS', name); }
  catch (error) { report.checks.push({ name, status: 'fail', error: error.message }); process.exitCode = 1; console.error('FAIL', name, error.message); }
}

(async () => {
  try {
    report.browser = execFileSync(chromium.executablePath(), ['--version'], { encoding: 'utf8' }).trim();
    context = await chromium.launchPersistentContext(dir, { channel: 'chromium', headless: true, args: ['--disable-extensions-except=' + extension, '--load-extension=' + extension] });
    const worker = context.serviceWorkers()[0] || await context.waitForEvent('serviceworker', { timeout: 20000 });
    const origin = worker.url().split('/').slice(0, 3).join('/');
    const page = await context.newPage();
    await page.goto(origin + '/options.html');
    await check('Original unpacked MV3 extension starts with localhost-only access', async () => {
      const state = await worker.evaluate(async () => ({ manifest: chrome.runtime.getManifest(), permissions: await chrome.permissions.getAll() }));
      assert.equal(state.manifest.manifest_version, 3);
      assert.equal(state.manifest.background.service_worker, 'background.mjs');
      assert.deepEqual(state.permissions.origins, ['http://127.0.0.1/*']);
    });
    await check('Options saves and normalizes localhost URL', async () => {
      await page.locator('#backend').fill('http://127.0.0.1:8000/');
      await page.locator('#save').click();
      await page.getByText('Đã lưu địa chỉ backend.').waitFor();
      assert.deepEqual(await worker.evaluate(() => chrome.storage.local.get(null)), { backend: 'http://127.0.0.1:8000' });
    });
    await check('Options rejects HTTP remote origin without replacing saved backend', async () => {
      await page.locator('#backend').fill('http://example.org');
      await page.locator('#save').click();
      await page.getByText('Nhập địa chỉ gốc HTTPS hoặc HTTP trên localhost/127.0.0.1.').waitFor();
      assert.deepEqual(await worker.evaluate(() => chrome.storage.local.get(null)), { backend: 'http://127.0.0.1:8000' });
    });
    await page.locator('#backend').fill('https://phishguardvn-api.onrender.com');
    await page.locator('#save').click();
    await page.waitForTimeout(2500);
    const feedback = await page.locator('#feedback').textContent();
    const origins = (await worker.evaluate(() => chrome.permissions.getAll())).origins || [];
    const saveDisabled = await page.locator('#save').isDisabled();
    report.https_permission_observation = { feedback, origins, save_disabled: saveDisabled };
    report.checks.push({ name: 'HTTPS optional-host permission confirmation', status: 'blocked', reason: 'Native browser permission prompt cannot be confirmed through the headless run; no conclusion about product behavior.' });
    console.log('BLOCKED HTTPS permission: manual headed Chrome confirmation required');
  } catch (error) {
    report.fatal = String(error.stack || error); process.exitCode = 1; console.error(report.fatal);
  } finally {
    if (context) await context.close();
    removeProfile();
    for (const status of ['pass', 'fail', 'blocked']) report[status] = report.checks.filter(c => c.status === status).length;
    report.status = process.exitCode ? 'fail' : report.blocked ? 'partial' : 'pass';
    const output = path.resolve(opts['--output']);
    fs.mkdirSync(path.dirname(output), { recursive: true });
    fs.writeFileSync(output, JSON.stringify(report, null, 2) + '\n');
    console.log(JSON.stringify({ status: report.status, pass: report.pass, fail: report.fail, blocked: report.blocked, output }));
    if (report.blocked && !process.exitCode) process.exitCode = 2;
  }
})();
