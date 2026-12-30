// The whole app in one browser tab: the same compiled service, called directly instead of over the network.
// Data lives in this tab until it is closed. Addresses live after the #, so any static host will do.
import { start } from './web/start.mjs';
import { openStore } from './runtime/store.mjs';
import { createHandler } from './runtime/http.mjs';
import { compose, routes, errors, seeds, title } from './app/compose.mjs';

const key = `kgraphit:${title}`;
const store = openStore({
  load: () => { try { return JSON.parse(sessionStorage.getItem(key)); } catch { return null; } },
  save: tables => { try { sessionStorage.setItem(key, JSON.stringify(tables)); } catch { /* private window: keep it in memory */ } },
});
const app = compose({ store, clock: () => new Date().toISOString(), id: () => crypto.randomUUID() });
if (store.empty) app.seed(seeds);
const handle = createHandler({ call: app.call, routes, errors });

start({
  // Through JSON and back, so nothing works here that would not work over HTTP.
  transport: async request => JSON.parse(JSON.stringify(await handle(JSON.parse(JSON.stringify(request))))),
  address: {
    read: () => (location.hash.startsWith('#/') ? location.hash.slice(1) : '/'), push: path => { location.hash = path; },
    changed: fn => addEventListener('hashchange', () => { if (!location.hash || location.hash.startsWith('#/')) fn(); }),
    href: path => `#${path}`, asset: path => `web${path}`,
  },
});
