'use strict';
const { EventEmitter, once } = require('node:events');
const { PassThrough } = require('node:stream');
const assert = require('node:assert/strict');
const { test } = require('node:test');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { createService } = require('../server.cjs');
const { adapters } = require('../lib/game-adapters.cjs');

function fakeRuntime() {
  const requests = [];
  function startWorker(executable, args, options) {
    const child = new EventEmitter();
    child.stdout = new PassThrough();
    child.kill = signal => { setImmediate(() => child.emit('close', null, signal)); return true; };
    const event = (type, details = {}) => child.stdout.write(`ROBOS_GAME_EVENT ${JSON.stringify({ type, ...details })}\n`);
    requests.push({ executable, args, room: JSON.parse(options.env.ROBOS_GAME_ROOM), child, event });
    return child;
  }
  return { requests, startWorker };
}

async function service(t, dir, options = {}) {
  const secret = 'test-admin-only';
  const server = createService(options.id || 'game-server', { dir, secret, ...options });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(() => { if (server.listening) server.close(); });
  async function request(route, method = 'GET', value, authorized = true) {
    const response = await fetch(`http://127.0.0.1:${server.address().port}${route}`, {
      method, headers: authorized ? { authorization: `Bearer ${secret}` } : {},
      body: value === undefined ? undefined : JSON.stringify(value),
    });
    return { status: response.status, data: await response.json() };
  }
  return { server, request };
}

test('room API reserves capacity, hands out distinct seat invites, and persists results without tickets', async t => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-room-'));
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
  const fake = fakeRuntime();
  const adapter = { ...adapters()[0], ready: true, launch: () => ({ executable: 'fake-worker', args: ['--headless'] }) };
  const gameOptions = { games: [adapter], ports: [18202], limit: 1, startWorker: fake.startWorker };
  const game = await service(t, dir, { gameOptions });
  const gateway = await service(t, dir, { id: 'gateway', ports: { 'game-server': game.server.address().port } });
  const base = '/game-server/v1/rooms', setup = { game: 'robos-rts', host: 'game.lan', settings: { difficulty: 'brutal_plus', intensity: 6 } };
  assert.equal((await gateway.request(base, 'GET', undefined, false)).status, 401);
  assert.equal((await gateway.request(base, 'POST', { ...setup, settings: { difficulty: 'brutal_plus', intensity: 7 } })).status, 400);
  assert.equal((await gateway.request(base, 'POST', { ...setup, game: '/usr/bin/anything' })).status, 404);
  const { status, data } = await gateway.request(base, 'POST', setup);
  assert.equal(status, 201);
  assert.equal(data.room.status, 'starting');
  assert.equal(data.room.capacity, 2);
  assert(data.invites.every(invite => /^game\.lan:18202\/[0-9a-f]{32}$/.test(invite.code)));
  assert.notEqual(data.invites[0].code, data.invites[1].code);
  assert.equal(fake.requests.length, 1);
  assert.equal(fake.requests[0].room.tickets[0], data.invites[0].code.split('/')[1]);
  assert.equal((await gateway.request(base, 'POST', setup)).status, 409);
  const roomPath = `${base}/${data.room.id}`;
  fake.requests[0].event('ready');
  fake.requests[0].event('players', { count: 1 });
  assert.equal((await gateway.request(roomPath)).data.players, 1);
  fake.requests[0].event('started');
  fake.requests[0].event('finished', { result: { winner: 1, reason: 'temple_activated' } });
  assert.equal((await gateway.request(roomPath)).data.result.winner, 1);
  fake.requests[0].child.emit('close', 0, null);
  const restart = await service(t, dir, { gameOptions });
  const persisted = await restart.request('/v1/rooms');
  assert.equal(persisted.data.rooms[0].status, 'finished');
  for (const ticket of fake.requests[0].room.tickets) assert(!JSON.stringify(persisted).includes(ticket));
  const second = await restart.request('/v1/rooms', 'POST', setup);
  assert.equal(second.status, 201);
  assert.equal((await restart.request(`/v1/rooms/${second.data.room.id}`, 'DELETE')).data.status, 'stopped');
  assert.equal((await restart.request(`/v1/rooms/${second.data.room.id}`)).data.reason, 'operator_stopped');
});
