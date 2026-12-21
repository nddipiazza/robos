'use strict';

const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');

const DEFAULT_SERVICE_PORT = 19240;
const EARTH_RADIUS_MILES = 3958.7613;
const NM_TO_MILES = 1.15077945;
const MILES_TO_NM = 1 / NM_TO_MILES;
const FEET_PER_MILE = 5280;
const USER_AGENT = 'RobOS-NearbyFlightNotifier/1.0 (+https://github.com/robos)';

const AIRLINE_PREFIXES = {
  AAL: 'American Airlines',
  DAL: 'Delta Air Lines',
  UAL: 'United Airlines',
  SWA: 'Southwest Airlines',
  JBU: 'JetBlue',
  ASA: 'Alaska Airlines',
  NKS: 'Spirit Airlines',
  FFT: 'Frontier Airlines',
  AAY: 'Allegiant Air',
  SCX: 'Sun Country',
  HAL: 'Hawaiian Airlines',
  SKW: 'SkyWest',
  RPA: 'Republic Airways',
  ENY: 'Envoy Air',
  JIA: 'PSA Airlines',
  PDT: 'Piedmont Airlines',
  EDV: 'Endeavor Air',
  GJS: 'GoJet Airlines',
  QXE: 'Horizon Air',
  ASH: 'Mesa Airlines',
  FDX: 'FedEx',
  UPS: 'UPS',
  GTI: 'Atlas Air',
  ABX: 'ABX Air',
  ACA: 'Air Canada',
  WJA: 'WestJet',
  AMX: 'Aeromexico',
  VOI: 'Volaris',
  BAW: 'British Airways',
  VIR: 'Virgin Atlantic',
  DLH: 'Lufthansa',
  AFR: 'Air France',
  KLM: 'KLM',
  IBE: 'Iberia',
  SWR: 'Swiss',
  AUA: 'Austrian Airlines',
  SAS: 'Scandinavian Airlines',
  EIN: 'Aer Lingus',
  TAP: 'TAP Air Portugal',
  ITA: 'ITA Airways',
  THY: 'Turkish Airlines',
  UAE: 'Emirates',
  QTR: 'Qatar Airways',
  ETD: 'Etihad Airways',
  SIA: 'Singapore Airlines',
  ANA: 'All Nippon Airways',
  JAL: 'Japan Airlines',
  KAL: 'Korean Air',
  CPA: 'Cathay Pacific',
  QFA: 'Qantas',
  ANZ: 'Air New Zealand',
  LAN: 'LATAM',
  AVA: 'Avianca',
  CMP: 'Copa Airlines',
  EJA: 'NetJets',
  LXJ: 'Flexjet',
};

const AIRCRAFT_TYPES = {
  B737: 'Boeing 737',
  B738: 'Boeing 737',
  B739: 'Boeing 737',
  B38M: 'Boeing 737 MAX',
  B39M: 'Boeing 737 MAX',
  B752: 'Boeing 757',
  B753: 'Boeing 757',
  B763: 'Boeing 767',
  B764: 'Boeing 767',
  B772: 'Boeing 777',
  B77W: 'Boeing 777',
  B77L: 'Boeing 777',
  B788: 'Boeing 787 Dreamliner',
  B789: 'Boeing 787 Dreamliner',
  B78X: 'Boeing 787 Dreamliner',
  B744: 'Boeing 747',
  B748: 'Boeing 747',
  B712: 'Boeing 717',
  A319: 'Airbus A319',
  A320: 'Airbus A320',
  A20N: 'Airbus A320neo',
  A321: 'Airbus A321',
  A21N: 'Airbus A321neo',
  A332: 'Airbus A330',
  A333: 'Airbus A330',
  A339: 'Airbus A330neo',
  A359: 'Airbus A350',
  A35K: 'Airbus A350',
  A388: 'Airbus A380',
  BCS1: 'Airbus A220',
  BCS3: 'Airbus A220',
  E170: 'Embraer 170',
  E75L: 'Embraer 175',
  E75S: 'Embraer 175',
  E190: 'Embraer 190',
  E195: 'Embraer 195',
  CRJ2: 'Bombardier CRJ-200',
  CRJ7: 'Bombardier CRJ-700',
  CRJ9: 'Bombardier CRJ-900',
  DH8D: 'Dash 8 turboprop',
  MD11: 'MD-11 freighter',
  C172: 'Cessna 172',
  C182: 'Cessna 182',
  C208: 'Cessna Caravan',
  SR22: 'Cirrus SR22',
  PA28: 'Piper Cherokee',
  PC12: 'Pilatus PC-12',
  BE20: 'King Air',
  C56X: 'Cessna Citation',
  CL35: 'Challenger 350',
  GLF5: 'Gulfstream G550',
  GLF6: 'Gulfstream G650',
  R44: 'Robinson R44 helicopter',
  R66: 'Robinson R66 helicopter',
  B407: 'Bell 407 helicopter',
  EC35: 'Airbus H135 helicopter',
  EC45: 'Airbus H145 helicopter',
  S76: 'Sikorsky S-76 helicopter',
};

const CARGO_PREFIXES = new Set(['FDX', 'UPS', 'GTI', 'ABX', 'ATN', 'KFS', 'CLX', 'GEC', 'SQC']);

// Typical seating capacity by ICAO aircraft type code.
// Note: Exact passenger / souls-on-board counts are private airline manifest data
// and are never broadcast over public ADS-B or public flight APIs.
const AIRCRAFT_SEAT_CAPACITY = {
  B737: { min: 126, max: 149, label: '~126–149 seats (typical)' },
  B738: { min: 162, max: 189, label: '~162–189 seats (typical)' },
  B739: { min: 177, max: 215, label: '~177–215 seats (typical)' },
  B38M: { min: 162, max: 189, label: '~162–189 seats (typical)' },
  B39M: { min: 178, max: 204, label: '~178–204 seats (typical)' },
  B752: { min: 169, max: 200, label: '~169–200 seats (typical)' },
  B753: { min: 234, max: 280, label: '~234–280 seats (typical)' },
  B763: { min: 214, max: 269, label: '~214–269 seats (typical)' },
  B764: { min: 240, max: 304, label: '~240–304 seats (typical)' },
  B772: { min: 276, max: 364, label: '~276–364 seats (typical)' },
  B77W: { min: 350, max: 400, label: '~350–400 seats (typical)' },
  B77L: { min: 276, max: 317, label: '~276–317 seats (typical)' },
  B788: { min: 234, max: 248, label: '~234–248 seats (typical)' },
  B789: { min: 257, max: 296, label: '~257–296 seats (typical)' },
  B78X: { min: 318, max: 336, label: '~318–336 seats (typical)' },
  B744: { min: 360, max: 416, label: '~360–416 seats (typical)' },
  B748: { min: 364, max: 467, label: '~364–467 seats (typical)' },
  B712: { min: 106, max: 117, label: '~106–117 seats (typical)' },
  A319: { min: 124, max: 144, label: '~124–144 seats (typical)' },
  A320: { min: 150, max: 180, label: '~150–180 seats (typical)' },
  A20N: { min: 150, max: 186, label: '~150–186 seats (typical)' },
  A321: { min: 185, max: 220, label: '~185–220 seats (typical)' },
  A21N: { min: 190, max: 236, label: '~190–236 seats (typical)' },
  A332: { min: 230, max: 277, label: '~230–277 seats (typical)' },
  A333: { min: 277, max: 300, label: '~277–300 seats (typical)' },
  A339: { min: 280, max: 310, label: '~280–310 seats (typical)' },
  A359: { min: 300, max: 350, label: '~300–350 seats (typical)' },
  A35K: { min: 350, max: 410, label: '~350–410 seats (typical)' },
  A388: { min: 480, max: 555, label: '~480–555 seats (typical)' },
  BCS1: { min: 108, max: 120, label: '~108–120 seats (typical)' },
  BCS3: { min: 130, max: 145, label: '~130–145 seats (typical)' },
  E170: { min: 66, max: 76, label: '~66–76 seats (typical)' },
  E75L: { min: 70, max: 76, label: '~70–76 seats (typical)' },
  E75S: { min: 70, max: 76, label: '~70–76 seats (typical)' },
  E190: { min: 96, max: 114, label: '~96–114 seats (typical)' },
  E195: { min: 116, max: 132, label: '~116–132 seats (typical)' },
  CRJ2: { min: 50, max: 50, label: '~50 seats (typical)' },
  CRJ7: { min: 65, max: 70, label: '~65–70 seats (typical)' },
  CRJ9: { min: 76, max: 76, label: '~76 seats (typical)' },
  DH8D: { min: 74, max: 78, label: '~74–78 seats (typical)' },
  MD11: { min: 2, max: 3, label: 'Cargo freighter (~2–3 flight crew)', isCargo: true },
  C172: { min: 1, max: 4, label: 'Up to 4 seats (light aircraft)' },
  C182: { min: 1, max: 4, label: 'Up to 4 seats (light aircraft)' },
  C208: { min: 9, max: 14, label: 'Up to 9–14 seats (utility turboprop)' },
  SR22: { min: 1, max: 4, label: 'Up to 4 seats (light aircraft)' },
  PA28: { min: 1, max: 4, label: 'Up to 4 seats (light aircraft)' },
  PC12: { min: 6, max: 9, label: 'Up to 6–9 seats (turboprop)' },
  BE20: { min: 7, max: 9, label: 'Up to 7–9 seats (twin turboprop)' },
  C56X: { min: 8, max: 9, label: 'Up to 8–9 seats (business jet)' },
  CL35: { min: 8, max: 10, label: 'Up to 8–10 seats (business jet)' },
  GLF5: { min: 14, max: 18, label: 'Up to 14–18 seats (business jet)' },
  GLF6: { min: 14, max: 19, label: 'Up to 14–19 seats (business jet)' },
  R44: { min: 1, max: 4, label: 'Up to 4 seats (helicopter)' },
  R66: { min: 1, max: 5, label: 'Up to 5 seats (helicopter)' },
  B407: { min: 1, max: 7, label: 'Up to 7 seats (helicopter)' },
  EC35: { min: 1, max: 7, label: 'Up to 7 seats (helicopter)' },
  EC45: { min: 1, max: 10, label: 'Up to 10 seats (helicopter)' },
  S76: { min: 1, max: 13, label: 'Up to 13 seats (helicopter)' },
};

const EMITTER_CATEGORIES = {
  A0: 'No ADS-B emitter category info',
  A1: 'Light aircraft (< 15,500 lbs)',
  A2: 'Small aircraft (15,500–75,000 lbs)',
  A3: 'Large airliner (75,000–300,000 lbs)',
  A4: 'High-vortex large aircraft',
  A5: 'Heavy wide-body (> 300,000 lbs)',
  A6: 'High-performance / fighter',
  A7: 'Rotorcraft / helicopter',
  B1: 'Glider / sailplane',
  B2: 'Lighter-than-air / balloon',
  B4: 'Ultralight / hang-glider',
  B6: 'Unmanned aerial vehicle (UAV)',
};

function estimateAircraftCapacity(typeCode, airlinePrefix = '') {
  const code = String(typeCode || '').trim().toUpperCase();
  const prefix = String(airlinePrefix || '').trim().toUpperCase();
  const note = 'Exact passenger count is private airline data and is not broadcast over public ADS-B.';
  if (prefix && CARGO_PREFIXES.has(prefix)) {
    return {
      label: 'Cargo flight (~2–4 flight crew)',
      minSeats: 2,
      maxSeats: 4,
      isCargo: true,
      note,
    };
  }
  const entry = code ? AIRCRAFT_SEAT_CAPACITY[code] : null;
  if (entry) {
    return {
      label: entry.label,
      minSeats: entry.min,
      maxSeats: entry.max,
      isCargo: Boolean(entry.isCargo),
      note,
    };
  }
  return {
    label: 'Unknown capacity (aircraft type not in seating table)',
    minSeats: null,
    maxSeats: null,
    isCargo: false,
    note,
  };
}

function createDefaultConfig() {
  return {
    version: 1,
    configured: false,
    enabled: false,
    location: {
      streetAddress: '',
      displayName: '',
      lat: null,
      lon: null,
      geocodedAt: null,
      geocodeProvider: null,
    },
    speaker: {
      target: '',
      targetName: '',
      voice: 'af_heart',
      engine: 'kokoro',
      prependChime: true,
      volume: null,
    },
    detection: {
      maxDistanceMiles: 3.0,
      radarRadiusMiles: 15.0,
      maxAltitudeFeet: 12000,
      minAltitudeFeet: 300,
      commercialOnly: false,
      pollIntervalSeconds: 30,
      cooldownMinutes: 15,
      apiProvider: 'auto', // 'auto' | 'adsb.lol' | 'adsb.fi' | 'opensky'
      announcementStyle: 'detailed', // 'detailed' | 'concise'
      lookupRoutes: true,
    },
    quietHours: {
      enabled: false,
      start: '22:00',
      end: '07:00',
    },
    updatedAt: null,
  };
}

function isValidCoord(lat, lon) {
  return (
    typeof lat === 'number' &&
    typeof lon === 'number' &&
    Number.isFinite(lat) &&
    Number.isFinite(lon) &&
    lat >= -90 &&
    lat <= 90 &&
    lon >= -180 &&
    lon <= 180
  );
}

function isConfigurationComplete(cfg) {
  if (!cfg || typeof cfg !== 'object') return false;
  const loc = cfg.location || {};
  const spk = cfg.speaker || {};
  const hasAddress = Boolean(String(loc.streetAddress || loc.displayName || '').trim());
  const hasCoords = isValidCoord(Number(loc.lat), Number(loc.lon));
  const hasSpeaker = Boolean(String(spk.target || '').trim());
  return Boolean(cfg.configured && hasAddress && hasCoords && hasSpeaker);
}

function toRad(deg) {
  return (deg * Math.PI) / 180;
}

function haversineMiles(lat1, lon1, lat2, lon2) {
  const dLat = toRad(lat2 - lat1);
  const dLon = toRad(lon2 - lon1);
  const a =
    Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLon / 2) * Math.sin(dLon / 2);
  const c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
  return EARTH_RADIUS_MILES * c;
}

function initialBearingDegrees(lat1, lon1, lat2, lon2) {
  const phi1 = toRad(lat1);
  const phi2 = toRad(lat2);
  const dLon = toRad(lon2 - lon1);
  const y = Math.sin(dLon) * Math.cos(phi2);
  const x = Math.cos(phi1) * Math.sin(phi2) - Math.sin(phi1) * Math.cos(phi2) * Math.cos(dLon);
  return ((Math.atan2(y, x) * 180) / Math.PI + 360) % 360;
}

function bearingToCompass(deg) {
  const dirs = ['north', 'northeast', 'east', 'southeast', 'south', 'southwest', 'west', 'northwest'];
  const shortDirs = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
  const idx = Math.round((((deg % 360) + 360) % 360) / 45) % 8;
  return { full: dirs[idx], short: shortDirs[idx] };
}

function parseCallsign(rawCallsign) {
  const callsign = String(rawCallsign || '').trim().toUpperCase();
  if (!callsign) {
    return { callsign: '', prefix: '', flightNumber: '', airlineName: '', isCommercial: false };
  }
  const m = callsign.match(/^([A-Z]{3})(\d+[A-Z]?)$/);
  if (m) {
    const prefix = m[1];
    const flightNumber = m[2];
    const airlineName = AIRLINE_PREFIXES[prefix] || '';
    return {
      callsign,
      prefix,
      flightNumber,
      airlineName,
      isCommercial: true,
    };
  }
  return {
    callsign,
    prefix: '',
    flightNumber: '',
    airlineName: '',
    isCommercial: false,
  };
}

function describeAircraftType(typeCode, rawDesc = '') {
  const code = String(typeCode || '').trim().toUpperCase();
  if (code && AIRCRAFT_TYPES[code]) return AIRCRAFT_TYPES[code];
  const cleaned = String(rawDesc || '').trim();
  if (cleaned) return cleaned;
  return '';
}

function isWithinQuietHours(quietHours, nowDate = new Date()) {
  if (!quietHours || !quietHours.enabled) return false;
  const parseMinutes = (hhmm) => {
    const m = String(hhmm || '').match(/^(\d{1,2}):(\d{2})$/);
    if (!m) return null;
    const h = Number(m[1]);
    const min = Number(m[2]);
    if (h < 0 || h > 23 || min < 0 || min > 59) return null;
    return h * 60 + min;
  };
  const startMin = parseMinutes(quietHours.start);
  const endMin = parseMinutes(quietHours.end);
  if (startMin === null || endMin === null || startMin === endMin) return false;
  const curMin = nowDate.getHours() * 60 + nowDate.getMinutes();
  if (startMin < endMin) {
    return curMin >= startMin && curMin < endMin;
  }
  // Spans midnight (e.g., 22:00 to 07:00)
  return curMin >= startMin || curMin < endMin;
}

function normalizeAdsbAircraft(raw, homeLat, homeLon) {
  if (!raw || typeof raw !== 'object') return null;
  const lat = typeof raw.lat === 'number' ? raw.lat : Number(raw.lat);
  const lon = typeof raw.lon === 'number' ? raw.lon : Number(raw.lon);
  if (!isValidCoord(lat, lon)) return null;

  const onGround = raw.alt_baro === 'ground' || raw.on_ground === true;
  let altitudeFeet = null;
  if (!onGround) {
    if (typeof raw.alt_baro === 'number' && Number.isFinite(raw.alt_baro)) {
      altitudeFeet = Math.round(raw.alt_baro);
    } else if (typeof raw.alt_geom === 'number' && Number.isFinite(raw.alt_geom)) {
      altitudeFeet = Math.round(raw.alt_geom);
    }
  } else {
    altitudeFeet = 0;
  }

  const distanceMiles = haversineMiles(homeLat, homeLon, lat, lon);
  const bearingDeg = initialBearingDegrees(homeLat, homeLon, lat, lon);
  const compass = bearingToCompass(bearingDeg);
  const altMiles = altitudeFeet !== null ? Math.max(0, altitudeFeet) / FEET_PER_MILE : 0;
  const slantDistanceMiles = Math.sqrt(distanceMiles * distanceMiles + altMiles * altMiles);
  const elevationDeg =
    distanceMiles > 0.001
      ? Math.atan2(altMiles, distanceMiles) * (180 / Math.PI)
      : altitudeFeet && altitudeFeet > 0
      ? 90
      : 0;

  const parsed = parseCallsign(raw.flight || raw.callsign);
  const typeCode = String(raw.t || raw.typeCode || '').trim().toUpperCase();
  const aircraftModel = describeAircraftType(typeCode, raw.desc);
  const hex = String(raw.hex || raw.icao24 || '').trim().toLowerCase();
  const category = String(raw.category || '').trim().toUpperCase();
  const dbFlags = typeof raw.dbFlags === 'number' ? raw.dbFlags : null;
  const numOrNull = (v, decimals = null) => {
    if (typeof v !== 'number' || !Number.isFinite(v)) return null;
    return decimals === null ? Math.round(v) : Number(v.toFixed(decimals));
  };
  const gsKnots = numOrNull(raw.gs);

  return {
    hex,
    callsign: parsed.callsign || String(raw.r || hex || 'UNKNOWN').toUpperCase(),
    registration: String(raw.r || '').trim().toUpperCase(),
    airlinePrefix: parsed.prefix,
    airlineName: parsed.airlineName,
    flightNumber: parsed.flightNumber,
    isCommercial: parsed.isCommercial,
    typeCode,
    aircraftModel,
    rawDescription: String(raw.desc || '').trim(),
    ownerOperator: String(raw.ownOp || '').trim(),
    yearBuilt: String(raw.year || '').trim(),
    category,
    categoryLabel: EMITTER_CATEGORIES[category] || '',
    typicalCapacity: estimateAircraftCapacity(typeCode, parsed.prefix),
    dbFlags,
    isMilitary: dbFlags !== null ? Boolean(dbFlags & 1) : false,
    lat,
    lon,
    onGround,
    altitudeFeet,
    altGeomFeet: numOrNull(raw.alt_geom),
    navAltitudeMcp: numOrNull(raw.nav_altitude_mcp),
    navQnh: numOrNull(raw.nav_qnh, 1),
    groundSpeedKnots: gsKnots,
    groundSpeedMph: gsKnots !== null ? Math.round(gsKnots * NM_TO_MILES) : null,
    iasKnots: numOrNull(raw.ias),
    tasKnots: numOrNull(raw.tas),
    mach: numOrNull(raw.mach, 3),
    trackDeg: numOrNull(raw.track),
    trueHeadingDeg: numOrNull(raw.true_heading),
    magHeadingDeg: numOrNull(raw.mag_heading),
    rollDeg: numOrNull(raw.roll, 1),
    verticalRateFpm:
      typeof raw.baro_rate === 'number' && Number.isFinite(raw.baro_rate)
        ? Math.round(raw.baro_rate)
        : typeof raw.geom_rate === 'number' && Number.isFinite(raw.geom_rate)
        ? Math.round(raw.geom_rate)
        : null,
    squawk: String(raw.squawk || '').trim(),
    emergency: String(raw.emergency || '').trim(),
    signalSource: String(raw.type || '').trim(),
    rssi: numOrNull(raw.rssi, 1),
    messages: numOrNull(raw.messages),
    seenSec: numOrNull(raw.seen, 1),
    seenPosSec: numOrNull(raw.seen_pos, 1),
    adsbVersion: numOrNull(raw.version),
    nic: numOrNull(raw.nic),
    nacP: numOrNull(raw.nac_p),
    sil: numOrNull(raw.sil),
    distanceMiles: Number(distanceMiles.toFixed(2)),
    distanceNm: Number((distanceMiles * MILES_TO_NM).toFixed(2)),
    slantDistanceMiles: Number(slantDistanceMiles.toFixed(2)),
    bearingDeg: Math.round(bearingDeg),
    compassShort: compass.short,
    compassFull: compass.full,
    elevationDeg: Math.round(elevationDeg),
    route: null,
    raw,
  };
}

function normalizeOpenSkyState(state, homeLat, homeLon) {
  if (!Array.isArray(state) || state.length < 11) return null;
  const lon = state[5];
  const lat = state[6];
  if (!isValidCoord(lat, lon)) return null;
  const baroMeters = state[7];
  const geoMeters = state[13];
  const meters = typeof baroMeters === 'number' ? baroMeters : typeof geoMeters === 'number' ? geoMeters : null;
  const altFeet = meters !== null ? Math.round(meters * 3.28084) : null;
  const gsKnots = typeof state[9] === 'number' ? state[9] * 1.94384 : null;
  const vertFpm = typeof state[11] === 'number' ? state[11] * 196.8504 : null;

  return normalizeAdsbAircraft(
    {
      hex: state[0],
      flight: state[1],
      lat,
      lon,
      on_ground: Boolean(state[8]),
      alt_baro: state[8] ? 'ground' : altFeet,
      gs: gsKnots,
      track: state[10],
      baro_rate: vertFpm,
      squawk: state[14] || '',
    },
    homeLat,
    homeLon
  );
}

function evaluateAircraftAudibility(aircraft, detection = {}) {
  const maxDist = Number(detection.maxDistanceMiles ?? 3.0);
  const maxAlt = Number(detection.maxAltitudeFeet ?? 12000);
  const minAlt = Number(detection.minAltitudeFeet ?? 300);
  const commercialOnly = Boolean(detection.commercialOnly);

  if (aircraft.onGround) {
    return { audible: false, reason: 'on_ground' };
  }
  if (aircraft.altitudeFeet === null) {
    return { audible: false, reason: 'no_altitude' };
  }
  if (aircraft.altitudeFeet < minAlt) {
    return { audible: false, reason: 'below_min_altitude' };
  }
  if (aircraft.altitudeFeet > maxAlt) {
    return { audible: false, reason: 'above_max_altitude' };
  }
  if (aircraft.distanceMiles > maxDist) {
    return { audible: false, reason: 'outside_distance' };
  }
  if (commercialOnly && !aircraft.isCommercial) {
    return { audible: false, reason: 'non_commercial' };
  }
  return { audible: true, reason: 'overhead_audible' };
}

function formatFlightRouteText(route) {
  if (!route) return '';
  const orig = route.originName || route.originCode || '';
  const dest = route.destinationName || route.destinationCode || '';
  if (orig && dest) return `from ${orig} to ${dest}`;
  if (dest) return `headed to ${dest}`;
  if (orig) return `departing ${orig}`;
  return '';
}

function formatAnnouncement(aircraft, style = 'detailed') {
  const identity = aircraft.airlineName && aircraft.flightNumber
    ? `${aircraft.airlineName} flight ${aircraft.flightNumber}`
    : aircraft.callsign && aircraft.callsign !== 'UNKNOWN'
    ? `Flight ${aircraft.callsign}`
    : 'An aircraft';

  const distText =
    aircraft.distanceMiles < 0.25
      ? 'directly overhead'
      : `${aircraft.distanceMiles.toFixed(1)} miles ${aircraft.compassFull}`;

  const altText =
    aircraft.altitudeFeet !== null
      ? `at ${Math.round(aircraft.altitudeFeet / 100) * 100} feet`
      : '';

  if (style === 'concise') {
    return [
      'Overhead flight:',
      `${identity},`,
      distText,
      altText,
    ]
      .filter(Boolean)
      .join(' ')
      .replace(/\s+,/g, ',') + '.';
  }

  const parts = [`Overhead flight alert. ${identity}`];
  if (aircraft.aircraftModel) {
    parts.push(`a ${aircraft.aircraftModel}`);
  }
  const routeText = formatFlightRouteText(aircraft.route);
  if (routeText) {
    parts.push(routeText);
  }
  const posClause = [`passing ${distText}`, altText].filter(Boolean).join(' ');
  parts.push(posClause);

  return parts.join(', ') + '.';
}

async function fetchJsonWithTimeout(url, options = {}, timeoutMs = 9000, fetchImpl = globalThis.fetch) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const res = await fetchImpl(url, {
      ...options,
      signal: controller.signal,
      headers: {
        'User-Agent': USER_AGENT,
        Accept: 'application/json',
        ...(options.headers || {}),
      },
    });
    if (!res.ok) {
      throw new Error(`HTTP ${res.status} from ${new URL(url).hostname}`);
    }
    return await res.json();
  } finally {
    clearTimeout(timer);
  }
}

async function geocodeAddress(streetAddress, options = {}) {
  const query = String(streetAddress || '').trim();
  if (!query) {
    return { ok: false, error: 'Please enter a street address.' };
  }
  const fetchImpl = options.fetchImpl || globalThis.fetch;
  const errors = [];

  // 1. Primary: OpenStreetMap Nominatim
  try {
    const url = `https://nominatim.openstreetmap.org/search?format=jsonv2&limit=5&addressdetails=1&q=${encodeURIComponent(query)}`;
    const rows = await fetchJsonWithTimeout(url, {}, 9000, fetchImpl);
    if (Array.isArray(rows) && rows.length > 0) {
      const candidates = rows
        .map((r) => ({
          displayName: String(r.display_name || query),
          lat: Number(r.lat),
          lon: Number(r.lon),
          type: String(r.type || r.addresstype || ''),
          provider: 'nominatim',
        }))
        .filter((c) => isValidCoord(c.lat, c.lon));
      if (candidates.length > 0) {
        return {
          ok: true,
          provider: 'nominatim',
          streetAddress: query,
          displayName: candidates[0].displayName,
          lat: candidates[0].lat,
          lon: candidates[0].lon,
          candidates,
        };
      }
    }
  } catch (err) {
    errors.push(`Nominatim: ${err.message}`);
  }

  // 2. Fallback: US Census Geocoder
  try {
    const url = `https://geocoding.geo.census.gov/geocoder/locations/onelineaddress?address=${encodeURIComponent(query)}&benchmark=Public_AR_Current&format=json`;
    const data = await fetchJsonWithTimeout(url, {}, 9000, fetchImpl);
    const matches = data?.result?.addressMatches || [];
    if (Array.isArray(matches) && matches.length > 0) {
      const candidates = matches
        .map((m) => ({
          displayName: String(m.matchedAddress || query),
          lat: Number(m.coordinates?.y),
          lon: Number(m.coordinates?.x),
          type: 'address',
          provider: 'us-census',
        }))
        .filter((c) => isValidCoord(c.lat, c.lon));
      if (candidates.length > 0) {
        return {
          ok: true,
          provider: 'us-census',
          streetAddress: query,
          displayName: candidates[0].displayName,
          lat: candidates[0].lat,
          lon: candidates[0].lon,
          candidates,
        };
      }
    }
  } catch (err) {
    errors.push(`US Census: ${err.message}`);
  }

  return {
    ok: false,
    error: errors.length
      ? `Could not geocode address (${errors.join('; ')})`
      : `No location matched "${query}". Try including city and state/ZIP.`,
  };
}

async function fetchFromAdsbLol(lat, lon, radiusNm, fetchImpl) {
  const dist = Math.max(1, Math.min(250, Math.ceil(radiusNm)));
  const url = `https://api.adsb.lol/v2/point/${lat.toFixed(5)}/${lon.toFixed(5)}/${dist}`;
  const data = await fetchJsonWithTimeout(url, {}, 9000, fetchImpl);
  const rawList = Array.isArray(data?.ac) ? data.ac : [];
  return {
    provider: 'adsb.lol',
    aircraft: rawList.map((r) => normalizeAdsbAircraft(r, lat, lon)).filter(Boolean),
  };
}

async function fetchFromAdsbFi(lat, lon, radiusNm, fetchImpl) {
  const dist = Math.max(1, Math.min(250, Math.ceil(radiusNm)));
  const url = `https://opendata.adsb.fi/api/v3/lat/${lat.toFixed(5)}/lon/${lon.toFixed(5)}/dist/${dist}`;
  const data = await fetchJsonWithTimeout(url, {}, 9000, fetchImpl);
  const rawList = Array.isArray(data?.ac) ? data.ac : Array.isArray(data?.aircraft) ? data.aircraft : [];
  return {
    provider: 'adsb.fi',
    aircraft: rawList.map((r) => normalizeAdsbAircraft(r, lat, lon)).filter(Boolean),
  };
}

async function fetchFromOpenSky(lat, lon, radiusNm, fetchImpl) {
  const radiusMiles = radiusNm * NM_TO_MILES;
  const latDelta = radiusMiles / 69.0;
  const lonDelta = radiusMiles / (69.0 * Math.max(0.2, Math.cos(toRad(lat))));
  const url =
    `https://opensky-network.org/api/states/all` +
    `?lamin=${(lat - latDelta).toFixed(4)}&lomin=${(lon - lonDelta).toFixed(4)}` +
    `&lamax=${(lat + latDelta).toFixed(4)}&lomax=${(lon + lonDelta).toFixed(4)}`;
  const data = await fetchJsonWithTimeout(url, {}, 10000, fetchImpl);
  const states = Array.isArray(data?.states) ? data.states : [];
  return {
    provider: 'opensky',
    aircraft: states.map((s) => normalizeOpenSkyState(s, lat, lon)).filter(Boolean),
  };
}

async function fetchNearbyFlights(lat, lon, radiusMiles = 15, options = {}) {
  const fetchImpl = options.fetchImpl || globalThis.fetch;
  const preferred = options.provider || 'auto';
  const radiusNm = Math.max(2, Math.min(250, radiusMiles * MILES_TO_NM));

  const order =
    preferred === 'adsb.lol'
      ? ['adsb.lol', 'adsb.fi', 'opensky']
      : preferred === 'adsb.fi'
      ? ['adsb.fi', 'adsb.lol', 'opensky']
      : preferred === 'opensky'
      ? ['opensky', 'adsb.lol', 'adsb.fi']
      : ['adsb.lol', 'adsb.fi', 'opensky'];

  const errors = [];
  for (const prov of order) {
    try {
      let result;
      if (prov === 'adsb.lol') result = await fetchFromAdsbLol(lat, lon, radiusNm, fetchImpl);
      else if (prov === 'adsb.fi') result = await fetchFromAdsbFi(lat, lon, radiusNm, fetchImpl);
      else result = await fetchFromOpenSky(lat, lon, radiusNm, fetchImpl);

      const sorted = result.aircraft
        .filter((a) => a.distanceMiles <= radiusMiles * 1.15)
        .sort((a, b) => a.distanceMiles - b.distanceMiles);
      return { ok: true, provider: result.provider, aircraft: sorted, errors };
    } catch (err) {
      errors.push(`${prov}: ${err.message}`);
    }
  }

  return {
    ok: false,
    provider: null,
    aircraft: [],
    error: `All flight APIs failed (${errors.join('; ')})`,
    errors,
  };
}

async function lookupFlightRoutes(aircraftList, options = {}) {
  const fetchImpl = options.fetchImpl || globalThis.fetch;
  const cache = options.routeCache || new Map();
  const now = Date.now();
  const ttlMs = 30 * 60 * 1000;
  const toQuery = [];

  for (const ac of aircraftList) {
    if (!ac.callsign || !ac.isCommercial) continue;
    const cached = cache.get(ac.callsign);
    if (cached && now - cached.ts < ttlMs) {
      ac.route = cached.route;
    } else {
      toQuery.push(ac);
    }
  }

  if (toQuery.length === 0) return;

  try {
    const payload = {
      planes: toQuery.slice(0, 15).map((ac) => ({
        callsign: ac.callsign,
        lat: ac.lat,
        lng: ac.lon,
      })),
    };
    const rows = await fetchJsonWithTimeout(
      'https://api.adsb.lol/api/0/routeset',
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(payload),
      },
      5000,
      fetchImpl
    );

    if (Array.isArray(rows)) {
      for (const row of rows) {
        const cs = String(row?.callsign || '').trim().toUpperCase();
        if (!cs) continue;
        const airports = Array.isArray(row?._airports) ? row._airports : [];
        let route = null;
        if (airports.length >= 2) {
          const orig = airports[0];
          const dest = airports[airports.length - 1];
          route = {
            airportCodes: String(row.airport_codes || ''),
            originCode: orig.iata || orig.icao || '',
            originIcao: orig.icao || '',
            originIata: orig.iata || '',
            originName: orig.location || orig.name || orig.iata || '',
            originAirportName: orig.name || '',
            originCountry: orig.countryiso2 || '',
            destinationCode: dest.iata || dest.icao || '',
            destinationIcao: dest.icao || '',
            destinationIata: dest.iata || '',
            destinationName: dest.location || dest.name || dest.iata || '',
            destinationAirportName: dest.name || '',
            destinationCountry: dest.countryiso2 || '',
          };
        } else if (row?.airport_codes && String(row.airport_codes).includes('-')) {
          const parts = String(row.airport_codes).split('-').filter(Boolean);
          if (parts.length >= 2) {
            route = {
              airportCodes: String(row.airport_codes),
              originCode: parts[0],
              originName: parts[0],
              destinationCode: parts[parts.length - 1],
              destinationName: parts[parts.length - 1],
            };
          }
        }
        cache.set(cs, { ts: now, route });
        for (const ac of toQuery) {
          if (ac.callsign === cs) ac.route = route;
        }
      }
    }
  } catch {
    // Route enrichment is best-effort; never fail flight detection if unavailable.
  }
}

class NearbyFlightServiceEngine {
  constructor(options = {}) {
    this.configDir = options.configDir || process.env.ROBOS_CONFIG_DIR || path.join(os.homedir(), '.config', 'robos');
    this.configFile = path.join(this.configDir, 'nearby-flight-notifier.json');
    this.historyFile = path.join(this.configDir, 'nearby-flight-history.json');
    this.fetchImpl = options.fetchImpl || globalThis.fetch;
    this.speakerBridge = options.speakerBridge || null;
    this.nowFn = options.nowFn || (() => new Date());

    this.config = this._loadConfig();
    this.history = this._loadHistory();
    this.notifiedAircraft = new Map(); // key (hex or callsign) -> timestamp ms
    this.routeCache = new Map();

    this.pollTimer = null;
    this.isPolling = false;
    this.startedAt = Date.now();
    this.lastPollAt = null;
    this.lastProvider = null;
    this.lastError = null;
    this.lastPollFlights = [];
    this.totalPolls = 0;
    this.totalNotifications = this.history.length;
  }

  _loadConfig() {
    const def = createDefaultConfig();
    try {
      if (fs.existsSync(this.configFile)) {
        const parsed = JSON.parse(fs.readFileSync(this.configFile, 'utf8'));
        return this._mergeConfig(def, parsed);
      }
    } catch (err) {
      console.warn('[NearbyFlight] Failed to load config, starting unconfigured:', err.message);
    }
    return def;
  }

  _mergeConfig(base, patch) {
    const merged = {
      ...base,
      ...patch,
      location: { ...base.location, ...(patch?.location || {}) },
      speaker: { ...base.speaker, ...(patch?.speaker || {}) },
      detection: { ...base.detection, ...(patch?.detection || {}) },
      quietHours: { ...base.quietHours, ...(patch?.quietHours || {}) },
    };
    if (merged.location.lat !== null && merged.location.lat !== undefined && merged.location.lat !== '') {
      merged.location.lat = Number(merged.location.lat);
    } else {
      merged.location.lat = null;
    }
    if (merged.location.lon !== null && merged.location.lon !== undefined && merged.location.lon !== '') {
      merged.location.lon = Number(merged.location.lon);
    } else {
      merged.location.lon = null;
    }
    merged.detection.maxDistanceMiles = Math.max(0.2, Math.min(50, Number(merged.detection.maxDistanceMiles) || 3.0));
    merged.detection.radarRadiusMiles = Math.max(
      merged.detection.maxDistanceMiles,
      Math.min(100, Number(merged.detection.radarRadiusMiles) || 15.0)
    );
    merged.detection.maxAltitudeFeet = Math.max(500, Math.min(60000, Number(merged.detection.maxAltitudeFeet) || 12000));
    merged.detection.minAltitudeFeet = Math.max(0, Math.min(merged.detection.maxAltitudeFeet - 100, Number(merged.detection.minAltitudeFeet ?? 300)));
    merged.detection.pollIntervalSeconds = Math.max(10, Math.min(600, Number(merged.detection.pollIntervalSeconds) || 30));
    merged.detection.cooldownMinutes = Math.max(1, Math.min(180, Number(merged.detection.cooldownMinutes) || 15));
    return merged;
  }

  _saveConfig() {
    fs.mkdirSync(this.configDir, { recursive: true });
    this.config.updatedAt = this.nowFn().toISOString();
    fs.writeFileSync(this.configFile, JSON.stringify(this.config, null, 2));
  }

  _loadHistory() {
    try {
      if (fs.existsSync(this.historyFile)) {
        const parsed = JSON.parse(fs.readFileSync(this.historyFile, 'utf8'));
        return Array.isArray(parsed.entries) ? parsed.entries.slice(0, 200) : [];
      }
    } catch {}
    return [];
  }

  _saveHistory() {
    try {
      fs.mkdirSync(this.configDir, { recursive: true });
      fs.writeFileSync(
        this.historyFile,
        JSON.stringify({ updatedAt: this.nowFn().toISOString(), entries: this.history.slice(0, 200) }, null, 2)
      );
    } catch {}
  }

  isActive() {
    return isConfigurationComplete(this.config) && Boolean(this.config.enabled);
  }

  getServiceState() {
    if (!isConfigurationComplete(this.config)) return 'unconfigured';
    if (!this.config.enabled) return 'paused';
    if (isWithinQuietHours(this.config.quietHours, this.nowFn())) return 'quiet_hours';
    return 'monitoring';
  }

  start() {
    this._reschedule();
  }

  stop() {
    if (this.pollTimer) {
      clearInterval(this.pollTimer);
      this.pollTimer = null;
    }
  }

  _reschedule() {
    this.stop();
    if (!this.isActive()) {
      return;
    }
    const intervalMs = this.config.detection.pollIntervalSeconds * 1000;
    this.pollTimer = setInterval(() => {
      this.pollOnce().catch((err) => {
        this.lastError = err.message;
        console.warn('[NearbyFlight] Poll error:', err.message);
      });
    }, intervalMs);
    this.pollTimer.unref?.();
  }

  async updateConfig(patch = {}) {
    const next = this._mergeConfig(this.config, patch);

    // If streetAddress changed without explicit matching coordinates, geocode automatically
    const addr = String(next.location.streetAddress || '').trim();
    const addrChanged = addr && addr !== String(this.config.location.streetAddress || '').trim();
    const patchHasCoords =
      patch?.location && isValidCoord(Number(patch.location.lat), Number(patch.location.lon));
    if (addr && (!isValidCoord(next.location.lat, next.location.lon) || (addrChanged && !patchHasCoords))) {
      const geo = await geocodeAddress(addr, { fetchImpl: this.fetchImpl });
      if (!geo.ok) {
        return { ok: false, error: geo.error };
      }
      next.location.lat = geo.lat;
      next.location.lon = geo.lon;
      next.location.displayName = geo.displayName;
      next.location.geocodedAt = this.nowFn().toISOString();
      next.location.geocodeProvider = geo.provider;
    }

    const ready =
      Boolean(String(next.location.streetAddress || next.location.displayName || '').trim()) &&
      isValidCoord(next.location.lat, next.location.lon) &&
      Boolean(String(next.speaker.target || '').trim());

    if (patch.configured === false) {
      next.configured = false;
      next.enabled = false;
    } else if (ready) {
      next.configured = true;
      if (patch.enabled === undefined && !this.config.configured) {
        next.enabled = true;
      }
    } else {
      next.configured = false;
      next.enabled = false;
    }

    this.config = next;
    this._saveConfig();
    this._reschedule();

    // Immediately run a poll when freshly activated so the dashboard shows live sky data right away
    if (this.isActive() && patch.runImmediatePoll !== false) {
      this.pollOnce({ notify: true }).catch(() => {});
    }

    return { ok: true, config: this.config, state: this.getServiceState() };
  }

  resetConfig() {
    this.stop();
    this.config = createDefaultConfig();
    this.lastPollFlights = [];
    this.lastError = null;
    this.notifiedAircraft.clear();
    this._saveConfig();
    return { ok: true, config: this.config, state: this.getServiceState() };
  }

  clearHistory(resetCooldowns = false) {
    this.history = [];
    if (resetCooldowns) {
      this.notifiedAircraft.clear();
    }
    this._saveHistory();
    return { ok: true };
  }

  async pollOnce(options = {}) {
    const allowNotify = options.notify !== false;
    const force = Boolean(options.force);

    // STRICT GUARD: Never poll or notify if unconfigured!
    if (!isConfigurationComplete(this.config)) {
      return {
        ok: false,
        skipped: true,
        reason: 'unconfigured',
        error: 'Service is not configured. Set your street address and smart speaker in the client app first.',
        flights: [],
        notified: [],
      };
    }

    if (!this.config.enabled && !force) {
      return {
        ok: true,
        skipped: true,
        reason: 'paused',
        flights: this.lastPollFlights,
        notified: [],
      };
    }

    if (this.isPolling) {
      return {
        ok: true,
        skipped: true,
        reason: 'already_polling',
        flights: this.lastPollFlights,
        notified: [],
      };
    }

    this.isPolling = true;
    const now = this.nowFn();
    const nowMs = now.getTime();

    try {
      const { lat, lon } = this.config.location;
      const radarRadius = Math.max(
        this.config.detection.radarRadiusMiles,
        this.config.detection.maxDistanceMiles
      );

      const res = await fetchNearbyFlights(lat, lon, radarRadius, {
        provider: this.config.detection.apiProvider,
        fetchImpl: this.fetchImpl,
      });

      this.totalPolls += 1;
      this.lastPollAt = now.toISOString();

      if (!res.ok) {
        this.lastError = res.error;
        return { ok: false, error: res.error, flights: this.lastPollFlights, notified: [] };
      }

      this.lastProvider = res.provider;
      this.lastError = null;

      // Evaluate audibility for every aircraft in radar range
      const cooldownMs = this.config.detection.cooldownMinutes * 60 * 1000;
      const evaluated = res.aircraft.map((ac) => {
        const check = evaluateAircraftAudibility(ac, this.config.detection);
        const key = ac.hex || ac.callsign;
        const lastNotifiedAt = this.notifiedAircraft.get(key) || null;
        const inCooldown = Boolean(lastNotifiedAt && nowMs - lastNotifiedAt < cooldownMs);
        return {
          ...ac,
          audible: check.audible,
          statusReason: check.reason,
          inCooldown,
          lastNotifiedAt: lastNotifiedAt ? new Date(lastNotifiedAt).toISOString() : null,
        };
      });

      const audibleNew = evaluated.filter((ac) => ac.audible && !ac.inCooldown);

      // Enrich audible flights (and top 15 nearby commercial flights for radar display) with route info
      if (this.config.detection.lookupRoutes) {
        const toEnrich = [
          ...audibleNew,
          ...evaluated.filter((ac) => !ac.audible && ac.isCommercial).slice(0, 15),
        ];
        if (toEnrich.length > 0) {
          await lookupFlightRoutes(toEnrich, {
            fetchImpl: this.fetchImpl,
            routeCache: this.routeCache,
          });
        }
      }

      this.lastPollFlights = evaluated;

      // Prune stale cooldown entries
      for (const [key, ts] of this.notifiedAircraft.entries()) {
        if (nowMs - ts > Math.max(cooldownMs * 2, 60 * 60 * 1000)) {
          this.notifiedAircraft.delete(key);
        }
      }

      const notified = [];
      const quiet = isWithinQuietHours(this.config.quietHours, now);

      if (allowNotify && !quiet && audibleNew.length > 0) {
        // Announce at most 2 flights per poll cycle to avoid overwhelming the speaker
        for (const ac of audibleNew.slice(0, 2)) {
          const key = ac.hex || ac.callsign;
          const message = formatAnnouncement(ac, this.config.detection.announcementStyle);
          const target = this.config.speaker.target;
          let delivery = { ok: false, error: 'Speaker bridge not attached' };

          if (this.speakerBridge) {
            try {
              delivery = await this.speakerBridge.announce(target, message, {
                voice: this.config.speaker.voice,
                engine: this.config.speaker.engine,
                prependChime: this.config.speaker.prependChime,
                volume: this.config.speaker.volume,
                title: `Overhead Flight: ${ac.callsign}`,
              });
            } catch (err) {
              delivery = { ok: false, error: err.message };
            }
          }

          this.notifiedAircraft.set(key, nowMs);
          ac.inCooldown = true;
          ac.lastNotifiedAt = now.toISOString();

          const entry = {
            id: `flt_${nowMs}_${Math.random().toString(36).slice(2, 6)}`,
            timestamp: now.toISOString(),
            callsign: ac.callsign,
            hex: ac.hex,
            registration: ac.registration,
            airlineName: ac.airlineName,
            aircraftModel: ac.aircraftModel,
            typeCode: ac.typeCode,
            typicalCapacity: ac.typicalCapacity,
            route: ac.route,
            distanceMiles: ac.distanceMiles,
            altitudeFeet: ac.altitudeFeet,
            compassShort: ac.compassShort,
            compassFull: ac.compassFull,
            groundSpeedKnots: ac.groundSpeedKnots,
            targetSpeaker: target,
            targetSpeakerName: this.config.speaker.targetName || target,
            message,
            ok: Boolean(delivery.ok),
            error: delivery.error || null,
            provider: res.provider,
            flightDetails: { ...ac },
          };

          this.history.unshift(entry);
          if (this.history.length > 200) this.history.length = 200;
          this.totalNotifications += 1;
          notified.push(entry);
        }
        this._saveHistory();
      }

      return {
        ok: true,
        provider: res.provider,
        quietHoursActive: quiet,
        flights: evaluated,
        audibleCount: evaluated.filter((a) => a.audible).length,
        notified,
      };
    } finally {
      this.isPolling = false;
    }
  }

  getStatus() {
    const state = this.getServiceState();
    const audibleFlights = this.lastPollFlights.filter((f) => f.audible);
    return {
      ok: true,
      service: 'robos-nearby-flight',
      version: '1.0.0',
      state,
      configured: isConfigurationComplete(this.config),
      enabled: Boolean(this.config.enabled),
      quietHoursActive: isWithinQuietHours(this.config.quietHours, this.nowFn()),
      uptimeSec: Math.floor((Date.now() - this.startedAt) / 1000),
      lastPollAt: this.lastPollAt,
      lastProvider: this.lastProvider,
      lastError: this.lastError,
      totalPolls: this.totalPolls,
      totalNotifications: this.totalNotifications,
      audibleCount: audibleFlights.length,
      radarCount: this.lastPollFlights.length,
      config: this.config,
      flights: this.lastPollFlights,
      history: this.history.slice(0, 60),
    };
  }
}

module.exports = {
  DEFAULT_SERVICE_PORT,
  AIRLINE_PREFIXES,
  AIRCRAFT_TYPES,
  AIRCRAFT_SEAT_CAPACITY,
  EMITTER_CATEGORIES,
  estimateAircraftCapacity,
  createDefaultConfig,
  isValidCoord,
  isConfigurationComplete,
  haversineMiles,
  initialBearingDegrees,
  bearingToCompass,
  parseCallsign,
  describeAircraftType,
  isWithinQuietHours,
  normalizeAdsbAircraft,
  normalizeOpenSkyState,
  evaluateAircraftAudibility,
  formatAnnouncement,
  geocodeAddress,
  fetchNearbyFlights,
  lookupFlightRoutes,
  NearbyFlightServiceEngine,
};
