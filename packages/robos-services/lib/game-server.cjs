'use strict';
const { randomBytes, randomUUID } = require('node:crypto');
const { spawn } = require('node:child_process');
const { isIP } = require('node:net');
const path = require('node:path');
const readline = require('node:readline');
const { readJSON, writeJSON } = require('./store.cjs');
const { adapters } = require('./game-adapters.cjs');

const END_STATES = new Set(['finished', 'stopped', 'failed', 'expired']);
const EVENT_PREFIX = 'ROBOS_GAME_EVENT ';
const PORTS = Object.freeze(Array.from({ length: 8 }, (_, index) => 18196 + index));

function fail(status, message) { throw Object.assign(new Error(message), { status }); }

function inviteAddress(input) {
  if (typeof input !== 'string') return null;
  const address = input.replace(/^\[(.+)\]$/, '$1');
  if (isIP(address) === 6) return `[${address}]`;
  if (isIP(address) === 4 || /^(?=.{1,253}$)[a-z0-9](?:[a-z0-9.-]*[a-z0-9])?$/i.test(address)) return address;
  return null;
}

class GameRooms {
  constructor({ dir, logger, games = adapters(), startWorker = spawn, ports = PORTS, limit = 4 }) {
    this.file = path.join(dir, 'data', 'game-server.json');
    this.logger = logger;
    this.games = games;
    this.startWorker = startWorker;
    this.ports = ports;
    this.limit = limit;
    this.workers = new Map();
    this.rooms = readJSON(this.file, []);
    const interrupted = this.rooms.filter(room => !END_STATES.has(room.status));
    for (const room of interrupted) this.update(room, 'stopped', { reason: 'service_restarted' });
  }

  catalog() {
    return this.games.map(({ id, name, capacity, transport, ready, options }) => ({ id, name, capacity, transport, ready, options }));
  }

  update(room, status, extra = {}) {
    Object.assign(room, extra, { status, updatedAt: new Date().toISOString() });
    try { writeJSON(this.file, this.rooms); }
    catch (error) { this.logger?.error({ room: room.id, code: error.code }, 'Could not persist room status'); }
  }

  create(value) {
    if (!value || typeof value !== 'object' || Array.isArray(value)) fail(400, 'Expected a game room object');
    const game = this.games.find(entry => entry.id === value.game);
    if (!game) fail(404, 'Game adapter not found');
    if (!game.ready) fail(503, 'Install the game adapter runtime on this host');
    const settings = game.parse(value.settings ?? {});
    if (!settings) fail(400, 'Invalid game settings');
    const host = inviteAddress(value.host ?? '127.0.0.1');
    if (!host) fail(400, 'Enter a reachable IP address or hostname for invites');
    const minutes = value.minutes ?? 30;
    if (!Number.isInteger(minutes) || minutes < 5 || minutes > 240) fail(400, 'Room duration must be 5–240 minutes');
    const port = this.ports.find(candidate => !Array.from(this.workers.values()).some(worker => worker.port === candidate));
    if (!port || this.workers.size >= this.limit) fail(409, 'All game room slots are in use');
    const createdAt = new Date().toISOString();
    const room = { id: randomUUID(), game: game.id, transport: game.transport, host, port, capacity: game.capacity,
      players: 0, settings, createdAt, updatedAt: createdAt, status: 'starting', expiresAt: new Date(Date.now() + minutes * 60000).toISOString() };
    const tickets = Array.from({ length: game.capacity }, () => randomBytes(16).toString('hex'));
    const next = [room, ...this.rooms.filter(previous => !END_STATES.has(previous.status)),
      ...this.rooms.filter(previous => END_STATES.has(previous.status)).slice(0, 49)];
    writeJSON(this.file, next);
    this.rooms = next;
    this.launch(game, room, tickets);
    return { room, invites: tickets.map((ticket, index) => ({ seat: index + 1, code: `${host}:${port}/${ticket}` })) };
  }

  launch(game, room, tickets) {
    let child;
    try {
      const { executable, args } = game.launch();
      child = this.startWorker(executable, args, { windowsHide: true, stdio: ['ignore', 'pipe', 'ignore'],
        env: { ...process.env, ROBOS_GAME_ROOM: JSON.stringify({ id: room.id, port: room.port, settings: room.settings, tickets }) } });
    } catch {
      this.update(room, 'failed', { reason: 'worker_launch_failed' });
      return;
    }
    const worker = { child, port: room.port };
    this.workers.set(room.id, worker);
    const deadline = setTimeout(() => this.stop(room, 'failed', 'worker_start_timeout'), 15000).unref();
    const lease = setTimeout(() => this.stop(room, 'expired', 'lease_expired'), Date.parse(room.expiresAt) - Date.now()).unref();
    const lines = readline.createInterface({ input: child.stdout });
    lines.on('line', line => {
      if (!line.startsWith(EVENT_PREFIX) || END_STATES.has(room.status)) return;
      let event;
      try { event = JSON.parse(line.slice(EVENT_PREFIX.length)); } catch { return; }
      if (event?.type === 'ready' && room.status === 'starting') {
        clearTimeout(deadline);
        this.update(room, 'waiting');
      } else if (event?.type === 'players' && Number.isInteger(event.count) && event.count >= 0 && event.count <= room.capacity) {
        this.update(room, room.status, { players: event.count });
      } else if (event?.type === 'started' && room.status === 'waiting') {
        const activePlayers = Number.isInteger(event.players) && event.players >= 1 && event.players <= room.capacity ? event.players : room.capacity;
        this.update(room, 'running', { players: activePlayers });
      } else if (event?.type === 'finished' && ['waiting', 'running'].includes(room.status)) {
        const result = event.result;
        if (result && typeof result === 'object' && JSON.stringify(result).length <= 4096) {
          this.update(room, 'finished', { result });
          worker.expiry = setTimeout(() => this.terminate(worker), 15000).unref();
        }
      }
    });
    child.once('error', () => {
      if (!END_STATES.has(room.status)) this.update(room, 'failed', { reason: 'worker_launch_failed' });
    });
    child.once('close', (code, signal) => {
      clearTimeout(deadline);
      clearTimeout(lease);
      clearTimeout(worker.expiry);
      clearTimeout(worker.kill);
      lines.close();
      this.workers.delete(room.id);
      if (!END_STATES.has(room.status)) this.update(room, 'failed', { reason: 'worker_exited', exitCode: code, signal });
    });
  }

  terminate(worker) {
    if (worker.kill) return;
    worker.child.kill('SIGTERM');
    worker.kill = setTimeout(() => worker.child.kill('SIGKILL'), 3000).unref();
  }

  stop(room, status = 'stopped', reason = 'operator_stopped') {
    if (!END_STATES.has(room.status)) this.update(room, status, { reason });
    const worker = this.workers.get(room.id);
    if (worker) this.terminate(worker);
    return room;
  }

  close() {
    for (const room of this.rooms) {
      if (this.workers.has(room.id)) this.stop(room, 'stopped', 'service_stopped');
    }
  }

  async route(req, parts, body) {
    if (parts[0] !== 'v1') fail(404, 'Use the /v1 game server API');
    if (req.method === 'GET' && parts.length === 2 && parts[1] === 'games') return [200, { games: this.catalog() }];
    if (parts[1] !== 'rooms' || parts.length > 3) fail(404, 'Unknown game server resource');
    if (parts.length === 2) {
      if (req.method === 'GET') return [200, { rooms: this.rooms }];
      if (req.method === 'POST') return [201, this.create(await body(req))];
    } else {
      const room = this.rooms.find(entry => entry.id === parts[2]);
      if (!room) fail(404, 'Room not found');
      if (req.method === 'GET') return [200, room];
      if (req.method === 'DELETE') return [200, this.stop(room)];
    }
    fail(405, 'Method not allowed');
  }
}

module.exports = { GameRooms, PORTS };
