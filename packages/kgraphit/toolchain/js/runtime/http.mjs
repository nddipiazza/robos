// One description of the HTTP binding, used from both ends: the server decodes with it and the web client encodes with it.
import { Trap } from './kernel.mjs';

const plain = t => (t.t === 'option' ? t.of : t);

/** Operation + input -> request */
export function encode(route, input) {
  const query = new URLSearchParams(), body = {};
  let url = route.path, hasBody = false;
  for (const p of route.params) {
    const v = input[p.name];
    if (p.in === 'path') url = url.replace(`{${p.name}}`, encodeURIComponent(v));
    else if (v === undefined || v === null) continue;
    else if (p.in === 'query') query.set(p.name, String(v));
    else if (p.in === 'whole') { Object.assign(body, v); hasBody = true; } else { body[p.name] = v; hasBody = true; }
  }
  return { method: route.method, url: url + (query.size ? `?${query}` : ''), body: hasBody || route.params.some(p => ['body', 'whole'].includes(p.in)) ? body : undefined };
}

const text = (type, raw) => {
  const t = plain(type).t;
  if (t === 'int' || t === 'float') return raw.trim() === '' ? NaN : Number(raw);
  return t === 'bool' ? (raw === 'true' ? true : raw === 'false' ? false : raw) : raw;
};
const segments = path => path.split('/').filter(Boolean);
export function matchPath(pattern, path) {
  const a = segments(pattern), b = segments(path), params = {};
  if (a.length !== b.length) return null;
  for (let i = 0; i < a.length; i++) {
    if (a[i].startsWith('{')) { try { params[a[i].slice(1, -1)] = decodeURIComponent(b[i]); } catch { return null; } } else if (a[i] !== b[i]) return null;
  }
  return params;
}
/** Literal segments win over {placeholders}: /pets/new is not a pet called "new". */
export const bySpecificity = (a, b) => (a.path.match(/\{/g) || []).length - (b.path.match(/\{/g) || []).length;

/** @returns async ({method, url, body}) -> {status, json} */
export function createHandler({ call, routes, errors }) {
  const sorted = [...routes].sort(bySpecificity);
  return async ({ method, url, body }) => {
    const { pathname, searchParams } = new URL(url, 'http://contract');
    const hits = sorted.map(r => [r, matchPath(r.path, pathname)]).filter(([, p]) => p);
    if (!hits.length) return { status: 404, json: { error: 'no-such-route', message: `Nothing is bound to ${pathname}` } };
    const hit = hits.find(([r]) => r.method === method);
    if (!hit) return { status: 405, json: { error: 'method-not-allowed', message: `Use ${hits.map(([r]) => r.method).join(' or ')}` } };
    const [route, path] = hit, input = {};
    const known = new Set(route.params.filter(p => p.in === 'body').map(p => p.name));
    for (const p of route.params) {
      if (p.in === 'path') input[p.name] = text(p.type, path[p.name]);
      else if (p.in === 'query') { if (searchParams.has(p.name)) input[p.name] = text(p.type, searchParams.get(p.name)); }
      else if (p.in === 'whole') input[p.name] = body ?? {};
    }
    if (known.size && body && typeof body === 'object') Object.assign(input, Object.fromEntries(Object.entries(body).filter(([k]) => !Object.hasOwn(input, k))));
    try {
      const result = call(route.operation, input);
      return result === undefined || result === null ? { status: 204, json: null } : { status: route.status, json: result };
    } catch (e) {
      if (!(e instanceof Trap)) throw e;
      if (e.code === 'invalid') return { status: 422, json: { error: 'invalid', message: 'Some values are not allowed', details: e.details, clause: e.clause } };
      const status = e.code === 'denied' ? 500 : errors[e.code] || 400;
      return { status, json: { error: e.code, message: e.code.replaceAll('-', ' '), clause: e.clause } };
    }
  };
}
