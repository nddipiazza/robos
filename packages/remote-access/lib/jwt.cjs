'use strict';

const { createPublicKey, verify } = require('node:crypto');

function jwtVerifier({ fetchKeys = fetch, now = Date.now } = {}) {
  const providers = new Map();

  async function keysFor(url, kid) {
    const entry = providers.get(url) || { keys: new Map(), expires: 0, retryAt: 0 };
    providers.set(url, entry);
    if ((entry.expires <= now() || !entry.keys.has(kid)) && entry.retryAt <= now() && !entry.pending) {
      entry.retryAt = now() + 30_000;
      entry.pending = (async () => {
        const response = await fetchKeys(url, { signal: AbortSignal.timeout(5000), redirect: 'error' });
        if (!response.ok) throw new Error('Identity provider signing keys unavailable.');
        const { keys } = await response.json();
        entry.keys = new Map(keys.filter(key => key.kty === 'RSA' && key.kid)
          .map(key => [key.kid, createPublicKey({ key, format: 'jwk' })]));
        entry.expires = now() + 10 * 60_000;
      })().finally(() => { entry.pending = null; });
    }
    if (entry.pending && (!entry.keys.has(kid) || entry.expires <= now())) await entry.pending;
    return entry.expires > now() ? entry.keys.get(kid) : null;
  }

  return async (token, url, accept) => {
    if (typeof token !== 'string' || token.length > 8192) return null;
    try {
      const [header, payload, signature, extra] = token.split('.');
      if (extra !== undefined || ![header, payload, signature].every(part => /^[A-Za-z0-9_-]+$/.test(part || ''))) return null;
      const { alg, kid } = JSON.parse(Buffer.from(header, 'base64url'));
      const claims = JSON.parse(Buffer.from(payload, 'base64url'));
      const time = Math.floor(now() / 1000);
      if (alg !== 'RS256' || typeof kid !== 'string' || !Number.isSafeInteger(claims.exp) || claims.exp <= time ||
          (claims.nbf !== undefined && (!Number.isSafeInteger(claims.nbf) || claims.nbf > time)) ||
          typeof claims.sub !== 'string' || !claims.sub || !accept(claims)) return null;
      const key = await keysFor(url, kid);
      return key && verify('sha256', Buffer.from(header + '.' + payload), key, Buffer.from(signature, 'base64url')) ? claims : null;
    } catch {
      return null;
    }
  };
}

module.exports = { jwtVerifier };
