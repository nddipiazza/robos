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

  // The petstore page: choosing a clause also opens the screen it shapes.
  const tour = document.querySelector('[data-tour]');
  if (!tour) return;
  const tabs = [...tour.querySelectorAll('[role=tab]')], app = tour.querySelector('iframe');
  tour.classList.add('ready');
  const choose = (tab, focus) => {
    for (const t of tabs) {
      const on = t === tab;
      t.setAttribute('aria-selected', on); t.tabIndex = on ? 0 : -1;
      document.getElementById(t.getAttribute('aria-controls')).hidden = !on;
    }
    if (focus) tab.focus();
    app.contentWindow.location.hash = tab.dataset.at;
  };
  tabs.forEach((tab, i) => {
    tab.addEventListener('click', () => choose(tab));
    tab.addEventListener('keydown', e => {
      const to = { ArrowRight: i + 1, ArrowLeft: i - 1, Home: 0, End: tabs.length - 1 }[e.key];
      if (to !== undefined) { e.preventDefault(); choose(tabs[(to + tabs.length) % tabs.length], true); }
    });
  });
  tabs.slice(1).forEach(t => { document.getElementById(t.getAttribute('aria-controls')).hidden = true; });
  tour.querySelector('[data-reset]').addEventListener('click', () => {
    Object.keys(sessionStorage).filter(k => k.startsWith('kgraphit:')).forEach(k => sessionStorage.removeItem(k));
    app.contentWindow.location.reload();
  });
})();
