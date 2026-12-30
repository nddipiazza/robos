// The browser half of a running service: requests go to the server that sent this page.
import { start } from './start.mjs';

start({
  transport: async ({ method, url, body }) => {
    const res = await fetch(url, { method, headers: body ? { 'Content-Type': 'application/json' } : {}, body: body && JSON.stringify(body) });
    return { status: res.status, json: res.status === 204 ? null : await res.json() };
  },
  address: {
    read: () => location.pathname, push: path => history.pushState(null, '', path),
    changed: fn => addEventListener('popstate', fn), href: path => path, asset: path => path,
  },
});
