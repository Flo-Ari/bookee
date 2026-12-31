// Apache-2.0
import { createPrivateKey } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { pathToFileURL } from 'node:url';
import { SignJWT } from 'jose';

const owner = 'Flo-Ari';
const repository = 'Flo-Ari/bookee';
const repositoryId = 1498959471;

function hasOnlyFeedbackPermissions(permissions) {
  return permissions?.issues === 'write' && permissions.metadata === 'read' && Object.keys(permissions).length === 2;
}

export async function verifyInstallation(clientId, pem, request = fetch) {
  if (!/^[A-Za-z0-9._-]+$/.test(clientId ?? '')) throw new Error('Invalid GitHub App Client ID');
  const jwt = await new SignJWT({})
    .setProtectedHeader({ alg: 'RS256' })
    .setIssuer(clientId)
    .setIssuedAt(Math.floor(Date.now() / 1000) - 60)
    .setExpirationTime('5m')
    .sign(createPrivateKey(pem));

  async function github(path, { token = jwt, method = 'GET', payload, status = 200 } = {}) {
    const response = await request(`https://api.github.com${path}`, {
      method,
      redirect: 'error',
      headers: {
        Accept: 'application/vnd.github+json',
        Authorization: `Bearer ${token}`,
        'Content-Type': 'application/json',
        'User-Agent': 'Bookee-feedback',
        'X-GitHub-Api-Version': '2026-03-10',
      },
      body: payload === undefined ? undefined : JSON.stringify(payload),
      signal: AbortSignal.timeout(10000),
    });
    if (response.status !== status) throw new Error(`${method} ${path} returned HTTP ${response.status}`);
    return status === 204 ? undefined : response.json();
  }

  const app = await github('/app');
  if (app.owner?.login !== owner || app.client_id !== clientId || !hasOnlyFeedbackPermissions(app.permissions)) {
    throw new Error('Expected the Flo-Ari GitHub App with only Issues write and Metadata read');
  }
  const installations = await github('/app/installations?per_page=2');
  if (!Array.isArray(installations) || installations.length !== 1) throw new Error('Expected one GitHub App installation');
  const [installation] = installations;
  if (!Number.isSafeInteger(installation.id) || installation.id < 1 || installation.account?.login !== owner ||
      installation.repository_selection !== 'selected' || installation.suspended_at ||
      !hasOnlyFeedbackPermissions(installation.permissions)) {
    throw new Error('Expected an active installation scoped to selected Flo-Ari repositories');
  }
  // No repository filter here: verify the full installation scope with a read-only token.
  const { token } = await github(`/app/installations/${installation.id}/access_tokens`, {
    method: 'POST', payload: { permissions: { metadata: 'read' } }, status: 201,
  });
  if (typeof token !== 'string' || !token.startsWith('ghs_')) throw new Error('Invalid verification token');
  try {
    const result = await github('/installation/repositories?per_page=2', { token });
    if (result.total_count !== 1 || result.repositories?.length !== 1 ||
        result.repositories[0].id !== repositoryId || result.repositories[0].full_name !== repository) {
      throw new Error('GitHub App installation must select only Flo-Ari/bookee');
    }
  } finally {
    await github('/installation/token', { token, method: 'DELETE', status: 204 });
  }
  return installation.id;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    const [clientId, keyFile] = process.argv.slice(2);
    if (!clientId || !keyFile) throw new Error('Usage: node verify-installation.js <public-client-id> <private-key-file>');
    const id = await verifyInstallation(clientId, await readFile(keyFile));
    process.stdout.write(`Verified Flo-Ari/bookee only. GitHub installation ID: ${id}\n`);
  } catch (error) {
    process.stderr.write(`${error.message}\n`);
    process.exitCode = 1;
  }
}
