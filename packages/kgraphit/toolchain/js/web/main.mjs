import { createApp } from './runtime.mjs';
import { mount } from './dom.mjs';
import { config } from './app.mjs';

const transport = async ({ method, url, body }) => {
  const res = await fetch(url, { method, headers: body ? { 'Content-Type': 'application/json' } : {}, body: body && JSON.stringify(body) });
  return { status: res.status, json: res.status === 204 ? null : await res.json() };
};
let draw = () => {}, moved = false, back = false;
const app = createApp({
  config, transport,
  onChange: () => {
    draw();
    // After a page change, start at the top and tell assistive technology where we are.
    const heading = moved && document.querySelector('main h1');
    if (heading) { moved = false; scrollTo(0, 0); heading.focus({ preventScroll: true }); }
  },
  onNavigate: path => { if (!back && path !== location.pathname) { history.pushState(null, '', path); moved = true; } },
});
draw = mount(document.getElementById('app'), app);
addEventListener('popstate', async () => { back = true; await app.navigate(location.pathname).finally(() => { back = false; }); });
addEventListener('keydown', e => { if (e.key === 'Escape' && app.asking) app.answer(false); });
app.navigate(location.pathname, { replace: true });
