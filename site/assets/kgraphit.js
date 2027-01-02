// Films play while they are on screen, unless the visitor paused them or asked for less motion.
(() => {
  const calm = matchMedia('(prefers-reduced-motion: reduce)').matches;
  for (const film of document.querySelectorAll('[data-film]')) {
    const video = film.querySelector('video'), button = film.querySelector('[data-play]'), full = film.querySelector('[data-full]');
    let wanted = !calm;
    const show = () => { const on = !video.paused; button.textContent = on ? 'Pause' : 'Play'; button.setAttribute('aria-label', on ? 'Pause video' : 'Play video'); };
    const play = () => video.play().catch(() => {});
    video.addEventListener('play', show); video.addEventListener('pause', show); show();
    button.addEventListener('click', () => { wanted = video.paused; if (wanted) play(); else video.pause(); });
    // iPhones only offer their own full-screen player.
    if (!video.requestFullscreen && !video.webkitEnterFullscreen) full.hidden = true;
    full.addEventListener('click', () => { wanted = true; play(); if (video.requestFullscreen) video.requestFullscreen().catch(() => {}); else video.webkitEnterFullscreen(); });
    video.addEventListener('fullscreenchange', () => { video.controls = document.fullscreenElement === video; });
    new IntersectionObserver(([e]) => { if (!e.isIntersecting) video.pause(); else if (wanted) play(); }, { threshold: .35 }).observe(film);
  }

  // The long film waits to be started. Its links jump to a part of it.
  for (const film of document.querySelectorAll('[data-long-film]')) {
    const video = film.querySelector('video');
    film.addEventListener('click', e => {
      const link = e.target.closest('[data-at]');
      if (!link || e.ctrlKey || e.metaKey || e.shiftKey) return;
      e.preventDefault();
      const go = () => { video.currentTime = Number(link.dataset.at); };
      if (video.readyState) go(); else video.addEventListener('loadedmetadata', go, { once: true });
      video.play().catch(() => {});
    });
  }

  // The Commons page: run a tool on whatever is typed, and filter the list.
  const tools = [...document.querySelectorAll('.kg-tool')];
  for (const tool of tools) {
    let code;
    for (const form of tool.querySelectorAll('form')) {
      const inputs = [...form.querySelectorAll('input')], out = form.querySelector('output');
      const read = i => {
        const v = i.value, type = i.dataset.type;
        if (['int', 'money', 'float'].includes(type)) { const n = Number(v); if (!v.trim() || !Number.isFinite(n) || (type !== 'float' && !Number.isInteger(n))) throw new Error(type === 'float' ? 'Type a number' : 'Type a whole number'); return n; }
        if (type === 'datetime' && Number.isNaN(Date.parse(v))) throw new Error('Type a date like 2026-12-30T12:00:00.000Z');
        return v;
      };
      const run = async () => {
        let text, bad = false;
        try { const args = inputs.map(read); code ||= import(new URL(tool.dataset.skill, document.baseURI)); text = JSON.stringify((await code)[form.dataset.fn](...args)); } catch (e) { text = e.message; bad = true; }
        out.textContent = text; out.classList.toggle('bad', bad);
      };
      form.addEventListener('input', run); form.addEventListener('submit', e => { e.preventDefault(); run(); });
    }
  }
  const find = document.getElementById('kg-find');
  if (find) {
    const words = s => s.toLowerCase().split(/[^a-z0-9]+/).filter(w => w.length > 2).map(w => w.replace(/(ing|ed|es|s)$/, ''));
    find.closest('label').hidden = false;
    find.addEventListener('input', () => {
      const want = words(find.value);
      for (const t of tools) t.hidden = want.length > 0 && !want.some(w => t.textContent.toLowerCase().includes(w));
      document.getElementById('kg-none').hidden = tools.some(t => !t.hidden);
    });
  }

  /** Tabs for a mouse and a keyboard. `show(panel, on)` hides or shows one; `picked(tab)` runs when a person chooses. */
  const tabbed = (root, show, picked) => {
    const tabs = [...root.querySelectorAll('[role=tab]')];
    const choose = tab => tabs.forEach(t => { const on = t === tab; t.setAttribute('aria-selected', on); t.tabIndex = on ? 0 : -1; show(document.getElementById(t.getAttribute('aria-controls')), on); });
    const pick = tab => { choose(tab); picked(tab); };
    tabs.forEach((tab, i) => {
      tab.addEventListener('click', () => pick(tab));
      tab.addEventListener('keydown', e => {
        const to = { ArrowRight: i + 1, ArrowLeft: i - 1, Home: 0, End: tabs.length - 1 }[e.key];
        if (to !== undefined) { e.preventDefault(); const next = tabs[(to + tabs.length) % tabs.length]; pick(next); next.focus(); }
      });
    });
    root.classList.add('ready');
    choose(tabs[0]);
    return { tabs, choose };
  };

  // The four tools: plays through once while it is on screen, and stops as soon as somebody takes over.
  for (const root of document.querySelectorAll('[data-show]')) {
    const EACH = 11000, bar = root.querySelector('.kg-show-bar'), auto = bar.querySelector('[data-auto]');
    let at = 0, wanted = !calm, seen = false, held = false, left = EACH, since = 0, timer;
    const { tabs, choose } = tabbed(root, (panel, on) => panel.classList.toggle('on', on), tab => { at = tabs.indexOf(tab); stop(); });
    const go = i => { at = i; left = EACH; choose(tabs[i]); };
    const tick = () => {
      clearTimeout(timer);
      if (since) { left -= Date.now() - since; since = 0; }
      const on = wanted && seen && !held;
      root.classList.toggle('playing', wanted); root.classList.toggle('held', !on);
      auto.textContent = wanted ? 'Pause' : at === tabs.length - 1 ? 'Play again' : 'Play';
      if (on) { since = Date.now(); timer = setTimeout(() => { since = 0; if (at + 1 < tabs.length) { go(at + 1); tick(); } else stop(); }, Math.max(0, left)); }
    };
    const stop = () => { wanted = false; left = EACH; since = 0; tick(); };
    root.style.setProperty('--each', `${EACH}ms`);
    bar.hidden = false;
    auto.addEventListener('click', () => { if (wanted) return stop(); wanted = true; go(at === tabs.length - 1 ? 0 : at); tick(); });
    bar.querySelector('[data-next]').addEventListener('click', () => { go((at + 1) % tabs.length); stop(); });
    const slides = root.querySelector('.kg-slides'), hold = on => () => { held = on; tick(); };
    slides.addEventListener('pointerenter', hold(true)); slides.addEventListener('pointerleave', hold(false));
    slides.addEventListener('focusin', hold(true)); slides.addEventListener('focusout', hold(false));
    new IntersectionObserver(([e]) => { seen = e.isIntersecting; tick(); }, { threshold: .4 }).observe(root);
  }

  // The petstore page: choosing a clause also opens the screen it shapes.
  const tour = document.querySelector('[data-tour]');
  if (!tour) return;
  const app = tour.querySelector('iframe');
  tabbed(tour, (panel, on) => { panel.hidden = !on; }, tab => { app.contentWindow.location.hash = tab.dataset.at; });
  tour.querySelector('[data-reset]').addEventListener('click', () => {
    Object.keys(sessionStorage).filter(k => k.startsWith('kgraphit:')).forEach(k => sessionStorage.removeItem(k));
    app.contentWindow.location.reload();
  });
})();
