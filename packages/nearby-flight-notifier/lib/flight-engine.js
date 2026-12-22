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

const AIRPORT_CITY_NAMES = {
  MSN: 'Madison', MKE: 'Milwaukee', GRB: 'Green Bay', ATW: 'Appleton', CWA: 'Wausau', LSE: 'La Crosse',
  ORD: "Chicago O'Hare", MDW: 'Chicago Midway', RFD: 'Rockford', PIA: 'Peoria', MLI: 'Moline',
  MSP: 'Minneapolis', RST: 'Rochester', DLH: 'Duluth', DTW: 'Detroit', GRR: 'Grand Rapids', TVC: 'Traverse City',
  DSM: 'Des Moines', CID: 'Cedar Rapids', OMA: 'Omaha', FSD: 'Sioux Falls', FAR: 'Fargo',
  ATL: 'Atlanta', DFW: 'Dallas', DAL: 'Dallas Love Field', IAH: 'Houston', HOU: 'Houston Hobby', AUS: 'Austin', SAT: 'San Antonio',
  DEN: 'Denver', COS: 'Colorado Springs', SLC: 'Salt Lake City', PHX: 'Phoenix', TUS: 'Tucson', LAS: 'Las Vegas', ABQ: 'Albuquerque',
  LAX: 'Los Angeles', SFO: 'San Francisco', SJC: 'San Jose', OAK: 'Oakland', SAN: 'San Diego', SMF: 'Sacramento', SNA: 'Orange County', ONT: 'Ontario', BUR: 'Burbank',
  SEA: 'Seattle', PDX: 'Portland', BOI: 'Boise', ANC: 'Anchorage', HNL: 'Honolulu', OGG: 'Maui',
  JFK: 'New York JFK', LGA: 'New York LaGuardia', EWR: 'Newark', BOS: 'Boston', PHL: 'Philadelphia', BWI: 'Baltimore',
  DCA: 'Washington National', IAD: 'Washington Dulles', CLT: 'Charlotte', RDU: 'Raleigh', RIC: 'Richmond', ORF: 'Norfolk',
  MIA: 'Miami', FLL: 'Fort Lauderdale', MCO: 'Orlando', TPA: 'Tampa', RSW: 'Fort Myers', PBI: 'West Palm Beach', SRQ: 'Sarasota', JAX: 'Jacksonville',
  BNA: 'Nashville', MEM: 'Memphis', MSY: 'New Orleans', BHM: 'Birmingham', CHS: 'Charleston', SAV: 'Savannah',
  STL: 'St. Louis', MCI: 'Kansas City', IND: 'Indianapolis', SBN: 'South Bend', FWA: 'Fort Wayne',
  CMH: 'Columbus', CVG: 'Cincinnati', CLE: 'Cleveland', PIT: 'Pittsburgh', SDF: 'Louisville', LEX: 'Lexington',
  BUF: 'Buffalo', ROC: 'Rochester', SYR: 'Syracuse', ALB: 'Albany', BDL: 'Hartford', PVD: 'Providence', MHT: 'Manchester', PWM: 'Portland', BTV: 'Burlington',
  SJU: 'San Juan', YYZ: 'Toronto', YVR: 'Vancouver', YUL: 'Montreal', YYC: 'Calgary', YOW: 'Ottawa',
  MEX: 'Mexico City', CUN: 'Cancun', GDL: 'Guadalajara', SJD: 'Los Cabos', PVR: 'Puerto Vallarta',
  LHR: 'London', LGW: 'London Gatwick', MAN: 'Manchester', DUB: 'Dublin', CDG: 'Paris', AMS: 'Amsterdam', FRA: 'Frankfurt', MUC: 'Munich',
  MAD: 'Madrid', BCN: 'Barcelona', FCO: 'Rome', ZRH: 'Zurich', VIE: 'Vienna', CPH: 'Copenhagen', ARN: 'Stockholm', IST: 'Istanbul',
  DOH: 'Doha', DXB: 'Dubai', AUH: 'Abu Dhabi', HND: 'Tokyo', NRT: 'Tokyo Narita', ICN: 'Seoul', HKG: 'Hong Kong', SIN: 'Singapore', TPE: 'Taipei', SYD: 'Sydney', AKL: 'Auckland',
};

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
      adaptivePolling: true,
      activePollIntervalSeconds: 20,
      idlePollIntervalSeconds: 60,
      quietPollIntervalSeconds: 90,
      cooldownMinutes: 15,
      apiProvider: 'auto', // 'auto' (adsb.fi -> adsb.lol -> opensky) | 'adsb.fi' | 'adsb.lol' | 'opensky'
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

function detectEmergencyStatus(squawkRaw, emergencyRaw) {
  const squawk = String(squawkRaw || '').trim();
  const em = String(emergencyRaw || '').trim().toLowerCase();

  if (squawk === '7700' || em === 'general') {
    return {
      isEmergency: true,
      emergencyCode: squawk || '7700',
      emergencyLabel: squawk === '7700' ? 'General Emergency (Squawk 7700)' : 'General Emergency',
      spokenEmergency: squawk === '7700' ? 'General emergency, squawk 7700' : 'General emergency',
    };
  }
  if (squawk === '7600' || em === 'nordo') {
    return {
      isEmergency: true,
      emergencyCode: squawk || '7600',
      emergencyLabel: squawk === '7600' ? 'Radio Failure (Squawk 7600)' : 'Radio Failure Emergency',
      spokenEmergency: squawk === '7600' ? 'Radio failure emergency, squawk 7600' : 'Radio failure emergency',
    };
  }
  if (squawk === '7500' || em === 'unlawful') {
    return {
      isEmergency: true,
      emergencyCode: squawk || '7500',
      emergencyLabel: squawk === '7500' ? 'Hijacking Emergency (Squawk 7500)' : 'Unlawful Interference Emergency',
      spokenEmergency: squawk === '7500' ? 'Hijacking emergency, squawk 7500' : 'Unlawful interference emergency',
    };
  }
  if (em === 'minfuel') {
    return {
      isEmergency: true,
      emergencyCode: squawk || 'minfuel',
      emergencyLabel: 'Minimum Fuel Emergency',
      spokenEmergency: 'Minimum fuel emergency',
    };
  }
  if (em === 'lifeguard') {
    return {
      isEmergency: true,
      emergencyCode: squawk || 'lifeguard',
      emergencyLabel: 'Medical Emergency (Lifeguard)',
      spokenEmergency: 'Medical emergency lifeguard flight',
    };
  }
  if (em === 'downed') {
    return {
      isEmergency: true,
      emergencyCode: squawk || 'downed',
      emergencyLabel: 'Downed Aircraft Emergency',
      spokenEmergency: 'Downed aircraft emergency',
    };
  }
  if (em && em !== 'none' && em !== '0' && em !== 'no_emergency' && em !== 'normal') {
    return {
      isEmergency: true,
      emergencyCode: squawk || em,
      emergencyLabel: `Emergency (${em.toUpperCase()})`,
      spokenEmergency: `Emergency status ${em}`,
    };
  }
  return {
    isEmergency: false,
    emergencyCode: '',
    emergencyLabel: '',
    spokenEmergency: '',
  };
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
  const squawk = String(raw.squawk || '').trim();
  const emergency = String(raw.emergency || '').trim();
  const emInfo = detectEmergencyStatus(squawk, emergency);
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
    squawk,
    emergency,
    isEmergency: emInfo.isEmergency,
    emergencyCode: emInfo.emergencyCode,
    emergencyLabel: emInfo.emergencyLabel,
    spokenEmergency: emInfo.spokenEmergency,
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

function cleanSpokenCity(name) {
  const s = String(name || '').trim();
  if (!s) return '';
  // e.g. "Cincinnati / Covington" -> "Cincinnati"
  return s.split(/\s*\/\s*/)[0].trim();
}

function abbreviateSpokenAircraftModel(model) {
  const raw = String(model || '').trim();
  if (!raw) return '';
  const totalSeps = (raw.match(/[-/]/g) || []).length;
  if (totalSeps <= 1) return raw;

  const normalized = raw
    .replace(/\s*\/\s*/g, '/')
    .replace(/(\w)\s*-\s*(\d)/g, '$1-$2');

  return normalized
    .split(/\s+/)
    .map((token) => {
      let t = token;
      const slashIdx = t.indexOf('/');
      if (slashIdx > 0) {
        t = t.slice(0, slashIdx);
      }
      const dashParts = t.split('-').filter(Boolean);
      if (dashParts.length > 2) {
        t = `${dashParts[0]}-${dashParts[1]}`;
      }
      return t;
    })
    .filter(Boolean)
    .join(' ')
    .trim();
}

function formatFlightRouteText(route) {
  if (!route) return '';
  const orig = cleanSpokenCity(route.originName || route.originCode || '');
  const dest = cleanSpokenCity(route.destinationName || route.destinationCode || '');
  if (orig && dest) return `travelling from ${orig} to ${dest}`;
  if (dest) return `headed to ${dest}`;
  if (orig) return `departing ${orig}`;
  return '';
}

function formatAnnouncement(aircraft, style = 'detailed') {
  const identity = aircraft.airlineName && aircraft.flightNumber
    ? `${aircraft.airlineName} Flight ${aircraft.flightNumber}`
    : aircraft.callsign && aircraft.callsign !== 'UNKNOWN'
    ? `Flight ${aircraft.callsign}`
    : 'An aircraft';

  const routeText = formatFlightRouteText(aircraft.route);
  const distText =
    aircraft.distanceMiles < 0.25
      ? 'directly overhead'
      : `${aircraft.distanceMiles.toFixed(1)} miles ${aircraft.compassFull}`;
  const altText =
    aircraft.altitudeFeet !== null && aircraft.altitudeFeet !== undefined
      ? `at ${Math.round(aircraft.altitudeFeet / 100) * 100} feet`
      : '';

  const emInfo = aircraft.isEmergency
    ? {
        isEmergency: true,
        spokenEmergency: aircraft.spokenEmergency || aircraft.emergencyLabel || 'Emergency status declared',
      }
    : detectEmergencyStatus(aircraft.squawk, aircraft.emergency);

  const spokenModel = abbreviateSpokenAircraftModel(aircraft.aircraftModel);

  if (emInfo.isEmergency) {
    const emParts = [
      `EMERGENCY ALERT! EMERGENCY ALERT! ${emInfo.spokenEmergency}!`,
      `Flight overhead — ${identity}`,
    ];
    if (spokenModel) emParts.push(spokenModel);
    if (routeText) emParts.push(routeText);
    const posClause = [`passing ${distText}`, altText].filter(Boolean).join(' ');
    if (posClause) emParts.push(posClause);
    return emParts.join(', ').replace('!, ', '! ') + '!';
  }

  if (style === 'concise') {
    if (routeText) {
      return `Flight overhead — ${identity}, ${routeText}.`;
    }
    return [
      `Flight overhead — ${identity},`,
      distText,
      altText,
    ]
      .filter(Boolean)
      .join(' ')
      .replace(/\s+,/g, ',') + '.';
  }

  const parts = [`Flight overhead — ${identity}`];
  if (spokenModel) {
    parts.push(spokenModel);
  }
  if (routeText) {
    parts.push(routeText);
  } else {
    const posClause = [`passing ${distText}`, altText].filter(Boolean).join(' ');
    if (posClause) parts.push(posClause);
  }

  return parts.join(', ') + '.';
}

const PROVIDER_DAILY_BUDGETS = {
  'adsb.fi': 40000,   // ~1 req/s (~86,400/day allowed); 40k cap keeps us well below half
  'adsb.lol': 450,    // 500/day keyless cap -> stop at 450 safety threshold
  opensky: 350,       // 400 credits/day anonymous -> stop at 350 safety threshold
  'fr24-live': 2500,  // only queried for new uncached flights
  adsbdb: 500,
  hexdb: 500,
  nominatim: 500,
  'us-census': 500,
};

class ApiUsageTracker {
  constructor(options = {}) {
    this.configDir = options.configDir || null;
    this.usageFile = this.configDir ? path.join(this.configDir, 'nearby-flight-api-usage.json') : null;
    this.nowFn = options.nowFn || (() => new Date());
    this.state = this._load();
  }

  _todayKey() {
    return this.nowFn().toISOString().slice(0, 10);
  }

  _defaultState() {
    return {
      todayDate: this._todayKey(),
      totalCallsToday: 0,
      totalCallsLifetime: 0,
      totalErrorsToday: 0,
      providers: {},
    };
  }

  _load() {
    const def = this._defaultState();
    if (!this.usageFile) return def;
    try {
      if (fs.existsSync(this.usageFile)) {
        const parsed = JSON.parse(fs.readFileSync(this.usageFile, 'utf8'));
        const merged = { ...def, ...parsed, providers: parsed?.providers || {} };
        this._rolloverIfNeeded(merged);
        return merged;
      }
    } catch {}
    return def;
  }

  _save() {
    if (!this.usageFile) return;
    try {
      fs.mkdirSync(this.configDir, { recursive: true });
      fs.writeFileSync(this.usageFile, JSON.stringify(this.state, null, 2));
    } catch {}
  }

  _rolloverIfNeeded(st = this.state) {
    const today = this._todayKey();
    if (st.todayDate !== today) {
      st.todayDate = today;
      st.totalCallsToday = 0;
      st.totalErrorsToday = 0;
      for (const prov of Object.values(st.providers)) {
        if (prov && typeof prov === 'object') {
          prov.callsToday = 0;
          prov.errorsToday = 0;
          prov.backoffUntil = null;
        }
      }
    }
  }

  _ensureProvider(provider) {
    this._rolloverIfNeeded();
    if (!this.state.providers[provider]) {
      this.state.providers[provider] = {
        callsToday: 0,
        callsLifetime: 0,
        errorsToday: 0,
        lastCallAt: null,
        dailyBudget: PROVIDER_DAILY_BUDGETS[provider] || 1000,
        rateLimitLimit: null,
        rateLimitRemaining: null,
        rateLimitResetAt: null,
        backoffUntil: null,
      };
    }
    this.state.providers[provider].dailyBudget = PROVIDER_DAILY_BUDGETS[provider] || 1000;
    return this.state.providers[provider];
  }

  canCall(provider) {
    const rec = this._ensureProvider(provider);
    const nowMs = this.nowFn().getTime();
    if (rec.backoffUntil && nowMs < Date.parse(rec.backoffUntil)) {
      return { allowed: false, reason: `backed_off_until_${rec.backoffUntil}` };
    }
    if (rec.callsToday >= rec.dailyBudget) {
      return { allowed: false, reason: `daily_budget_reached_${rec.callsToday}/${rec.dailyBudget}` };
    }
    if (typeof rec.rateLimitRemaining === 'number' && rec.rateLimitRemaining <= 15) {
      if (!rec.rateLimitResetAt || nowMs < Date.parse(rec.rateLimitResetAt)) {
        return { allowed: false, reason: `ratelimit_buffer_reached_${rec.rateLimitRemaining}_remaining` };
      }
    }
    return { allowed: true };
  }

  recordCall(provider, meta = {}) {
    if (!provider) return;
    const rec = this._ensureProvider(provider);
    const now = this.nowFn();
    const nowMs = now.getTime();

    rec.callsToday += 1;
    rec.callsLifetime += 1;
    rec.lastCallAt = now.toISOString();
    this.state.totalCallsToday += 1;
    this.state.totalCallsLifetime += 1;

    if (!meta.ok) {
      rec.errorsToday += 1;
      this.state.totalErrorsToday += 1;
    }

    if (typeof meta.rateLimitLimit === 'number' && Number.isFinite(meta.rateLimitLimit)) {
      rec.rateLimitLimit = meta.rateLimitLimit;
    }
    if (typeof meta.rateLimitRemaining === 'number' && Number.isFinite(meta.rateLimitRemaining)) {
      rec.rateLimitRemaining = meta.rateLimitRemaining;
    }
    if (typeof meta.rateLimitResetSec === 'number' && Number.isFinite(meta.rateLimitResetSec) && meta.rateLimitResetSec > 0) {
      rec.rateLimitResetAt = new Date(nowMs + meta.rateLimitResetSec * 1000).toISOString();
    }

    if (meta.status === 429) {
      const waitSec =
        typeof meta.rateLimitResetSec === 'number' && meta.rateLimitResetSec > 0
          ? Math.min(meta.rateLimitResetSec, 6 * 3600)
          : 15 * 60;
      rec.backoffUntil = new Date(nowMs + waitSec * 1000).toISOString();
    } else if (typeof rec.rateLimitRemaining === 'number' && rec.rateLimitRemaining <= 15 && rec.rateLimitResetAt) {
      rec.backoffUntil = rec.rateLimitResetAt;
    } else if (meta.ok) {
      rec.backoffUntil = null;
    }

    this._save();
  }

  getSnapshot() {
    this._rolloverIfNeeded();
    return {
      todayDate: this.state.todayDate,
      totalCallsToday: this.state.totalCallsToday,
      totalCallsLifetime: this.state.totalCallsLifetime,
      totalErrorsToday: this.state.totalErrorsToday,
      providers: JSON.parse(JSON.stringify(this.state.providers)),
    };
  }
}

function parseRateLimitHeaders(res) {
  const getH = (name) => {
    try {
      return res?.headers && typeof res.headers.get === 'function' ? res.headers.get(name) : null;
    } catch {
      return null;
    }
  };
  const rawLimit = getH('x-ratelimit-limit');
  const rawRem = getH('x-ratelimit-remaining');
  const rawReset = getH('x-ratelimit-reset') || getH('retry-after');
  const rateLimitLimit = rawLimit ? Number(String(rawLimit).split(',')[0].trim()) : null;
  const rateLimitRemaining = rawRem !== null && rawRem !== '' ? Number(rawRem) : null;
  const rateLimitResetSec = rawReset ? Number(rawReset) : null;
  return {
    rateLimitLimit: Number.isFinite(rateLimitLimit) ? rateLimitLimit : null,
    rateLimitRemaining: Number.isFinite(rateLimitRemaining) ? rateLimitRemaining : null,
    rateLimitResetSec: Number.isFinite(rateLimitResetSec) ? rateLimitResetSec : null,
  };
}

async function fetchJsonWithTimeout(
  url,
  options = {},
  timeoutMs = 9000,
  fetchImpl = globalThis.fetch,
  usageTracker = null,
  providerName = null
) {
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
    const rl = parseRateLimitHeaders(res);
    if (usageTracker && providerName) {
      usageTracker.recordCall(providerName, { ok: Boolean(res.ok), status: res.status, ...rl });
    }
    if (!res.ok) {
      throw new Error(`HTTP ${res.status} from ${new URL(url).hostname}`);
    }
    return await res.json();
  } catch (err) {
    if (usageTracker && providerName && !String(err.message || '').startsWith('HTTP ')) {
      usageTracker.recordCall(providerName, { ok: false, status: 0 });
    }
    throw err;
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
  const usageTracker = options.usageTracker || null;
  const errors = [];

  // 1. Primary: OpenStreetMap Nominatim
  try {
    const url = `https://nominatim.openstreetmap.org/search?format=jsonv2&limit=5&addressdetails=1&q=${encodeURIComponent(query)}`;
    const rows = await fetchJsonWithTimeout(url, {}, 9000, fetchImpl, usageTracker, 'nominatim');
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
    const data = await fetchJsonWithTimeout(url, {}, 9000, fetchImpl, usageTracker, 'us-census');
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

async function fetchFromAdsbLol(lat, lon, radiusNm, fetchImpl, usageTracker = null) {
  const dist = Math.max(1, Math.min(250, Math.ceil(radiusNm)));
  const url = `https://api.adsb.lol/v2/point/${lat.toFixed(5)}/${lon.toFixed(5)}/${dist}`;
  const data = await fetchJsonWithTimeout(url, {}, 9000, fetchImpl, usageTracker, 'adsb.lol');
  const rawList = Array.isArray(data?.ac) ? data.ac : [];
  return {
    provider: 'adsb.lol',
    aircraft: rawList.map((r) => normalizeAdsbAircraft(r, lat, lon)).filter(Boolean),
  };
}

async function fetchFromAdsbFi(lat, lon, radiusNm, fetchImpl, usageTracker = null) {
  const dist = Math.max(1, Math.min(250, Math.ceil(radiusNm)));
  const url = `https://opendata.adsb.fi/api/v3/lat/${lat.toFixed(5)}/lon/${lon.toFixed(5)}/dist/${dist}`;
  const data = await fetchJsonWithTimeout(url, {}, 9000, fetchImpl, usageTracker, 'adsb.fi');
  const rawList = Array.isArray(data?.ac) ? data.ac : Array.isArray(data?.aircraft) ? data.aircraft : [];
  return {
    provider: 'adsb.fi',
    aircraft: rawList.map((r) => normalizeAdsbAircraft(r, lat, lon)).filter(Boolean),
  };
}

async function fetchFromOpenSky(lat, lon, radiusNm, fetchImpl, usageTracker = null) {
  const radiusMiles = radiusNm * NM_TO_MILES;
  const latDelta = radiusMiles / 69.0;
  const lonDelta = radiusMiles / (69.0 * Math.max(0.2, Math.cos(toRad(lat))));
  const url =
    `https://opensky-network.org/api/states/all` +
    `?lamin=${(lat - latDelta).toFixed(4)}&lomin=${(lon - lonDelta).toFixed(4)}` +
    `&lamax=${(lat + latDelta).toFixed(4)}&lomax=${(lon + lonDelta).toFixed(4)}`;
  const data = await fetchJsonWithTimeout(url, {}, 10000, fetchImpl, usageTracker, 'opensky');
  const states = Array.isArray(data?.states) ? data.states : [];
  return {
    provider: 'opensky',
    aircraft: states.map((s) => normalizeOpenSkyState(s, lat, lon)).filter(Boolean),
  };
}

async function fetchNearbyFlights(lat, lon, radiusMiles = 15, options = {}) {
  const fetchImpl = options.fetchImpl || globalThis.fetch;
  const usageTracker = options.usageTracker || null;
  const preferred = options.provider || 'auto';
  const radiusNm = Math.max(2, Math.min(250, radiusMiles * MILES_TO_NM));

  // Auto defaults to adsb.fi (~86,400/day, 1 req/s) first, preserving adsb.lol (500/day) & OpenSky (400/day) as fallbacks
  const order =
    preferred === 'adsb.lol'
      ? ['adsb.lol', 'adsb.fi', 'opensky']
      : preferred === 'adsb.fi'
      ? ['adsb.fi', 'adsb.lol', 'opensky']
      : preferred === 'opensky'
      ? ['opensky', 'adsb.fi', 'adsb.lol']
      : ['adsb.fi', 'adsb.lol', 'opensky'];

  const errors = [];
  for (const prov of order) {
    if (usageTracker) {
      const check = usageTracker.canCall(prov);
      if (!check.allowed) {
        errors.push(`${prov}: skipped (${check.reason})`);
        continue;
      }
    }
    try {
      let result;
      if (prov === 'adsb.lol') result = await fetchFromAdsbLol(lat, lon, radiusNm, fetchImpl, usageTracker);
      else if (prov === 'adsb.fi') result = await fetchFromAdsbFi(lat, lon, radiusNm, fetchImpl, usageTracker);
      else result = await fetchFromOpenSky(lat, lon, radiusNm, fetchImpl, usageTracker);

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

function isRouteGeographicallyPlausible(planeLat, planeLon, origLat, origLon, destLat, destLon) {
  if (
    !isValidCoord(planeLat, planeLon) ||
    !isValidCoord(origLat, origLon) ||
    !isValidCoord(destLat, destLon)
  ) {
    return true;
  }
  const directMiles = haversineMiles(origLat, origLon, destLat, destLon);
  const dOrig = haversineMiles(origLat, origLon, planeLat, planeLon);
  const dDest = haversineMiles(planeLat, planeLon, destLat, destLon);
  // Allow reasonable routing / holding detour, but reject completely unrelated routes (e.g. EWR->TPA when plane is in MSN)
  const maxAllowed = Math.max(directMiles * 1.35 + 150, 220);
  return dOrig + dDest <= maxAllowed;
}

async function resolveAirportInfo(code, airportCache, fetchImpl, usageTracker = null) {
  const iata = String(code || '').trim().toUpperCase();
  if (!iata) return null;
  if (airportCache && airportCache.has(iata)) {
    return airportCache.get(iata);
  }
  const knownCity = AIRPORT_CITY_NAMES[iata] || '';
  let info = {
    iata,
    icao: '',
    city: knownCity || iata,
    airportName: knownCity ? `${knownCity} (${iata})` : iata,
    country: '',
    lat: null,
    lon: null,
  };
  if (!knownCity && (!usageTracker || usageTracker.canCall('hexdb').allowed)) {
    try {
      const data = await fetchJsonWithTimeout(
        `https://hexdb.io/api/v1/airport/iata/${encodeURIComponent(iata)}`,
        {},
        3500,
        fetchImpl,
        usageTracker,
        'hexdb'
      );
      if (data && data.airport) {
        const cleanedAirport = String(data.airport)
          .replace(/\s*\([^)]*\)\s*/g, ' ')
          .replace(/\s+(International|Regional|Municipal|Metropolitan|County)\s+Airport$/i, '')
          .replace(/\s+Airport$/i, '')
          .trim();
        info = {
          iata: data.iata || iata,
          icao: data.icao || '',
          city: knownCity || cleanedAirport || iata,
          airportName: data.airport,
          country: data.country_code || '',
          lat: typeof data.latitude === 'number' ? data.latitude : null,
          lon: typeof data.longitude === 'number' ? data.longitude : null,
        };
      }
    } catch {}
  }
  if (airportCache) airportCache.set(iata, info);
  return info;
}

async function fetchLiveZoneRoutesFromFr24(lat, lon, radiusMiles, fetchImpl, usageTracker = null) {
  const byHex = new Map();
  const byCallsign = new Map();
  if (!isValidCoord(lat, lon)) return { byHex, byCallsign };
  if (usageTracker && !usageTracker.canCall('fr24-live').allowed) return { byHex, byCallsign };

  const padMiles = Math.max(radiusMiles + 10, 25);
  const latDelta = padMiles / 69.0;
  const lonDelta = padMiles / (69.0 * Math.max(0.2, Math.cos(toRad(lat))));
  const bounds = [
    (lat + latDelta).toFixed(3),
    (lat - latDelta).toFixed(3),
    (lon - lonDelta).toFixed(3),
    (lon + lonDelta).toFixed(3),
  ].join(',');

  const url = `https://data-cloud.flightradar24.com/zones/fcgi/feed.js?bounds=${bounds}&faa=1&satellite=1&mlat=1&flarm=1&adsb=1&gnd=1&air=1&vehicles=0&estimated=1`;
  const data = await fetchJsonWithTimeout(
    url,
    {
      headers: {
        'User-Agent': 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 Chrome/128.0.0.0 Safari/537.36',
      },
    },
    5000,
    fetchImpl,
    usageTracker,
    'fr24-live'
  );

  if (!data || typeof data !== 'object') return { byHex, byCallsign };

  for (const [key, val] of Object.entries(data)) {
    if (key === 'full_count' || key === 'version' || !Array.isArray(val) || val.length < 17) continue;
    const hex = String(val[0] || '').trim().toLowerCase();
    const origCode = String(val[11] || '').trim().toUpperCase();
    const destCode = String(val[12] || '').trim().toUpperCase();
    const marketingFlight = String(val[13] || '').trim().toUpperCase();
    const callsign = String(val[16] || '').trim().toUpperCase();
    if (!origCode && !destCode) continue;

    const rec = {
      hex,
      callsign,
      marketingFlight,
      originCode: origCode,
      destinationCode: destCode,
    };
    if (hex) byHex.set(hex, rec);
    if (callsign) byCallsign.set(callsign, rec);
  }

  return { byHex, byCallsign };
}

async function lookupRouteFromAdsbDb(callsign, planeLat, planeLon, fetchImpl, usageTracker = null) {
  if (usageTracker && !usageTracker.canCall('adsbdb').allowed) return null;
  const url = `https://api.adsbdb.com/v0/callsign/${encodeURIComponent(callsign)}`;
  const data = await fetchJsonWithTimeout(url, {}, 4500, fetchImpl, usageTracker, 'adsbdb');
  const fr = data?.response?.flightroute;
  if (!fr || typeof fr !== 'object') return null;
  const orig = fr.origin || null;
  const dest = fr.destination || null;
  if (!orig && !dest) return null;

  // Guard against stale callsign-number reuse (e.g. airline reassigned flight number to a different route)
  if (
    orig &&
    dest &&
    !isRouteGeographicallyPlausible(
      planeLat,
      planeLon,
      Number(orig.latitude),
      Number(orig.longitude),
      Number(dest.latitude),
      Number(dest.longitude)
    )
  ) {
    return null;
  }

  const origCode = orig?.iata_code || orig?.icao_code || '';
  const destCode = dest?.iata_code || dest?.icao_code || '';
  return {
    provider: 'adsbdb',
    airlineName: fr.airline?.name || '',
    callsignIata: fr.callsign_iata || '',
    airportCodes: [origCode, destCode].filter(Boolean).join('-'),
    originCode: origCode,
    originIcao: orig?.icao_code || '',
    originIata: orig?.iata_code || '',
    originName: AIRPORT_CITY_NAMES[origCode] || orig?.municipality || orig?.name || origCode,
    originAirportName: orig?.name || '',
    originCountry: orig?.country_iso_name || orig?.country_name || '',
    destinationCode: destCode,
    destinationIcao: dest?.icao_code || '',
    destinationIata: dest?.iata_code || '',
    destinationName: AIRPORT_CITY_NAMES[destCode] || dest?.municipality || dest?.name || destCode,
    destinationAirportName: dest?.name || '',
    destinationCountry: dest?.country_iso_name || dest?.country_name || '',
  };
}

async function lookupRouteFromHexDb(callsign, fetchImpl) {
  const url = `https://hexdb.io/api/v1/route/iata/${encodeURIComponent(callsign)}`;
  const data = await fetchJsonWithTimeout(url, {}, 4500, fetchImpl);
  const routeStr = String(data?.route || '').trim();
  if (!routeStr || !routeStr.includes('-')) return null;
  const parts = routeStr.split('-').map((s) => s.trim()).filter(Boolean);
  if (parts.length < 2) return null;
  const origCode = parts[0];
  const destCode = parts[parts.length - 1];

  // Try to enrich IATA airport codes with names from hexdb
  const fetchAirport = async (code) => {
    try {
      return await fetchJsonWithTimeout(`https://hexdb.io/api/v1/airport/iata/${encodeURIComponent(code)}`, {}, 3500, fetchImpl);
    } catch {
      return null;
    }
  };
  const [origInfo, destInfo] = await Promise.all([fetchAirport(origCode), fetchAirport(destCode)]);

  return {
    provider: 'hexdb',
    airportCodes: routeStr,
    originCode: origInfo?.iata || origCode,
    originIcao: origInfo?.icao || '',
    originIata: origInfo?.iata || origCode,
    originName: origInfo?.region_name || origInfo?.airport || origCode,
    originAirportName: origInfo?.airport || '',
    originCountry: origInfo?.country_code || '',
    destinationCode: destInfo?.iata || destCode,
    destinationIcao: destInfo?.icao || '',
    destinationIata: destInfo?.iata || destCode,
    destinationName: destInfo?.region_name || destInfo?.airport || destCode,
    destinationAirportName: destInfo?.airport || '',
    destinationCountry: destInfo?.country_code || '',
  };
}

async function lookupAircraftMetadata(hex, options = {}) {
  const cleanHex = String(hex || '').trim().toLowerCase();
  if (!cleanHex || !/^[0-9a-f]{6}$/.test(cleanHex)) return null;
  const fetchImpl = options.fetchImpl || globalThis.fetch;
  const usageTracker = options.usageTracker || null;
  const cache = options.aircraftCache || null;
  const now = Date.now();
  const ttlMs = 6 * 60 * 60 * 1000;

  if (cache && cache.has(cleanHex)) {
    const cached = cache.get(cleanHex);
    if (now - cached.ts < ttlMs) return cached.meta;
  }

  if (usageTracker && !usageTracker.canCall('adsbdb').allowed) return null;

  try {
    const data = await fetchJsonWithTimeout(
      `https://api.adsbdb.com/v0/aircraft/${encodeURIComponent(cleanHex)}`,
      {},
      4500,
      fetchImpl,
      usageTracker,
      'adsbdb'
    );
    const ac = data?.response?.aircraft;
    if (!ac || typeof ac !== 'object') {
      if (cache) cache.set(cleanHex, { ts: now, meta: null });
      return null;
    }
    const meta = {
      manufacturer: String(ac.manufacturer || '').trim(),
      exactType: String(ac.type || '').trim(),
      icaoType: String(ac.icao_type || '').trim().toUpperCase(),
      registration: String(ac.registration || '').trim().toUpperCase(),
      registeredOwner: String(ac.registered_owner || '').trim(),
      ownerCountry: String(ac.registered_owner_country_name || ac.registered_owner_country_iso_name || '').trim(),
      photoUrl: String(ac.url_photo || '').trim(),
      photoThumbUrl: String(ac.url_photo_thumbnail || '').trim(),
      provider: 'adsbdb',
    };
    if (cache) cache.set(cleanHex, { ts: now, meta });
    return meta;
  } catch {
    return null;
  }
}

async function lookupFlightRoutes(aircraftList, options = {}) {
  const fetchImpl = options.fetchImpl || globalThis.fetch;
  const usageTracker = options.usageTracker || null;
  const cache = options.routeCache || new Map();
  const airportCache = options.airportCache || new Map();
  const homeLat = options.homeLat;
  const homeLon = options.homeLon;
  const radiusMiles = options.radiusMiles || 20;
  const now = Date.now();
  const positiveTtlMs = 20 * 60 * 1000;
  const negativeTtlMs = 5 * 60 * 1000;
  const toQuery = [];

  for (const ac of aircraftList) {
    if (!ac.callsign && !ac.hex) continue;
    const cacheKey = `${ac.hex || ''}:${ac.callsign || ''}`;
    const cached = cache.get(cacheKey);
    if (cached && now - cached.ts < (cached.route ? positiveTtlMs : negativeTtlMs)) {
      ac.route = cached.route;
      if (cached.route?.airlineName && !ac.airlineName) {
        ac.airlineName = cached.route.airlineName;
      }
    } else if (!toQuery.some((q) => `${q.hex || ''}:${q.callsign || ''}` === cacheKey)) {
      toQuery.push(ac);
    }
  }

  if (toQuery.length === 0) return;

  // #1 Primary: Real-time live origin/destination from Flightradar24 zone feed (single request for all aircraft!)
  const refLat = isValidCoord(homeLat, homeLon) ? homeLat : toQuery[0]?.lat;
  const refLon = isValidCoord(homeLat, homeLon) ? homeLon : toQuery[0]?.lon;
  let fr24 = { byHex: new Map(), byCallsign: new Map() };
  try {
    if (isValidCoord(refLat, refLon)) {
      fr24 = await fetchLiveZoneRoutesFromFr24(refLat, refLon, radiusMiles, fetchImpl, usageTracker);
    }
  } catch {}

  for (const ac of toQuery) {
    const match =
      (ac.hex && fr24.byHex.get(String(ac.hex).toLowerCase())) ||
      (ac.callsign && fr24.byCallsign.get(String(ac.callsign).toUpperCase()));
    if (match && (match.originCode || match.destinationCode)) {
      const [origInfo, destInfo] = await Promise.all([
        match.originCode ? resolveAirportInfo(match.originCode, airportCache, fetchImpl, usageTracker) : Promise.resolve(null),
        match.destinationCode ? resolveAirportInfo(match.destinationCode, airportCache, fetchImpl, usageTracker) : Promise.resolve(null),
      ]);
      const route = {
        provider: 'fr24-live',
        callsignIata: match.marketingFlight || '',
        airportCodes: [match.originCode, match.destinationCode].filter(Boolean).join('-'),
        originCode: match.originCode || '',
        originIcao: origInfo?.icao || '',
        originIata: origInfo?.iata || match.originCode || '',
        originName: origInfo?.city || match.originCode || '',
        originAirportName: origInfo?.airportName || '',
        originCountry: origInfo?.country || '',
        destinationCode: match.destinationCode || '',
        destinationIcao: destInfo?.icao || '',
        destinationIata: destInfo?.iata || match.destinationCode || '',
        destinationName: destInfo?.city || match.destinationCode || '',
        destinationAirportName: destInfo?.airportName || '',
        destinationCountry: destInfo?.country || '',
      };
      const cacheKey = `${ac.hex || ''}:${ac.callsign || ''}`;
      cache.set(cacheKey, { ts: now, route });
      for (const item of aircraftList) {
        if ((item.hex && item.hex === ac.hex) || (item.callsign && item.callsign === ac.callsign)) {
          item.route = route;
        }
      }
    }
  }

  // #2 Fallback: Geographically-validated adsbdb.com for commercial flights still missing a route
  const unresolvedCommercial = toQuery.filter((ac) => !ac.route && ac.isCommercial && ac.callsign).slice(0, 8);
  await Promise.all(
    unresolvedCommercial.map(async (ac) => {
      let route = null;
      try {
        route = await lookupRouteFromAdsbDb(ac.callsign, ac.lat, ac.lon, fetchImpl, usageTracker);
      } catch {}
      const cacheKey = `${ac.hex || ''}:${ac.callsign || ''}`;
      if (route) {
        cache.set(cacheKey, { ts: now, route });
        for (const item of aircraftList) {
          if (item.callsign === ac.callsign) {
            item.route = route;
            if (route.airlineName && !item.airlineName) {
              item.airlineName = route.airlineName;
            }
          }
        }
      } else {
        cache.set(cacheKey, { ts: now, route: null });
      }
    })
  );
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
    this.usageTracker = new ApiUsageTracker({ configDir: this.configDir, nowFn: this.nowFn });
    this.notifiedAircraft = new Map(); // key (hex or callsign) -> timestamp ms
    this.routeCache = new Map();
    this.aircraftCache = new Map();
    this.airportCache = new Map();

    this.pollTimer = null;
    this.isPolling = false;
    this.startedAt = Date.now();
    this.lastPollAt = null;
    this.lastProvider = null;
    this.lastError = null;
    this.lastPollFlights = [];
    this.totalPolls = 0;
    this.totalNotifications = this.history.length;
    this.currentPollIntervalSeconds = this.config.detection.pollIntervalSeconds;
    this.pollingMode = this.config.detection.adaptivePolling !== false ? 'adaptive-idle' : 'fixed';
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
    merged.detection.adaptivePolling = merged.detection.adaptivePolling !== false;
    merged.detection.activePollIntervalSeconds = Math.max(15, Math.min(120, Number(merged.detection.activePollIntervalSeconds) || 20));
    merged.detection.idlePollIntervalSeconds = Math.max(30, Math.min(300, Number(merged.detection.idlePollIntervalSeconds) || 60));
    merged.detection.quietPollIntervalSeconds = Math.max(45, Math.min(600, Number(merged.detection.quietPollIntervalSeconds) || 90));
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
      clearTimeout(this.pollTimer);
      this.pollTimer = null;
    }
  }

  _computeNextPollSchedule() {
    const det = this.config.detection || {};
    if (det.adaptivePolling === false) {
      return { seconds: det.pollIntervalSeconds || 30, mode: 'fixed' };
    }
    if (isWithinQuietHours(this.config.quietHours, this.nowFn())) {
      return { seconds: det.quietPollIntervalSeconds || 90, mode: 'adaptive-quiet' };
    }
    const hasNearbyActivity = this.lastPollFlights.length > 0;
    if (hasNearbyActivity) {
      return { seconds: det.activePollIntervalSeconds || 20, mode: 'adaptive-active' };
    }
    return { seconds: det.idlePollIntervalSeconds || 60, mode: 'adaptive-idle' };
  }

  _reschedule() {
    this.stop();
    if (!this.isActive()) {
      return;
    }
    const next = this._computeNextPollSchedule();
    this.currentPollIntervalSeconds = next.seconds;
    this.pollingMode = next.mode;
    this.pollTimer = setTimeout(async () => {
      this.pollTimer = null;
      try {
        await this.pollOnce();
      } catch (err) {
        this.lastError = err.message;
        console.warn('[NearbyFlight] Poll error:', err.message);
      } finally {
        if (this.isActive()) {
          this._reschedule();
        }
      }
    }, next.seconds * 1000);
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
      const geo = await geocodeAddress(addr, { fetchImpl: this.fetchImpl, usageTracker: this.usageTracker });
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
        usageTracker: this.usageTracker,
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

      // Enrich audible flights and nearby flights with live origin/destination route info
      if (this.config.detection.lookupRoutes && evaluated.length > 0) {
        const toEnrich = [
          ...audibleNew,
          ...evaluated.filter((ac) => !ac.audible).slice(0, 15),
        ];
        if (toEnrich.length > 0) {
          await lookupFlightRoutes(toEnrich, {
            fetchImpl: this.fetchImpl,
            usageTracker: this.usageTracker,
            routeCache: this.routeCache,
            airportCache: this.airportCache,
            homeLat: lat,
            homeLon: lon,
            radiusMiles: radarRadius,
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

      // Emergency flights overhead/nearby always trigger loudly, bypassing quiet hours & normal cooldown
      const emergencyRadius = Math.max(this.config.detection.maxDistanceMiles, 6.0);
      const emergencyNew = evaluated.filter((ac) => {
        if (!ac.isEmergency || ac.onGround) return false;
        if (ac.distanceMiles > emergencyRadius) return false;
        const emKey = `emergency:${ac.hex || ac.callsign}`;
        const lastEmAt = this.notifiedAircraft.get(emKey) || null;
        return !(lastEmAt && nowMs - lastEmAt < cooldownMs);
      });

      const normalQueue = !quiet ? audibleNew.filter((ac) => !emergencyNew.includes(ac)) : [];
      const toAnnounce = [...emergencyNew, ...normalQueue].slice(0, Math.max(2, emergencyNew.length));

      if (allowNotify && toAnnounce.length > 0) {
        for (const ac of toAnnounce) {
          const isEm = Boolean(ac.isEmergency);
          const key = ac.hex || ac.callsign;
          const message = formatAnnouncement(ac, this.config.detection.announcementStyle);
          const target = this.config.speaker.target;
          let delivery = { ok: false, error: 'Speaker bridge not attached' };

          if (this.speakerBridge) {
            try {
              delivery = await this.speakerBridge.announce(target, message, {
                voice: this.config.speaker.voice,
                engine: this.config.speaker.engine,
                prependChime: isEm ? true : this.config.speaker.prependChime,
                volume: isEm ? Math.max(95, Number(this.config.speaker.volume) || 0) : this.config.speaker.volume,
                isEmergency: isEm,
                title: isEm ? `EMERGENCY FLIGHT ALERT: ${ac.callsign}` : `Overhead Flight: ${ac.callsign}`,
              });
            } catch (err) {
              delivery = { ok: false, error: err.message };
            }
          }

          this.notifiedAircraft.set(key, nowMs);
          if (isEm) {
            this.notifiedAircraft.set(`emergency:${key}`, nowMs);
          }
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
            isEmergency: isEm,
            emergencyCode: ac.emergencyCode || '',
            emergencyLabel: ac.emergencyLabel || '',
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
      currentPollIntervalSeconds: this.currentPollIntervalSeconds,
      pollingMode: this.pollingMode,
      apiUsage: this.usageTracker.getSnapshot(),
      config: this.config,
      flights: this.lastPollFlights,
      history: this.history.slice(0, 60),
    };
  }
}

module.exports = {
  DEFAULT_SERVICE_PORT,
  PROVIDER_DAILY_BUDGETS,
  ApiUsageTracker,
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
  abbreviateSpokenAircraftModel,
  isWithinQuietHours,
  detectEmergencyStatus,
  normalizeAdsbAircraft,
  normalizeOpenSkyState,
  evaluateAircraftAudibility,
  formatAnnouncement,
  geocodeAddress,
  fetchNearbyFlights,
  lookupFlightRoutes,
  lookupAircraftMetadata,
  isRouteGeographicallyPlausible,
  NearbyFlightServiceEngine,
};
