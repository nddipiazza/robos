// Step 3 of the film: draw every frame, then encode.
//   node render.mjs <folder from capture.mjs>      (tools.mjs has to have run too: its build graph is in the film)
//   node render.mjs <folder from capture.mjs> [--still 3,12.5]   (stills only, to check a moment)
// Needs ffmpeg, and playwright-core with Chrome.
import { createRequire } from 'node:module';
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import http from 'node:http';
import path from 'node:path';

const { chromium } = createRequire(import.meta.url)('playwright-core');
const dir = path.resolve(process.argv[2]), stills = process.argv[3] === '--still' ? process.argv[4].split(',').map(Number) : null, FPS = 30, WORKERS = 6;
const header = path.join(import.meta.dirname, '../../../../site/assets/kgraphit/kgraphit-header.jpg');
const server = http.createServer((req, res) => {
  const f = path.basename(req.url), file = f === 'stage.html' ? path.join(import.meta.dirname, f) : f === 'header.jpg' ? header : f === 'tools.json' ? path.join(import.meta.dirname, '../../../../site/_data/kgraphit_tools.json') : path.join(dir, f);
  if (!fs.existsSync(file)) { res.writeHead(404); return res.end(); }
  res.writeHead(200, { 'Content-Type': { '.html': 'text/html', '.json': 'application/json', '.png': 'image/png', '.jpg': 'image/jpeg' }[path.extname(file)] }); fs.createReadStream(file).pipe(res);
});
await new Promise(r => server.listen(0, '127.0.0.1', r));
const browser = await chromium.launch({ channel: 'chrome' });
const open = async () => {
  const p = await browser.newPage({ viewport: { width: 1920, height: 1080 } });
  p.on('pageerror', e => { console.error(e); process.exit(1); });
  await p.goto(`http://127.0.0.1:${server.address().port}/stage.html`); await p.waitForFunction('window.ready'); return p;
};
const run = args => new Promise((r, x) => spawn('ffmpeg', ['-v', 'error', '-y', ...args], { stdio: 'inherit' }).on('exit', c => (c ? x(new Error(`ffmpeg ${c}`)) : r())));
if (stills) {
  const p = await open();
  for (const t of stills) { await p.evaluate(x => window.seek(x), t); await p.screenshot({ path: path.join(dir, `still-${t}.jpg`), quality: 92, type: 'jpeg' }); }
} else {
  const frames = path.join(dir, 'frames'); fs.rmSync(frames, { recursive: true, force: true }); fs.mkdirSync(frames);
  let next = 0, total = Infinity;
  await Promise.all(Array.from({ length: WORKERS }, async () => {
    const p = await open(); total = Math.round(await p.evaluate(() => window.LENGTH) * FPS);
    while (next < total) { const i = next++; await p.evaluate(x => window.seek(x), i / FPS); await p.screenshot({ path: path.join(frames, `${String(i).padStart(5, '0')}.jpg`), quality: 96, type: 'jpeg' }); }
  }));
  console.log(`${total} frames`);
  const to = path.join(import.meta.dirname, '../../../../site/assets/kgraphit/film'), input = ['-framerate', String(FPS), '-i', path.join(frames, '%05d.jpg')];
  fs.mkdirSync(to, { recursive: true });
  const web = ['-pix_fmt', 'yuv420p', '-movflags', '+faststart', '-an'];
  // The whole film, and the scenes that stand on their own elsewhere on the page. The app only needs its picture: the page has the real thing.
  await run([...input, '-vf', 'scale=1600:-2', '-c:v', 'libx264', '-preset', 'slow', '-crf', '23', ...web, path.join(to, 'film.mp4')]);
  await Promise.all(Object.entries({ form: [7.4, 14.1], remote: [20.3, 28.5], proof: [28.6, 35.3], app: [35.5, 48.5], merge: [48.6, 58.5], forge: [58.7, 64.5] }).map(async ([name, [a, b]]) => {
    const cut = `trim=${a}:${b},setpts=PTS-STARTPTS,scale=1280:-2`;
    if (name !== 'app') await run([...input, '-vf', cut, '-c:v', 'libx264', '-preset', 'slow', '-crf', '25', ...web, path.join(to, `${name}.mp4`)]);
    await run(['-i', path.join(frames, `${String(Math.round((b - 1) * FPS)).padStart(5, '0')}.jpg`), '-vf', 'scale=1280:-2', '-q:v', '4', path.join(to, `${name}.jpg`)]);
  }));
  await run(['-i', path.join(frames, '00000.jpg'), '-vf', 'scale=1600:-2', '-q:v', '4', path.join(to, 'film.jpg')]);
}
await browser.close(); server.close();
