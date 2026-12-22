'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const {
  ApiUsageTracker,
  haversineMiles,
  bearingToCompass,
  parseCallsign,
  estimateAircraftCapacity,
  normalizeAdsbAircraft,
  evaluateAircraftAudibility,
  abbreviateSpokenAircraftModel,
  formatAnnouncement,
  isWithinQuietHours,
  detectEmergencyStatus,
  isRouteGeographicallyPlausible,
  geocodeAddress,
  fetchNearbyFlights,
  NearbyFlightServiceEngine,
} = require('./flight-engine');
const { createServer } = require('../server');

function makeTempConfigDir() {
  return fs.mkdtempSync(path.join(os.tmpdir(), 'robos-nearby-flight-test-'));
}

test('haversineMiles and compass direction calculate accurately', () => {
  // ~1 degree of latitude is ~69.09 miles north
  const dist = haversineMiles(41.0, -87.0, 42.0, -87.0);
  assert.ok(dist > 68.5 && dist < 69.5, `expected ~69.1 miles, got ${dist}`);
  assert.equal(bearingToCompass(0).full, 'north');
  assert.equal(bearingToCompass(45).short, 'NE');
  assert.equal(bearingToCompass(225).full, 'southwest');
});

test('parseCallsign identifies commercial airlines vs general aviation', () => {
  const ual = parseCallsign('UAL1422 ');
  assert.equal(ual.isCommercial, true);
  assert.equal(ual.airlineName, 'United Airlines');
  assert.equal(ual.flightNumber, '1422');

  const ga = parseCallsign('N6896H');
  assert.equal(ga.isCommercial, false);
  assert.equal(ga.callsign, 'N6896H');
});

test('evaluateAircraftAudibility enforces ground, altitude, distance, and commercial filters', () => {
  const base = {
    onGround: false,
    altitudeFeet: 4500,
    distanceMiles: 1.4,
    isCommercial: true,
  };
  const rules = {
    maxDistanceMiles: 3.0,
    maxAltitudeFeet: 12000,
    minAltitudeFeet: 300,
    commercialOnly: false,
  };

  assert.equal(evaluateAircraftAudibility(base, rules).audible, true);
  assert.equal(evaluateAircraftAudibility({ ...base, onGround: true }, rules).reason, 'on_ground');
  assert.equal(evaluateAircraftAudibility({ ...base, altitudeFeet: 150 }, rules).reason, 'below_min_altitude');
  assert.equal(evaluateAircraftAudibility({ ...base, altitudeFeet: 32000 }, rules).reason, 'above_max_altitude');
  assert.equal(evaluateAircraftAudibility({ ...base, distanceMiles: 6.5 }, rules).reason, 'outside_distance');
  assert.equal(
    evaluateAircraftAudibility({ ...base, isCommercial: false }, { ...rules, commercialOnly: true }).reason,
    'non_commercial'
  );
});

test('formatAnnouncement produces natural spoken alerts with travelling from/to phrasing', () => {
  const ac = {
    callsign: 'UAL1108',
    airlineName: 'United Airlines',
    flightNumber: '1108',
    aircraftModel: 'Boeing 737',
    distanceMiles: 0.9,
    compassFull: 'northeast',
    altitudeFeet: 5425,
    route: { originName: 'New York', destinationName: 'Tampa' },
  };

  const detailed = formatAnnouncement(ac, 'detailed');
  assert.equal(
    detailed,
    'Flight overhead — United Airlines Flight 1108, Boeing 737, travelling from New York to Tampa.'
  );

  const concise = formatAnnouncement(ac, 'concise');
  assert.equal(
    concise,
    'Flight overhead — United Airlines Flight 1108, travelling from New York to Tampa.'
  );

  // Without route, falls back cleanly to distance and altitude
  const noRoute = formatAnnouncement({ ...ac, route: null }, 'detailed');
  assert.equal(
    noRoute,
    'Flight overhead — United Airlines Flight 1108, Boeing 737, passing 0.9 miles northeast at 5400 feet.'
  );
});

test('abbreviateSpokenAircraftModel abbreviates models with more than one slash or dash for speech', () => {
  assert.equal(abbreviateSpokenAircraftModel('PIPER PA-28-140/150/160/180'), 'PIPER PA-28');
  assert.equal(abbreviateSpokenAircraftModel('EMBRAER ERJ-170-200LR'), 'EMBRAER ERJ-170');
  assert.equal(abbreviateSpokenAircraftModel('DE HAVILLAND DHC-8-402Q'), 'DE HAVILLAND DHC-8');
  assert.equal(abbreviateSpokenAircraftModel('BOMBARDIER CL-600-2B19'), 'BOMBARDIER CL-600');
  assert.equal(abbreviateSpokenAircraftModel('CESSNA 172N/P/R/S'), 'CESSNA 172N');
  assert.equal(abbreviateSpokenAircraftModel('Cessna 172 / 182 / 206'), 'Cessna 172');
  assert.equal(abbreviateSpokenAircraftModel('BEECH 35-C33/E33/F33 Bonanza'), 'BEECH 35-C33 Bonanza');
  assert.equal(abbreviateSpokenAircraftModel('Boeing 737-700/800'), 'Boeing 737-700');

  // Models with 0 or 1 slash/dash are preserved unchanged
  assert.equal(abbreviateSpokenAircraftModel('Boeing 737'), 'Boeing 737');
  assert.equal(abbreviateSpokenAircraftModel('Bombardier CRJ-700'), 'Bombardier CRJ-700');
  assert.equal(abbreviateSpokenAircraftModel('Pilatus PC-12'), 'Pilatus PC-12');
  assert.equal(abbreviateSpokenAircraftModel('HAWKER BEECHCRAFT Hawker 750/850'), 'HAWKER BEECHCRAFT Hawker 750/850');

  // Used when voicing notifications while keeping raw model untouched on the flight object
  const piperMsg = formatAnnouncement({
    callsign: 'N94DL',
    aircraftModel: 'PIPER PA-28-140/150/160/180',
    distanceMiles: 1.2,
    compassFull: 'north',
    altitudeFeet: 2550,
    route: { originName: 'Wittman', destinationName: 'Madison' },
  });
  assert.equal(
    piperMsg,
    'Flight overhead — Flight N94DL, PIPER PA-28, travelling from Wittman to Madison.'
  );
});

test('isWithinQuietHours handles overnight windows spanning midnight', () => {
  const qh = { enabled: true, start: '22:00', end: '07:00' };
  assert.equal(isWithinQuietHours(qh, new Date('2026-12-21T23:30:00')), true);
  assert.equal(isWithinQuietHours(qh, new Date('2026-12-21T06:15:00')), true);
  assert.equal(isWithinQuietHours(qh, new Date('2026-12-21T14:00:00')), false);
  assert.equal(isWithinQuietHours({ ...qh, enabled: false }, new Date('2026-12-21T23:30:00')), false);
});

test('geocodeAddress uses Nominatim and falls back to US Census Geocoder', async () => {
  const mockFetch = async (url) => {
    if (url.includes('nominatim')) {
      return { ok: false, status: 503 };
    }
    return {
      ok: true,
      status: 200,
      json: async () => ({
        result: {
          addressMatches: [
            {
              matchedAddress: '1600 PENNSYLVANIA AVE NW, WASHINGTON, DC, 20500',
              coordinates: { x: -77.0365, y: 38.8977 },
            },
          ],
        },
      }),
    };
  };

  const res = await geocodeAddress('1600 Pennsylvania Ave NW, Washington, DC', { fetchImpl: mockFetch });
  assert.equal(res.ok, true);
  assert.equal(res.provider, 'us-census');
  assert.equal(res.lat, 38.8977);
  assert.equal(res.lon, -77.0365);
});

test('fetchNearbyFlights falls back from adsb.lol to OpenSky when primary fails', async () => {
  const mockFetch = async (url) => {
    if (url.includes('adsb.lol') || url.includes('adsb.fi')) {
      return { ok: false, status: 502 };
    }
    return {
      ok: true,
      status: 200,
      json: async () => ({
        states: [
          ['a1b2c3', 'UAL999  ', 'United States', 0, 0, -87.905, 41.975, 1800, false, 110, 90, 0, null, 1850, '1200'],
        ],
      }),
    };
  };

  const res = await fetchNearbyFlights(41.9742, -87.9073, 10, { fetchImpl: mockFetch });
  assert.equal(res.ok, true);
  assert.equal(res.provider, 'opensky');
  assert.equal(res.aircraft.length, 1);
  assert.equal(res.aircraft[0].callsign, 'UAL999');
  assert.equal(res.aircraft[0].airlineName, 'United Airlines');
});

test('NearbyFlightServiceEngine stays idle when unconfigured and announces once configured', async () => {
  const configDir = makeTempConfigDir();
  let fetchCalls = 0;
  const announcements = [];

  const mockFetch = async (url) => {
    fetchCalls += 1;
    if (url.includes('nominatim')) {
      return {
        ok: true,
        status: 200,
        json: async () => [
          { display_name: '100 Main St, Chicago, IL', lat: '41.9742', lon: '-87.9073', type: 'house' },
        ],
      };
    }
    if (url.includes('adsb.fi') || url.includes('/v2/point/')) {
      return {
        ok: true,
        status: 200,
        json: async () => ({
          ac: [
            {
              hex: 'a01234',
              flight: 'AAL202  ',
              t: 'B738',
              alt_baro: 4200,
              gs: 220,
              track: 180,
              lat: 41.981,
              lon: -87.9073,
            },
            {
              hex: 'b99999',
              flight: 'DAL888  ',
              t: 'A320',
              alt_baro: 35000, // too high to be heard
              gs: 450,
              track: 90,
              lat: 41.975,
              lon: -87.908,
            },
          ],
        }),
      };
    }
    if (url.includes('data-cloud.flightradar24.com')) {
      return {
        ok: true,
        status: 200,
        json: async () => ({
          full_count: 1,
          version: 4,
          abc123: ['A01234', 41.981, -87.9073, 180, 4200, 220, '', 'T-KORD', 'B738', 'N123AA', 1700000000, 'DFW', 'ORD', 'AA202', 0, -500, 'AAL202', 0, 'AAL'],
        }),
      };
    }
    if (url.includes('api.adsbdb.com/v0/callsign/AAL202')) {
      return {
        ok: true,
        status: 200,
        json: async () => ({
          response: {
            flightroute: {
              callsign: 'AAL202',
              airline: { name: 'American Airlines' },
              origin: { iata_code: 'DFW', icao_code: 'KDFW', latitude: 32.8968, longitude: -97.038, municipality: 'Dallas', name: 'Dallas/Fort Worth International Airport' },
              destination: { iata_code: 'ORD', icao_code: 'KORD', latitude: 41.9786, longitude: -87.9047, municipality: 'Chicago', name: "Chicago O'Hare International Airport" },
            },
          },
        }),
      };
    }
    return { ok: false, status: 404 };
  };

  const mockSpeakerBridge = {
    listSpeakers: () => [{ ip: '192.168.1.10', name: 'Kitchen speaker', online: true }],
    announce: async (target, text, opts) => {
      announcements.push({ target, text, opts });
      return { ok: true, results: [{ ip: target, ok: true }] };
    },
  };

  const engine = new NearbyFlightServiceEngine({
    configDir,
    fetchImpl: mockFetch,
    speakerBridge: mockSpeakerBridge,
  });

  // 1. Fresh install MUST be unconfigured and do nothing
  assert.equal(engine.getServiceState(), 'unconfigured');
  assert.equal(engine.isActive(), false);
  const idleRes = await engine.pollOnce();
  assert.equal(idleRes.skipped, true);
  assert.equal(idleRes.reason, 'unconfigured');
  assert.equal(fetchCalls, 0);
  assert.equal(announcements.length, 0);

  // 2. Configure street address + smart speaker
  const cfgRes = await engine.updateConfig({
    location: { streetAddress: '100 Main St, Chicago, IL' },
    speaker: { target: '192.168.1.10', targetName: 'Kitchen speaker' },
    runImmediatePoll: false,
  });
  assert.equal(cfgRes.ok, true);
  assert.equal(cfgRes.config.configured, true);
  assert.equal(cfgRes.config.enabled, true);
  assert.equal(cfgRes.config.location.lat, 41.9742);
  assert.equal(engine.getServiceState(), 'monitoring');

  // 3. First poll announces only the audible low-altitude flight (AAL202), not the 35,000 ft flight
  const poll1 = await engine.pollOnce();
  assert.equal(poll1.ok, true);
  assert.equal(poll1.audibleCount, 1);
  assert.equal(poll1.notified.length, 1);
  assert.equal(announcements.length, 1);
  assert.equal(announcements[0].target, '192.168.1.10');
  assert.equal(
    announcements[0].text,
    "Flight overhead — American Airlines Flight 202, Boeing 737, travelling from Dallas to Chicago O'Hare."
  );

  // 4. Immediate second poll skips AAL202 due to cooldown
  const poll2 = await engine.pollOnce();
  assert.equal(poll2.ok, true);
  assert.equal(poll2.notified.length, 0);
  assert.equal(announcements.length, 1);

  // 5. Reset returns cleanly to unconfigured
  assert.ok(poll1.notified[0].flightDetails, 'history entry should preserve full flightDetails snapshot');
  assert.equal(poll1.notified[0].flightDetails.typeCode, 'B738');
  assert.match(poll1.notified[0].typicalCapacity.label, /162–189 seats/);

  engine.resetConfig();
  assert.equal(engine.getServiceState(), 'unconfigured');
  assert.equal(engine.config.configured, false);
  fs.rmSync(configDir, { recursive: true, force: true });
});

test('detectEmergencyStatus and loud emergency announcements bypass quiet hours and boost volume', async () => {
  assert.equal(detectEmergencyStatus('7700', 'none').isEmergency, true);
  assert.match(detectEmergencyStatus('7700', 'none').spokenEmergency, /squawk 7700/i);
  assert.equal(detectEmergencyStatus('7600', '').isEmergency, true);
  assert.match(detectEmergencyStatus('7600', '').spokenEmergency, /radio failure/i);
  assert.equal(detectEmergencyStatus('7500', '').isEmergency, true);
  assert.equal(detectEmergencyStatus('1200', 'minfuel').isEmergency, true);
  assert.equal(detectEmergencyStatus('1200', 'lifeguard').isEmergency, true);
  assert.equal(detectEmergencyStatus('1200', 'none').isEmergency, false);

  const msg = formatAnnouncement({
    callsign: 'UAL1108',
    airlineName: 'United Airlines',
    flightNumber: '1108',
    aircraftModel: 'Boeing 737',
    distanceMiles: 1.4,
    compassFull: 'north',
    altitudeFeet: 2900,
    squawk: '7700',
    emergency: 'general',
    isEmergency: true,
    spokenEmergency: 'General emergency, squawk 7700',
    route: { originName: 'Denver', destinationName: 'Madison' },
  });
  assert.match(msg, /^EMERGENCY ALERT! EMERGENCY ALERT! General emergency, squawk 7700!/);
  assert.match(msg, /United Airlines Flight 1108/);
  assert.match(msg, /travelling from Denver to Madison/);
  assert.match(msg, /1\.4 miles north at 2900 feet!/);

  // Verify engine announces emergency loudly (volume >= 95, isEmergency: true) even during quiet hours
  const configDir = makeTempConfigDir();
  const calls = [];
  const mockFetch = async (url) => {
    if (url.includes('adsb.fi') || url.includes('/v2/point/')) {
      return {
        ok: true,
        status: 200,
        json: async () => ({
          ac: [
            {
              hex: 'e7700a',
              flight: 'UAL1108 ',
              t: 'B738',
              alt_baro: 3100,
              gs: 180,
              track: 180,
              squawk: '7700',
              emergency: 'general',
              lat: 43.15,
              lon: -89.34,
            },
          ],
        }),
      };
    }
    return { ok: false, status: 404 };
  };
  const mockSpeaker = {
    listSpeakers: () => [{ ip: '192.168.1.10', name: 'Kitchen speaker', online: true }],
    announce: async (target, text, opts) => {
      calls.push({ target, text, opts });
      return { ok: true, results: [{ ip: target, ok: true }] };
    },
  };
  const engine = new NearbyFlightServiceEngine({
    configDir,
    fetchImpl: mockFetch,
    speakerBridge: mockSpeaker,
    nowFn: () => new Date('2026-12-21T23:30:00'), // inside quiet hours 22:00-07:00
  });
  await engine.updateConfig({
    location: { streetAddress: '100 Main St, Madison, WI', lat: 43.14, lon: -89.34 },
    speaker: { target: '192.168.1.10', targetName: 'Kitchen speaker', volume: 50, prependChime: false },
    quietHours: { enabled: true, start: '22:00', end: '07:00' },
    runImmediatePoll: false,
  });
  const res = await engine.pollOnce();
  assert.equal(res.ok, true);
  assert.equal(calls.length, 1);
  assert.equal(calls[0].opts.isEmergency, true);
  assert.equal(calls[0].opts.volume, 95);
  assert.equal(calls[0].opts.prependChime, true);
  assert.match(calls[0].text, /EMERGENCY ALERT! EMERGENCY ALERT!/);
  fs.rmSync(configDir, { recursive: true, force: true });
});

test('ApiUsageTracker tracks daily calls, enforces rate-limit buffers, and adaptive polling adjusts cadence', async () => {
  const configDir = makeTempConfigDir();
  const tracker = new ApiUsageTracker({ configDir });

  // Normal calls counted
  tracker.recordCall('adsb.fi', { ok: true, status: 200 });
  tracker.recordCall('adsb.fi', { ok: true, status: 200 });
  assert.equal(tracker.getSnapshot().totalCallsToday, 2);
  assert.equal(tracker.getSnapshot().providers['adsb.fi'].callsToday, 2);
  assert.equal(tracker.canCall('adsb.fi').allowed, true);

  // adsb.lol rate-limit remaining <= 15 triggers safety skip before hitting 0
  tracker.recordCall('adsb.lol', { ok: true, status: 200, rateLimitLimit: 500, rateLimitRemaining: 12, rateLimitResetSec: 3600 });
  assert.equal(tracker.canCall('adsb.lol').allowed, false);

  // HTTP 429 triggers backoff
  tracker.recordCall('opensky', { ok: false, status: 429 });
  assert.equal(tracker.canCall('opensky').allowed, false);

  // Adaptive polling schedule: 60s when idle, 20s when flights nearby, 90s during quiet hours
  const engine = new NearbyFlightServiceEngine({
    configDir,
    nowFn: () => new Date('2026-12-21T14:00:00'),
  });
  engine.lastPollFlights = [];
  assert.deepEqual(engine._computeNextPollSchedule(), { seconds: 60, mode: 'adaptive-idle' });

  engine.lastPollFlights = [{ hex: 'aa7e7c', callsign: 'UAL1108' }];
  assert.deepEqual(engine._computeNextPollSchedule(), { seconds: 20, mode: 'adaptive-active' });

  engine.config.quietHours = { enabled: true, start: '13:00', end: '16:00' };
  assert.deepEqual(engine._computeNextPollSchedule(), { seconds: 90, mode: 'adaptive-quiet' });

  fs.rmSync(configDir, { recursive: true, force: true });
});

test('isRouteGeographicallyPlausible rejects stale unrelated routes and accepts on-corridor routes', () => {
  // Plane approaching Madison, WI (43.16, -89.34):
  // Real route DEN (39.86, -104.67) -> MSN (43.14, -89.34) MUST pass
  assert.equal(isRouteGeographicallyPlausible(43.16, -89.34, 39.86, -104.67, 43.14, -89.34), true);
  // Stale flight-number reuse EWR (40.69, -74.17) -> TPA (27.98, -82.53) MUST be rejected
  assert.equal(isRouteGeographicallyPlausible(43.16, -89.34, 40.69, -74.17, 27.98, -82.53), false);
});

test('estimateAircraftCapacity and normalizeAdsbAircraft expose full telemetry and seating capacity note', () => {
  const b738 = estimateAircraftCapacity('B738', 'UAL');
  assert.equal(b738.minSeats, 162);
  assert.equal(b738.maxSeats, 189);
  assert.equal(b738.isCargo, false);
  assert.match(b738.note, /private airline data/i);

  const fdx = estimateAircraftCapacity('B763', 'FDX');
  assert.equal(fdx.isCargo, true);
  assert.match(fdx.label, /Cargo/i);

  const ac = normalizeAdsbAircraft(
    {
      hex: 'a12345',
      flight: 'UAL100 ',
      r: 'N12345',
      t: 'B738',
      desc: 'BOEING 737-800',
      ownOp: 'United Airlines',
      category: 'A3',
      lat: 41.98,
      lon: -87.91,
      alt_baro: 5200,
      alt_geom: 5350,
      gs: 240,
      ias: 230,
      tas: 248,
      mach: 0.38,
      track: 270,
      roll: -12.4,
      nav_altitude_mcp: 4000,
      nav_qnh: 1013.2,
      rssi: -8.5,
      messages: 1420,
      squawk: '4123',
      emergency: 'none',
      type: 'adsb_icao',
      version: 2,
    },
    41.9742,
    -87.9073
  );

  assert.equal(ac.registration, 'N12345');
  assert.equal(ac.ownerOperator, 'United Airlines');
  assert.equal(ac.categoryLabel, 'Large airliner (75,000–300,000 lbs)');
  assert.equal(ac.altGeomFeet, 5350);
  assert.equal(ac.groundSpeedMph, 276);
  assert.equal(ac.iasKnots, 230);
  assert.equal(ac.mach, 0.38);
  assert.equal(ac.rollDeg, -12.4);
  assert.equal(ac.navAltitudeMcp, 4000);
  assert.equal(ac.rssi, -8.5);
  assert.equal(ac.messages, 1420);
  assert.equal(ac.typicalCapacity.minSeats, 162);
  assert.equal(ac.raw.hex, 'a12345');
});

test('HTTP server API exposes health, status, geocode, config, poll, and reset', async () => {
  const configDir = makeTempConfigDir();
  const mockFetch = async (url) => {
    if (url.includes('nominatim')) {
      return {
        ok: true,
        status: 200,
        json: async () => [{ display_name: '1 Infinite Loop, Cupertino, CA', lat: '37.3318', lon: '-122.0312' }],
      };
    }
    return { ok: true, status: 200, json: async () => ({ ac: [] }) };
  };
  const mockSpeakerBridge = {
    listSpeakers: () => [{ ip: '192.168.1.10', name: 'Kitchen speaker', online: true }],
    scanSpeakers: async () => ({ ok: true, speakers: [{ ip: '192.168.1.10', name: 'Kitchen speaker', online: true }] }),
    announce: async () => ({ ok: true, results: [{ ip: '192.168.1.10', ok: true }] }),
  };

  const { server, engine } = createServer({
    configDir,
    fetchImpl: mockFetch,
    speakerBridge: mockSpeakerBridge,
  });

  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const { port } = server.address();
  const base = `http://127.0.0.1:${port}`;

  try {
    const h = await (await fetch(`${base}/api/health`)).json();
    assert.equal(h.ok, true);
    assert.equal(h.configured, false);
    assert.equal(h.state, 'unconfigured');

    const geo = await (
      await fetch(`${base}/api/geocode`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ address: '1 Infinite Loop, Cupertino, CA' }),
      })
    ).json();
    assert.equal(geo.ok, true);
    assert.equal(geo.lat, 37.3318);

    const saved = await (
      await fetch(`${base}/api/config`, {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          location: { streetAddress: '1 Infinite Loop, Cupertino, CA', lat: 37.3318, lon: -122.0312 },
          speaker: { target: '192.168.1.10', targetName: 'Kitchen speaker' },
          runImmediatePoll: false,
        }),
      })
    ).json();
    assert.equal(saved.ok, true);
    assert.equal(saved.status.configured, true);
    assert.equal(saved.status.state, 'monitoring');

    const tst = await (
      await fetch(`${base}/api/speakers/test`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ target: '192.168.1.10', message: 'Test flight alert' }),
      })
    ).json();
    assert.equal(tst.ok, true);

    const reset = await (await fetch(`${base}/api/config/reset`, { method: 'POST' })).json();
    assert.equal(reset.ok, true);
    assert.equal(reset.status.configured, false);
  } finally {
    engine.stop();
    await new Promise((resolve) => server.close(resolve));
    fs.rmSync(configDir, { recursive: true, force: true });
  }
});
