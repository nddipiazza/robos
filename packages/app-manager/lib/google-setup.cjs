'use strict';

const http = require('node:http');
const { createHash, randomBytes } = require('node:crypto');

const CALLBACK = '/robos-setup';
const ERROR_TEXT = new Map([
  ['denied', 'This Google email is not trusted by the Rowbose server.'],
  ['invalid', 'Google could not verify the account. Start sign-in again.'],
  ['unavailable', 'The Rowbose server could not complete Google sign-in. Try again.'],
  ['cancelled', 'Google sign-in was cancelled.'],
]);

async function signInWithGoogle({ origin, openBrowser, signal, redeem }) {
  const verifier = randomBytes(32).toString('base64url');
  const challenge = createHash('sha256').update(verifier).digest('base64url');
  let resolveCallback;
  const callback = new Promise(resolve => { resolveCallback = resolve; });
  const server = http.createServer((request, response) => {
    if (request.method !== 'GET' || request.headers.host !== '127.0.0.1:' + server.address().port ||
        !request.url.startsWith(CALLBACK + '?')) {
      response.writeHead(404).end();
      return;
    }
    const url = new URL(request.url, 'http://127.0.0.1');
    const valid = url.searchParams.get('state') === challenge;
    const grant = url.searchParams.get('grant');
    const error = ERROR_TEXT.get(url.searchParams.get('error'));
    if (!valid || (!/^[A-Za-z0-9_-]{43}$/.test(grant || '') && !error)) {
      response.writeHead(404).end();
      return;
    }
    response.writeHead(200, {
      'Content-Type': 'text/plain; charset=utf-8', 'Cache-Control': 'no-store', 'Referrer-Policy': 'no-referrer',
    });
    response.end('Return to RobOS App Manager to continue setup.', () => resolveCallback({ grant, error }));
  });
  const abort = () => resolveCallback({ error: signal.reason.message });
  signal.addEventListener('abort', abort, { once: true });
  try {
    await new Promise((resolve, reject) => {
      server.once('error', reject);
      server.listen(0, '127.0.0.1', resolve);
    });
    signal.throwIfAborted();
    const url = new URL('/v1/google/start', origin);
    url.search = new URLSearchParams({ port: String(server.address().port), challenge });
    await openBrowser(url.href);
    const { grant, error } = await callback;
    if (error) throw new Error(error);
    signal.throwIfAborted();
    return await redeem(grant, verifier);
  } finally {
    signal.removeEventListener('abort', abort);
    server.close();
    server.closeAllConnections();
  }
}

module.exports = { signInWithGoogle };
