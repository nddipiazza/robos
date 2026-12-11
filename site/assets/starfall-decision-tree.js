(function () {
  'use strict';

  const roots = document.querySelectorAll('[data-sf-decision-tree]');
  roots.forEach(function (root) {
    const raw = root.querySelector('[data-sf-cutscenes-json]');
    if (!raw) return;
    let cutscenes = [];
    try {
      cutscenes = JSON.parse(raw.textContent);
    } catch (_) {
      return;
    }
    if (!Array.isArray(cutscenes) || !cutscenes.length) return;

    const byNum = new Map(cutscenes.map(function (c, i) { return [c.num, { item: c, index: i }]; }));
    const iframe = root.querySelector('[data-sf-iframe]');
    const theater = root.querySelector('[data-sf-theater]');
    const badgeEl = root.querySelector('[data-sf-badge]');
    const runtimeEl = root.querySelector('[data-sf-runtime]');
    const titleEl = root.querySelector('[data-sf-title]');
    const subEl = root.querySelector('[data-sf-sub]');
    const summaryEl = root.querySelector('[data-sf-summary]');
    const triggerEl = root.querySelector('[data-sf-trigger]');
    const missionEl = root.querySelector('[data-sf-mission]');
    const consequenceEl = root.querySelector('[data-sf-consequence]');
    const ytLinkEl = root.querySelector('[data-sf-yt-link]');
    const routePill = root.querySelector('[data-sf-route-pill]');
    const prevBtn = root.querySelector('[data-sf-prev]');
    const nextBtn = root.querySelector('[data-sf-next]');
    const cards = Array.from(root.querySelectorAll('[data-cutscene-num]'));

    const choices = {
      haven: 'PROTECT (SANCTUARY)',
      covert: 'VOSS (SHADE CORPS)',
      cinderfall: 'TUNNELS (INTO THE DEEP)'
    };

    let activeIndex = 0;

    function updateRouteText() {
      if (!routePill) return;
      routePill.textContent =
        'ACTIVE ROUTE · Haven: ' + choices.haven +
        '  |  Covert: ' + choices.covert +
        '  |  Cinderfall: ' + choices.cinderfall;
    }

    function selectCutscene(num, autoplay, scrollTheater) {
      const entry = byNum.get(String(num).padStart(2, '0'));
      if (!entry) return;
      const c = entry.item;
      activeIndex = entry.index;

      if (c.branch_id && (c.kind === 'outcome_a' || c.kind === 'outcome_b')) {
        choices[c.branch_id] = (c.option_label || c.badge).toUpperCase();
        updateRouteText();
      }

      if (iframe) {
        const wantSrc = 'https://www.youtube-nocookie.com/embed/' + c.youtube_id +
          '?rel=0&modestbranding=1' + (autoplay ? '&autoplay=1' : '');
        if (iframe.getAttribute('src') !== wantSrc) {
          iframe.setAttribute('src', wantSrc);
        }
        iframe.setAttribute('title', 'Starfall Command Cutscene ' + c.num + ' — ' + c.title);
      }

      if (badgeEl) badgeEl.textContent = 'CUTSCENE ' + c.num + ' / 19 · ' + c.stage;
      if (runtimeEl) runtimeEl.textContent = c.shots + (c.shots === 1 ? ' shot · ' : ' shots · ') + c.duration;
      if (titleEl) titleEl.textContent = c.title;
      if (subEl) subEl.textContent = c.subtitle;
      if (summaryEl) summaryEl.textContent = c.summary;
      if (triggerEl) triggerEl.textContent = c.trigger;
      if (missionEl) missionEl.textContent = c.mission;
      if (consequenceEl) consequenceEl.textContent = c.consequence;
      if (ytLinkEl) ytLinkEl.setAttribute('href', c.youtube_url);

      cards.forEach(function (card) {
        const match = card.getAttribute('data-cutscene-num') === c.num;
        card.classList.toggle('is-active', match);
        const btn = card.querySelector('[data-sf-play-btn]');
        if (btn) btn.setAttribute('aria-pressed', match ? 'true' : 'false');
      });

      if (scrollTheater && theater) {
        const rect = theater.getBoundingClientRect();
        if (rect.top < -80 || rect.top > window.innerHeight * 0.55) {
          theater.scrollIntoView({ behavior: 'smooth', block: 'start' });
        }
      }
    }

    cards.forEach(function (card) {
      const num = card.getAttribute('data-cutscene-num');
      const playBtn = card.querySelector('[data-sf-play-btn]');
      if (playBtn) {
        playBtn.addEventListener('click', function () {
          selectCutscene(num, true, true);
          if (history.replaceState) {
            history.replaceState(null, '', '#cutscene-' + num);
          }
        });
      }
    });

    if (prevBtn) {
      prevBtn.addEventListener('click', function () {
        const prevIdx = (activeIndex - 1 + cutscenes.length) % cutscenes.length;
        selectCutscene(cutscenes[prevIdx].num, true, false);
      });
    }
    if (nextBtn) {
      nextBtn.addEventListener('click', function () {
        const nextIdx = (activeIndex + 1) % cutscenes.length;
        selectCutscene(cutscenes[nextIdx].num, true, false);
      });
    }

    updateRouteText();

    const hashMatch = (window.location.hash || '').match(/^#cutscene-(\d{1,2})$/);
    if (hashMatch) {
      selectCutscene(hashMatch[1], false, true);
    }
  });
})();
