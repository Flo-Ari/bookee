// Apache-2.0
import assert from 'node:assert/strict';
import test from 'node:test';
import { bindings, body, createFixture, feedbackPath, origin } from './fixture.js';
import worker, { FeedbackLedger } from './worker.js';

const id = 'a'.repeat(32);
const keyFor = n => n.toString(16).padStart(32, '0');

async function fixture(t, options) {
  const f = await createFixture(options);
  t.after(() => f.close());
  return {
    ...f,
    send({ key = id, path = feedbackPath, payload = { body }, headers = {} } = {}) {
      return f.fetch(path, { method: 'POST', body: JSON.stringify(payload), headers: {
        'Idempotency-Key': key, 'Content-Type': 'application/json', ...headers,
      } });
    },
  };
}

test('fresh anonymous client sends exact text only to issue 7 and can replay after restart', async t => {
  const f = await fixture(t);
  const health = await f.fetch('/healthz');
  assert.deepEqual(await health.json(), { status: 'ok', feedbackConfigured: true });
  assert.deepEqual(f.comments, []);
  const created = await f.send();
  assert.equal(created.status, 201);
  assert.deepEqual(await created.json(), { submissionId: id, status: 'sent' });
  await f.restart();
  const replay = await f.send({ headers: { 'CF-Connecting-IP': '192.0.2.7' } });
  assert.equal(replay.status, 200);
  assert.deepEqual(await replay.json(), { submissionId: id, status: 'sent' });
  assert.equal((await f.send({ payload: { body: `edited ${body}` } })).status, 409);
  assert.deepEqual(f.comments, [{ body }]);
});

test('rejects arbitrary destinations, obsolete login routes, invalid envelopes and oversized bodies', async t => {
  const f = await fixture(t);
  for (const path of ['/v1/feedback', '/v1/apps/prombee/feedback', '/v1/apps/fittee/feedback',
    '/v1/apps/bookee/auth/start', '/v1/apps/bookee/auth/session', '/v1/auth/github',
    `${feedbackPath}?issue=99`, `${feedbackPath}/99`, `https://other.example.test${feedbackPath}`]) {
    assert.equal((await f.send({ path })).status, 404, path);
  }
  assert.equal((await f.fetch('/v1/auth/github?code=fictional')).status, 404);
  assert.equal((await f.fetch(feedbackPath)).status, 405);
  assert.equal((await f.send({ key: '../other' })).status, 400);
  assert.equal((await f.send({ headers: { Authorization: 'Bearer fixture' } })).status, 400);
  for (const payload of [{ body, repo: 'other/repo' }, { body, issue: 99 }, { body: '  \n' }, { body: '\ud800' }]) {
    assert.equal((await f.send({ payload })).status, 400);
  }
  assert.equal((await f.send({ payload: { body: '中'.repeat(5_462) } })).status, 413);
  assert.equal((await f.fetch(feedbackPath, {
    method: 'POST', headers: { 'Idempotency-Key': id, 'Content-Type': 'application/json' },
    body: ' '.repeat(100_001),
  })).status, 413);
  assert.deepEqual(f.comments, []);
});

test('liveness remains available without credentials; limiter and storage failures fail closed', async t => {
  const f = await fixture(t, { runtimeBindings: { FEEDBACK_ORIGIN: origin } });
  assert.deepEqual(await (await f.fetch('/healthz')).json(), { status: 'ok', feedbackConfigured: false });
  assert.equal((await f.send()).status, 503);

  const request = () => new Request(origin + feedbackPath, { method: 'POST' });
  const fetchLedger = () => assert.fail('Denied request reached durable storage');
  const env = { ...bindings, FEEDBACK: { getByName: fetchLedger } };
  const limited = await worker.fetch(request(), {
    ...env, FEEDBACK_REQUESTS: { limit: async () => ({ success: false }) },
  });
  assert.equal(limited.status, 429);
  assert.equal(limited.headers.get('Retry-After'), '60');
  assert.equal((await worker.fetch(request(), {
    ...env, FEEDBACK_REQUESTS: { limit: async () => { throw new Error('fixture unavailable'); } },
  })).status, 503);

  const ledger = new FeedbackLedger({ storage: { kv: {
    get: key => key === 'rate:login-free' ? { day: -1 } : undefined,
    put: () => assert.fail('Corrupt budget allowed a write'),
  } } }, bindings);
  assert.equal((await ledger.submit(id, body)).status, 503);
});

test('coalesces simultaneous submissions and never repeats an ambiguous GitHub write', async t => {
  const { promise: started, resolve: start } = Promise.withResolvers();
  const { promise: gate, resolve: finish } = Promise.withResolvers();
  const f = await fixture(t, { post: async () => {
    start();
    await gate;
    return new Response(null, { status: 502 });
  } });
  const first = f.send();
  await Promise.race([started, first.then(() => assert.fail('POST did not reach GitHub fixture'))]);
  try {
    assert.equal((await f.send()).status, 202);
    const replay = await f.send({ key: keyFor(9) });
    assert.equal(replay.status, 429);
    assert.ok(Number(replay.headers.get('Retry-After')) > 0);
  } finally {
    finish();
  }
  assert.equal((await first).status, 202);
  await f.restart();
  assert.equal((await f.send()).status, 202);
  assert.deepEqual(f.comments, [{ body }]);
});

test('pre-dispatch failure and expired installation token retain exact retry ID', async t => {
  let mints = 0;
  let writes = 0;
  const f = await fixture(t, {
    mint: () => mints++ ? 201 : 503,
    post: () => new Response(null, { status: writes++ ? 422 : 401 }),
  });
  assert.equal((await f.send()).status, 503);
  assert.equal(f.comments.length, 0);
  assert.equal((await f.send({ payload: { body: 'changed' } })).status, 409);
  assert.equal((await f.send()).status, 503);
  const rejected = await f.send();
  assert.equal(rejected.status, 422);
  assert.deepEqual(await rejected.json(), { submissionId: id, status: 'rejected' });
  assert.equal((await f.send()).status, 422);
  assert.deepEqual(f.comments, [{ body }, { body }]);
});

test('honors previously stored operation receipts without a login identity', async () => {
  const idFor = status => ({ sent: keyFor(1), pending: keyFor(2), rejected: keyFor(3) })[status];
  const hash = Buffer.from(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(body))).toString('hex');
  const kv = new Map();
  for (const status of ['sent', 'pending', 'rejected']) {
    kv.set(`operation:${idFor(status)}`, { actor: 'legacy-fixture', hash, status });
  }
  kv.put = () => assert.fail('A legacy receipt must never reserve a second send');
  const ledger = new FeedbackLedger({ storage: { kv } }, {});
  assert.deepEqual(await (await ledger.submit(idFor('sent'), body)).json(), {
    submissionId: idFor('sent'), status: 'sent',
  });
  assert.equal((await ledger.submit(idFor('pending'), body)).status, 202);
  assert.equal((await ledger.submit(idFor('rejected'), body)).status, 422);
  assert.equal((await ledger.submit(idFor('sent'), 'changed')).status, 409);
});

test('respects durable upstream cooldown and never follows comment redirects', async t => {
  const throttled = await fixture(t, { post: () => new Response(null, { status: 429, headers: { 'Retry-After': '300' } }) });
  assert.equal((await throttled.send()).status, 429);
  await throttled.restart();
  const limited = await throttled.send({ key: keyFor(9), payload: { body: 'new text' } });
  assert.equal(limited.status, 429);
  assert.ok(Number(limited.headers.get('Retry-After')) > 0);
  assert.equal(throttled.comments.length, 1);

  const redirected = await fixture(t, { post: () => Response.redirect('https://another.example.test/issues/99/comments') });
  assert.equal((await redirected.send()).status, 202);
  assert.equal(redirected.comments.length, 1);
});

test('caps new sends globally across IPs and restarts and still serves old receipts', async t => {
  const f = await fixture(t);
  for (let n = 1; n <= 20; n++) {
    const response = await f.send({ key: keyFor(n), payload: { body: `message ${n}` },
      headers: { 'CF-Connecting-IP': `192.0.2.${n}` } });
    assert.equal(response.status, 201);
  }
  await f.restart();
  const limited = await f.send({ key: keyFor(21), payload: { body: 'message 21' } });
  assert.equal(limited.status, 429);
  assert.ok(Number(limited.headers.get('Retry-After')) > 0);
  assert.equal((await f.send({ key: keyFor(1), payload: { body: 'message 1' } })).status, 200);
  assert.equal(f.comments.length, 20);
});

test('the daily budget resets at midnight UTC and expires old body replay guards', () => {
  const now = Date.now();
  const today = Math.floor(now / 86_400_000);
  const digest = 'a'.repeat(64);
  const kv = new Map([['rate:login-free', { day: today - 1, attempts: 20, recent: [
    { id: keyFor(2), hash: digest, until: now - 1 },
  ] }]]);
  kv.put = kv.set.bind(kv);
  const ledger = new FeedbackLedger({ storage: { kv } }, bindings);
  assert.equal(ledger.reserve(id, digest, `operation:${id}`, undefined), undefined);
  const budget = kv.get('rate:login-free');
  assert.equal(budget.day, today);
  assert.equal(budget.attempts, 1);
  assert.deepEqual(budget.recent.map(entry => entry.id), [id]);
});
