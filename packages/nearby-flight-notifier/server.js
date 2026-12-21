#!/usr/bin/env node
'use strict';

/**
 * RobOS Nearby Flight Service (:19240)
 *
 * Always-on headless HTTP & polling daemon for RobOS Servers (e.g. 192.168.1.25).
 * Stays completely dormant until configured with a street address ("My Location")
 * and a Smart Speaker via the RobOS Nearby Flight Notifier client app.
 */

const http = require('node:http');
const os = require('node:os');
const {
  DEFAULT_SERVICE_PORT,
  NearbyFlightServiceEngine,
  geocodeAddress,
  lookupFlightRoutes,
  lookupAircraftMetadata,
  normalizeAdsbAircraft,
  isValidCoord,
} = require('./lib/flight-engine');
const { SmartSpeakerBridge } = require('./lib/speaker-bridge');

const PORT = Number(process.env.ROBOS_NEARBY_FLIGHT_PORT || DEFAULT_SERVICE_PORT);
const HOST = process.env.ROBOS_NEARBY_FLIGHT_HOST || '0.0.0.0';

function sendJson(res, statusCode, payload) {
  const body = JSON.stringify(payload, null, 2);
  res.writeHead(statusCode, {
    'Content-Type': 'application/json; charset=utf-8',
    'Content-Length': Buffer.byteLength(body),
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type',
    'Cache-Control': 'no-store',
  });
  res.end(body);
}

function readJsonBody(req, maxBytes = 1024 * 1024) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let total = 0;
    req.on('data', (chunk) => {
      total += chunk.length;
      if (total > maxBytes) {
        reject(new Error('Request body too large'));
        req.destroy();
        return;
      }
      chunks.push(chunk);
    });
    req.on('end', () => {
      const text = Buffer.concat(chunks).toString('utf8').trim();
      if (!text) return resolve({});
      try {
        resolve(JSON.parse(text));
      } catch {
        reject(new Error('Invalid JSON payload'));
      }
    });
    req.on('error', reject);
  });
}

function createServer(options = {}) {
  const speakerBridge = options.speakerBridge || new SmartSpeakerBridge({ configDir: options.configDir });
  const engine =
    options.engine ||
    new NearbyFlightServiceEngine({
      configDir: options.configDir,
      speakerBridge,
      fetchImpl: options.fetchImpl,
    });

  engine.start();

  const server = http.createServer(async (req, res) => {
    if (req.method === 'OPTIONS') {
      res.writeHead(204, {
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, OPTIONS',
        'Access-Control-Allow-Headers': 'Content-Type',
      });
      res.end();
      return;
    }

    const parsedUrl = new URL(req.url || '/', `http://${req.headers.host || '127.0.0.1'}`);
    const pathname = parsedUrl.pathname;

    try {
      if (req.method === 'GET' && pathname === '/') {
        const st = engine.getStatus();
        return sendJson(res, 200, {
          service: 'RobOS Nearby Flight Service',
          version: st.version,
          hostname: os.hostname(),
          port: PORT,
          state: st.state,
          configured: st.configured,
          enabled: st.enabled,
          endpoints: [
            'GET  /api/health',
            'GET  /api/status',
            'POST /api/geocode',
            'PUT  /api/config',
            'POST /api/config/reset',
            'POST /api/poll',
            'GET  /api/speakers',
            'POST /api/speakers/scan',
            'POST /api/speakers/test',
            'POST /api/history/clear',
          ],
        });
      }

      if (req.method === 'GET' && pathname === '/api/health') {
        const st = engine.getStatus();
        return sendJson(res, 200, {
          ok: true,
          service: 'robos-nearby-flight',
          hostname: os.hostname(),
          port: PORT,
          state: st.state,
          configured: st.configured,
          enabled: st.enabled,
          uptimeSec: st.uptimeSec,
          audibleCount: st.audibleCount,
          radarCount: st.radarCount,
        });
      }

      if (req.method === 'GET' && pathname === '/api/status') {
        return sendJson(res, 200, {
          ...engine.getStatus(),
          hostname: os.hostname(),
          speakers: speakerBridge.listSpeakers(),
          speakerBridgeError: speakerBridge.initError || null,
        });
      }

      if (req.method === 'POST' && pathname === '/api/geocode') {
        const body = await readJsonBody(req);
        const geo = await geocodeAddress(body.address || body.streetAddress || '', {
          fetchImpl: engine.fetchImpl,
          usageTracker: engine.usageTracker,
        });
        return sendJson(res, geo.ok ? 200 : 400, geo);
      }

      if (req.method === 'PUT' && pathname === '/api/config') {
        const body = await readJsonBody(req);
        const result = await engine.updateConfig(body);
        return sendJson(res, result.ok ? 200 : 400, {
          ...result,
          status: engine.getStatus(),
        });
      }

      if (req.method === 'POST' && pathname === '/api/config/reset') {
        const result = engine.resetConfig();
        return sendJson(res, 200, {
          ...result,
          status: engine.getStatus(),
        });
      }

      if (req.method === 'POST' && pathname === '/api/poll') {
        const body = await readJsonBody(req);
        const result = await engine.pollOnce({
          notify: body.notify !== false,
          force: body.force !== false,
        });
        return sendJson(res, result.ok || result.skipped ? 200 : 502, {
          ...result,
          status: engine.getStatus(),
        });
      }

      if (req.method === 'GET' && pathname === '/api/speakers') {
        return sendJson(res, 200, {
          ok: true,
          speakers: speakerBridge.listSpeakers(),
          error: speakerBridge.initError || null,
        });
      }

      if (req.method === 'POST' && pathname === '/api/speakers/scan') {
        const result = await speakerBridge.scanSpeakers();
        return sendJson(res, result.ok ? 200 : 500, result);
      }

      if (req.method === 'POST' && pathname === '/api/speakers/test') {
        const body = await readJsonBody(req);
        const target = body.target || engine.config.speaker.target;
        if (!target) {
          return sendJson(res, 400, { ok: false, error: 'Please select a smart speaker first.' });
        }
        const message =
          String(body.message || '').trim() ||
          'RobOS Nearby Flight Notifier test announcement. Your smart speaker is connected and ready for overhead flight alerts.';
        const delivery = await speakerBridge.announce(target, message, {
          voice: body.voice || engine.config.speaker.voice,
          engine: body.engine || engine.config.speaker.engine,
          prependChime: body.prependChime !== undefined ? Boolean(body.prependChime) : engine.config.speaker.prependChime,
          volume: body.volume !== undefined ? body.volume : engine.config.speaker.volume,
          isEmergency: Boolean(body.isEmergency),
          title: body.isEmergency ? 'EMERGENCY FLIGHT ALERT' : 'RobOS Flight Notifier Test',
        });
        return sendJson(res, delivery.ok ? 200 : 502, {
          ...delivery,
          target,
          message,
        });
      }

      if (req.method === 'POST' && pathname === '/api/history/clear') {
        const body = await readJsonBody(req);
        engine.clearHistory(Boolean(body.resetCooldowns));
        return sendJson(res, 200, { ok: true, status: engine.getStatus() });
      }

      if (req.method === 'POST' && pathname === '/api/flight/enrich') {
        const body = await readJsonBody(req);
        const hex = String(body.hex || '').trim().toLowerCase();
        const callsign = String(body.callsign || '').trim().toUpperCase();
        const lat = Number(body.lat);
        const lon = Number(body.lon);
        const homeLat = engine.config.location?.lat;
        const homeLon = engine.config.location?.lon;

        let liveAircraft = null;
        if (hex && /^[0-9a-f]{6}$/.test(hex) && isValidCoord(homeLat, homeLon)) {
          try {
            const ctrl = new AbortController();
            const t = setTimeout(() => ctrl.abort(), 5000);
            const r = await engine.fetchImpl(`https://api.adsb.lol/v2/hex/${hex}`, {
              signal: ctrl.signal,
              headers: { Accept: 'application/json', 'User-Agent': 'RobOS-NearbyFlightNotifier/1.0' },
            });
            clearTimeout(t);
            if (r.ok) {
              const j = await r.json();
              const rawAc = Array.isArray(j?.ac) && j.ac[0] ? j.ac[0] : null;
              if (rawAc) {
                liveAircraft = normalizeAdsbAircraft(rawAc, homeLat, homeLon);
              }
            }
          } catch {}
        }

        const routeTarget = liveAircraft || {
          callsign,
          isCommercial: /^[A-Z]{3}\d+[A-Z]?$/.test(callsign),
          lat: isValidCoord(lat, lon) ? lat : homeLat,
          lon: isValidCoord(lat, lon) ? lon : homeLon,
          route: null,
        };

        if ((routeTarget.callsign || routeTarget.hex) && isValidCoord(routeTarget.lat, routeTarget.lon)) {
          await lookupFlightRoutes([routeTarget], {
            fetchImpl: engine.fetchImpl,
            usageTracker: engine.usageTracker,
            routeCache: engine.routeCache,
            airportCache: engine.airportCache,
            homeLat: isValidCoord(homeLat, homeLon) ? homeLat : routeTarget.lat,
            homeLon: isValidCoord(homeLat, homeLon) ? homeLon : routeTarget.lon,
            radiusMiles: engine.config.detection?.radarRadiusMiles || 20,
          });
        }

        const aircraftMeta = hex
          ? await lookupAircraftMetadata(hex, {
              fetchImpl: engine.fetchImpl,
              usageTracker: engine.usageTracker,
              aircraftCache: engine.aircraftCache,
            })
          : null;

        return sendJson(res, 200, {
          ok: true,
          liveAircraft,
          route: routeTarget.route || null,
          aircraftMeta,
        });
      }

      return sendJson(res, 404, { ok: false, error: `Not found: ${req.method} ${pathname}` });
    } catch (err) {
      console.error('[NearbyFlight:Server] Request error:', err);
      return sendJson(res, 500, { ok: false, error: err.message || 'Internal server error' });
    }
  });

  return { server, engine, speakerBridge };
}

if (require.main === module) {
  const { server, engine } = createServer();
  server.listen(PORT, HOST, () => {
    const st = engine.getStatus();
    console.log(
      `[RobOS Nearby Flight Service] Listening on http://${HOST}:${PORT} (state=${st.state}, configured=${st.configured})`
    );
  });

  const shutdown = () => {
    engine.stop();
    server.close(() => process.exit(0));
  };
  process.on('SIGINT', shutdown);
  process.on('SIGTERM', shutdown);
}

module.exports = { createServer };
