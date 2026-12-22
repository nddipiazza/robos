'use strict';

/**
 * RobOS Media Server — Big-Button Launch Page & Full Web Theater Clients
 * (`/`, `/audio-player/`, `/movie-player/`)
 *
 * Shares the warm dark theater design language (`#15120f`, `#1c1814`, `#26211b`,
 * `#e8a33d`, `#f1e9dc`) across the Launch Page, Audio Player, Movie Player, and
 * Book Player (`/ereader/`).
 */

function escHtml(s) {
  return String(s ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

const SHARED_THEATER_VARS = `
  :root {
    --bg: #15120f;
    --bg-elev: #1c1814;
    --bg-card: #26211b;
    --bg-hover: #312a22;
    --border: #3a3128;
    --border-strong: #524538;
    --fg: #f1e9dc;
    --muted: #b5a795;
    --dim: #857868;
    --accent: #e8a33d;
    --accent-soft: rgba(232, 163, 61, 0.16);
    --rose: #f472b6;
    --sky: #38bdf8;
    --emerald: #34d399;
  }
`;

const SHARED_SPEAKER_MIXER_SNIPPET = `
<div class="del-overlay" id="spk-vol-modal">
  <div class="del-card" style="max-width:440px;">
    <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:10px;">
      <strong style="font-size:15px;color:var(--accent);">🔊 Smart Speaker Volume</strong>
      <div style="display:flex;gap:6px;">
        <button class="btn-ghost" id="spk-vol-scan" style="padding:5px 10px;font-size:12px;">Scan LAN</button>
        <button class="btn-ghost" id="spk-vol-close" style="padding:5px 10px;font-size:12px;">✕</button>
      </div>
    </div>
    <div id="spk-vol-body" style="max-height:58vh;overflow-y:auto;display:flex;flex-direction:column;gap:9px;font-size:13px;">
      <span style="color:var(--muted);">Loading smart speakers…</span>
    </div>
  </div>
</div>
<script>
(function(){
  const modal = document.getElementById('spk-vol-modal');
  const body = document.getElementById('spk-vol-body');
  const openBtn = document.getElementById('btn-open-spk-vol');
  if (!modal || !body || !openBtn) return;
  const escH = s => String(s ?? '').replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/"/g,'&quot;');
  let speakers = [];
  async function loadSpk(scan) {
    body.innerHTML = '<span style="color:var(--muted);">' + (scan ? 'Scanning local network for smart speakers…' : 'Querying smart speakers…') + '</span>';
    try {
      const r = await fetch('/api/smart-speakers?includeTvs=1&scan=' + (scan ? '1' : '0')).then(x => x.json());
      speakers = r.speakers || [];
      drawSpk();
    } catch (e) {
      body.innerHTML = '<span style="color:#f29b97;">Could not load speakers: ' + escH(e.message) + '</span>';
    }
  }
  function drawSpk() {
    if (!speakers.length) {
      body.innerHTML = '<span style="color:var(--muted);">No smart speakers found yet. Click <b>Scan LAN</b> to discover Google Cast &amp; ESPHome speakers.</span>';
      return;
    }
    const cont = speakers.filter(s => s.volumeMode !== 'step');
    const avg = cont.length ? Math.round(cont.reduce((a, s) => a + (Number(s.volume) || 0.65), 0) / cont.length * 100) : 65;
    let html = '';
    if (cont.length > 1) {
      html += '<div style="padding:9px 10px;border-radius:9px;background:rgba(232,163,61,0.12);border:1px solid rgba(232,163,61,0.35);">' +
        '<div style="font-weight:700;color:var(--accent);margin-bottom:5px;">All Smart Speakers (' + cont.length + ')</div>' +
        '<div style="display:flex;align-items:center;gap:8px;">' +
        '<input type="range" min="0" max="100" value="' + avg + '" data-spk-slider="all" style="flex:1;accent-color:#e8a33d;"/>' +
        '<span data-spk-lbl="all" style="min-width:36px;text-align:right;font-size:12px;">' + avg + '%</span></div></div>';
    }
    for (const s of speakers) {
      const pct = s.muted ? 0 : Math.round((Number(s.volume) || 0.65) * 100);
      html += '<div style="padding:9px 10px;border-radius:9px;background:rgba(0,0,0,0.25);border:1px solid var(--border);">' +
        '<div style="font-weight:600;">' + escH(s.name) + ' <small style="color:var(--muted);font-weight:400;">(' + escH(s.ip) + ')</small></div>';
      if (s.volumeMode === 'step') {
        html += '<div style="display:flex;gap:6px;margin-top:6px;">' +
          '<button class="btn-ghost" data-spk-step="' + escH(s.ip) + '" data-act="mute" style="padding:5px 10px;font-size:12px;">Mute</button>' +
          '<button class="btn-ghost" data-spk-step="' + escH(s.ip) + '" data-act="down" style="padding:5px 10px;font-size:12px;">Vol −</button>' +
          '<button class="btn-ghost" data-spk-step="' + escH(s.ip) + '" data-act="up" style="padding:5px 10px;font-size:12px;">Vol +</button></div>';
      } else {
        html += '<div style="display:flex;align-items:center;gap:8px;margin-top:6px;">' +
          '<button class="btn-ghost" data-spk-mute="' + escH(s.ip) + '" style="padding:4px 8px;font-size:12px;">' + (s.muted ? '🔇' : '🔊') + '</button>' +
          '<input type="range" min="0" max="100" value="' + pct + '" data-spk-slider="' + escH(s.ip) + '" style="flex:1;accent-color:#e8a33d;"/>' +
          '<span data-spk-lbl="' + escH(s.ip) + '" style="min-width:36px;text-align:right;font-size:12px;">' + (s.muted ? 'Mute' : pct + '%') + '</span></div>';
      }
      html += '</div>';
    }
    body.innerHTML = html;
    body.querySelectorAll('[data-spk-slider]').forEach(inp => {
      let tmr = null;
      inp.oninput = () => {
        const ip = inp.dataset.spkSlider;
        const v = Number(inp.value);
        const lbl = body.querySelector('[data-spk-lbl="' + ip + '"]');
        if (lbl) lbl.textContent = v + '%';
        clearTimeout(tmr);
        tmr = setTimeout(() => {
          fetch('/api/smart-speakers/volume', {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ ip, level: v / 100, muted: v === 0 }),
          }).catch(() => {});
        }, 120);
      };
    });
    body.querySelectorAll('[data-spk-mute]').forEach(btn => {
      btn.onclick = async () => {
        const ip = btn.dataset.spkMute;
        const sp = speakers.find(x => x.ip === ip);
        const nextMuted = !(sp && sp.muted);
        if (sp) sp.muted = nextMuted;
        drawSpk();
        await fetch('/api/smart-speakers/volume', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ ip, muted: nextMuted, action: nextMuted ? 'mute' : 'unmute' }),
        }).catch(() => {});
      };
    });
    body.querySelectorAll('[data-spk-step]').forEach(btn => {
      btn.onclick = () => {
        fetch('/api/smart-speakers/volume', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ ip: btn.dataset.spkStep, action: btn.dataset.act }),
        }).catch(() => {});
      };
    });
  }
  openBtn.onclick = () => { modal.classList.add('open'); loadSpk(false); };
  document.getElementById('spk-vol-close').onclick = () => modal.classList.remove('open');
  document.getElementById('spk-vol-scan').onclick = () => loadSpk(true);
  modal.onclick = (e) => { if (e.target === modal) modal.classList.remove('open'); };
})();
</script>
`;

function renderMediaLaunchPageHtml({ launchState = {}, ereaderBooksCount = 0 } = {}) {
  const docUrl = launchState.docUrl || '';
  const folderUrl = launchState.folderUrl || '';
  const tunnelUrl = launchState.publicTunnelUrl || '';

  return `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8"/>
<meta name="viewport" content="width=device-width,initial-scale=1"/>
<title>RobOS Media Server — Launch Audio, Movie &amp; Book Players</title>
<style>
  ${SHARED_THEATER_VARS}
  * { box-sizing: border-box; }
  body {
    margin: 0;
    min-height: 100vh;
    background: var(--bg);
    color: var(--fg);
    font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Inter, Roboto, sans-serif;
    display: flex;
    flex-direction: column;
  }
  header {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    padding: 12px 20px;
    background: var(--bg-elev);
    border-bottom: 1px solid var(--border);
    flex-wrap: wrap;
  }
  .brand { display: flex; align-items: baseline; gap: 10px; flex-wrap: wrap; }
  .brand h1 { margin: 0; font-size: 16px; font-weight: 700; letter-spacing: -0.2px; }
  .brand small { font-size: 12px; color: var(--muted); }
  .hdr-actions { display: flex; gap: 8px; align-items: center; flex-wrap: wrap; }
  .hdr-link {
    display: inline-flex; align-items: center; gap: 6px;
    padding: 6px 11px; border-radius: 6px;
    background: transparent; color: var(--muted);
    border: 1px solid var(--border);
    font-size: 12.5px; font-weight: 600; text-decoration: none; cursor: pointer;
  }
  .hdr-link:hover { color: var(--fg); border-color: var(--border-strong); background: var(--bg-card); }

  main { max-width: 1120px; width: 100%; margin: 0 auto; padding: 20px; flex: 1; }
  .section-label {
    font-size: 11px; font-weight: 700; letter-spacing: 0.08em; text-transform: uppercase;
    color: var(--dim); margin: 0 0 10px;
  }

  .launch-grid {
    display: grid;
    grid-template-columns: repeat(3, minmax(0, 1fr));
    gap: 12px;
    margin-bottom: 24px;
  }
  @media (max-width: 720px) {
    .launch-grid { grid-template-columns: 1fr; }
  }

  .launch-card {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 14px;
    text-decoration: none;
    color: var(--fg);
    background: var(--bg-elev);
    border: 1px solid var(--border);
    border-radius: 10px;
    padding: 16px 18px;
    transition: border-color .12s ease, background .12s ease;
    cursor: pointer;
  }
  .launch-card:hover { background: var(--bg-card); border-color: var(--accent); }
  .launch-card.audio:hover { border-color: var(--rose); }
  .launch-card.movie:hover { border-color: var(--sky); }
  .launch-card.books:hover { border-color: var(--emerald); }

  .lc-meta { min-width: 0; }
  .lc-title { font-size: 16px; font-weight: 700; margin: 0 0 4px; }
  .lc-count { font-size: 12.5px; color: var(--muted); margin: 0; }
  .lc-arrow { font-size: 16px; color: var(--dim); flex-shrink: 0; }
  .launch-card:hover .lc-arrow { color: var(--fg); }

  .share-box {
    margin-top: 24px;
    padding-top: 14px;
    border-top: 1px solid var(--border);
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    flex-wrap: wrap;
    font-size: 12.5px;
    color: var(--muted);
  }
  .share-actions { display: flex; gap: 8px; flex-wrap: wrap; }

  .shelf { margin-bottom: 24px; display: none; }
  .shelf.has-items { display: block; }
  .shelf-row { display: grid; grid-template-columns: repeat(auto-fill, minmax(190px, 1fr)); gap: 10px; }
  .mini-card {
    display: flex; gap: 10px; align-items: center;
    background: var(--bg-elev); border: 1px solid var(--border);
    border-radius: 8px; padding: 8px; text-decoration: none; color: var(--fg);
  }
  .mini-card:hover { border-color: var(--accent); background: var(--bg-card); }
  .mini-card img { width: 42px; height: 60px; object-fit: cover; border-radius: 4px; background: #0e0c0a; flex-shrink: 0; }
  .mini-meta { min-width: 0; }
  .mini-title { font-size: 13px; font-weight: 600; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
  .mini-sub { font-size: 11.5px; color: var(--muted); margin-top: 2px; }
  #toast {
    position: fixed; bottom: 16px; right: 16px; background: var(--bg-card); color: var(--fg);
    border: 1px solid var(--border-strong); padding: 8px 14px; border-radius: 8px;
    font-size: 12.5px; display: none; z-index: 90;
  }
</style>
</head>
<body>
<header>
  <div class="brand">
    <h1 id="srv-title">RobOS Media Server</h1>
    <small id="srv-sub">Loading library…</small>
  </div>
  <div class="hdr-actions">
    ${docUrl ? `<a class="hdr-link" id="btn-open-gdoc" href="${escHtml(docUrl)}" target="_blank" rel="noopener">Google Doc</a>` : ''}
    ${folderUrl ? `<a class="hdr-link" href="${escHtml(folderUrl)}" target="_blank" rel="noopener">Drive</a>` : ''}
    <a class="hdr-link" href="/console">Console</a>
  </div>
</header>

<main>
  <p class="section-label">Libraries</p>
  <section class="launch-grid" aria-label="Media Player Launchers">
    <a class="launch-card movie" id="btn-launch-movie" href="/movie-player/">
      <div class="lc-meta">
        <div class="lc-title">Movie Player</div>
        <div class="lc-count" id="badge-movie">Movies &amp; TV Series</div>
      </div>
      <span class="lc-arrow" aria-hidden="true">→</span>
    </a>

    <a class="launch-card audio" id="btn-launch-audio" href="/audio-player/">
      <div class="lc-meta">
        <div class="lc-title">Audio Player</div>
        <div class="lc-count" id="badge-audio">Music &amp; Playlists</div>
      </div>
      <span class="lc-arrow" aria-hidden="true">→</span>
    </a>

    <a class="launch-card books" id="btn-launch-books" href="/ereader/">
      <div class="lc-meta">
        <div class="lc-title">eBook Reader</div>
        <div class="lc-count" id="badge-books">${ereaderBooksCount ? `${Number(ereaderBooksCount).toLocaleString()} Books` : 'EPUB, PDF &amp; Kindle'}</div>
      </div>
      <span class="lc-arrow" aria-hidden="true">→</span>
    </a>
  </section>

  <section class="shelf" id="continue-shelf">
    <p class="section-label">Continue</p>
    <div class="shelf-row" id="continue-row"></div>
  </section>

  <section class="share-box">
    <span id="gdoc-status">${tunnelUrl ? 'Public HTTPS tunnel active' : 'LAN mode'}</span>
    <div class="share-actions">
      ${docUrl ? `<button class="hdr-link" id="btn-copy-doc" data-url="${escHtml(docUrl)}">Copy Doc Link</button>` : ''}
      <button class="hdr-link" id="btn-sync-doc">Sync Google Doc</button>
    </div>
  </section>
</main>

<div id="toast"></div>

<script>
const initialEreaderCount = ${Number(ereaderBooksCount) || 0};
function showToast(msg) {
  const t = document.getElementById('toast');
  t.textContent = msg;
  t.style.display = 'block';
  clearTimeout(window.__toastT);
  window.__toastT = setTimeout(() => { t.style.display = 'none'; }, 3600);
}

async function init() {
  try {
    const info = await fetch('/api/info').then(r => r.json());
    const c = info.counts || {};
    const booksTotal = Math.max(Number(c.books || 0), initialEreaderCount);
    document.getElementById('srv-title').textContent = info.serverName || 'RobOS Media Server';
    document.getElementById('srv-sub').textContent =
      (c.musicTracks || 0).toLocaleString() + ' Songs · ' +
      (c.movies || 0).toLocaleString() + ' Movies · ' +
      (c.shows || 0).toLocaleString() + ' TV Series · ' +
      booksTotal.toLocaleString() + ' Books';

    document.getElementById('badge-audio').textContent =
      (c.musicTracks || 0).toLocaleString() + ' Songs · ' + (c.albums || 0).toLocaleString() + ' Albums';
    document.getElementById('badge-movie').textContent =
      (c.movies || 0).toLocaleString() + ' Movies · ' + (c.shows || 0).toLocaleString() + ' Series (' + (c.episodes || 0).toLocaleString() + ' Eps)';
    document.getElementById('badge-books').textContent =
      booksTotal.toLocaleString() + ' Books · EPUB, PDF & Kindle';
  } catch {}

  try {
    const cont = await fetch('/api/continue?limit=6').then(r => r.json());
    const items = (cont.items || []).slice(0, 6);
    if (items.length) {
      const shelf = document.getElementById('continue-shelf');
      const row = document.getElementById('continue-row');
      shelf.classList.add('has-items');
      row.innerHTML = items.map(it => {
        const href = it.mediaType === 'music' ? '/audio-player/' : (it.mediaType === 'book' ? '/ereader/' : ('/movie-player/?play=' + encodeURIComponent(it.id)));
        return '<a class="mini-card" href="' + href + '">' +
          '<img src="' + (it.artUrl || '') + '" alt="" loading="lazy"/>' +
          '<div class="mini-meta"><div class="mini-title">' + String(it.title || '').replace(/</g,'&lt;') + '</div>' +
          '<div class="mini-sub">' + (it.progressPct ? it.progressPct + '% · Resume' : 'Continue') + '</div></div></a>';
      }).join('');
    }
  } catch {}
}

const copyBtn = document.getElementById('btn-copy-doc');
if (copyBtn) {
  copyBtn.onclick = async () => {
    try {
      await navigator.clipboard.writeText(copyBtn.dataset.url);
      showToast('Copied Google Doc Launch link to clipboard!');
    } catch {
      prompt('Copy Google Doc URL:', copyBtn.dataset.url);
    }
  };
}

document.getElementById('btn-sync-doc').onclick = async () => {
  showToast('Syncing Google Drive Launch Doc…');
  try {
    const r = await fetch('/api/launch-doc/sync', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{}' }).then(x => x.json());
    if (r.ok && r.state?.docUrl) {
      showToast('Synced! Opening or refreshing link…');
      setTimeout(() => window.location.reload(), 700);
    } else {
      showToast(r.error || 'Sync failed');
    }
  } catch (e) {
    showToast('Sync error: ' + e.message);
  }
};

init();
</script>
</body>
</html>`;
}

function renderAudioPlayerWebHtml() {
  return `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8"/>
<meta name="viewport" content="width=device-width,initial-scale=1"/>
<title>RobOS Audio Player</title>
<style>
  ${SHARED_THEATER_VARS}
  * { box-sizing: border-box; }
  body { margin: 0; height: 100vh; display: flex; flex-direction: column; background: var(--bg); color: var(--fg); font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Inter, sans-serif; overflow: hidden; }
  header { display: flex; align-items: center; justify-content: space-between; gap: 12px; padding: 11px 20px; background: var(--bg-elev); border-bottom: 1px solid var(--border); flex-wrap: wrap; }
  .hdr-left { display: flex; align-items: center; gap: 12px; }
  .back-btn { background: var(--bg-card); color: var(--fg); border: 1px solid var(--border); border-radius: 8px; padding: 7px 12px; font-size: 13px; font-weight: 600; text-decoration: none; }
  .back-btn:hover { border-color: var(--accent); color: var(--accent); }
  .title-block strong { display: block; font-size: 16px; }
  .title-block small { font-size: 11.5px; color: var(--muted); }
  .search { flex: 1; max-width: 420px; background: var(--bg); border: 1px solid var(--border); border-radius: 9px; color: var(--fg); padding: 8px 13px; font-size: 13.5px; }
  .tabs { display: flex; gap: 6px; padding: 8px 20px; background: var(--bg-elev); border-bottom: 1px solid var(--border); overflow-x: auto; }
  .tab { background: transparent; color: var(--muted); border: 1px solid transparent; padding: 7px 14px; border-radius: 8px; font-size: 13px; font-weight: 600; cursor: pointer; white-space: nowrap; }
  .tab.active { background: var(--accent-soft); border-color: rgba(232,163,61,0.45); color: var(--accent); }
  .workspace { flex: 1; display: grid; grid-template-columns: 1fr 310px; min-height: 0; overflow: hidden; }
  @media (max-width: 900px) { .workspace { grid-template-columns: 1fr; } .queue-pane { display: none; } }
  .stage { overflow-y: auto; padding: 22px 24px 110px; }
  .queue-pane { background: var(--bg-elev); border-left: 1px solid var(--border); display: flex; flex-direction: column; min-height: 0; }
  .queue-head { padding: 12px 16px; border-bottom: 1px solid var(--border); font-size: 13px; font-weight: 700; display: flex; justify-content: space-between; align-items: center; }
  .queue-list { flex: 1; overflow-y: auto; padding: 8px; padding-bottom: 100px; }
  .q-row { display: flex; align-items: center; gap: 10px; padding: 8px 10px; border-radius: 8px; cursor: pointer; font-size: 12.5px; }
  .q-row:hover { background: var(--bg-card); }
  .q-row.active { background: var(--accent-soft); color: var(--accent); font-weight: 700; }
  .q-row .q-meta { min-width: 0; flex: 1; }
  .q-row .q-t { white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
  .q-row .q-a { font-size: 11px; color: var(--muted); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
  .hero { display: flex; gap: 22px; align-items: center; background: var(--bg-card); border: 1px solid var(--border); border-radius: 16px; padding: 20px; margin-bottom: 24px; flex-wrap: wrap; }
  .hero img { width: 136px; height: 136px; border-radius: 12px; object-fit: cover; background: #0d0b09; box-shadow: 0 12px 28px rgba(0,0,0,0.45); }
  .hero-meta h2 { margin: 4px 0 6px; font-size: 24px; }
  .hero-meta p { margin: 0 0 14px; color: var(--muted); font-size: 13.5px; }
  .btn-gold { background: var(--accent); color: #15120f; border: none; border-radius: 9px; padding: 9px 16px; font-weight: 800; font-size: 13.5px; cursor: pointer; margin-right: 8px; }
  .btn-ghost { background: var(--bg-elev); color: var(--fg); border: 1px solid var(--border); border-radius: 9px; padding: 9px 15px; font-weight: 600; font-size: 13.5px; cursor: pointer; }
  .grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(168px, 1fr)); gap: 16px; }
  .album-card { background: var(--bg-elev); border: 1px solid var(--border); border-radius: 12px; overflow: hidden; cursor: pointer; transition: transform .14s, border-color .14s; }
  .album-card:hover { transform: translateY(-3px); border-color: var(--accent); }
  .album-card img { width: 100%; aspect-ratio: 1/1; object-fit: cover; background: #0e0c0a; display: block; }
  .album-body { padding: 10px 12px; }
  .album-title { font-size: 13.5px; font-weight: 700; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
  .album-sub { font-size: 12px; color: var(--muted); margin-top: 3px; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
  .track-row { display: flex; align-items: center; justify-content: space-between; gap: 12px; padding: 10px 14px; background: var(--bg-elev); border: 1px solid var(--border); border-radius: 9px; margin-bottom: 7px; cursor: pointer; }
  .track-row:hover { border-color: var(--accent); background: var(--bg-card); }
  .deck {
    position: fixed; left: 0; right: 0; bottom: 0; z-index: 40;
    background: #1a1612; border-top: 1px solid var(--border-strong);
    padding: 10px 20px; display: flex; align-items: center; gap: 16px; flex-wrap: wrap;
  }
  .deck-now { display: flex; align-items: center; gap: 11px; min-width: 210px; max-width: 280px; }
  .deck-now img { width: 46px; height: 46px; border-radius: 8px; object-fit: cover; background: #0e0c0a; }
  .deck-controls { display: flex; align-items: center; gap: 8px; }
  .ctrl-btn { background: var(--bg-card); color: var(--fg); border: 1px solid var(--border); border-radius: 8px; padding: 7px 11px; cursor: pointer; font-weight: 700; }
  .ctrl-btn.play { background: var(--accent); color: #15120f; border-color: var(--accent); padding: 8px 15px; }
  .ctrl-btn.on { border-color: var(--accent); color: var(--accent); }
  .scrubber { flex: 1; display: flex; align-items: center; gap: 10px; min-width: 200px; font-size: 12px; color: var(--muted); }
  .scrubber input[type=range] { flex: 1; accent-color: var(--accent); cursor: pointer; }
  .btn-del { background: transparent; color: #f29b97; border: 1px solid rgba(217,83,79,0.45); border-radius: 8px; padding: 7px 11px; font-size: 12.5px; font-weight: 600; cursor: pointer; }
  .btn-del:hover { background: rgba(217,83,79,0.18); border-color: #d9534f; }
  .del-overlay { position: fixed; inset: 0; background: rgba(0,0,0,0.72); z-index: 90; display: none; align-items: center; justify-content: center; padding: 16px; }
  .del-overlay.open { display: flex; }
  .del-card { background: var(--bg-card); border: 1px solid var(--border-strong); border-radius: 14px; max-width: 540px; width: 100%; padding: 20px 22px; box-shadow: 0 20px 48px rgba(0,0,0,0.65); }
  .del-list { max-height: 200px; overflow-y: auto; background: rgba(0,0,0,0.28); border: 1px solid var(--border); border-radius: 8px; padding: 8px 10px; margin: 12px 0; font-size: 12.5px; }
  .robos-embed .back-btn { display: none !important; }
</style>
<script>if (new URLSearchParams(location.search).get('embed') === '1') document.documentElement.classList.add('robos-embed');</script>
</head>
<body>
<header>
  <div class="hdr-left">
    <a class="back-btn" href="/">← Launch Page</a>
    <div class="title-block">
      <strong>🎵 RobOS Audio Player</strong>
      <small id="hdr-counts">Loading music library…</small>
    </div>
  </div>
  <input class="search" id="search-input" placeholder="Search songs, artists, albums…"/>
  <button class="btn-ghost" id="btn-open-spk-vol" style="padding:7px 12px;font-size:13px;">🔊 Speaker Vol</button>
</header>
<nav class="tabs">
  <button class="tab active" data-tab="albums">Albums</button>
  <button class="tab" data-tab="artists">Artists</button>
  <button class="tab" data-tab="songs">All Songs</button>
  <button class="tab" data-tab="playlists">Playlists</button>
</nav>
<div class="workspace">
  <div class="stage" id="stage"></div>
  <aside class="queue-pane">
    <div class="queue-head"><span>Up Next Queue</span><span id="q-count" style="color:var(--muted);font-weight:500;">0</span></div>
    <div class="queue-list" id="queue-list"></div>
  </aside>
</div>

<div class="deck">
  <div class="deck-now">
    <img id="np-art" src="" alt="" style="visibility:hidden;"/>
    <div style="min-width:0;">
      <div id="np-title" style="font-size:13.5px;font-weight:700;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">Pick an album or song</div>
      <div id="np-artist" style="font-size:11.5px;color:var(--muted);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">Ready to stream</div>
    </div>
  </div>
  <div class="deck-controls">
    <button class="ctrl-btn" id="btn-shuffle" title="Shuffle">🔀</button>
    <button class="ctrl-btn" id="btn-prev" title="Previous">⏮</button>
    <button class="ctrl-btn play" id="btn-play" title="Play / Pause">▶</button>
    <button class="ctrl-btn" id="btn-next" title="Next">⏭</button>
  </div>
  <div class="scrubber">
    <span id="cur-time">0:00</span>
    <input type="range" id="seek-bar" min="0" max="100" value="0"/>
    <span id="dur-time">0:00</span>
  </div>
  <audio id="audio-el" preload="metadata"></audio>
</div>

<div class="del-overlay" id="del-modal">
  <div class="del-card">
    <h3 id="del-title" style="margin:0 0 8px;color:#f29b97;">Delete from Filesystem?</h3>
    <p style="margin:0;font-size:13.5px;color:var(--muted);line-height:1.45;">
      This will <strong style="color:var(--fg);">permanently delete</strong> the selected audio file(s) from the RobOS Media Server filesystem and catalog. <strong style="color:var(--fg);">This action cannot be undone.</strong>
    </p>
    <div class="del-list" id="del-list"></div>
    <div id="del-err" style="display:none;color:#f29b97;font-size:12.5px;margin-bottom:10px;"></div>
    <div style="display:flex;justify-content:flex-end;gap:10px;">
      <button class="btn-ghost" id="del-cancel">Cancel</button>
      <button class="btn-gold" id="del-confirm" style="background:#c94440;color:#fff;margin-right:0;">Delete Permanently</button>
    </div>
  </div>
</div>

<script>
const cleanTag = s => String(s ?? '').replace(/^\d*\s*[\u00ff\u00fe\ufeff]+/g, '').replace(/\u0000/g, '').trim();
const esc = s => cleanTag(s).replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/"/g,'&quot;');
const fmtTime = sec => {
  if (!Number.isFinite(sec) || sec < 0) return '0:00';
  const m = Math.floor(sec / 60), s = Math.floor(sec % 60);
  return m + ':' + String(s).padStart(2, '0');
};
function rankAlbumsByCollection(albums) {
  const artistTotals = new Map();
  for (const a of albums) {
    const k = cleanTag(a.artist || 'Unknown Artist').toLowerCase();
    artistTotals.set(k, (artistTotals.get(k) || 0) + (Number(a.trackCount) || 0));
  }
  return [...albums].sort((a, b) => {
    const aFull = (a.trackCount || 0) >= 5 ? 1 : 0;
    const bFull = (b.trackCount || 0) >= 5 ? 1 : 0;
    if (bFull !== aFull) return bFull - aFull;
    const aTot = artistTotals.get(cleanTag(a.artist || 'Unknown Artist').toLowerCase()) || 0;
    const bTot = artistTotals.get(cleanTag(b.artist || 'Unknown Artist').toLowerCase()) || 0;
    if (bTot !== aTot) return bTot - aTot;
    return (b.trackCount || 0) - (a.trackCount || 0);
  });
}
function pickFeaturedIndex(albums, excludeIdx = -1) {
  if (!albums.length) return -1;
  const poolSize = Math.min(40, albums.length);
  const candidates = [];
  for (let i = 0; i < poolSize; i++) {
    if (i !== excludeIdx && (albums[i].trackCount || 0) >= 6) candidates.push(i);
  }
  if (!candidates.length) return 0;
  return candidates[Math.floor(Math.random() * candidates.length)];
}

let state = { tab: 'albums', albums: [], featuredIdx: -1, queue: [], qIdx: -1, shuffle: false, query: '', pendingDelete: [] };
const audio = document.getElementById('audio-el');

function promptDeleteTracks(items) {
  const list = (Array.isArray(items) ? items : [items]).filter(x => x && x.id);
  if (!list.length) return;
  state.pendingDelete = list;
  document.getElementById('del-title').textContent = 'Delete ' + (list.length === 1 ? 'File' : list.length + ' Files') + ' from Filesystem?';
  document.getElementById('del-list').innerHTML = list.slice(0, 25).map(t =>
    '<div style="padding:4px 0;border-bottom:1px solid rgba(255,255,255,0.05);">' +
    '<strong>' + esc(t.title || 'Untitled') + '</strong>' + (t.artist ? ' — ' + esc(t.artist) : '') +
    '<div style="font-size:11px;color:var(--muted);word-break:break-all;"><code>' + esc(t.filePath || t.id) + '</code></div></div>'
  ).join('') + (list.length > 25 ? '<div style="padding-top:4px;color:var(--muted);">…and ' + (list.length - 25) + ' more file(s)</div>' : '');
  const errEl = document.getElementById('del-err');
  errEl.style.display = 'none';
  errEl.textContent = '';
  document.getElementById('del-modal').classList.add('open');
}

document.getElementById('del-cancel').onclick = () => {
  state.pendingDelete = [];
  document.getElementById('del-modal').classList.remove('open');
};

document.getElementById('del-confirm').onclick = async () => {
  if (!state.pendingDelete.length) return;
  const btn = document.getElementById('del-confirm');
  btn.disabled = true;
  btn.textContent = 'Deleting…';
  try {
    const ids = state.pendingDelete.map(t => t.id);
    const res = await fetch('/api/items/delete', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ ids }),
    }).then(r => r.json());
    if (!res.ok && (!res.deletedIds || !res.deletedIds.length)) {
      const msg = (res.failed && res.failed[0] && res.failed[0].error) || res.error || 'Failed to delete file(s)';
      const errEl = document.getElementById('del-err');
      errEl.textContent = msg;
      errEl.style.display = 'block';
    } else {
      const delSet = new Set(res.deletedIds || []);
      state.queue = state.queue.filter(t => !delSet.has(t.id));
      renderQueue();
      state.pendingDelete = [];
      document.getElementById('del-modal').classList.remove('open');
      await boot();
    }
  } catch (err) {
    const errEl = document.getElementById('del-err');
    errEl.textContent = err.message || String(err);
    errEl.style.display = 'block';
  } finally {
    btn.disabled = false;
    btn.textContent = 'Delete Permanently';
  }
};

async function boot() {
  const [info, albRes] = await Promise.all([
    fetch('/api/info').then(r => r.json()),
    fetch('/api/albums').then(r => r.json()),
  ]);
  state.albums = rankAlbumsByCollection(albRes.albums || []);
  state.featuredIdx = pickFeaturedIndex(state.albums);
  document.getElementById('hdr-counts').textContent =
    (info.counts?.musicTracks || 0).toLocaleString() + ' Songs · ' + state.albums.length.toLocaleString() + ' Albums';
  render();
}

function playQueue(tracks, startIdx = 0) {
  if (!tracks || !tracks.length) return;
  state.queue = tracks.slice();
  state.qIdx = Math.max(0, Math.min(startIdx, state.queue.length - 1));
  loadCurrentTrack();
}

function loadCurrentTrack() {
  const tr = state.queue[state.qIdx];
  if (!tr) return;
  document.getElementById('np-title').textContent = tr.title || 'Untitled';
  document.getElementById('np-artist').textContent = (tr.artist || 'Unknown Artist') + (tr.album ? ' · ' + tr.album : '');
  const art = document.getElementById('np-art');
  if (tr.artUrl) { art.src = tr.artUrl; art.style.visibility = 'visible'; }
  audio.src = tr.streamUrl;
  audio.play().catch(() => {});
  renderQueue();
  if ('mediaSession' in navigator) {
    try {
      navigator.mediaSession.metadata = new MediaMetadata({
        title: tr.title || '', artist: tr.artist || '', album: tr.album || '',
        artwork: tr.artUrl ? [{ src: tr.artUrl }] : []
      });
      navigator.mediaSession.setActionHandler('previoustrack', prevTrack);
      navigator.mediaSession.setActionHandler('nexttrack', nextTrack);
    } catch {}
  }
}

function nextTrack() {
  if (!state.queue.length) return;
  state.qIdx = state.shuffle ? Math.floor(Math.random() * state.queue.length) : ((state.qIdx + 1) % state.queue.length);
  loadCurrentTrack();
}

function prevTrack() {
  if (!state.queue.length) return;
  if (audio.currentTime > 4) { audio.currentTime = 0; return; }
  state.qIdx = (state.qIdx - 1 + state.queue.length) % state.queue.length;
  loadCurrentTrack();
}

function renderQueue() {
  document.getElementById('q-count').textContent = state.queue.length.toLocaleString();
  const qEl = document.getElementById('queue-list');
  qEl.innerHTML = state.queue.slice(0, 200).map((t, idx) =>
    '<div class="q-row ' + (idx === state.qIdx ? 'active' : '') + '" data-qi="' + idx + '">' +
    '<span>' + (idx === state.qIdx ? '▶' : (idx + 1)) + '</span>' +
    '<div class="q-meta"><div class="q-t">' + esc(t.title) + '</div><div class="q-a">' + esc(t.artist || '') + '</div></div></div>'
  ).join('');
  qEl.querySelectorAll('[data-qi]').forEach(el => {
    el.onclick = () => { state.qIdx = Number(el.dataset.qi); loadCurrentTrack(); };
  });
}

async function render() {
  const stage = document.getElementById('stage');
  const q = state.query.trim();
  if (q) {
    const res = await fetch('/api/catalog?type=music&q=' + encodeURIComponent(q) + '&limit=200').then(r => r.json());
    const tracks = res.items || [];
    stage.innerHTML = '<h2>Songs matching “' + esc(q) + '” (' + tracks.length + ')</h2>' +
      tracks.map((t, i) => '<div class="track-row" data-ti="' + i + '"><div><strong>' + esc(t.title) + '</strong><div style="font-size:12px;color:var(--muted);">' + esc(t.artist || '') + (t.album ? ' · ' + esc(t.album) : '') + '</div></div><div style="display:flex;gap:8px;"><button class="btn-gold">▶ Play</button><button class="btn-del" data-del="' + i + '" title="Delete file from server">🗑</button></div></div>').join('');
    stage.querySelectorAll('[data-ti]').forEach(r => r.onclick = () => playQueue(tracks, Number(r.dataset.ti)));
    stage.querySelectorAll('[data-del]').forEach(b => b.onclick = (e) => { e.stopPropagation(); promptDeleteTracks([tracks[Number(b.dataset.del)]]); });
    return;
  }

  if (state.tab === 'albums') {
    if (state.featuredIdx < 0 || state.featuredIdx >= state.albums.length) {
      state.featuredIdx = pickFeaturedIndex(state.albums);
    }
    const feat = state.albums[state.featuredIdx] || state.albums[0];
    const heroHtml = feat ? \`
      <div class="hero">
        <img src="\${esc(feat.artUrl)}" alt=""/>
        <div class="hero-meta">
          <div style="font-size:11.5px;font-weight:700;color:var(--accent);text-transform:uppercase;">Featured Album</div>
          <h2>\${esc(feat.album)}</h2>
          <p>\${esc(feat.artist || 'Various Artists')} · \${feat.trackCount} tracks</p>
          <button class="btn-gold" id="hero-play">▶ Play Album</button>
          <button class="btn-ghost" id="hero-shuffle">🔀 Shuffle All Albums</button>
          <button class="btn-ghost" id="hero-next-pick">🎲 Another Pick</button>
        </div>
      </div>\` : '';
    stage.innerHTML = heroHtml + '<div class="grid">' + state.albums.slice(0, 300).map((a, idx) => \`
      <div class="album-card" data-ai="\${idx}">
        <img loading="lazy" src="\${esc(a.artUrl)}" alt=""/>
        <div class="album-body">
          <div class="album-title">\${esc(a.album)}</div>
          <div class="album-sub">\${esc(a.artist)} · \${a.trackCount} tracks</div>
        </div>
      </div>\`).join('') + '</div>';
    if (feat) {
      document.getElementById('hero-play').onclick = () => playQueue(feat.tracks, 0);
      document.getElementById('hero-shuffle').onclick = () => {
        const all = state.albums.flatMap(a => a.tracks || []);
        state.shuffle = true;
        document.getElementById('btn-shuffle').classList.add('on');
        playQueue(all, Math.floor(Math.random() * Math.max(1, all.length)));
      };
      document.getElementById('hero-next-pick').onclick = () => {
        state.featuredIdx = pickFeaturedIndex(state.albums, state.featuredIdx);
        render();
      };
    }
    stage.querySelectorAll('[data-ai]').forEach(c => c.onclick = () => renderAlbumView(state.albums[Number(c.dataset.ai)]));
  } else if (state.tab === 'artists') {
    const byArtist = new Map();
    for (const a of state.albums) {
      const k = a.artist || 'Unknown Artist';
      if (!byArtist.has(k)) byArtist.set(k, { artist: k, artUrl: a.artUrl, albums: [], tracks: [] });
      byArtist.get(k).albums.push(a);
      byArtist.get(k).tracks.push(...(a.tracks || []));
    }
    const artists = [...byArtist.values()].sort((a, b) => b.tracks.length - a.tracks.length);
    stage.innerHTML = '<h2>Artists (' + artists.length + ')</h2><div class="grid">' + artists.slice(0, 300).map((ar, idx) => \`
      <div class="album-card" data-ari="\${idx}">
        <img loading="lazy" src="\${esc(ar.artUrl)}" alt=""/>
        <div class="album-body">
          <div class="album-title">\${esc(ar.artist)}</div>
          <div class="album-sub">\${ar.albums.length} albums · \${ar.tracks.length} songs</div>
        </div>
      </div>\`).join('') + '</div>';
    stage.querySelectorAll('[data-ari]').forEach(c => c.onclick = () => playQueue(artists[Number(c.dataset.ari)].tracks, 0));
  } else if (state.tab === 'songs') {
    const res = await fetch('/api/catalog?type=music&limit=250').then(r => r.json());
    const tracks = res.items || [];
    stage.innerHTML = '<h2>All Songs (' + (res.total || tracks.length).toLocaleString() + ')</h2>' +
      tracks.map((t, i) => '<div class="track-row" data-ti="' + i + '"><div><strong>' + esc(t.title) + '</strong><div style="font-size:12px;color:var(--muted);">' + esc(t.artist || '') + (t.album ? ' · ' + esc(t.album) : '') + '</div></div><div style="display:flex;gap:8px;"><button class="btn-gold">▶ Play</button><button class="btn-del" data-del="' + i + '" title="Delete file from server">🗑</button></div></div>').join('');
    stage.querySelectorAll('[data-ti]').forEach(r => r.onclick = () => playQueue(tracks, Number(r.dataset.ti)));
    stage.querySelectorAll('[data-del]').forEach(b => b.onclick = (e) => { e.stopPropagation(); promptDeleteTracks([tracks[Number(b.dataset.del)]]); });
  } else if (state.tab === 'playlists') {
    const res = await fetch('/api/playlists').then(r => r.json());
    const pls = res.playlists || [];
    stage.innerHTML = '<h2>Saved Playlists (' + pls.length + ')</h2>' +
      (pls.length ? pls.map(p => '<div class="track-row"><div><strong>' + esc(p.name) + '</strong><div style="font-size:12px;color:var(--muted);">' + (p.itemIds?.length || 0) + ' tracks</div></div><a class="btn-ghost" href="/api/playlists/' + encodeURIComponent(p.id) + '.m3u">Download .M3U</a></div>').join('') : '<p style="color:var(--muted);">Use Albums or Search to start playing your collection.</p>');
  }
}

function renderAlbumView(album) {
  const stage = document.getElementById('stage');
  stage.innerHTML = '<button class="btn-ghost" id="back-alb" style="margin-bottom:14px;">← Back to Albums</button>' +
    '<div class="hero"><img src="' + esc(album.artUrl) + '" alt=""/><div class="hero-meta"><h2>' + esc(album.album) + '</h2><p>' + esc(album.artist) + ' · ' + album.trackCount + ' songs</p><button class="btn-gold" id="play-all-alb">▶ Play Album</button><button class="btn-del" id="del-all-alb">🗑 Delete Album Files…</button></div></div>' +
    (album.tracks || []).map((t, i) => '<div class="track-row" data-ti="' + i + '"><div><strong>' + (t.trackNumber ? t.trackNumber + '. ' : '') + esc(t.title) + '</strong><div style="font-size:12px;color:var(--muted);">' + esc(t.artist || '') + '</div></div><div style="display:flex;gap:8px;"><button class="btn-gold">▶</button><button class="btn-del" data-del="' + i + '" title="Delete file from server">🗑</button></div></div>').join('');
  document.getElementById('back-alb').onclick = render;
  document.getElementById('play-all-alb').onclick = () => playQueue(album.tracks, 0);
  document.getElementById('del-all-alb').onclick = () => promptDeleteTracks(album.tracks || []);
  stage.querySelectorAll('[data-ti]').forEach(r => r.onclick = () => playQueue(album.tracks, Number(r.dataset.ti)));
  stage.querySelectorAll('[data-del]').forEach(b => b.onclick = (e) => { e.stopPropagation(); promptDeleteTracks([album.tracks[Number(b.dataset.del)]]); });
}

document.querySelectorAll('.tab').forEach(b => b.onclick = () => {
  document.querySelectorAll('.tab').forEach(x => x.classList.remove('active'));
  b.classList.add('active');
  state.tab = b.dataset.tab;
  state.query = '';
  document.getElementById('search-input').value = '';
  render();
});

let st = null;
document.getElementById('search-input').oninput = e => {
  clearTimeout(st);
  st = setTimeout(() => { state.query = e.target.value; render(); }, 220);
};

document.getElementById('btn-play').onclick = () => {
  if (!audio.src && state.albums[0]?.tracks?.length) return playQueue(state.albums[0].tracks, 0);
  if (audio.paused) audio.play().catch(() => {}); else audio.pause();
};
document.getElementById('btn-next').onclick = nextTrack;
document.getElementById('btn-prev').onclick = prevTrack;
document.getElementById('btn-shuffle').onclick = (e) => {
  state.shuffle = !state.shuffle;
  e.currentTarget.classList.toggle('on', state.shuffle);
};
audio.onplay = () => { document.getElementById('btn-play').textContent = '⏸'; };
audio.onpause = () => { document.getElementById('btn-play').textContent = '▶'; };
audio.onended = nextTrack;
audio.ontimeupdate = () => {
  document.getElementById('cur-time').textContent = fmtTime(audio.currentTime);
  document.getElementById('dur-time').textContent = fmtTime(audio.duration);
  if (audio.duration > 0) document.getElementById('seek-bar').value = String((audio.currentTime / audio.duration) * 100);
};
document.getElementById('seek-bar').oninput = (e) => {
  if (audio.duration > 0) audio.currentTime = (Number(e.target.value) / 100) * audio.duration;
};

boot();
</script>
${SHARED_SPEAKER_MIXER_SNIPPET}
</body>
</html>`;
}

function renderMoviePlayerWebHtml() {
  return `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8"/>
<meta name="viewport" content="width=device-width,initial-scale=1"/>
<title>RobOS Movie Player</title>
<style>
  ${SHARED_THEATER_VARS}
  * { box-sizing: border-box; }
  body { margin: 0; min-height: 100vh; display: flex; flex-direction: column; background: var(--bg); color: var(--fg); font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Inter, sans-serif; }
  header { display: flex; align-items: center; justify-content: space-between; gap: 12px; padding: 11px 22px; background: var(--bg-elev); border-bottom: 1px solid var(--border); flex-wrap: wrap; position: sticky; top: 0; z-index: 20; }
  .hdr-left { display: flex; align-items: center; gap: 12px; }
  .back-btn { background: var(--bg-card); color: var(--fg); border: 1px solid var(--border); border-radius: 8px; padding: 7px 12px; font-size: 13px; font-weight: 600; text-decoration: none; }
  .back-btn:hover { border-color: var(--accent); color: var(--accent); }
  .title-block strong { display: block; font-size: 16px; }
  .title-block small { font-size: 11.5px; color: var(--muted); }
  .search { flex: 1; max-width: 420px; background: var(--bg); border: 1px solid var(--border); border-radius: 9px; color: var(--fg); padding: 8px 13px; font-size: 13.5px; }
  .tabs { display: flex; gap: 6px; padding: 8px 22px; background: var(--bg-elev); border-bottom: 1px solid var(--border); overflow-x: auto; }
  .tab { background: transparent; color: var(--muted); border: 1px solid transparent; padding: 7px 14px; border-radius: 8px; font-size: 13px; font-weight: 600; cursor: pointer; white-space: nowrap; }
  .tab.active { background: var(--accent-soft); border-color: rgba(232,163,61,0.45); color: var(--accent); }
  main { max-width: 1380px; width: 100%; margin: 0 auto; padding: 24px 22px 60px; flex: 1; }
  .hero { display: flex; gap: 24px; align-items: center; background: var(--bg-card); border: 1px solid var(--border); border-radius: 18px; padding: 22px; margin-bottom: 26px; flex-wrap: wrap; }
  .hero img { width: 140px; height: 210px; border-radius: 12px; object-fit: cover; background: #0d0b09; box-shadow: 0 14px 32px rgba(0,0,0,0.5); }
  .hero-meta { flex: 1; min-width: 240px; }
  .hero-meta h2 { margin: 6px 0 8px; font-size: 26px; }
  .hero-meta p { margin: 0 0 16px; color: var(--muted); font-size: 14px; line-height: 1.5; max-width: 680px; }
  .btn-gold { background: var(--accent); color: #15120f; border: none; border-radius: 10px; padding: 10px 18px; font-weight: 800; font-size: 14px; cursor: pointer; margin-right: 8px; }
  .btn-ghost { background: var(--bg-elev); color: var(--fg); border: 1px solid var(--border); border-radius: 10px; padding: 9px 15px; font-weight: 600; font-size: 13.5px; cursor: pointer; }
  .btn-ghost.active { border-color: var(--accent); color: var(--accent); background: var(--accent-soft); }
  .poster-grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(176px, 1fr)); gap: 18px; }
  .poster-card { background: var(--bg-elev); border: 1px solid var(--border); border-radius: 13px; overflow: hidden; cursor: pointer; transition: transform .14s, border-color .14s; position: relative; }
  .poster-card:hover { transform: translateY(-4px); border-color: var(--accent); }
  .poster-card img { width: 100%; aspect-ratio: 2/3; object-fit: cover; background: #0e0c0a; display: block; }
  .badge-q { position: absolute; top: 8px; right: 8px; background: rgba(21,18,15,0.86); color: var(--accent); border: 1px solid rgba(232,163,61,0.4); border-radius: 6px; padding: 2px 7px; font-size: 11px; font-weight: 700; }
  .poster-body { padding: 10px 12px; }
  .poster-title { font-size: 13.5px; font-weight: 700; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
  .poster-sub { font-size: 12px; color: var(--muted); margin-top: 3px; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
  .ep-row { display: flex; align-items: center; justify-content: space-between; gap: 12px; padding: 12px 16px; background: var(--bg-elev); border: 1px solid var(--border); border-radius: 10px; margin-bottom: 8px; cursor: pointer; }
  .ep-row:hover { border-color: var(--accent); background: var(--bg-card); }
  .season-pills { display: flex; gap: 8px; flex-wrap: wrap; margin: 14px 0 18px; }

  .stage-modal { position: fixed; inset: 0; background: rgba(10,8,6,0.96); z-index: 60; display: none; flex-direction: column; }
  .stage-modal.open { display: flex; }
  .stage-bar { display: flex; align-items: center; justify-content: space-between; gap: 12px; padding: 12px 20px; background: var(--bg-elev); border-bottom: 1px solid var(--border); flex-wrap: wrap; }
  .stage-video-wrap { flex: 1; display: flex; align-items: center; justify-content: center; min-height: 0; padding: 12px; }
  .stage-video-wrap video { width: 100%; height: 100%; max-height: calc(100vh - 76px); background: #000; border-radius: 8px; }
  .btn-del { background: rgba(21,18,15,0.88); color: #f29b97; border: 1px solid rgba(217,83,79,0.45); border-radius: 8px; padding: 7px 12px; font-size: 12.5px; font-weight: 600; cursor: pointer; }
  .btn-del:hover { background: rgba(217,83,79,0.22); border-color: #d9534f; }
  .poster-del { position: absolute; top: 8px; left: 8px; background: rgba(21,18,15,0.86); color: #f29b97; border: 1px solid rgba(217,83,79,0.45); border-radius: 6px; padding: 3px 7px; font-size: 11px; cursor: pointer; opacity: 0; transition: opacity .14s; }
  .poster-card:hover .poster-del { opacity: 1; }
  .del-overlay { position: fixed; inset: 0; background: rgba(0,0,0,0.75); z-index: 95; display: none; align-items: center; justify-content: center; padding: 16px; }
  .del-overlay.open { display: flex; }
  .del-card { background: var(--bg-card); border: 1px solid var(--border-strong); border-radius: 14px; max-width: 540px; width: 100%; padding: 20px 22px; box-shadow: 0 20px 48px rgba(0,0,0,0.65); }
  .del-list { max-height: 200px; overflow-y: auto; background: rgba(0,0,0,0.28); border: 1px solid var(--border); border-radius: 8px; padding: 8px 10px; margin: 12px 0; font-size: 12.5px; }
  .robos-embed .back-btn { display: none !important; }
</style>
<script>if (new URLSearchParams(location.search).get('embed') === '1') document.documentElement.classList.add('robos-embed');</script>
</head>
<body>
<header>
  <div class="hdr-left">
    <a class="back-btn" href="/">← Launch Page</a>
    <div class="title-block">
      <strong>🎬 RobOS Movie Player</strong>
      <small id="hdr-counts">Loading cinema catalog…</small>
    </div>
  </div>
  <input class="search" id="search-input" placeholder="Search movies, TV shows, episodes…"/>
  <button class="btn-ghost" id="btn-open-spk-vol" style="padding:7px 12px;font-size:13px;">🔊 Speaker Vol</button>
</header>
<nav class="tabs">
  <button class="tab active" data-tab="movies">Movies Theater</button>
  <button class="tab" data-tab="shows">TV Shows &amp; Seasons</button>
  <button class="tab" data-tab="continue">Continue Watching</button>
  <button class="tab" data-tab="education">Courses</button>
</nav>
<main id="main"></main>

<div class="stage-modal" id="stage-modal">
  <div class="stage-bar">
    <div>
      <strong id="st-title">Now Screening</strong>
      <span id="st-sub" style="margin-left:10px;font-size:12px;color:var(--muted);"></span>
    </div>
    <div style="display:flex;gap:8px;flex-wrap:wrap;">
      <button class="btn-ghost" id="btn-speed">1x Speed</button>
      <button class="btn-ghost" id="btn-pip">PiP</button>
      <button class="btn-ghost" id="btn-transcode">Switch Stream Mode</button>
      <button class="btn-del" id="btn-delete-stage">🗑 Delete File…</button>
      <button class="btn-gold" id="btn-close-stage">Close ✕</button>
    </div>
  </div>
  <div class="stage-video-wrap">
    <video id="video-el" controls playsinline crossorigin="anonymous">
      <track id="track-el" kind="subtitles" srclang="en" label="English" default />
    </video>
  </div>
</div>

<div class="del-overlay" id="del-modal">
  <div class="del-card">
    <h3 id="del-title" style="margin:0 0 8px;color:#f29b97;">Delete from Filesystem?</h3>
    <p style="margin:0;font-size:13.5px;color:var(--muted);line-height:1.45;">
      This will <strong style="color:var(--fg);">permanently delete</strong> the selected video file(s) from the RobOS Media Server filesystem and catalog. <strong style="color:var(--fg);">This action cannot be undone.</strong>
    </p>
    <div class="del-list" id="del-list"></div>
    <div id="del-err" style="display:none;color:#f29b97;font-size:12.5px;margin-bottom:10px;"></div>
    <div style="display:flex;justify-content:flex-end;gap:10px;">
      <button class="btn-ghost" id="del-cancel">Cancel</button>
      <button class="btn-gold" id="del-confirm" style="background:#c94440;color:#fff;margin-right:0;">Delete Permanently</button>
    </div>
  </div>
</div>

<script>
const esc = s => String(s ?? '').replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/"/g,'&quot;');
let state = { tab: 'movies', query: '', activeItem: null, usingTranscode: false, speedIdx: 1, pendingDelete: [], activeSlug: null, activeSeason: null };
const speeds = [0.75, 1, 1.25, 1.5, 2];
const video = document.getElementById('video-el');

function promptDeleteItems(items) {
  const list = (Array.isArray(items) ? items : [items]).filter(x => x && x.id);
  if (!list.length) return;
  state.pendingDelete = list;
  document.getElementById('del-title').textContent = 'Delete ' + (list.length === 1 ? 'File' : list.length + ' Files') + ' from Filesystem?';
  document.getElementById('del-list').innerHTML = list.slice(0, 25).map(it =>
    '<div style="padding:4px 0;border-bottom:1px solid rgba(255,255,255,0.05);">' +
    '<strong>' + esc(it.episodeCode ? (it.episodeCode + ' — ' + (it.episodeTitle || it.title)) : (it.title || 'Untitled')) + '</strong>' +
    '<div style="font-size:11px;color:var(--muted);word-break:break-all;"><code>' + esc(it.filePath || it.id) + '</code></div></div>'
  ).join('') + (list.length > 25 ? '<div style="padding-top:4px;color:var(--muted);">…and ' + (list.length - 25) + ' more file(s)</div>' : '');
  const errEl = document.getElementById('del-err');
  errEl.style.display = 'none';
  errEl.textContent = '';
  document.getElementById('del-modal').classList.add('open');
}

document.getElementById('del-cancel').onclick = () => {
  state.pendingDelete = [];
  document.getElementById('del-modal').classList.remove('open');
};

document.getElementById('del-confirm').onclick = async () => {
  if (!state.pendingDelete.length) return;
  const btn = document.getElementById('del-confirm');
  btn.disabled = true;
  btn.textContent = 'Deleting…';
  try {
    const ids = state.pendingDelete.map(x => x.id);
    const res = await fetch('/api/items/delete', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ ids }),
    }).then(r => r.json());
    if (!res.ok && (!res.deletedIds || !res.deletedIds.length)) {
      const msg = (res.failed && res.failed[0] && res.failed[0].error) || res.error || 'Failed to delete file(s)';
      const errEl = document.getElementById('del-err');
      errEl.textContent = msg;
      errEl.style.display = 'block';
    } else {
      const delSet = new Set(res.deletedIds || []);
      if (state.activeItem && delSet.has(state.activeItem.id)) {
        video.pause();
        video.removeAttribute('src');
        video.load();
        document.getElementById('stage-modal').classList.remove('open');
        state.activeItem = null;
      }
      state.pendingDelete = [];
      document.getElementById('del-modal').classList.remove('open');
      if (state.activeSlug) {
        await renderShowNavigator(state.activeSlug, state.activeSeason);
      } else {
        await boot();
      }
    }
  } catch (err) {
    const errEl = document.getElementById('del-err');
    errEl.textContent = err.message || String(err);
    errEl.style.display = 'block';
  } finally {
    btn.disabled = false;
    btn.textContent = 'Delete Permanently';
  }
};

async function boot() {
  const info = await fetch('/api/info').then(r => r.json());
  const c = info.counts || {};
  document.getElementById('hdr-counts').textContent =
    (c.movies || 0).toLocaleString() + ' Movies · ' + (c.shows || 0).toLocaleString() + ' TV Series (' + (c.episodes || 0).toLocaleString() + ' Episodes)';
  await render();

  const playId = new URLSearchParams(window.location.search).get('play');
  if (playId) {
    const r = await fetch('/api/items/' + encodeURIComponent(playId)).then(x => x.json()).catch(() => null);
    if (r?.item) openCinema(r.item);
  }
}

async function render() {
  const main = document.getElementById('main');
  const q = state.query.trim();
  if (q) {
    const res = await fetch('/api/catalog?type=movie,tv&q=' + encodeURIComponent(q) + '&limit=180').then(r => r.json());
    const items = res.items || [];
    main.innerHTML = '<h2>Results for “' + esc(q) + '” (' + items.length + ')</h2>' + renderPosterGrid(items);
    bindPosters(main, items);
    return;
  }

  if (state.tab === 'movies') {
    state.activeSlug = null;
    const res = await fetch('/api/catalog?type=movie&limit=300').then(r => r.json());
    const items = res.items || [];
    const feat = items[0];
    const hero = feat ? \`
      <div class="hero">
        <img src="\${esc(feat.artUrl)}" alt=""/>
        <div class="hero-meta">
          <div style="font-size:11.5px;font-weight:700;color:var(--accent);text-transform:uppercase;">Feature Film Spotlight</div>
          <h2>\${esc(feat.title)}\${feat.year ? ' (' + feat.year + ')' : ''}</h2>
          <p>\${esc(feat.overview || (feat.qualityBadge ? feat.qualityBadge + ' · Ready for instant theater playback.' : 'Stream directly from your RobOS Media Server.'))}</p>
          <button class="btn-gold" id="hero-watch">▶ Watch Movie</button>
          <button class="btn-del" id="hero-del">🗑 Delete File…</button>
        </div>
      </div>\` : '';
    main.innerHTML = hero + '<h2>All Movies (' + (res.total || items.length).toLocaleString() + ')</h2>' + renderPosterGrid(items);
    if (feat) {
      document.getElementById('hero-watch').onclick = () => openCinema(feat);
      document.getElementById('hero-del').onclick = () => promptDeleteItems([feat]);
    }
    bindPosters(main, items);
  } else if (state.tab === 'shows') {
    const res = await fetch('/api/shows').then(r => r.json());
    const shows = res.shows || [];
    main.innerHTML = '<h2>TV Series (' + shows.length.toLocaleString() + ')</h2><div class="poster-grid">' +
      shows.map(s => \`
        <div class="poster-card" data-slug="\${esc(s.slug)}">
          <img loading="lazy" src="\${esc(s.artUrl)}" alt=""/>
          <span class="badge-q">\${s.seasonCount} Seasons</span>
          <div class="poster-body">
            <div class="poster-title">\${esc(s.showName)}</div>
            <div class="poster-sub">\${s.episodeCount} Episodes</div>
          </div>
        </div>\`).join('') + '</div>';
    main.querySelectorAll('[data-slug]').forEach(c => c.onclick = () => renderShowNavigator(c.dataset.slug));
  } else if (state.tab === 'continue') {
    const res = await fetch('/api/continue?limit=40').then(r => r.json());
    const items = (res.items || []).filter(i => i.mediaType !== 'music' && i.mediaType !== 'book');
    main.innerHTML = '<h2>Continue Watching (' + items.length + ')</h2>' +
      (items.length ? renderPosterGrid(items) : '<p style="color:var(--muted);">Movies and episodes you start watching will appear here so you can resume right where you left off.</p>');
    bindPosters(main, items);
  } else if (state.tab === 'education') {
    const res = await fetch('/api/catalog?type=education&limit=240').then(r => r.json());
    const items = res.items || [];
    main.innerHTML = '<h2>Courses &amp; Video Lessons (' + items.length + ')</h2>' + renderPosterGrid(items);
    bindPosters(main, items);
  }
}

function renderPosterGrid(items) {
  if (!items.length) return '<p style="color:var(--muted);">No titles indexed yet.</p>';
  return '<div class="poster-grid">' + items.map((it, i) => \`
    <div class="poster-card" data-pi="\${i}">
      <img loading="lazy" src="\${esc(it.artUrl)}" alt=""/>
      <button class="poster-del" data-pdel="\${i}" title="Delete file from filesystem">🗑</button>
      \${it.qualityBadge ? '<span class="badge-q">' + esc(it.qualityBadge) + '</span>' : ''}
      <div class="poster-body">
        <div class="poster-title">\${esc(it.title)}</div>
        <div class="poster-sub">\${esc(it.episodeCode || it.year || it.genre || 'Feature')}</div>
      </div>
    </div>\`).join('') + '</div>';
}

function bindPosters(container, items) {
  container.querySelectorAll('[data-pi]').forEach(c => {
    c.onclick = () => openCinema(items[Number(c.dataset.pi)]);
  });
  container.querySelectorAll('[data-pdel]').forEach(b => {
    b.onclick = (e) => {
      e.stopPropagation();
      const target = items[Number(b.dataset.pdel)];
      promptDeleteItems([target?.item || target]);
    };
  });
}

async function renderShowNavigator(slug, activeSeason = null) {
  const show = await fetch('/api/shows/' + encodeURIComponent(slug)).then(r => r.json());
  if (!show.ok) { state.activeSlug = null; return render(); }
  const seasons = show.seasons || [];
  const chosenSeason = activeSeason != null ? activeSeason : (seasons[0]?.seasonNumber ?? 1);
  const seasonObj = seasons.find(s => s.seasonNumber === chosenSeason) || seasons[0] || { episodes: [] };
  state.activeSlug = slug;
  state.activeSeason = chosenSeason;

  const main = document.getElementById('main');
  main.innerHTML = \`
    <button class="btn-ghost" id="back-shows" style="margin-bottom:14px;">← All TV Series</button>
    <div class="hero">
      <img src="\${esc(show.artUrl || '')}" alt=""/>
      <div class="hero-meta">
        <div style="font-size:11.5px;font-weight:700;color:var(--accent);text-transform:uppercase;">Show &amp; Season Navigator</div>
        <h2>\${esc(show.showName)}</h2>
        <p>\${seasons.length} Season(s) · \${show.episodeCount} Episodes</p>
        <div class="season-pills">
          \${seasons.map(sn => '<button class="btn-ghost ' + (sn.seasonNumber === chosenSeason ? 'active' : '') + '" data-sn="' + sn.seasonNumber + '">Season ' + sn.seasonNumber + ' (' + sn.episodeCount + ')</button>').join('')}
        </div>
        \${(seasonObj.episodes || []).length ? '<button class="btn-del" id="del-season">🗑 Delete Season ' + chosenSeason + ' Files…</button>' : ''}
      </div>
    </div>
    <div id="ep-list">
      \${(seasonObj.episodes || []).map((ep, idx) => \`
        <div class="ep-row" data-ei="\${idx}">
          <div>
            <strong>\${esc(ep.episodeCode)} — \${esc(ep.episodeTitle || ep.title)}</strong>
            <div style="font-size:12px;color:var(--muted);margin-top:2px;">\${esc(ep.qualityBadge || '')}</div>
          </div>
          <div style="display:flex;gap:8px;">
            <button class="btn-gold">▶ Play</button>
            <button class="btn-del" data-edel="\${idx}" title="Delete episode file from server">🗑</button>
          </div>
        </div>\`).join('')}
    </div>\`;
  document.getElementById('back-shows').onclick = () => { state.activeSlug = null; render(); };
  const delSeasonBtn = document.getElementById('del-season');
  if (delSeasonBtn) delSeasonBtn.onclick = () => promptDeleteItems(seasonObj.episodes || []);
  main.querySelectorAll('[data-sn]').forEach(b => b.onclick = () => renderShowNavigator(slug, Number(b.dataset.sn)));
  main.querySelectorAll('[data-ei]').forEach(r => r.onclick = () => openCinema(seasonObj.episodes[Number(r.dataset.ei)]));
  main.querySelectorAll('[data-edel]').forEach(b => b.onclick = (e) => { e.stopPropagation(); promptDeleteItems([seasonObj.episodes[Number(b.dataset.edel)]]); });
}

function openCinema(item) {
  if (!item) return;
  state.activeItem = item;
  state.usingTranscode = Boolean(item.needsTranscode);
  document.getElementById('st-title').textContent = item.title;
  document.getElementById('st-sub').textContent = (item.qualityBadge || '') + (state.usingTranscode ? ' · FFmpeg Live MP4' : ' · Direct Play');
  document.getElementById('track-el').src = item.subtitlesUrl || '';
  video.src = state.usingTranscode && item.transcodeUrl ? item.transcodeUrl : item.directStreamUrl;
  if (item.positionSec > 10 && !item.completed) {
    video.currentTime = item.positionSec;
  }
  video.onerror = () => {
    if (!state.usingTranscode && item.transcodeUrl) {
      state.usingTranscode = true;
      document.getElementById('st-sub').textContent = (item.qualityBadge || '') + ' · Auto-Switched to FFmpeg Live MP4';
      video.src = item.transcodeUrl;
      video.play().catch(() => {});
    }
  };
  document.getElementById('stage-modal').classList.add('open');
  video.play().catch(() => {});
}

document.getElementById('btn-delete-stage').onclick = () => {
  if (state.activeItem) promptDeleteItems([state.activeItem]);
};

document.getElementById('btn-close-stage').onclick = () => {
  if (state.activeItem && video.currentTime > 3) {
    fetch('/api/progress', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ itemId: state.activeItem.id, positionSec: Math.floor(video.currentTime), durationSec: Math.floor(video.duration || 0) }),
    }).catch(() => {});
  }
  video.pause();
  video.removeAttribute('src');
  video.load();
  document.getElementById('stage-modal').classList.remove('open');
};

document.getElementById('btn-transcode').onclick = () => {
  const item = state.activeItem;
  if (!item || !item.transcodeUrl) return;
  state.usingTranscode = !state.usingTranscode;
  const pos = Math.floor(video.currentTime || 0);
  video.src = state.usingTranscode ? (item.transcodeUrl + (pos > 2 ? '?start=' + pos : '')) : item.directStreamUrl;
  document.getElementById('st-sub').textContent = (item.qualityBadge || '') + (state.usingTranscode ? ' · FFmpeg Live MP4' : ' · Direct Play');
  video.play().catch(() => {});
};

document.getElementById('btn-speed').onclick = (e) => {
  state.speedIdx = (state.speedIdx + 1) % speeds.length;
  video.playbackRate = speeds[state.speedIdx];
  e.currentTarget.textContent = speeds[state.speedIdx] + 'x Speed';
};

document.getElementById('btn-pip').onclick = () => {
  if (document.pictureInPictureElement) document.exitPictureInPicture().catch(() => {});
  else if (video.requestPictureInPicture) video.requestPictureInPicture().catch(() => {});
};

document.querySelectorAll('.tab').forEach(b => b.onclick = () => {
  document.querySelectorAll('.tab').forEach(x => x.classList.remove('active'));
  b.classList.add('active');
  state.tab = b.dataset.tab;
  state.query = '';
  document.getElementById('search-input').value = '';
  render();
});

let st = null;
document.getElementById('search-input').oninput = e => {
  clearTimeout(st);
  st = setTimeout(() => { state.query = e.target.value; render(); }, 220);
};

boot();
</script>
${SHARED_SPEAKER_MIXER_SNIPPET}
</body>
</html>`;
}

module.exports = {
  renderMediaLaunchPageHtml,
  renderAudioPlayerWebHtml,
  renderMoviePlayerWebHtml,
};
