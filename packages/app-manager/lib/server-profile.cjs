'use strict';
const fs = require('node:fs');
const path = require('node:path');
const https = require('node:https');
const tls = require('node:tls');
const { createHash } = require('node:crypto');
const { isIP } = require('node:net');
const { urlToHttpOptions } = require('node:url');
const { DEFAULT_PORT, INVITE, DEVICE_TOKEN, httpsOrigin, validateProfile, readJSON, writeJSON } = require('./profile-schema.cjs');
const { signInWithGoogle } = require('./google-setup.cjs');

function parseAddress(value) {
  const [host, rawPort, extra] = String(value).trim().split(':');
  const port = rawPort === undefined ? DEFAULT_PORT : Number(rawPort);
  if (isIP(host) !== 4 || host === '0.0.0.0' || extra !== undefined ||
      !Number.isInteger(port) || port < 1024 || port > 65535) {
    throw new Error('Enter the server IPv4 address, optionally followed by its port');
  }
  return { host, port };
}

function requestSetup({ host, port, fingerprint, origin }, route, { token, body, signal } = {}) {
  return new Promise((resolve, reject) => {
    const agent = new https.Agent();
    // LAN pairing codes pin the certificate. Public origins use normal HTTPS validation.
    if (fingerprint) agent.createConnection = (_options, callback) => {
      const socket = tls.connect({ host, port, rejectUnauthorized: false, minVersion: 'TLSv1.2' });
      const timer = setTimeout(() => socket.destroy(new Error('RobOS server connection timed out')), 5000);
      const fail = error => { clearTimeout(timer); callback(error); };
      socket.once('error', fail);
      socket.once('secureConnect', () => {
        clearTimeout(timer);
        socket.removeListener('error', fail);
        const cert = socket.getPeerCertificate();
        const actual = cert.raw && createHash('sha256').update(cert.raw).digest('hex');
        if (actual !== fingerprint) {
          socket.destroy();
          callback(new Error('The server identity does not match the pairing code'));
        } else callback(null, socket);
      });
    };
    const data = body && JSON.stringify(body);
    const destination = origin ? urlToHttpOptions(new URL(route, origin)) : { hostname: host, port, path: route };
    const timeout = AbortSignal.timeout(10000);
    const req = https.request({ ...destination, method: body ? 'POST' : 'GET', agent,
      signal: signal ? AbortSignal.any([signal, timeout]) : timeout,
      headers: {
        ...(data && { 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(data) }),
        ...(token && { Authorization: 'Bearer ' + token }),
      },
    }, async response => {
      try {
        const chunks = [];
        let size = 0;
        for await (const chunk of response) {
          size += chunk.length;
          if (size > 32 * 1024) throw new Error('RobOS server response is too large');
          chunks.push(chunk);
        }
        let result;
        try { result = JSON.parse(Buffer.concat(chunks).toString('utf8')); }
        catch { throw new Error('The address did not return a Rowbose setup response'); }
        if (response.statusCode !== 200) throw new Error(result.error || 'The setup request failed');
        resolve(result);
      } catch (error) { reject(error); }
      finally { agent.destroy(); }
    });
    req.once('error', error => { agent.destroy(); reject(error); });
    req.end(data);
  });
}

class ServerProfile {
  constructor({ dataDir, configDir, storage, deviceName, request = requestSetup }) {
    this.file = path.join(dataDir, 'server-profile.json');
    this.settingsFile = path.join(configDir, 'settings.json');
    this.mediaFile = path.join(configDir, 'media-servers.json');
    this.storage = storage;
    this.request = request;
    this.deviceName = deviceName;
    this.pending = false;
  }

  requireSecureStorage() {
    if (!this.storage.isEncryptionAvailable() || this.storage.getSelectedStorageBackend?.() === 'basic_text') {
      throw new Error('Unlock the system credential store before pairing with a RobOS server');
    }
  }

  state() {
    const cache = readJSON(this.file, null);
    if (!cache) return null;
    return { address: cache.address, email: cache.email, profile: validateProfile(cache.profile), fetchedAt: cache.fetchedAt };
  }

  async fetchProfile(operation) {
    if (this.pending) throw new Error('A server request is already in progress');
    this.pending = true;
    try { return await operation(); }
    finally { this.pending = false; }
  }

  pair(address, pairingCode) {
    return this.fetchProfile(async () => {
      const { host, port } = parseAddress(address);
      const invite = typeof pairingCode === 'string' && INVITE.exec(pairingCode.trim().toLowerCase());
      if (!invite) throw new Error('Enter a valid RobOS pairing code');
      if (readJSON(this.file, null)) throw new Error('Disconnect the current RobOS server before pairing again');
      this.requireSecureStorage();
      const [, fingerprint, code] = invite;
      const result = await this.request({ host, port, fingerprint }, '/v1/pair', { body: { code, name: this.deviceName } });
      return this.savePair({ address: port === DEFAULT_PORT ? host : host + ':' + port, fingerprint }, result);
    });
  }

  pairGoogle(address, openBrowser) {
    return this.fetchProfile(async () => {
      const origin = httpsOrigin(address);
      if (readJSON(this.file, null)) throw new Error('Disconnect the current Rowbose server before pairing again');
      this.requireSecureStorage();
      const controller = new AbortController();
      this.signInController = controller;
      const timeout = setTimeout(() => controller.abort(new Error('Google sign-in timed out. Please start again.')), 5 * 60_000);
      try {
        const readiness = await this.request({ origin }, '/v1/setup', { signal: controller.signal });
        if (readiness?.auth !== 'google') throw new Error('Google sign-in is not configured at this Rowbose server address');
        const result = await signInWithGoogle({
          origin, openBrowser, signal: controller.signal,
          redeem: (grant, verifier) => this.request({ origin }, '/v1/google/redeem', {
            body: { name: this.deviceName, grant, verifier }, signal: controller.signal,
          }),
        });
        controller.signal.throwIfAborted();
        if (typeof result.email !== 'string' || !result.email) throw new Error('The server did not return a verified email');
        return this.savePair({ address: origin, origin, email: result.email }, result);
      } catch (error) {
        controller.signal.throwIfAborted();
        throw error;
      } finally {
        clearTimeout(timeout);
        this.signInController = null;
      }
    });
  }

  cancelSignIn() {
    this.signInController?.abort(new Error('Google sign-in was cancelled.'));
  }

  savePair(cache, result) {
    if (typeof result.token !== 'string' || !DEVICE_TOKEN.test(result.token)) throw new Error('Invalid device credential from the server');
    const credential = this.storage.encryptString(result.token).toString('base64');
    return this.save({ ...cache, credential }, result.profile);
  }

  refresh() {
    return this.fetchProfile(async () => {
      const cache = readJSON(this.file, null);
      if (!cache) throw new Error('Pair with a RobOS server first');
      return this.save(cache, await this.getProfile(cache));
    });
  }

  async getProfile(cache) {
    this.requireSecureStorage();
    const token = this.storage.decryptString(Buffer.from(cache.credential, 'base64'));
    const address = cache.origin ? { origin: httpsOrigin(cache.origin) } :
      { ...parseAddress(cache.address), fingerprint: cache.fingerprint };
    const result = await this.request(address, '/v1/profile', { token });
    return validateProfile(result.profile);
  }

  async verifyForApply(profile) {
    const cache = readJSON(this.file, null);
    if (!cache?.origin) return;
    const current = await this.getProfile(cache);
    if (JSON.stringify(current) !== JSON.stringify(profile)) {
      this.save(cache, current);
      throw new Error('The server published a new setup profile. Review it before applying.');
    }
  }

  save(cache, value) {
    const profile = validateProfile(value);
    writeJSON(this.file, { ...cache, profile, fetchedAt: new Date().toISOString() });
    return this.state();
  }

  disconnect() {
    if (this.pending) throw new Error('Wait for the server request to finish');
    fs.rmSync(this.file, { force: true });
  }

  applySettings(profile) {
    const { settings, services = [] } = validateProfile(profile);
    const media = services.filter(service => service.type === 'media');
    const preferences = readJSON(this.settingsFile, {});
    if (!preferences || typeof preferences !== 'object' || Array.isArray(preferences)) {
      throw new Error('RobOS Preferences contains invalid settings');
    }
    let mediaConfig;
    if (media.length) {
      mediaConfig = readJSON(this.mediaFile, { version: 1, autoSyncPlayers: true, servers: [] });
      if (!Array.isArray(mediaConfig?.servers)) throw new Error('RobOS Media Services contains invalid settings');
      for (const service of media) {
        if (!mediaConfig.servers.some(server => typeof server?.url === 'string' && server.url.replace(/\/+$/, '') === service.url)) {
          const id = 'ms_' + createHash('sha1').update(service.url.toLowerCase()).digest('hex').slice(0, 12);
          mediaConfig.servers.push({ id, name: service.name, url: service.url, enabled: true });
        }
      }
      mediaConfig.defaultServerId ||= mediaConfig.servers.find(server => server?.id && server.enabled !== false)?.id ?? null;
    }
    if (Object.keys(settings).length) writeJSON(this.settingsFile, { ...preferences, ...settings });
    if (mediaConfig) writeJSON(this.mediaFile, mediaConfig);
  }
}

module.exports = { ServerProfile, requestSetup };
