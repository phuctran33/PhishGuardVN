import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

import { backendOrigin, CheckError, DEFAULT_BACKEND, hostPermission, parsePrediction, predict, riskForPrediction, selectedHostname, waitForBackend } from '../prediction.mjs';

const testResponse = {
  label: 'phishing',
  model: 'teacher-stacking-v2',
  score: 0.73,
  score_kind: 'probability',
  decision_rule: 'score >= threshold',
  score_definition: 'fixture',
  protocol: 'test fixture',
  threshold: 0.7,
};

test('Manifest V3 grants only the chosen checks and configuration', () => {
  const m = JSON.parse(readFileSync(new URL('../manifest.json', import.meta.url), 'utf-8'));
  assert.equal(m.manifest_version, 3);
  assert.deepEqual(m.permissions, ['contextMenus', 'storage']);
  assert.deepEqual(m.host_permissions, ['http://127.0.0.1/*']);
  assert.equal(m.content_scripts, undefined);
  assert.equal(m.web_accessible_resources, undefined);
});

test('backend URL is an HTTPS origin or HTTP loopback', () => {
  assert.equal(backendOrigin(DEFAULT_BACKEND), DEFAULT_BACKEND);
  assert.equal(backendOrigin('https://EXAMPLE.com/'), 'https://example.com');
  assert.equal(hostPermission('http://localhost:18380'), 'http://localhost/*');
  for (const origin of ['http://example.com', 'https://user@example.com', 'https://example.com/api',
    'https://example.com/?key=private', 'https://example.com/#x', 'https:example.com', 'file:///file']) {
    assert.throws(() => backendOrigin(origin), { code: 'BACKEND_ORIGIN' });
  }
});

test('source URL is never visited and is passed unmodified only in POST JSON', async () => {
  const raw = 'https://EXAMPLE.com:443/A%2Fa?temp=private';
  const send = async (url, options) => {
    assert.equal(url, DEFAULT_BACKEND + '/predict?assessment=v1');
    assert.deepEqual(JSON.parse(options.body), { url: raw });
    assert.equal(options.credentials, 'omit');
    assert.equal(options.cache, 'no-store');
    assert.equal(options.method, 'POST');
    assert.equal(options.redirect, 'error');
    assert.equal(options.referrerPolicy, 'no-referrer');
    return Response.json(testResponse);
  };
  assert.equal(selectedHostname(raw), 'example.com');
  assert.equal((await predict(raw, DEFAULT_BACKEND, { send })).label, 'phishing');
});

test('prediction display follows API label and uses the API threshold', () => {
  const p = parsePrediction({ ...testResponse, threshold: 0.9, label: 'benign' });
  assert.equal(p.label, 'benign');
  assert.equal(p.threshold, 0.9);
  for (const patch of [
    { label: 'safe' }, { score: NaN }, { score: 1.2 }, { model: '' },
    { threshold: undefined }, { threshold: -1 }, { decision_rule: 'invalid' },
    { score_kind: 'decision_function' },
  ]) {
    assert.throws(() => parsePrediction({ ...testResponse, ...patch }), { code: 'INVALID_RESPONSE' });
  }
});

test('product caution keeps the model label and requires a valid assessment', async () => {
  const risk = {
    risk_level: 'caution',
    risk_reasons: ['brand_credential_cue'],
    hostname: 'example.com',
    inspection_complete: true,
    policy_version: 'url-risk-v1+brand-preview',
    model_version: testResponse.model,
    inspection_engine_version: 'brand-inspection-v3.2.0',
    capabilities: ['model', 'brand_direct'],
    scope_limits: [],
    brand_ids: ['paypal'],
  };
  const raw = { ...testResponse, label: 'benign', score: 0.3 };
  const prediction = parsePrediction({ ...raw, risk });
  assert.equal(prediction.label, 'benign');
  assert.equal(riskForPrediction(prediction).risk_level, 'caution');
  assert.equal(riskForPrediction(parsePrediction(raw)).risk_level, 'inconclusive');
  assert.throws(() => parsePrediction({ ...raw, risk: {
    ...risk, risk_level: 'no_clear_signal', inspection_complete: false,
  } }), { code: 'INVALID_RESPONSE' });
  const send = async () => Response.json({ ...raw, risk: { ...risk, hostname: 'example.org' } });
  await assert.rejects(predict('https://example.com/', DEFAULT_BACKEND, { send }), { code: 'INVALID_RESPONSE' });
});

for (const [status, code] of [[422, 'INVALID_URL'], [503, 'MODEL_UNAVAILABLE'], [500, 'INFERENCE_FAILED']]) {
  test('HTTP ' + status + ' has its own sanitized status', async () => {
    const send = async () => new Response('test-only private diagnostics', { status });
    await assert.rejects(predict('https://example.com', DEFAULT_BACKEND, { send }), { code });
  });
}

test('invalid URL and unsupported schemes never make a request', async () => {
  const send = async () => assert.fail('unexpected request');
  await assert.rejects(predict('ftp://example.com', DEFAULT_BACKEND, { send }), { code: 'UNSUPPORTED_SCHEME' });
  await assert.rejects(predict('https://example.com:bad', DEFAULT_BACKEND, { send }), { code: 'INVALID_URL' });
});

test('malformed response and offline are distinguishable', async () => {
  const url = 'https://example.com';
  const malformed = async () => new Response('<html>test-only</html>');
  await assert.rejects(predict(url, DEFAULT_BACKEND, { send: malformed }), { code: 'INVALID_RESPONSE' });
  const offline = async () => { throw new TypeError('test-only network error'); };
  await assert.rejects(predict(url, DEFAULT_BACKEND, { send: offline }), { code: 'NETWORK_ERROR' });
});

test('timeout aborts the configured backend request and supports retry', async () => {
  const send = async (_, { signal }) => {
    // Keep the test event loop alive while AbortSignal.timeout() is pending.
    const timer = setTimeout(() => {}, 100);
    try {
      await new Promise((_, reject) =>
        signal.addEventListener('abort', () => reject(signal.reason), { once: true }),
      );
    } finally {
      clearTimeout(timer);
    }
  };
  await assert.rejects(
    predict('https://example.com', DEFAULT_BACKEND, { timeoutMs: 5, send }),
    { code: 'TIMEOUT', retryable: true },
  );
});

test('cloud startup retries only a URL-free health probe', async () => {
  const delays = [];
  let requests = 0;
  let starting = 0;
  await waitForBackend('https://api.example.org', {
    onStarting: () => starting++,
    pause: async delay => { delays.push(delay); },
    send: async (url, options) => {
      assert.equal(url, 'https://api.example.org/health');
      assert.equal(options.body, undefined);
      assert.equal(options.credentials, 'omit');
      ++requests;
      return requests < 3
        ? new Response('<html>startup</html>', { status: 503 })
        : Response.json({ model_ready: true });
    },
  });
  assert.equal(requests, 3);
  assert.equal(starting, 1);
  assert.deepEqual(delays, [2000, 4000]);
  await assert.rejects(waitForBackend('https://api.example.org', {
    send: async () => Response.json({ model_ready: false }),
    pause: async () => assert.fail('model is loaded only at process startup'),
  }), { code: 'MODEL_UNAVAILABLE', retryable: true });
});

test('unreachable cloud timeout allows one minute of startup and stops probing', async () => {
  let waited = 0;
  let requests = 0;
  await assert.rejects(waitForBackend('https://api.example.org', {
    pause: async delay => { waited += delay; },
    send: async () => {
      requests++;
      throw new TypeError('network unavailable');
    },
  }), { code: 'BACKEND_UNREACHABLE', retryable: true });
  assert.equal(requests, 7);
  assert.equal(waited, 62000);
});

const productUrls = JSON.parse(readFileSync(
  new URL('../../../tests/fixtures/url_input_cases.json', import.meta.url),
  'utf8',
));
for (const { id, url, hostname, append_a = 0 } of productUrls) {
  test('shared URL contract: ' + id, () => {
    const exactUrl = url + 'a'.repeat(append_a);
    if (hostname && /^https?:\/\//iu.test(exactUrl)) {
      assert.equal(selectedHostname(exactUrl), hostname);
    } else {
      assert.throws(() => selectedHostname(exactUrl), CheckError);
    }
  });
}
