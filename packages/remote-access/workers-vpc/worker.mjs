export function shoppingRelay(publicHost) {
  return async function fetch(request, env) {
    const url = new URL(request.url);
    if (url.hostname !== publicHost || url.protocol !== 'https:') {
      return new Response('Not found.', { status: 404 });
    }
    const origin = new URL('http://127.0.0.1:19408');
    origin.pathname = url.pathname;
    origin.search = url.search;
    const headers = new Headers(request.headers);
    headers.set('X-RobOS-Public-Host', publicHost);
    try {
      return await env.ROBOS_GATEWAY.fetch(origin.href, {
        method: request.method, headers, body: request.body || undefined, redirect: 'manual',
      });
    } catch (error) {
      const code = error.message?.match(/ProxyError:\s*([a-z_]+)/)?.[1];
      if (code) console.error('Shopping gateway unavailable', code);
      return new Response('RobOS Remote Access is temporarily unavailable.', {
        status: 502, headers: { 'Cache-Control': 'no-store' },
      });
    }
  };
}

export default {
  fetch(request, env) {
    return shoppingRelay(env.ROBOS_PUBLIC_HOST)(request, env);
  },
};
