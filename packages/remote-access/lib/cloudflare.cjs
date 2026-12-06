'use strict';

const { createPublicKey, verify } = require('node:crypto');

function accessVerifier({ fetchKeys = fetch, now = Date.now } = {}) {
  let cache;
  let loading;
  let lastAttempt = -Infinity;

  async function getKeys(team) {
    if (loading?.team === team) return loading.promise;
    lastAttempt = now();
    const promise = (async () => {
      const response = await fetchKeys('https://' + team + '/cdn-cgi/access/certs', {
        signal: AbortSignal.timeout(5000), redirect: 'error',
      });
      if (!response.ok) throw new Error('Cloudflare signing keys unavailable.');
      const { keys } = await response.json();
      cache = {
        team, expires: now() + 10 * 60_000,
        keys: new Map(keys.filter(key => key.kty === 'RSA' && key.kid)
          .map(key => [key.kid, createPublicKey({ key, format: 'jwk' })])),
      };
      return cache;
    })();
    loading = { team, promise };
    try {
      return await promise;
    } finally {
      if (loading?.promise === promise) loading = null;
    }
  }

  return async (token, team, audience) => {
    if (!/^[a-z0-9-]+\.cloudflareaccess\.com$/.test(team) || typeof token !== 'string' || token.length > 8192) return null;
    try {
      const [header, payload, signature, extra] = token.split('.');
      if (extra !== undefined || ![header, payload, signature].every(part => /^[A-Za-z0-9_-]+$/.test(part || ''))) return null;
      const { alg, kid } = JSON.parse(Buffer.from(header, 'base64url'));
      const claims = JSON.parse(Buffer.from(payload, 'base64url'));
      const time = Math.floor(now() / 1000);
      if (alg !== 'RS256' || typeof kid !== 'string' || claims.iss !== 'https://' + team ||
          !Array.isArray(claims.aud) || !claims.aud.includes(audience) || claims.type !== 'app' ||
          !Number.isSafeInteger(claims.exp) || claims.exp <= time ||
          (claims.nbf !== undefined && (!Number.isSafeInteger(claims.nbf) || claims.nbf > time)) ||
          typeof claims.sub !== 'string' || !claims.sub || typeof claims.email !== 'string' || !claims.email) return null;

      const current = cache?.team === team && cache.expires > now();
      if (!current || (!cache.keys.has(kid) && now() - lastAttempt >= 30_000)) await getKeys(team);
      const key = cache?.team === team && cache.keys.get(kid);
      return key && verify('sha256', Buffer.from(header + '.' + payload), key, Buffer.from(signature, 'base64url'))
        ? { email: claims.email.trim().toLowerCase(), expires: claims.exp * 1000 } : null;
    } catch {
      return null;
    }
  };
}

module.exports = { accessVerifier };
