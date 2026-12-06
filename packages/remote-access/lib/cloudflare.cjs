'use strict';

const { jwtVerifier } = require('./jwt.cjs');

function accessVerifier(options) {
  const verify = jwtVerifier(options);
  return async (token, team, audience) => {
    if (!/^[a-z0-9-]+\.cloudflareaccess\.com$/.test(team)) return null;
    const issuer = 'https://' + team;
    const claims = await verify(token, issuer + '/cdn-cgi/access/certs', claims =>
      claims.iss === issuer && Array.isArray(claims.aud) && claims.aud.includes(audience) &&
      claims.type === 'app' && typeof claims.email === 'string' && claims.email);
    return claims ? { email: claims.email.trim().toLowerCase(), expires: claims.exp * 1000 } : null;
  };
}

module.exports = { accessVerifier };
