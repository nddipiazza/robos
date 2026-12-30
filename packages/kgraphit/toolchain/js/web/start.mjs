// Put an app on a page. Where requests go and how addresses look is up to the caller.
import { createApp } from './runtime.mjs';
import { mount } from './dom.mjs';
import { config } from './app.mjs';

/** @param address {read, push, changed(fn), href, asset}: how a path in the app maps to the address bar and to files */
export function start({ transport, address }) {
  let draw = () => {}, moved = false, back = false;
  const app = createApp({
    config, transport, href: address.href, asset: address.asset,
    onChange: () => {
      draw();
      // After a page change, start at the top and tell assistive technology where we are.
      const heading = moved && document.querySelector('main h1');
      if (heading) { moved = false; scrollTo(0, 0); heading.focus({ preventScroll: true }); }
    },
    onNavigate: path => { if (!back && path !== address.read()) { address.push(path); moved = true; } },
  });
  draw = mount(document.getElementById('app'), app);
  address.changed(async () => { if (address.read() === app.path) return; back = true; await app.navigate(address.read()).finally(() => { back = false; }); });
  addEventListener('keydown', e => { if (e.key === 'Escape' && app.asking) app.answer(false); });
  app.navigate(address.read(), { replace: true });
}
