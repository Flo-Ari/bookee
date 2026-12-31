// Apache-2.0
import assert from 'node:assert/strict';
import { generateKeyPairSync } from 'node:crypto';
import test from 'node:test';
import { verifyInstallation } from './verify-installation.js';

const { privateKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
const pem = privateKey.export({ type: 'pkcs8', format: 'pem' });
const permissions = { issues: 'write', metadata: 'read' };
const app = { owner: { login: 'Flo-Ari' }, client_id: 'Iv1.fixture', permissions };
const installation = { id: 23, account: { login: 'Flo-Ari' }, repository_selection: 'selected', permissions };
const bookee = { id: 1498959471, full_name: 'Flo-Ari/bookee' };

function fixture({ appInfo = app, installations = [installation], repositories = [bookee] } = {}) {
  const calls = [];
  const request = async (url, options) => {
    const parsed = new URL(url);
    assert.equal(parsed.origin, 'https://api.github.com');
    assert.equal(options.redirect, 'error');
    const call = `${options.method} ${parsed.pathname}`;
    calls.push(call);
    switch (call) {
      case 'GET /app': return Response.json(appInfo);
      case 'GET /app/installations': return Response.json(installations);
      case 'POST /app/installations/23/access_tokens':
        assert.deepEqual(JSON.parse(options.body), { permissions: { metadata: 'read' } });
        return Response.json({ token: 'ghs_fixture' }, { status: 201 });
      case 'GET /installation/repositories':
        assert.equal(options.headers.Authorization, 'Bearer ghs_fixture');
        return Response.json({ total_count: repositories.length, repositories });
      case 'DELETE /installation/token':
        assert.equal(options.headers.Authorization, 'Bearer ghs_fixture');
        return new Response(null, { status: 204 });
      default: assert.fail(`Unexpected request: ${call}`);
    }
  };
  return { calls, request };
}

test('checks the complete installation scope and revokes its metadata-only token', async () => {
  const { calls, request } = fixture();
  assert.equal(await verifyInstallation('Iv1.fixture', pem, request), 23);
  assert.deepEqual(calls, ['GET /app', 'GET /app/installations', 'POST /app/installations/23/access_tokens',
    'GET /installation/repositories', 'DELETE /installation/token']);
});

test('rejects extra permissions, multiple or suspended installations, wrong owner, all-repo access, and extra repositories', async () => {
  for (const options of [
    { appInfo: { ...app, owner: { login: 'other-owner' } } },
    { appInfo: { ...app, permissions: { ...permissions, contents: 'write' } } },
    { installations: [installation, { ...installation, id: 24 }] },
    { installations: [{ ...installation, repository_selection: 'all' }] },
    { installations: [{ ...installation, suspended_at: '2026-12-30T00:00:00Z' }] },
  ]) {
    const { calls, request } = fixture(options);
    await assert.rejects(verifyInstallation('Iv1.fixture', pem, request));
    assert.ok(calls.every(call => call.startsWith('GET ')));
  }
  const { calls, request } = fixture({ repositories: [bookee, { id: 23, full_name: 'Flo-Ari/Prombee' }] });
  await assert.rejects(verifyInstallation('Iv1.fixture', pem, request), /select only Flo-Ari\/bookee/);
  assert.equal(calls.at(-1), 'DELETE /installation/token');
});
