// Apache-2.0
import { createServer } from 'node:http';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { build } from 'esbuild';
import { exportPKCS8, generateKeyPair, jwtVerify } from 'jose';
import { convertV4MiniflareOptions, Miniflare } from 'miniflare';
import assert from 'node:assert/strict';

export const origin = 'https://feedback.example.test';
export const feedbackPath = '/v1/apps/bookee/feedback';
export const commentsUrl = 'https://api.github.com/repos/Flo-Ari/bookee/issues/7/comments';
export const body = '  设置建议 😃\nrepo=elsewhere&issue=99\n末行  \n';
const script = (await build({
  entryPoints: [fileURLToPath(new URL('worker.js', import.meta.url))],
  bundle: true, format: 'esm', write: false,
})).outputFiles[0].text;
const { privateKey, publicKey } = await generateKeyPair('RS256', { extractable: true });
export const bindings = {
  FEEDBACK_ORIGIN: origin,
  GITHUB_APP_CLIENT_ID: 'Iv1.fixture',
  GITHUB_APP_PRIVATE_KEY: await exportPKCS8(privateKey),
  GITHUB_INSTALLATION_ID: '23',
};

export async function createFixture({ post = () => new Response(null, { status: 201 }),
  mint = () => 201, runtimeBindings = bindings } = {}) {
  const persistence = await mkdtemp(join(tmpdir(), 'bookee-feedback-test-'));
  const upstreamErrors = [];
  const comments = [];
  let mf;
  function start() {
    mf = new Miniflare(convertV4MiniflareOptions({
      name: 'fixture-worker', modules: true, script, compatibilityDate: '2026-12-01',
      durableObjects: { FEEDBACK: { className: 'FeedbackLedger', useSQLite: true } },
      resourcePersistencePath: persistence,
      ratelimits: { FEEDBACK_REQUESTS: { namespace_id: '1498959471', simple: { limit: 12, period: 60 } } },
      bindings: runtimeBindings,
      outboundService: async request => {
        try {
          const authorization = request.headers.get('Authorization');
          assert.equal(request.method, 'POST');
          switch (request.url) {
            case 'https://api.github.com/app/installations/23/access_tokens':
              await jwtVerify(authorization.slice('Bearer '.length), publicKey, { issuer: 'Iv1.fixture', algorithms: ['RS256'] });
              assert.deepEqual(await request.json(), { repository_ids: [1498959471], permissions: { issues: 'write' } });
              return Response.json({ token: 'ghs_fixture.stateless.token' }, { status: mint() });
            case commentsUrl:
              assert.equal(authorization, 'Bearer ghs_fixture.stateless.token');
              assert.equal(request.headers.get('X-GitHub-Api-Version'), '2026-03-10');
              comments.push(await request.json());
              return await post();
            default: assert.fail(`Unexpected upstream route ${new URL(request.url).pathname}`);
          }
        } catch (error) {
          upstreamErrors.push(error);
          return new Response(null, { status: 500 });
        }
      },
    }));
  }
  start();
  return {
    comments,
    fetch: (path, init) => mf.dispatchFetch(new URL(path, origin), init),
    async restart() { await mf.dispose(); start(); },
    async close() {
      await mf.dispose();
      await rm(persistence, { recursive: true, force: true });
      assert.deepEqual(upstreamErrors, []);
    },
  };
}

// Optional loopback bridge for the Flutter-to-Worker acceptance test.
if (process.argv[1] === fileURLToPath(import.meta.url)) {
  let mints = 0;
  const fixture = await createFixture({ mint: () => mints++ ? 201 : 503 });
  const server = createServer(async (request, response) => {
    if (request.url === '/fixture-count' && request.method === 'GET') {
      response.end(JSON.stringify({ comments: fixture.comments.length, exact: fixture.comments[0]?.body === body }));
      return;
    }
    if (request.url !== feedbackPath || request.method !== 'POST') {
      response.writeHead(404).end();
      return;
    }
    try {
      const chunks = [];
      for await (const chunk of request) chunks.push(chunk);
      const result = await fixture.fetch(feedbackPath, {
        method: 'POST', headers: request.headers, body: Buffer.concat(chunks),
      });
      // Simulate a lost receipt after the fixture accepted the first comment.
      response.writeHead(result.status === 201 ? 502 : result.status);
      response.end(result.status === 201 ? '{}' : await result.text());
    } catch {
      response.writeHead(500).end();
    }
  });
  server.listen(0, '127.0.0.1', () => console.log(`http://127.0.0.1:${server.address().port}`));
  process.on('SIGTERM', () => server.close(async () => { await fixture.close(); }));
}
