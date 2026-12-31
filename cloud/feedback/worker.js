// Apache-2.0
import { importPKCS8, SignJWT } from 'jose';

const api = 'https://api.github.com';
const issue = '/repos/Flo-Ari/bookee/issues/7';
const repositoryId = 1498959471;
const feedbackPath = '/v1/apps/bookee/feedback';
const idPattern = /^[a-f0-9]{32}$/;
const hashPattern = /^[a-f0-9]{64}$/;
const encoder = new TextEncoder();
const dayMs = 86_400_000;
const duplicateWindowMs = 600_000;
const dailyCap = 20;
const requestByteLimit = 100_000;
const feedbackByteLimit = 16_384;

function json(status, body = {}, headers = {}) {
  return Response.json(body, { status, headers: { 'Cache-Control': 'no-store', ...headers } });
}

const receipt = (code, submissionId, status) => json(code, { submissionId, status });
const limited = (until, now = Date.now()) => json(429, {}, {
  'Retry-After': String(Math.max(1, Math.ceil((until - now) / 1000))),
});

async function hash(body) {
  const digest = await crypto.subtle.digest('SHA-256', encoder.encode(body));
  return Array.from(new Uint8Array(digest), b => b.toString(16).padStart(2, '0')).join('');
}

function github(path, authorization, payload) {
  return fetch(api + path, {
    method: 'POST',
    redirect: 'manual',
    signal: AbortSignal.timeout(10_000),
    headers: {
      Authorization: authorization,
      Accept: 'application/vnd.github+json',
      'Content-Type': 'application/json',
      'User-Agent': 'Bookee-feedback',
      'X-GitHub-Api-Version': '2026-03-10',
    },
    body: JSON.stringify(payload),
  });
}

async function readBody(request) {
  if (Number(request.headers.get('Content-Length')) > requestByteLimit) return { status: 413 };
  if (!request.body) return { status: 400 };
  const buffer = new Uint8Array(requestByteLimit);
  const reader = request.body.getReader();
  let size = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      if (size + value.length > requestByteLimit) {
        await reader.cancel();
        return { status: 413 };
      }
      buffer.set(value, size);
      size += value.length;
    }
    const value = JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(buffer.subarray(0, size)));
    if (!value || typeof value.body !== 'string' || Object.keys(value).length !== 1) return { status: 400 };
    const { body } = value;
    if (!body.isWellFormed() || !body.trim()) return { status: 400 };
    return encoder.encode(body).length > feedbackByteLimit ? { status: 413 } : { body };
  } catch {
    return { status: 400 };
  } finally {
    reader.releaseLock();
  }
}

function validBudget(value, day) {
  return value && Number.isSafeInteger(value.day) && value.day >= 0 && value.day <= day &&
    Number.isSafeInteger(value.attempts) && value.attempts >= 0 && value.attempts <= dailyCap &&
    Array.isArray(value.recent) && value.recent.every(entry => entry && hashPattern.test(entry.hash) &&
      idPattern.test(entry.id) && Number.isSafeInteger(entry.until) && entry.until >= 0);
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const health = url.pathname === '/healthz';
    if (url.search || (!health && url.pathname !== feedbackPath) ||
        url.protocol !== 'https:' || url.origin !== env.FEEDBACK_ORIGIN) return json(404);
    if (request.method !== (health ? 'GET' : 'POST')) return json(405);
    const feedbackConfigured = Boolean(/^[A-Za-z0-9._-]+$/.test(env.GITHUB_APP_CLIENT_ID ?? '') &&
      env.GITHUB_APP_PRIVATE_KEY && /^[1-9]\d*$/.test(env.GITHUB_INSTALLATION_ID ?? '') &&
      env.FEEDBACK && env.FEEDBACK_REQUESTS);
    if (health) return json(200, { status: 'ok', feedbackConfigured });
    if (!feedbackConfigured) return json(503);
    try {
      // Cloudflare supplies this header. It is used only by the edge limiter.
      const key = request.headers.get('CF-Connecting-IP') ?? 'unknown';
      if (!(await env.FEEDBACK_REQUESTS.limit({ key })).success) return limited(Date.now() + 60_000);
      return await env.FEEDBACK.getByName(issue).fetch(request);
    } catch {
      return json(503);
    }
  },
};

export class FeedbackLedger {
  constructor(ctx, env) {
    this.ctx = ctx;
    this.storage = ctx.storage.kv;
    this.env = env;
    this.preparing = new Set();
  }

  async installationToken() {
    const env = this.env;
    const key = await importPKCS8(env.GITHUB_APP_PRIVATE_KEY, 'RS256');
    const now = Math.floor(Date.now() / 1000);
    const assertion = await new SignJWT({})
      .setProtectedHeader({ alg: 'RS256' })
      .setIssuer(env.GITHUB_APP_CLIENT_ID)
      .setIssuedAt(now - 60)
      .setExpirationTime(now + 540)
      .sign(key);
    const response = await github(`/app/installations/${env.GITHUB_INSTALLATION_ID}/access_tokens`,
      `Bearer ${assertion}`, { repository_ids: [repositoryId], permissions: { issues: 'write' } });
    if (response.status !== 201) throw new Error('Installation authorization unavailable');
    const { token } = await response.json();
    if (typeof token !== 'string' || !token.startsWith('ghs_')) throw new Error('Invalid installation token');
    return token;
  }

  async fetch(request) {
    if (issue !== this.ctx.id.name) return json(404);
    const id = request.headers.get('Idempotency-Key');
    if (request.headers.has('Authorization') || !idPattern.test(id ?? '') ||
        !/^application\/json(?:;|$)/i.test(request.headers.get('Content-Type') ?? '')) return json(400);
    const { status, body } = await readBody(request);
    if (status) return json(status);
    return this.submit(id, body);
  }

  reserve(id, hash, key, existing) {
    const now = Date.now();
    const day = Math.floor(now / dayMs);
    const budget = this.storage.get('rate:login-free');
    const cooldown = this.storage.get('rate:retry-after') ?? 0;
    if (!Number.isSafeInteger(cooldown) || cooldown < 0 ||
        (budget !== undefined && !validBudget(budget, day))) return json(503);
    if (now < cooldown) return limited(cooldown, now);
    const attempts = budget?.day === day ? budget.attempts : 0;
    if (attempts >= dailyCap) return limited((day + 1) * dayMs, now);
    const recent = budget?.recent.filter(entry => now < entry.until) ?? [];
    const repeat = recent.find(entry => entry.hash === hash && entry.id !== id);
    if (repeat) return limited(repeat.until, now);
    // These synchronous writes are committed together before outbound I/O.
    if (existing === undefined) this.storage.put(key, { hash, status: 'retryable' });
    this.storage.put('rate:login-free', { day, attempts: attempts + 1, recent: [
      ...recent.filter(entry => entry.id !== id), { hash, id, until: now + duplicateWindowMs },
    ] });
  }

  async submit(id, body) {
    const bodyHash = await hash(body);
    const key = `operation:${id}`;
    const existing = this.storage.get(key);
    if (existing !== undefined) {
      if (!existing || !hashPattern.test(existing.hash ?? '')) return json(503);
      if (existing.hash !== bodyHash) return json(409);
      if (existing.status === 'sent') return receipt(200, id, 'sent');
      if (existing.status === 'rejected') return receipt(422, id, 'rejected');
      if (existing.status === 'pending') return json(202);
      if (existing.status !== 'retryable') return json(503);
    }
    if (this.preparing.has(id)) return json(202);

    const limitResponse = this.reserve(id, bodyHash, key, existing);
    if (limitResponse) return limitResponse;

    this.preparing.add(id);
    let token;
    try {
      await this.ctx.storage.sync();
      token = await this.installationToken();
    } catch {
      return json(503);
    } finally {
      this.preparing.delete(id);
    }
    // Persist the irreversible boundary before dispatching any comment POST.
    const operation = { hash: bodyHash, status: 'pending' };
    this.storage.put(key, operation);
    await this.ctx.storage.sync();
    try {
      const result = await github(`${issue}/comments`, `Bearer ${token}`, { body });
      if (result.status === 201) {
        this.storage.put(key, { ...operation, status: 'sent' });
        return receipt(201, id, 'sent');
      }
      const retryAfter = Number.parseInt(result.headers.get('Retry-After'), 10);
      const primaryLimit = result.headers.get('X-RateLimit-Remaining') === '0';
      if (result.status === 429 || (result.status === 403 && (retryAfter > 0 || primaryLimit))) {
        const now = Date.now();
        const reset = primaryLimit ? Number.parseInt(result.headers.get('X-RateLimit-Reset'), 10) * 1000 : 0;
        const current = this.storage.get('rate:retry-after') ?? 0;
        const until = Math.max(now + (retryAfter > 0 ? retryAfter : 60) * 1000, reset || 0, current);
        this.storage.put('rate:retry-after', until);
        this.storage.put(key, { ...operation, status: 'retryable' });
        return limited(until, now);
      }
      if (result.status === 401) {
        // GitHub declined the token before writing the comment; try a fresh token later.
        this.storage.put(key, { ...operation, status: 'retryable' });
        return json(503);
      }
      if ([400, 403, 404, 410, 422].includes(result.status)) {
        this.storage.put(key, { ...operation, status: 'rejected' });
        return receipt(422, id, 'rejected');
      }
    } catch {
      // A network error after dispatch may have created a public comment.
    }
    return json(202);
  }
}
