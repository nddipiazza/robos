'use strict';
const $ = id => document.getElementById(id);
let hostId = 'local', hosts = [], snapshot = { services: [] }, selected = '', busy = false, generation = 0, logView = null;
const esc = value => String(value ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
function message(text, error = false) { $('message').textContent = text; $('message').className = error ? 'error' : ''; }
async function invoke(name, ...args) { const response = await window.services[name](...args); if (!response.ok) throw new Error(response.error); return response.result; }
async function operation(fn, text = 'Working…') {
  if (busy) return; busy = true; message(text); render();
  try { await fn(); } catch (e) { message(e.message, true); } finally { busy = false; render(); }
}
function renderHosts() {
  $('hosts').replaceChildren(...hosts.map(h => { const button = document.createElement('button'); button.textContent = `${h.local ? '▣' : '▤'}  ${h.name}`; button.className = h.id === hostId ? 'active' : ''; button.disabled = busy; button.onclick = () => { hostId = h.id; selected = ''; snapshot = { services: [] }; renderHosts(); refresh(); }; return button; }));
  const h = hosts.find(h => h.id === hostId); $('host-title').textContent = h?.name || hostId; $('host-subtitle').textContent = h?.local ? 'Services on this computer' : `${h?.user}@${h?.address} · SSH ${h?.port}`;
}
async function refresh() {
  const current = ++generation, id = hostId;
  message('Checking services…');
  try { const result = await invoke('list', id); if (current !== generation || id !== hostId) return; snapshot = result; message(result.errors?.join('\n') || 'Service status is up to date.', !!result.errors?.length); }
  catch (e) { if (current === generation) { snapshot = { services: [] }; message(e.message, true); } }
  render();
}
const keyOf = s => `${s.scope || ''}:${s.id}`;
function render() {
  renderHosts();
  for (const id of ['install', 'boot', 'refresh', 'test-ssh', 'connection', 'add-host', 'game-rooms']) $(id).disabled = busy;
  $('boot').disabled = busy || snapshot.platform === 'win32';
  $('boot').textContent = snapshot.platform === 'win32' ? 'Starts at sign-in' : snapshot.bootStartup ? 'Boot startup enabled' : 'Enable boot startup';
  $('running-count').textContent = snapshot.services.filter(s => ['active', 'running', 'Running'].includes(s.status)).length;
  $('installed-count').textContent = snapshot.services.filter(s => s.control).length;
  $('catalog-count').textContent = snapshot.services.filter(s => ['catalog', 'embedded'].includes(s.kind)).length;
  $('startup-note').textContent = snapshot.startupNote || 'Add a host or install the server to get started.';
  const search = $('search').value.toLowerCase(), view = $('view').value;
  const rows = snapshot.services.filter(s => (view === 'all' || s.kind === view || view === 'installed' && s.control) && JSON.stringify(s).toLowerCase().includes(search));
  $('service-rows').innerHTML = rows.length ? rows.map(s => `<tr data-key="${esc(keyOf(s))}" class="${selected === keyOf(s) ? 'selected' : ''}"><td><strong>${esc(s.name)}</strong><small>${esc(s.group || s.kind)}</small></td><td><span class="badge ${['active', 'running', 'Running'].includes(s.status) ? 'running' : ''}">${esc(s.status)}</span></td><td>${esc(s.startup || 'with app')}</td><td>${esc(s.port ? `127.0.0.1:${s.port}` : s.endpoint ? JSON.stringify(s.endpoint) : s.scope || s.source || '—')}</td></tr>`).join('') : '<tr><td colspan="4">No services in this view. Install the server or choose another filter.</td></tr>';
  for (const row of $('service-rows').querySelectorAll('tr[data-key]')) row.onclick = () => { selected = row.dataset.key; logView = null; render(); };
  const s = snapshot.services.find(s => keyOf(s) === selected);
  if (!s) { $('detail').innerHTML = '<p>Select a service to see its controls, storage and logs.</p>'; return; }
  $('detail').innerHTML = `<h3>${esc(s.name)}</h3><p>${esc(s.description || s.unit || s.source)}</p><p>${esc(s.control ? `${s.scope} service · PID ${s.pid || '—'}` : s.kind === 'embedded' ? 'This listener runs with its owning app. Its lifecycle belongs to that app.' : 'Install the server to manage this service.')}</p><div class="actions"></div><pre id="service-output" hidden></pre>`;
  if (logView?.key === `${hostId}:${selected}`) { $('service-output').hidden = false; $('service-output').textContent = logView.text; }
  const actions = s.control ? ['start', 'stop', 'restart', 'enable', 'disable', 'logs'] : s.installable ? ['install'] : [];
  for (const action of actions) {
    const button = document.createElement('button'); button.textContent = ({ enable: 'Enable startup', disable: 'Disable startup', logs: 'View logs', install: 'Install suite' })[action] || action[0].toUpperCase() + action.slice(1); button.disabled = busy;
    button.onclick = () => operation(async () => {
      if (action === 'install') { snapshot = await invoke('install', hostId); message('Service suite installed and enabled.'); }
      else { const result = await invoke('action', hostId, { unit: s.unit, scope: s.scope, action }); if (action === 'logs') { logView = { key: `${hostId}:${selected}`, text: result.logs || 'No log entries yet.' }; message('Recent service logs.'); return; } snapshot = result; message(`${s.name}: ${action} completed.`); }
    }, `${action} ${s.name}…`);
    $('detail').querySelector('.actions').append(button);
  }
}
$('refresh').onclick = refresh; $('search').oninput = render; $('view').onchange = render;
$('install').onclick = () => operation(async () => { snapshot = await invoke('install', hostId); message('Server installed. Services are enabled and running.'); }, 'Installing server and runtime. This may take a few minutes…');
$('test-ssh').onclick = () => operation(async () => message(JSON.stringify(await invoke('probe', hostId))), 'Testing authenticated connection…');
$('boot').onclick = () => operation(async () => message(`Boot startup: ${JSON.stringify(await invoke('linger', hostId))}`));
$('add-host').onclick = () => $('host-dialog').showModal(); $('cancel-host').onclick = () => $('host-dialog').close();
$('create-key').onclick = async () => { try { const result = await invoke('key'); $('host-form').elements.identity.value = result.identity; $('public-key').textContent = result.publicKey + '\n\n' + result.instruction; } catch (e) { $('public-key').textContent = e.message; } };
$('host-form').onsubmit = async event => { event.preventDefault(); try { const value = Object.fromEntries(new FormData(event.target)); hosts = await invoke('saveHost', value); hostId = value.id; $('host-dialog').close(); renderHosts(); await refresh(); } catch (e) { $('public-key').textContent = e.message; } };
$('connection').onclick = () => operation(async () => { const result = await invoke('connection', hostId), h = hosts.find(h => h.id === hostId); $('connection-details').textContent = JSON.stringify({ ...result, ...(h?.local ? {} : { tunnel: `ssh ${h.identity ? `-i "${h.identity}" ` : ''}-N -L 19400:127.0.0.1:19400 -p ${h.port} ${h.user}@${h.address}` }) }, null, 2); $('connection-dialog').showModal(); message('Connection details ready.'); });
$('close-connection').onclick = () => { $('connection-dialog').close(); $('connection-details').textContent = ''; };

const gameForm = $('game-form');
let games = [], roomBusy = false;
function showGameOptions() {
  const game = games.find(entry => entry.id === gameForm.elements.game.value);
  gameForm.elements.difficulty.replaceChildren(...(game?.options?.difficulties ?? []).map(value => new Option(value === 'brutal_plus' ? 'Brutal+' : value[0].toUpperCase() + value.slice(1), value)));
  if (gameForm.elements.difficulty.querySelector('option[value="medium"]')) gameForm.elements.difficulty.value = 'medium';
  toggleIntensity();
}
function toggleIntensity() { $('game-intensity').hidden = gameForm.elements.difficulty.value !== 'brutal_plus'; }
function gameMessage(value) { $('game-feedback').textContent = value; }
async function withRooms(task) {
  if (roomBusy) return;
  roomBusy = true;
  $('game-dialog').setAttribute('aria-busy', 'true');
  $('game-dialog').querySelectorAll('button').forEach(button => { button.disabled = true; });
  try { await task(); } catch (error) { gameMessage(error.message); }
  finally {
    roomBusy = false;
    $('game-dialog').removeAttribute('aria-busy');
    $('game-dialog').querySelectorAll('button').forEach(button => { button.disabled = false; });
  }
}
async function refreshGameRooms() {
  const result = await invoke('gameRooms', hostId, { action: 'list' });
  const list = $('game-list');
  list.replaceChildren();
  if (!result.rooms.length) { list.textContent = 'No game rooms yet.'; return; }
  for (const room of result.rooms) {
    const row = document.createElement('div');
    const title = document.createElement('span');
    title.textContent = `${games.find(game => game.id === room.game)?.name ?? room.game} · ${room.status} · ${room.players}/${room.capacity} · UDP ${room.port}`;
    title.title = new Date(room.createdAt).toLocaleString();
    row.append(title);
    if (['starting', 'waiting', 'running'].includes(room.status)) {
      const stop = document.createElement('button');
      stop.textContent = 'Stop room';
      stop.onclick = () => withRooms(async () => {
        await invoke('gameRooms', hostId, { action: 'stop', room: room.id });
        gameMessage('Room stopped.');
        await refreshGameRooms();
      });
      row.append(stop);
    }
    list.append(row);
  }
}
async function loadGameRooms() {
  gameForm.hidden = true;
  $('install-game-server').hidden = hostId === 'local';
  gameMessage('Checking the game server…');
  const result = await invoke('gameRooms', hostId, { action: 'games' });
  games = result.games;
  const installed = games.filter(game => game.ready);
  gameForm.elements.game.replaceChildren(...installed.map(game => new Option(game.name, game.id)));
  showGameOptions();
  gameForm.hidden = !installed.length;
  $('install-game-server').hidden = hostId === 'local' || installed.length > 0;
  gameMessage(installed.length ? 'Create a room and give each player their own seat invite.' : 'Install an adapter runtime to create rooms on this host.');
  await refreshGameRooms();
}
$('game-rooms').onclick = () => {
  $('game-list').replaceChildren();
  gameForm.elements.host.value = hosts.find(host => host.id === hostId)?.address || '127.0.0.1';
  $('game-dialog').showModal();
  withRooms(loadGameRooms);
};
$('refresh-game-rooms').onclick = () => withRooms(loadGameRooms);
$('install-game-server').onclick = () => withRooms(async () => {
  gameMessage('Installing the game runtime and service…');
  await invoke('installGameServer', hostId);
  await loadGameRooms();
  await refresh();
});
$('close-game-rooms').onclick = () => $('game-dialog').close();
$('game-dialog').addEventListener('cancel', event => { if (roomBusy) event.preventDefault(); });
$('game-dialog').addEventListener('close', () => {
  $('game-invites').replaceChildren();
  $('game-invites').hidden = true;
});
gameForm.elements.game.onchange = showGameOptions;
gameForm.elements.difficulty.onchange = toggleIntensity;
gameForm.onsubmit = event => {
  event.preventDefault();
  withRooms(async () => {
    const output = $('game-invites');
    output.replaceChildren();
    output.hidden = true;
    const { game, difficulty, intensity, host } = Object.fromEntries(new FormData(gameForm));
    gameMessage('Starting the dedicated game process…');
    const result = await invoke('gameRooms', hostId, { action: 'create', value: {
      game, host: host.trim(), settings: { difficulty, intensity: difficulty === 'brutal_plus' ? Number(intensity) : 0 },
    } });
    let room = result.room;
    const deadline = Date.now() + 17000;
    while (room.status === 'starting' && Date.now() < deadline) {
      await new Promise(resolve => setTimeout(resolve, 450));
      room = await invoke('gameRooms', hostId, { action: 'status', room: room.id });
    }
    await refreshGameRooms();
    if (room.status !== 'waiting') throw new Error('The game process did not open its room. Check the room status and server logs.');
    output.replaceChildren(...result.invites.map(invite => {
      const label = document.createElement('label');
      label.textContent = `Seat ${invite.seat} invite`;
      const field = document.createElement('input');
      field.value = invite.code;
      field.readOnly = true;
      field.onfocus = () => field.select();
      label.append(field);
      return label;
    }));
    output.hidden = false;
    gameMessage('Paste each invite into Starfall Command’s F8 → Co-op menu.');
  });
};
(async () => { try { hosts = await invoke('hosts'); renderHosts(); await refresh(); } catch (e) { message(e.message, true); } })();
