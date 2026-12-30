'use strict';
// Each person signs receipts with an ed25519 key. The forge knows the public half, so a receipt names who vouched for it.
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { canonical, sha256 } = require('./canon');
const { home, writeFile } = require('./repo');

function identity() {
  const file = path.join(home(), 'signing-key.pem');
  if (!fs.existsSync(file)) {
    const { privateKey } = crypto.generateKeyPairSync('ed25519');
    writeFile(file, privateKey.export({ type: 'pkcs8', format: 'pem' }), 0o600);
  }
  const privateKey = crypto.createPrivateKey(fs.readFileSync(file));
  const publicKey = crypto.createPublicKey(privateKey).export({ type: 'spki', format: 'der' }).toString('base64');
  return { privateKey, publicKey };
}
const fingerprint = publicKey => sha256(Buffer.from(publicKey, 'base64')).slice(0, 16);
function sign(body) {
  const { privateKey, publicKey } = identity();
  return { body, key: publicKey, signature: crypto.sign(null, Buffer.from(canonical(body)), privateKey).toString('base64') };
}
function verify({ body, key, signature } = {}) {
  try {
    const publicKey = crypto.createPublicKey({ key: Buffer.from(key, 'base64'), type: 'spki', format: 'der' });
    return publicKey.asymmetricKeyType === 'ed25519' && crypto.verify(null, Buffer.from(canonical(body)), publicKey, Buffer.from(signature, 'base64'));
  } catch { return false; }
}
module.exports = { identity, fingerprint, sign, verify };
