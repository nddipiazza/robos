// Runs one skill inside the sandbox, with everything that could make an answer depend on time, chance or the machine removed.
import fs from 'node:fs';
const calls = JSON.parse(fs.readFileSync(new URL('calls.json', import.meta.url), 'utf8'));
const print = s => process.stdout.write(s);
const no = what => () => { throw new Error(`a skill may not use ${what}`); };
for (const n of ['fetch', 'setTimeout', 'setInterval', 'setImmediate', 'queueMicrotask', 'WebSocket', 'EventSource']) Object.defineProperty(globalThis, n, { value: no(n) });
Math.random = no('Math.random'); Date.now = no('Date.now');
const RealDate = Date;
globalThis.Date = new Proxy(RealDate, { construct: (D, args) => (args.length ? new D(...args) : no('the current time')()), apply: no('the current time') });
const skill = await import('./skill.mjs');
const results = calls.map(({ fn, args }) => {
  try { const run = () => JSON.stringify(skill[fn](...structuredClone(args))); const a = run(); return { value: a === undefined ? undefined : JSON.parse(a), steady: a === run() }; } catch (e) { return { error: e.message }; }
});
print(JSON.stringify({ exports: Object.keys(skill), results }));
