'use strict';
const { managed } = require('./catalog.cjs');
const { token } = require('./store.cjs');

async function gameRequest({ action = 'list', room, value } = {}) {
  let route = '/v1/rooms', method = 'GET';
  if (action === 'games') route = '/v1/games';
  else if (action === 'create') method = 'POST';
  else if (action === 'stop' || action === 'status') {
    if (typeof room !== 'string' || !/^[0-9a-f-]{36}$/.test(room)) throw new Error('Enter a valid room id');
    route += '/' + room;
    if (action === 'stop') method = 'DELETE';
  } else if (action !== 'list') throw new Error('Unknown game room command');
  const { port } = managed.find(service => service.id === 'game-server');
  let response;
  try {
    response = await fetch(`http://127.0.0.1:${port}${route}`, {
      method, signal: AbortSignal.timeout(10000),
      headers: { authorization: `Bearer ${token()}`, 'content-type': 'application/json' },
      body: method === 'POST' ? JSON.stringify(value) : undefined,
    });
  } catch {
    throw new Error('RobOS Game Server is not reachable on this host. Start the managed service.');
  }
  const result = await response.json();
  if (!response.ok) throw new Error(result.error || 'Game server request failed');
  return result;
}

module.exports = { gameRequest };
