'use strict';

/**
 * RobOS iPad Developer Mode & Sideload Engine (`robos-lib/ipad-engine`)
 *
 * Enables building, signing, and sideloading native iPadOS apps directly from
 * Linux (Ubuntu / Debian) over USB in Developer Mode using:
 *   - `usbmuxd` + `libimobiledevice-utils` (`idevice_id`, `ideviceinfo`, `idevicepair`)
 *   - `ideviceinstaller` (inspect installed apps on the connected iPad)
 *   - `xtool` (cross-platform Xcode replacement for SwiftPM -> iOS `.app`/`.ipa` build,
 *     Free or Paid Apple ID code-signing, and USB installation)
 *   - `Swift 6` toolchain (`swiftly` / `~/.local/share/swiftly/bin`) + Darwin iOS SDK
 *   - Optional `SideStore` (`SideStore.ipa` + `iloader`) for Free Apple ID on-device
 *     7-day auto-refresh over Wi-Fi
 *   - Optional Zero-Expiry Apple Configuration Profile (`.mobileconfig` WebClips)
 *     and Companion LAN Installer HTTP Server (`:19238`)
 */

const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const http = require('node:http');
const https = require('node:https');
const crypto = require('node:crypto');
const zlib = require('node:zlib');
const { spawnSync, spawn } = require('node:child_process');

const DEFAULT_COMPANION_PORT = 19238;
const FREE_APPLE_ID_MAX_SLOTS = 3;
const FREE_APPLE_ID_EXPIRY_DAYS = 7;
const PAID_APPLE_ID_EXPIRY_DAYS = 365;
const SIDESTORE_BUNDLE_ID = 'com.SideStore.SideStore';
const SIDESTORE_RELEASE_URL = 'https://github.com/SideStore/SideStore/releases/download/0.6.4/SideStore.ipa';
const PREBUILT_IPA_RELEASE_BASE = process.env.ROBOS_IPAD_PREBUILT_BASE || 'https://github.com/nddipiazza/robos/releases/download/ipad-apps-latest';

const IPAD_MODEL_NAMES = {
  'iPad8,1': 'iPad Pro 11-inch (1st Gen)',
  'iPad8,2': 'iPad Pro 11-inch (1st Gen, 1TB)',
  'iPad8,3': 'iPad Pro 11-inch (1st Gen, Cellular)',
  'iPad8,4': 'iPad Pro 11-inch (1st Gen, 1TB Cellular)',
  'iPad8,5': 'iPad Pro 12.9-inch (3rd Gen)',
  'iPad8,6': 'iPad Pro 12.9-inch (3rd Gen, 1TB)',
  'iPad8,7': 'iPad Pro 12.9-inch (3rd Gen, Cellular)',
  'iPad8,8': 'iPad Pro 12.9-inch (3rd Gen, 1TB Cellular)',
  'iPad8,9': 'iPad Pro 11-inch (2nd Gen)',
  'iPad8,10': 'iPad Pro 11-inch (2nd Gen, Cellular)',
  'iPad8,11': 'iPad Pro 12.9-inch (4th Gen)',
  'iPad8,12': 'iPad Pro 12.9-inch (4th Gen, Cellular)',
  'iPad11,6': 'iPad (8th Gen)',
  'iPad11,7': 'iPad (8th Gen, Cellular)',
  'iPad12,1': 'iPad (9th Gen)',
  'iPad12,2': 'iPad (9th Gen, Cellular)',
  'iPad13,1': 'iPad Air (4th Gen)',
  'iPad13,2': 'iPad Air (4th Gen, Cellular)',
  'iPad13,4': 'iPad Pro 11-inch (3rd Gen, M1)',
  'iPad13,5': 'iPad Pro 11-inch (3rd Gen, M1)',
  'iPad13,8': 'iPad Pro 12.9-inch (5th Gen, M1)',
  'iPad13,16': 'iPad Air (5th Gen, M1)',
  'iPad13,18': 'iPad (10th Gen)',
  'iPad14,1': 'iPad mini (6th Gen)',
  'iPad14,3': 'iPad Pro 11-inch (4th Gen, M2)',
  'iPad14,5': 'iPad Pro 12.9-inch (6th Gen, M2)',
  'iPad14,8': 'iPad Air 11-inch (M2)',
  'iPad14,10': 'iPad Air 13-inch (M2)',
  'iPad16,1': 'iPad mini (A17 Pro)',
  'iPad16,3': 'iPad Pro 11-inch (M4)',
  'iPad16,5': 'iPad Pro 13-inch (M4)',
};

const ROBOS_WEB_EXPERIENCES = [
  {
    id: 'movie-player',
    title: 'Movie Player',
    subtitle: 'Cinema & TV Shows from RobOS Media Server (:19234)',
    port: 19234,
    path: '/movie-player/',
    sfSymbol: 'film.fill',
    accentRgb: [56, 189, 248],
  },
  {
    id: 'audio-player',
    title: 'Audio Player',
    subtitle: 'Music Library, Playlists & Streaming from RobOS Server (:19234)',
    port: 19234,
    path: '/audio-player/',
    sfSymbol: 'music.note.list',
    accentRgb: [244, 114, 182],
  },
  {
    id: 'ereader',
    title: 'eBook Reader',
    subtitle: 'EPUB, PDF & Kindle 2-Page Spread + Calibre OPDS (:19236)',
    port: 19236,
    path: '/',
    sfSymbol: 'book.pages.fill',
    accentRgb: [52, 211, 153],
  },
  {
    id: 'media-server',
    title: 'RobOS Media',
    subtitle: 'All-in-One Launch Portal for Movies, Music & Books (:19234)',
    port: 19234,
    path: '/',
    sfSymbol: 'play.tv.fill',
    accentRgb: [232, 163, 61],
  },
  {
    id: 'shopping-lists',
    title: 'Shopping Lists',
    subtitle: 'Grocery, Target & Costco Household Touch Lists',
    port: 19225,
    path: '/',
    sfSymbol: 'checklist',
    accentRgb: [34, 197, 94],
  },
  {
    id: 'dashboards',
    title: 'RobOS Dashboards',
    subtitle: 'KGraph Widgets, 10-Foot Portal & PR Review Theater',
    port: 19210,
    path: '/',
    sfSymbol: 'square.grid.2x2.fill',
    accentRgb: [59, 130, 246],
  },
  {
    id: 'calendar-add',
    title: 'Add Calendar Event',
    subtitle: 'RobOS Family & Google Calendar Quick Event Form',
    port: 19226,
    path: '/',
    sfSymbol: 'calendar.badge.plus',
    accentRgb: [124, 58, 237],
  },
  {
    id: 'game-theater',
    title: 'Game Theater',
    subtitle: 'Multiplayer Game Stage & Party Game Controller',
    port: 19228,
    path: '/',
    sfSymbol: 'gamecontroller.fill',
    accentRgb: [236, 72, 153],
  },
];

const IPAD_APP_TEMPLATES = [
  {
    id: 'voice-assistant',
    packageName: 'RobOSAssistant',
    moduleName: 'RobOSAssistant',
    displayName: 'RobOS Voice Assistant',
    bundleId: 'com.robos.ipad.assistant',
    sourcePackageDir: 'robos-assistant-ios',
    recommendedForFreeAppleId: true,
    slotCost: 1,
    accentRgb: [34, 197, 94],
    summary: 'Exact iPadOS native Swift 6 / SwiftUI port of RobOS Assistant for Android: 24/7 microphone surveillance (.wav + offline on-device Apple Neural STT), live 16-bar dBFS waveform, OLED Blackout wall-mount mode, embedded LAN HTTP/WAV/SSE console (:8090), and RobOS Voice Server (:19188) Whisper + "Commander" voice action & WeSpeaker voiceprint gate.',
    capabilities: [
      '4 tabs matching Android 1-for-1: Listen, Recordings, Assistant, Server + OLED Blackout mode',
      '24/7 background audio session + circular 400ms pre-roll VAD segmenter + offline on-device STT',
      'Auto-discovers RobOS Voice Server (:19188) on Wi-Fi for Whisper + "Commander" actions & Kokoro TTS replies',
      'Built-in LAN surveillance web console, /audio.wav live 16 kHz stream & /api/stream SSE on :8090',
    ],
  },
  {
    id: 'hub',
    packageName: 'RobOSiPadHub',
    moduleName: 'RobOSiPadHub',
    displayName: 'RobOS',
    bundleId: 'com.robos.ipad.hub',
    recommendedForFreeAppleId: true,
    slotCost: 1,
    accentRgb: [0, 188, 212],
    summary: 'All-in-one native SwiftUI iPadOS Split-View app hosting Media Player (:19234), eReader (:19236), native LAN Smart Home light control, Shopping Lists (:19225), Dashboards (:19210), Calendar (:19226), and Game Theater (:19228) in a single Free Apple ID slot.',
    capabilities: [
      'Uses only 1 of your 3 Free Apple ID sideload slots',
      'Native SwiftUI NavigationSplitView + iPad Stage Manager & Split View multitasking',
      'Built-in native UDP/HTTP LAN Smart Home bulb control (Philips WiZ :38899 & WLED :80) — works even when your computer is off',
      'Fullscreen & Picture-in-Picture WKWebView for RobOS Media Server & eReader',
      'Live RobOS Host LAN health scanner & editable Host IP sheet',
    ],
  },
  {
    id: 'smart-home',
    packageName: 'RobOSSmartHome',
    moduleName: 'RobOSSmartHome',
    displayName: 'RobOS Home',
    bundleId: 'com.robos.ipad.smarthome',
    recommendedForFreeAppleId: false,
    slotCost: 1,
    accentRgb: [234, 179, 8],
    summary: 'Standalone native SwiftUI local Wi-Fi Smart Home controller for iPad (Philips WiZ UDP :38899, WLED JSON HTTP :80, and Hue Bridge REST) with rooms, brightness, color temperature presets, and scenes — zero cloud or PC required.',
    capabilities: [
      '100% standalone native Swift 6 + Network.framework UDP/HTTP on iPad',
      'Controls Philips WiZ (:38899) and WLED (:80) lights directly over local Wi-Fi',
      'Room grouping, instant scenes (Warm Evening, Focus Daylight, Nightlight, All Off)',
    ],
  },
  {
    id: 'movie-player',
    packageName: 'RobOSMoviePlayer',
    moduleName: 'RobOSMoviePlayer',
    displayName: 'Movie Player',
    bundleId: 'com.robos.ipad.movieplayer',
    recommendedForFreeAppleId: false,
    slotCost: 1,
    accentRgb: [56, 189, 248],
    summary: 'Dedicated native SwiftUI iPad cinema app streaming Movies & TV Shows directly from your RobOS Media Server (:19234/movie-player/) with auto-discovery, Picture-in-Picture, and fullscreen playback.',
    capabilities: [
      'Auto-discovers your RobOS Server (:19234) on Wi-Fi (defaults to 192.168.1.25)',
      'Native iPadOS Picture-in-Picture video, AirPlay & inline playback',
      'Warm dark theater UI synced with RobOS Media Server watch progress',
    ],
  },
  {
    id: 'audio-player',
    packageName: 'RobOSAudioPlayer',
    moduleName: 'RobOSAudioPlayer',
    displayName: 'Audio Player',
    bundleId: 'com.robos.ipad.audioplayer',
    recommendedForFreeAppleId: false,
    slotCost: 1,
    accentRgb: [244, 114, 182],
    summary: 'Dedicated native SwiftUI iPad music player streaming your full music library directly from RobOS Media Server (:19234/audio-player/) with auto-discovery and background audio playback.',
    capabilities: [
      'Auto-discovers your RobOS Server (:19234) on Wi-Fi (defaults to 192.168.1.25)',
      'Background audio mode (UIBackgroundModes: audio) keeps music playing when locked',
      'Browse artists, albums, playlists & stream lossless/transcoded tracks from the server',
    ],
  },
  {
    id: 'ebook-reader',
    packageName: 'RobOSeBookReader',
    moduleName: 'RobOSeBookReader',
    displayName: 'eBook Reader',
    bundleId: 'com.robos.ipad.ebookreader',
    recommendedForFreeAppleId: false,
    slotCost: 1,
    accentRgb: [52, 211, 153],
    summary: 'Dedicated native SwiftUI iPad eBook & PDF reader connecting directly to your RobOS eBook Server (:19236) with auto-discovery, 2-page landscape spreads, bookmarks, and Calibre/OPDS library sync.',
    capabilities: [
      'Auto-discovers your RobOS eBook Server (:19236) on Wi-Fi (defaults to 192.168.1.25)',
      'Reads EPUB, PDF, Amazon Kindle (AZW3/MOBI), CBZ & M4B audiobooks from the server',
      'Warm dark & sepia 2-page iPad spreads with synced reading progress',
    ],
  },
  {
    id: 'media-reader',
    packageName: 'RobOSMediaReader',
    moduleName: 'RobOSMediaReader',
    displayName: 'RobOS Media',
    bundleId: 'com.robos.ipad.media',
    recommendedForFreeAppleId: true,
    slotCost: 1,
    accentRgb: [232, 163, 61],
    summary: 'All-in-one warm-theater iPad app combining Movie Player (:19234/movie-player/), Audio Player (:19234/audio-player/), and eBook Reader (:19236) in a single Free Apple ID slot with automatic RobOS Server discovery.',
    capabilities: [
      'Combines Movie Player, Audio Player & eBook Reader into 1 Free Apple ID slot',
      'Auto-discovers your RobOS Server (:19234 & :19236) on Wi-Fi',
      'Native iPadOS Picture-in-Picture video, background audio & 2-page book spreads',
    ],
  },
  {
    id: 'nearby-flights',
    packageName: 'RobOSFlightNotifier',
    moduleName: 'RobOSFlightNotifier',
    displayName: 'Flight Notifier',
    bundleId: 'com.robos.ipad.flights',
    sourcePackageDir: 'nearby-flight-ios',
    recommendedForFreeAppleId: true,
    slotCost: 1,
    accentRgb: [0, 188, 212],
    summary: 'Native SwiftUI iPad & iPhone manager for the RobOS Nearby Flight Service (:19240): live overhead radar Canvas, clickable flights with real-time FR24 origin/destination routes, aircraft photos & typical seating capacity, alert history, and Kitchen/Smart Speaker setup.',
    capabilities: [
      'Connects over Wi-Fi to RobOS Nearby Flight Service (:19240, defaults to 192.168.1.25)',
      'Native SwiftUI live overhead radar scope with audible radius ring and heading arrows',
      'Tap any nearby or historical flight for full ADS-B telemetry, live origin/destination route, aircraft photo & typical seating capacity',
      'Configure your street address, Smart Speaker target, audibility ceiling/radius, and quiet hours directly from iPad',
    ],
  },
];

const DEVELOPER_MODE_STEPS = [
  {
    step: 1,
    title: 'Connect & Trust This Linux Computer',
    detail: 'Plug your iPad into USB, unlock the screen, click "Pair iPad" in RobOS iPad Studio (or run `robos-ipad pair`), and tap "Trust" on the iPad prompt with your passcode.',
  },
  {
    step: 2,
    title: 'Reveal & Enable iPadOS Developer Mode (One-Time Reboot)',
    detail: 'Apple hides Developer Mode by default! Click "Reveal Developer Mode in Settings" on your iPad card (or run `robos-ipad reveal-dev-mode`), then re-open Settings -> Privacy & Security -> scroll to the bottom -> Developer Mode -> toggle ON -> Restart -> tap "Turn On".',
  },
  {
    step: 3,
    title: 'Sign In to xtool & Install Darwin iOS SDK (One-Time)',
    detail: 'Download Xcode.xip from developer.apple.com/download/all/?q=Xcode with your free Apple ID, then run `xtool setup` in a terminal (select [1] Password for a free Apple ID and provide the path to Xcode.xip).',
  },
  {
    step: 4,
    title: 'Build, Sign & Sideload RobOS iPad Hub',
    detail: 'Click "Build & Sideload to iPad" (or run `robos-ipad deploy hub`). On first install, open Settings -> General -> VPN & Device Management on your iPad and tap "Trust" under your Apple ID.',
  },
  {
    step: 5,
    title: 'Optional: Keep Free Apple ID Apps Refreshed Past 7 Days',
    detail: 'Free Apple ID certificates expire every 7 days. Re-run `robos-ipad deploy hub` over USB weekly, or install SideStore (`robos-ipad sidestore`) to auto-refresh right on the iPad over Wi-Fi.',
  },
];

function buildAugmentedEnv(extraEnv = {}) {
  const home = process.env.HOME || os.homedir();
  const extraPaths = [
    path.join(home, '.local', 'share', 'robos', 'ipad', 'venv', 'bin'),
    path.join(home, '.local', 'share', 'swiftly', 'bin'),
    path.join(home, '.swiftly', 'bin'),
    '/usr/local/bin',
    '/usr/bin',
    '/bin',
    '/usr/sbin',
  ];
  const current = (extraEnv.PATH || process.env.PATH || '').split(path.delimiter).filter(Boolean);
  const merged = [...new Set([...extraPaths, ...current])].join(path.delimiter);
  return {
    ...process.env,
    ...extraEnv,
    PATH: merged,
  };
}

function defaultExecRunner(cmd, args = [], opts = {}) {
  const env = buildAugmentedEnv(opts.env);
  const res = spawnSync(cmd, args, {
    cwd: opts.cwd || process.cwd(),
    env,
    encoding: 'utf8',
    timeout: opts.timeout || 15000,
    maxBuffer: 16 * 1024 * 1024,
  });
  return {
    status: typeof res.status === 'number' ? res.status : (res.error ? 127 : 1),
    stdout: String(res.stdout || ''),
    stderr: String(res.stderr || ''),
    error: res.error ? res.error.message : null,
  };
}

function detectLanIp() {
  const nets = os.networkInterfaces();
  const candidates = [];
  for (const [name, addrs] of Object.entries(nets || {})) {
    if (/^(lo|docker|br-|veth|virbr|tun|tap|wg|zt|tailscale)/i.test(name)) continue;
    for (const addr of addrs || []) {
      if ((addr.family === 'IPv4' || addr.family === 4) && !addr.internal && addr.address) {
        candidates.push(addr.address);
      }
    }
  }
  const preferred = candidates.find((ip) => /^192\.168\./.test(ip))
    || candidates.find((ip) => /^10\./.test(ip))
    || candidates.find((ip) => /^172\.(1[6-9]|2\d|3[0-1])\./.test(ip))
    || candidates[0];
  return preferred || '127.0.0.1';
}

/**
 * Generates an opaque 24-bit RGB PNG (no alpha channel, as required by Apple
 * for iOS/iPadOS primary app icons) featuring the RobOS dark-navy & accent emblem.
 */
function buildIpadAppIconPng(size = 1024, accentRgb = [0, 188, 212]) {
  const width = Math.max(32, Math.min(1024, Number(size) || 1024));
  const height = width;
  const [ar, ag, ab] = accentRgb;

  const crcTable = (() => {
    const t = new Uint32Array(256);
    for (let n = 0; n < 256; n++) {
      let c = n;
      for (let k = 0; k < 8; k++) c = (c & 1) ? (0xedb88320 ^ (c >>> 1)) : (c >>> 1);
      t[n] = c >>> 0;
    }
    return t;
  })();

  const crc32 = (buf) => {
    let c = 0xffffffff;
    for (let i = 0; i < buf.length; i++) c = crcTable[(c ^ buf[i]) & 0xff] ^ (c >>> 8);
    return (c ^ 0xffffffff) >>> 0;
  };

  const chunk = (type, data) => {
    const tb = Buffer.from(type, 'ascii');
    const out = Buffer.alloc(12 + data.length);
    out.writeUInt32BE(data.length, 0);
    tb.copy(out, 4);
    data.copy(out, 8);
    out.writeUInt32BE(crc32(Buffer.concat([tb, data])), 8 + data.length);
    return out;
  };

  const stride = 1 + width * 3;
  const raw = Buffer.alloc(stride * height, 0);
  const cx = width / 2;
  const cy = height / 2;
  const stroke = Math.max(3, Math.round(width * 0.045));
  const headW = Math.round(width * 0.34);
  const headH = Math.round(width * 0.24);
  const headX0 = Math.round(cx - headW / 2);
  const headY0 = Math.round(cy - width * 0.14);
  const headX1 = headX0 + headW;
  const headY1 = headY0 + headH;
  const eyeR = Math.max(3, Math.round(width * 0.036));
  const eyeY = Math.round(headY0 + headH * 0.48);
  const eyeL = Math.round(cx - headW * 0.23);
  const eyeRgt = Math.round(cx + headW * 0.23);
  const antTop = Math.round(headY0 - width * 0.1);
  const antBulbR = Math.max(3, Math.round(width * 0.032));
  const mouthY = Math.round(headY0 + headH * 0.77);
  const mouthHalfW = Math.round(headW * 0.22);
  const ringR = Math.round(width * 0.39);

  for (let y = 0; y < height; y++) {
    const rowOff = y * stride;
    raw[rowOff] = 0; // filter type None
    for (let x = 0; x < width; x++) {
      // Base dark navy gradient (#0d1117 -> #161b22)
      let r = 13;
      let g = 17;
      let b = 23;
      const distCenter = Math.hypot(x - cx, y - cy);
      if (distCenter < ringR) {
        r = 22;
        g = 27;
        b = 34;
      }
      if (Math.abs(distCenter - ringR) <= stroke * 0.45) {
        r = ar; g = ag; b = ab;
      }

      // Robot head outline
      const inHeadOuter = x >= headX0 && x <= headX1 && y >= headY0 && y <= headY1;
      const inHeadInner = x >= headX0 + stroke && x <= headX1 - stroke && y >= headY0 + stroke && y <= headY1 - stroke;
      if (inHeadOuter && !inHeadInner) {
        r = ar; g = ag; b = ab;
      }

      // Antenna stem + bulb
      if ((Math.abs(x - cx) <= Math.max(2, Math.round(stroke * 0.38)) && y >= antTop && y <= headY0)
        || Math.hypot(x - cx, y - antTop) <= antBulbR) {
        r = ar; g = ag; b = ab;
      }

      // Eyes + smile bar
      if (Math.hypot(x - eyeL, y - eyeY) <= eyeR || Math.hypot(x - eyeRgt, y - eyeY) <= eyeR) {
        r = ar; g = ag; b = ab;
      }
      if (Math.abs(y - mouthY) <= Math.max(2, Math.round(stroke * 0.3)) && Math.abs(x - cx) <= mouthHalfW) {
        r = 230; g = 237; b = 243;
      }

      const px = rowOff + 1 + x * 3;
      raw[px] = r;
      raw[px + 1] = g;
      raw[px + 2] = b;
    }
  }

  const sig = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]);
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(width, 0);
  ihdr.writeUInt32BE(height, 4);
  ihdr[8] = 8;  // 8-bit depth
  ihdr[9] = 2;  // color type 2 = opaque RGB (no alpha)
  ihdr[10] = 0;
  ihdr[11] = 0;
  ihdr[12] = 0;

  const idat = zlib.deflateSync(raw, { level: 6 });
  return Buffer.concat([
    sig,
    chunk('IHDR', ihdr),
    chunk('IDAT', idat),
    chunk('IEND', Buffer.alloc(0)),
  ]);
}

function escapeXml(str) {
  return String(str || '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&apos;');
}

function buildInfoPlist({ displayName, backgroundAudio = false }) {
  const bgBlock = backgroundAudio
    ? `  <key>UIBackgroundModes</key>
  <array>
    <string>audio</string>
  </array>
`
    : '';
  return `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDisplayName</key>
  <string>${escapeXml(displayName)}</string>
  <key>UIRequiresFullScreen</key>
  <false/>
${bgBlock}  <key>UISupportedInterfaceOrientations</key>
  <array>
    <string>UIInterfaceOrientationPortrait</string>
    <string>UIInterfaceOrientationPortraitUpsideDown</string>
    <string>UIInterfaceOrientationLandscapeLeft</string>
    <string>UIInterfaceOrientationLandscapeRight</string>
  </array>
  <key>UISupportedInterfaceOrientations~ipad</key>
  <array>
    <string>UIInterfaceOrientationPortrait</string>
    <string>UIInterfaceOrientationPortraitUpsideDown</string>
    <string>UIInterfaceOrientationLandscapeLeft</string>
    <string>UIInterfaceOrientationLandscapeRight</string>
  </array>
  <key>NSLocalNetworkUsageDescription</key>
  <string>RobOS connects directly to your RobOS workstation, Media Server, eReader, and Wi-Fi Smart Home devices over your local network.</string>
  <key>NSAppTransportSecurity</key>
  <dict>
    <key>NSAllowsLocalNetworking</key>
    <true/>
    <key>NSAllowsArbitraryLoads</key>
    <true/>
    <key>NSAllowsArbitraryLoadsInWebContent</key>
    <true/>
  </dict>
</dict>
</plist>
`;
}

function buildWebContainerSwift() {
  return `import SwiftUI
import Foundation
#if canImport(UIKit) && canImport(WebKit)
import UIKit
import WebKit

@MainActor
final class RobOSWebModel: ObservableObject {
    @Published var isLoading: Bool = false
    @Published var lastError: String? = nil
    @Published var currentURLString: String = ""
    @Published var pageTitle: String = ""
    weak var webView: WKWebView?

    func load(_ urlString: String) {
        guard let url = URL(string: urlString) else {
            lastError = "Invalid URL: \\(urlString)"
            return
        }
        lastError = nil
        currentURLString = urlString
        webView?.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20))
    }

    func reload() {
        lastError = nil
        if webView?.url != nil {
            webView?.reload()
        } else if !currentURLString.isEmpty {
            load(currentURLString)
        }
    }
}

struct RobOSWKWebView: UIViewRepresentable {
    let urlString: String
    @ObservedObject var model: RobOSWebModel

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model)
    }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.allowsPictureInPictureMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.navigationDelegate = context.coordinator
        wv.allowsBackForwardNavigationGestures = true
        wv.isOpaque = false
        wv.backgroundColor = UIColor(red: 13/255, green: 17/255, blue: 23/255, alpha: 1)
        wv.scrollView.backgroundColor = wv.backgroundColor
        model.webView = wv
        if let url = URL(string: urlString) {
            model.currentURLString = urlString
            wv.load(URLRequest(url: url))
        }
        return wv
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if model.currentURLString != urlString {
            model.load(urlString)
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        let model: RobOSWebModel
        init(model: RobOSWebModel) { self.model = model }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            Task { @MainActor in
                model.isLoading = true
                model.lastError = nil
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            let docTitle = (webView.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            Task { @MainActor in
                model.isLoading = false
                if !docTitle.isEmpty {
                    model.pageTitle = docTitle
                }
            }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            Task { @MainActor in
                model.isLoading = false
                model.lastError = error.localizedDescription
            }
        }
    }
}

struct RobOSWebExperienceView: View {
    let title: String
    let urlString: String
    @StateObject private var model = RobOSWebModel()
    @Environment(\\.openURL) private var openURL

    var body: some View {
        ZStack {
            Color(red: 0.05, green: 0.07, blue: 0.09).ignoresSafeArea()
            RobOSWKWebView(urlString: urlString, model: model)

            if let err = model.lastError {
                VStack(spacing: 14) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 40))
                        .foregroundStyle(.cyan)
                    Text("\\(title) Unreachable")
                        .font(.title3.bold())
                        .foregroundStyle(.white)
                    Text(urlString)
                        .font(.footnote.monospaced())
                        .foregroundStyle(.secondary)
                    Text(err)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                    Button("Retry Connection") {
                        model.load(urlString)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.cyan)
                }
                .padding(28)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
                .padding()
            }
        }
        .navigationTitle(model.pageTitle.isEmpty ? title : model.pageTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if model.isLoading {
                    ProgressView().tint(.cyan)
                }
                Button {
                    model.webView?.goBack()
                } label: {
                    Image(systemName: "chevron.left")
                }
                Button {
                    model.reload()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                Button {
                    if let u = URL(string: urlString) { openURL(u) }
                } label: {
                    Image(systemName: "safari")
                }
            }
        }
    }
}
#else
struct RobOSWebExperienceView: View {
    let title: String
    let urlString: String
    var body: some View {
        VStack(spacing: 12) {
            Text(title).font(.title2.bold())
            Text(urlString).font(.footnote.monospaced())
        }
    }
}
#endif
`;
}

function buildSmartHomeLanSwift() {
  return `import SwiftUI
import Foundation
#if canImport(Network)
import Network
#endif

struct LanSmartLight: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var room: String
    var ip: String
    var protocolKind: String // "wiz" or "wled"
    var isOn: Bool = true
    var brightness: Double = 80
    var kelvin: Int = 3000
}

@MainActor
final class SmartHomeLanStore: ObservableObject {
    @Published var lights: [LanSmartLight] = []
    @Published var statusBanner: String = "Direct local Wi-Fi light control (Philips WiZ UDP :38899 & WLED HTTP :80)"

    private let storageKey = "robos.ipad.smarthome.lights"

    init() {
        load()
    }

    func load() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([LanSmartLight].self, from: data) {
            lights = decoded
        }
    }

    func save() {
        if let data = try? JSONEncoder().encode(lights) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    func addLight(name: String, room: String, ip: String, protocolKind: String) {
        let trimmedIp = ip.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedIp.isEmpty else { return }
        let light = LanSmartLight(
            name: name.isEmpty ? "Smart Light (\\(trimmedIp))" : name,
            room: room.isEmpty ? "Living Room" : room,
            ip: trimmedIp,
            protocolKind: protocolKind
        )
        lights.append(light)
        save()
    }

    func removeLights(at offsets: IndexSet) {
        lights.remove(atOffsets: offsets)
        save()
    }

    func applyScene(name: String, on: Bool, brightness: Double, kelvin: Int) {
        for idx in lights.indices {
            lights[idx].isOn = on
            lights[idx].brightness = brightness
            lights[idx].kelvin = kelvin
            sendState(lights[idx])
        }
        save()
        statusBanner = "Applied scene '\\(name)' to \\(lights.count) light(s)"
    }

    func updateLight(_ updated: LanSmartLight) {
        if let idx = lights.firstIndex(where: { $0.id == updated.id }) {
            lights[idx] = updated
            save()
            sendState(updated)
        }
    }

    func sendState(_ light: LanSmartLight) {
        if light.protocolKind == "wled" {
            sendWledHttp(light)
        } else {
            sendWizUdp(light)
        }
    }

    private func sendWizUdp(_ light: LanSmartLight) {
        #if canImport(Network)
        let payload: [String: Any]
        if light.isOn {
            payload = [
                "id": 1,
                "method": "setPilot",
                "params": [
                    "state": true,
                    "dimming": max(10, min(100, Int(light.brightness.rounded()))),
                    "temp": light.kelvin
                ]
            ]
        } else {
            payload = [
                "id": 1,
                "method": "setPilot",
                "params": ["state": false]
            ]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return }
        let host = NWEndpoint.Host(light.ip)
        let port = NWEndpoint.Port(rawValue: 38899)!
        let conn = NWConnection(host: host, port: port, using: .udp)
        conn.stateUpdateHandler = { state in
            if case .ready = state {
                conn.send(content: data, completion: .contentProcessed { _ in
                    conn.cancel()
                })
            }
        }
        conn.start(queue: .global(qos: .userInitiated))
        statusBanner = "Sent WiZ UDP :38899 -> \\(light.name) (\\(light.ip))"
        #endif
    }

    private func sendWledHttp(_ light: LanSmartLight) {
        guard let url = URL(string: "http://\\(light.ip)/json/state") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let bri = max(1, min(255, Int((light.brightness / 100.0) * 255.0)))
        let body: [String: Any] = ["on": light.isOn, "bri": bri]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        URLSession.shared.dataTask(with: req).resume()
        statusBanner = "Sent WLED HTTP -> \\(light.name) (\\(light.ip))"
    }
}

struct SmartHomeLanView: View {
    @StateObject private var store = SmartHomeLanStore()
    @State private var showingAdd = false
    @State private var newName = ""
    @State private var newRoom = "Living Room"
    @State private var newIp = ""
    @State private var newProto = "wiz"

    var body: some View {
        List {
            Section {
                Text(store.statusBanner)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        Button("Warm Evening") { store.applyScene(name: "Warm Evening", on: true, brightness: 75, kelvin: 2700) }
                            .buttonStyle(.borderedProminent).tint(.orange)
                        Button("Focus Daylight") { store.applyScene(name: "Focus Daylight", on: true, brightness: 100, kelvin: 5000) }
                            .buttonStyle(.borderedProminent).tint(.cyan)
                        Button("Nightlight") { store.applyScene(name: "Nightlight", on: true, brightness: 15, kelvin: 2200) }
                            .buttonStyle(.borderedProminent).tint(.indigo)
                        Button("All Off") { store.applyScene(name: "All Off", on: false, brightness: 50, kelvin: 2700) }
                            .buttonStyle(.bordered)
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                Text("Instant Room Scenes (Zero Cloud / Zero Computer)")
            }

            Section {
                if store.lights.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("No Wi-Fi lights added yet")
                            .font(.headline)
                        Text("Tap + Add Light to control Philips WiZ (:38899) or WLED (:80) lights directly from your iPad over Wi-Fi.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                }
                ForEach(store.lights) { light in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(light.name).font(.headline)
                                Text("\\(light.room) · \\(light.ip) · \\(light.protocolKind.uppercased())")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { light.isOn },
                                set: { val in
                                    var copy = light
                                    copy.isOn = val
                                    store.updateLight(copy)
                                }
                            ))
                            .labelsHidden()
                            .tint(.cyan)
                        }
                        HStack {
                            Image(systemName: "sun.min")
                            Slider(value: Binding(
                                get: { light.brightness },
                                set: { val in
                                    var copy = light
                                    copy.brightness = val
                                    copy.isOn = true
                                    store.updateLight(copy)
                                }
                            ), in: 10...100, step: 5)
                            .tint(.cyan)
                            Text("\\(Int(light.brightness))%")
                                .font(.caption.monospaced())
                                .frame(width: 42, alignment: .trailing)
                        }
                        if light.protocolKind == "wiz" {
                            HStack(spacing: 8) {
                                ForEach([2700, 3500, 5000, 6500], id: \\.self) { temp in
                                    Button("\\(temp)K") {
                                        var copy = light
                                        copy.kelvin = temp
                                        copy.isOn = true
                                        store.updateLight(copy)
                                    }
                                    .buttonStyle(.bordered)
                                    .tint(light.kelvin == temp ? .cyan : .gray)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .onDelete(perform: store.removeLights)
            } header: {
                Text("Local Wi-Fi Lights (\\(store.lights.count))")
            }
        }
        .navigationTitle("RobOS Smart Home")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingAdd = true
                } label: {
                    Label("Add Light", systemImage: "plus.circle.fill")
                }
            }
        }
        .sheet(isPresented: $showingAdd) {
            NavigationStack {
                Form {
                    TextField("Light Name (e.g. Desk Lamp)", text: $newName)
                    TextField("Room (e.g. Office)", text: $newRoom)
                    TextField("LAN IP Address (e.g. 192.168.1.50)", text: $newIp)
                        .autocorrectionDisabled()
                    Picker("Protocol", selection: $newProto) {
                        Text("Philips WiZ (UDP :38899)").tag("wiz")
                        Text("WLED Controller (HTTP :80)").tag("wled")
                    }
                }
                .navigationTitle("Add Wi-Fi Light")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showingAdd = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            store.addLight(name: newName, room: newRoom, ip: newIp, protocolKind: newProto)
                            newName = ""
                            newIp = ""
                            showingAdd = false
                        }
                    }
                }
            }
        }
    }
}
`;
}

function buildHubContentViewSwift(defaultHostIp) {
  const expEntries = ROBOS_WEB_EXPERIENCES.map((e) => (
    `        HubServiceItem(id: "${e.id}", title: "${e.title}", subtitle: "${e.subtitle}", port: ${e.port}, path: "${e.path}", icon: "${e.sfSymbol}")`
  )).join(',\n');

  return `import SwiftUI
import Foundation

struct HubServiceItem: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let port: Int
    let path: String
    let icon: String

    func urlString(hostIp: String) -> String {
        "http://\\(hostIp):\\(port)\\(path)"
    }
}

enum HubSection: Hashable, Identifiable {
    case overview
    case smartHome
    case service(HubServiceItem)

    var id: String {
        switch self {
        case .overview: return "overview"
        case .smartHome: return "smart-home"
        case .service(let item): return item.id
        }
    }
}

struct ContentView: View {
    @AppStorage("robos.host.ip") private var hostIp: String = "${defaultHostIp}"
    @State private var selection: HubSection? = .overview
    @State private var serviceReachability: [String: Bool] = [:]
    @State private var showingHostSheet: Bool = false
    @State private var draftHostIp: String = ""

    let services: [HubServiceItem] = [
${expEntries}
    ]

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("RobOS iPad") {
                    NavigationLink(value: HubSection.overview) {
                        Label("RobOS Hub & Host", systemImage: "cpu.fill")
                    }
                    NavigationLink(value: HubSection.smartHome) {
                        Label("Smart Home (Direct Wi-Fi)", systemImage: "lightbulb.2.fill")
                    }
                }
                Section("RobOS Workstation Apps (\\(hostIp))") {
                    ForEach(services) { svc in
                        NavigationLink(value: HubSection.service(svc)) {
                            HStack {
                                Label(svc.title, systemImage: svc.icon)
                                Spacer()
                                Circle()
                                    .fill((serviceReachability[svc.id] ?? false) ? Color.green : Color.gray.opacity(0.45))
                                    .frame(width: 8, height: 8)
                            }
                        }
                    }
                }
            }
            .navigationTitle("RobOS")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        draftHostIp = hostIp
                        showingHostSheet = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                    }
                }
            }
        } detail: {
            switch selection ?? .overview {
            case .overview:
                overviewPane
            case .smartHome:
                SmartHomeLanView()
            case .service(let svc):
                RobOSWebExperienceView(title: svc.title, urlString: svc.urlString(hostIp: hostIp))
                    .id("\\(svc.id)-\\(hostIp)")
            }
        }
        .preferredColorScheme(.dark)
        .task {
            await probeServices()
        }
        .sheet(isPresented: $showingHostSheet) {
            NavigationStack {
                Form {
                    Section("RobOS Workstation / Media Server LAN IP") {
                        TextField("e.g. ${defaultHostIp}", text: $draftHostIp)
                            .autocorrectionDisabled()
                    }
                    Section {
                        Button("Reset to ${defaultHostIp}") {
                            draftHostIp = "${defaultHostIp}"
                        }
                    }
                }
                .navigationTitle("RobOS Host Settings")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showingHostSheet = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            let cleaned = draftHostIp.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !cleaned.isEmpty { hostIp = cleaned }
                            showingHostSheet = false
                            Task { await probeServices() }
                        }
                    }
                }
            }
        }
    }

    private var overviewPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("RobOS iPad Hub")
                            .font(.largeTitle.bold())
                        Text("Connected to RobOS Host: \\(hostIp)")
                            .font(.subheadline.monospaced())
                            .foregroundStyle(.cyan)
                    }
                    Spacer()
                    Button {
                        Task { await probeServices() }
                    } label: {
                        Label("Refresh Status", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.cyan)
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 16)], spacing: 16) {
                    Button {
                        selection = .smartHome
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: "lightbulb.2.fill")
                                    .font(.title2)
                                    .foregroundStyle(.yellow)
                                Spacer()
                                Text("OFFLINE LAN")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.yellow.opacity(0.2), in: Capsule())
                                    .foregroundStyle(.yellow)
                            }
                            Text("RobOS Smart Home")
                                .font(.headline)
                                .foregroundStyle(.white)
                            Text("Control WiZ & WLED lights directly over Wi-Fi with no computer needed.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.leading)
                        }
                        .padding(18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(red: 0.09, green: 0.11, blue: 0.14), in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)

                    ForEach(services) { svc in
                        let online = serviceReachability[svc.id] ?? false
                        Button {
                            selection = .service(svc)
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Image(systemName: svc.icon)
                                        .font(.title2)
                                        .foregroundStyle(.cyan)
                                    Spacer()
                                    Text(online ? "ONLINE :\\(svc.port)" : "PORT :\\(svc.port)")
                                        .font(.caption2.bold().monospaced())
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background((online ? Color.green : Color.gray).opacity(0.2), in: Capsule())
                                        .foregroundStyle(online ? .green : .secondary)
                                }
                                Text(svc.title)
                                    .font(.headline)
                                    .foregroundStyle(.white)
                                Text(svc.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.leading)
                            }
                            .padding(18)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(red: 0.09, green: 0.11, blue: 0.14), in: RoundedRectangle(cornerRadius: 16))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(24)
        }
        .background(Color(red: 0.05, green: 0.07, blue: 0.09))
        .navigationTitle("Overview")
    }

    private func probeServices() async {
        let currentHost = hostIp
        for svc in services {
            guard let url = URL(string: svc.urlString(hostIp: currentHost)) else { continue }
            var req = URLRequest(url: url)
            req.httpMethod = "HEAD"
            req.timeoutInterval = 1.8
            do {
                let (_, resp) = try await URLSession.shared.data(for: req)
                let ok = (resp as? HTTPURLResponse)?.statusCode ?? 0 > 0
                serviceReachability[svc.id] = ok
            } catch {
                serviceReachability[svc.id] = false
            }
        }
    }
}
`;
}

function buildServerResolverSwift() {
  return `import Foundation
#if canImport(Darwin)
import Darwin
#endif

@MainActor
final class RobOSServerResolver: ObservableObject {
    @Published var hostIp: String
    @Published var isDiscovering: Bool = false
    @Published var serverReachable: Bool = false
    @Published var statusNote: String = ""

    private let probePort: Int
    private let storageKey = "robos.host.ip"

    init(defaultHostIp: String, probePort: Int = 19234) {
        self.probePort = probePort
        let saved = UserDefaults.standard.string(forKey: "robos.host.ip")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.hostIp = !saved.isEmpty ? saved : (defaultHostIp.isEmpty ? "192.168.1.25" : defaultHostIp)
    }

    func saveHost(_ ip: String) {
        let clean = ip.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        hostIp = clean
        UserDefaults.standard.set(clean, forKey: storageKey)
    }

    func discoverIfNeeded(force: Bool = false) async {
        if isDiscovering { return }
        isDiscovering = true
        defer { isDiscovering = false }

        if !force, await probe(host: hostIp) {
            serverReachable = true
            statusNote = "Connected to RobOS Server (\\(hostIp):\\(probePort))"
            return
        }

        let subnet = Self.currentWifiSubnetPrefix() ?? "192.168.1."
        let priority = [hostIp, "\\(subnet)25", "192.168.1.25", "\\(subnet)34", "\\(subnet)10", "\\(subnet)2", "\\(subnet)100"]
        var seen = Set<String>()
        for candidate in priority {
            let clean = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            if clean.isEmpty || seen.contains(clean) { continue }
            seen.insert(clean)
            if await probe(host: clean) {
                saveHost(clean)
                serverReachable = true
                statusNote = "Connected to RobOS Server (\\(clean):\\(probePort))"
                return
            }
        }
        serverReachable = false
        statusNote = "RobOS Server not reached on :\\(probePort) — check Wi-Fi or tap Settings"
    }

    private func probe(host: String) async -> Bool {
        guard let url = URL(string: "http://\\(host):\\(probePort)/api/health") else { return false }
        var req = URLRequest(url: url)
        req.timeoutInterval = 1.6
        do {
            let (_, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            return (200...299).contains(code)
        } catch {
            return false
        }
    }

    private static func currentWifiSubnetPrefix() -> String? {
        #if canImport(Darwin)
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = ptr {
            defer { ptr = cur.pointee.ifa_next }
            guard let addr = cur.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: cur.pointee.ifa_name)
            if !name.hasPrefix("en") { continue }
            var hostBuf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &hostBuf, socklen_t(hostBuf.count), nil, 0, NI_NUMERICHOST) == 0 {
                let ip = String(cString: hostBuf)
                let parts = ip.split(separator: ".")
                if parts.count == 4 {
                    return "\\(parts[0]).\\(parts[1]).\\(parts[2])."
                }
            }
        }
        #endif
        return nil
    }
}
`;
}

function buildStandaloneServerAppContentViewSwift({ defaultHostIp, title, port, urlPath, accentColor, sfSymbol, serverLabel }) {
  return `import SwiftUI

struct ContentView: View {
    @StateObject private var resolver = RobOSServerResolver(defaultHostIp: "${defaultHostIp}", probePort: ${port})
    @State private var showingSettings = false
    @State private var draftIp = ""

    var body: some View {
        NavigationStack {
            RobOSWebExperienceView(
                title: "${title}",
                urlString: "http://\\(resolver.hostIp):${port}${urlPath}"
            )
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        draftIp = resolver.hostIp
                        showingSettings = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "${sfSymbol}")
                            Circle()
                                .fill(resolver.serverReachable ? Color.green : Color.orange)
                                .frame(width: 8, height: 8)
                            Text(resolver.hostIp)
                                .font(.caption.monospaced())
                        }
                    }
                }
            }
            .sheet(isPresented: $showingSettings) {
                NavigationStack {
                    Form {
                        Section("${serverLabel}") {
                            TextField("RobOS Server IP", text: $draftIp)
                                .autocorrectionDisabled()
                            Text("Endpoint: http://\\(draftIp.isEmpty ? resolver.hostIp : draftIp):${port}${urlPath}")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                            if !resolver.statusNote.isEmpty {
                                Text(resolver.statusNote)
                                    .font(.caption)
                                    .foregroundStyle(resolver.serverReachable ? .green : .orange)
                            }
                        }
                        Section {
                            Button("Auto-Discover RobOS Server on Wi-Fi") {
                                Task {
                                    await resolver.discoverIfNeeded(force: true)
                                    draftIp = resolver.hostIp
                                }
                            }
                            .disabled(resolver.isDiscovering)
                        }
                    }
                    .navigationTitle("RobOS Server")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { showingSettings = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Save") {
                                resolver.saveHost(draftIp)
                                showingSettings = false
                                Task { await resolver.discoverIfNeeded() }
                            }
                        }
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(.${accentColor})
        .task {
            await resolver.discoverIfNeeded()
        }
    }
}
`;
}

function buildMediaReaderContentViewSwift(defaultHostIp) {
  return `import SwiftUI

struct ContentView: View {
    @StateObject private var resolver = RobOSServerResolver(defaultHostIp: "${defaultHostIp}", probePort: 19234)
    @State private var draftIp = ""

    var body: some View {
        TabView {
            NavigationStack {
                RobOSWebExperienceView(title: "Movie Player", urlString: "http://\\(resolver.hostIp):19234/movie-player/?embed=1")
            }
            .toolbarBackground(.visible, for: .tabBar)
            .toolbarBackground(Color(red: 0.08, green: 0.07, blue: 0.06), for: .tabBar)
            .tabItem {
                Label("Movies", systemImage: "film.fill")
            }

            NavigationStack {
                RobOSWebExperienceView(title: "Audio Player", urlString: "http://\\(resolver.hostIp):19234/audio-player/?embed=1")
            }
            .toolbarBackground(.visible, for: .tabBar)
            .toolbarBackground(Color(red: 0.08, green: 0.07, blue: 0.06), for: .tabBar)
            .tabItem {
                Label("Audio", systemImage: "music.note.list")
            }

            NavigationStack {
                RobOSWebExperienceView(title: "eBook Reader", urlString: "http://\\(resolver.hostIp):19236/?embed=1")
            }
            .toolbarBackground(.visible, for: .tabBar)
            .toolbarBackground(Color(red: 0.08, green: 0.07, blue: 0.06), for: .tabBar)
            .tabItem {
                Label("eBooks", systemImage: "book.pages.fill")
            }

            NavigationStack {
                Form {
                    Section("RobOS Media & eBook Server") {
                        TextField("Server IP", text: Binding(
                            get: { draftIp.isEmpty ? resolver.hostIp : draftIp },
                            set: { draftIp = $0 }
                        ))
                        .autocorrectionDisabled()
                        Button("Save Server IP") {
                            if !draftIp.isEmpty { resolver.saveHost(draftIp) }
                            Task { await resolver.discoverIfNeeded() }
                        }
                        Button("Auto-Discover RobOS Server on Wi-Fi") {
                            Task {
                                await resolver.discoverIfNeeded(force: true)
                                draftIp = resolver.hostIp
                            }
                        }
                        .disabled(resolver.isDiscovering)
                        if !resolver.statusNote.isEmpty {
                            Text(resolver.statusNote)
                                .font(.caption)
                                .foregroundStyle(resolver.serverReachable ? .green : .orange)
                        }
                    }
                    Section("Server Endpoints") {
                        Text("Movie Player: http://\\(resolver.hostIp):19234/movie-player/")
                            .font(.caption.monospaced())
                        Text("Audio Player: http://\\(resolver.hostIp):19234/audio-player/")
                            .font(.caption.monospaced())
                        Text("eBook Reader: http://\\(resolver.hostIp):19236/")
                            .font(.caption.monospaced())
                    }
                }
                .navigationTitle("RobOS Server")
            }
            .toolbarBackground(.visible, for: .tabBar)
            .toolbarBackground(Color(red: 0.08, green: 0.07, blue: 0.06), for: .tabBar)
            .tabItem {
                Label("Server", systemImage: "server.rack")
            }
        }
        .preferredColorScheme(.dark)
        .tint(.orange)
        .task {
            await resolver.discoverIfNeeded()
        }
    }
}
`;
}

function parseIdeviceInfoOutput(raw) {
  const map = {};
  for (const line of String(raw || '').split(/\r?\n/)) {
    const idx = line.indexOf(':');
    if (idx <= 0) continue;
    const key = line.slice(0, idx).trim();
    const val = line.slice(idx + 1).trim();
    if (key && !key.startsWith(' ')) map[key] = val;
  }
  return map;
}

function parseInstalledAppsCsv(raw) {
  const apps = [];
  const lines = String(raw || '').split(/\r?\n/).map((l) => l.trim()).filter(Boolean);
  for (const line of lines) {
    if (line.startsWith('CFBundleIdentifier') || line.startsWith('Total:') || line.startsWith('WARNING')) continue;
    const m = line.match(/^([^,]+),\s*"?([^",]*)"?,\s*"?([^"]*)"?$/);
    if (m) {
      apps.push({
        bundleId: m[1].trim(),
        version: m[2].trim(),
        name: m[3].trim(),
      });
    }
  }
  return apps;
}

function createIpadEngine(options = {}) {
  const homeDir = process.env.HOME || os.homedir();
  const configDir = options.configDir || process.env.ROBOS_CONFIG_DIR || path.join(homeDir, '.config', 'robos');
  const dataDir = options.dataDir || process.env.ROBOS_IPAD_DATA_DIR || path.join(homeDir, '.local', 'share', 'robos', 'ipad');
  const configFile = path.join(configDir, 'ipad-studio.json');
  const projectsDir = path.join(dataDir, 'projects');
  const cacheDir = path.join(dataDir, 'cache');
  const execRunner = options.execRunner || defaultExecRunner;
  const iconSize = options.iconSize || 1024;
  let companionServer = null;
  let companionPort = Number(options.companionPort ?? DEFAULT_COMPANION_PORT);

  function loadState() {
    try {
      if (fs.existsSync(configFile)) {
        const parsed = JSON.parse(fs.readFileSync(configFile, 'utf8'));
        return {
          accountType: parsed.accountType === 'paid' ? 'paid' : 'free',
          hostIp: parsed.hostIp || detectLanIp(),
          bundlePrefix: parsed.bundlePrefix || 'com.robos.ipad',
          devices: Array.isArray(parsed.devices) ? parsed.devices : [],
          leases: Array.isArray(parsed.leases) ? parsed.leases : [],
        };
      }
    } catch {}
    return {
      accountType: 'free',
      hostIp: options.hostIp || detectLanIp(),
      bundlePrefix: 'com.robos.ipad',
      devices: [],
      leases: [],
    };
  }

  function saveState(next) {
    fs.mkdirSync(configDir, { recursive: true });
    const clean = {
      accountType: next.accountType === 'paid' ? 'paid' : 'free',
      hostIp: String(next.hostIp || detectLanIp()).trim(),
      bundlePrefix: String(next.bundlePrefix || 'com.robos.ipad').trim(),
      devices: Array.isArray(next.devices) ? next.devices : [],
      leases: Array.isArray(next.leases) ? next.leases : [],
      updatedAt: new Date().toISOString(),
    };
    fs.writeFileSync(configFile, JSON.stringify(clean, null, 2) + '\n', 'utf8');
    return clean;
  }

  function updateSettings(patch = {}) {
    const cur = loadState();
    return saveState({
      ...cur,
      ...(patch.accountType ? { accountType: patch.accountType } : {}),
      ...(patch.hostIp ? { hostIp: patch.hostIp } : {}),
      ...(patch.bundlePrefix ? { bundlePrefix: patch.bundlePrefix } : {}),
    });
  }

  function inspectToolchain() {
    const usbmuxRes = execRunner('usbmuxd', ['--version']);
    const usbmuxInstalled = usbmuxRes.status === 0 || /usbmuxd/i.test(usbmuxRes.stdout + usbmuxRes.stderr);

    const ideviceRes = execRunner('idevice_id', ['--version']);
    const libimobiledeviceInstalled = ideviceRes.status === 0 || /idevice_id/i.test(ideviceRes.stdout + ideviceRes.stderr);

    const installerRes = execRunner('ideviceinstaller', ['--version']);
    const ideviceinstallerInstalled = installerRes.status === 0 || /ideviceinstaller/i.test(installerRes.stdout + installerRes.stderr);

    const pmdRes = execRunner('pymobiledevice3', ['version']);
    const pymobiledeviceInstalled = pmdRes.status === 0 || /\d+\.\d+/.test(pmdRes.stdout + pmdRes.stderr);

    const xtoolRes = execRunner('xtool', ['--version']);
    const xtoolInstalled = xtoolRes.status === 0;
    const xtoolVersion = xtoolInstalled ? (xtoolRes.stdout || xtoolRes.stderr).trim().split(/\r?\n/)[0] : '';

    const swiftRes = execRunner('swift', ['--version']);
    const swiftInstalled = swiftRes.status === 0;
    const swiftVersion = swiftInstalled ? (swiftRes.stdout || swiftRes.stderr).trim().split(/\r?\n/)[0] : '';

    let darwinSdkInstalled = false;
    let darwinSdkStatus = 'Not installed';
    let appleAuthLoggedIn = false;
    let appleAuthStatus = 'Logged out';

    if (xtoolInstalled) {
      const sdkRes = execRunner('xtool', ['sdk', 'status']);
      const sdkText = `${sdkRes.stdout}\n${sdkRes.stderr}`.trim();
      darwinSdkStatus = sdkText.split(/\r?\n/)[0] || 'Not installed';
      darwinSdkInstalled = sdkRes.status === 0 && !/not installed|missing|none/i.test(sdkText);

      const authRes = execRunner('xtool', ['auth', 'status']);
      const authText = `${authRes.stdout}\n${authRes.stderr}`.trim();
      appleAuthStatus = authText.split(/\r?\n/)[0] || 'Logged out';
      appleAuthLoggedIn = authRes.status === 0 && !/logged out|not logged in|unauthenticated/i.test(authText);
    }

    if (!darwinSdkInstalled && swiftInstalled) {
      const swiftSdkRes = execRunner('swift', ['sdk', 'list']);
      if (swiftSdkRes.status === 0 && /darwin|ios/i.test(swiftSdkRes.stdout)) {
        darwinSdkInstalled = true;
        darwinSdkStatus = swiftSdkRes.stdout.trim().split(/\r?\n/).find((l) => /darwin|ios/i.test(l)) || 'darwin';
      }
    }

    const sideStorePath = path.join(cacheDir, 'SideStore.ipa');
    const sideStoreCached = fs.existsSync(sideStorePath);

    const nextSteps = [];
    if (!usbmuxInstalled || !libimobiledeviceInstalled || !ideviceinstallerInstalled || !xtoolInstalled || !swiftInstalled) {
      nextSteps.push({
        id: 'install-linux-deps',
        title: 'Install Linux USB, xtool & Swift 6 toolchain',
        command: './scripts/setup-ipad-dev.sh --with-sidestore',
      });
    }
    if (!appleAuthLoggedIn || !darwinSdkInstalled) {
      nextSteps.push({
        id: 'xtool-setup',
        title: !darwinSdkInstalled
          ? 'Authenticate your Free Apple ID & import Xcode.xip Darwin iOS SDK'
          : 'Authenticate your Free Apple ID with xtool',
        command: !darwinSdkInstalled ? 'xtool setup' : 'xtool auth login',
        note: 'Download Xcode.xip from https://developer.apple.com/download/all/?q=Xcode with your free Apple ID, then choose [1] Password in `xtool setup`.',
      });
    }
    if (xtoolInstalled && swiftInstalled && darwinSdkInstalled && appleAuthLoggedIn) {
      nextSteps.push({
        id: 'deploy-hub',
        title: 'Build, sign & install RobOS iPad Hub directly onto your iPad',
        command: './packages/robos-cli/robos-ipad deploy hub',
      });
    }

    return {
      usbmuxd: { installed: usbmuxInstalled },
      libimobiledevice: { installed: libimobiledeviceInstalled },
      ideviceinstaller: { installed: ideviceinstallerInstalled },
      pymobiledevice3: { installed: pymobiledeviceInstalled },
      xtool: { installed: xtoolInstalled, version: xtoolVersion },
      swift: { installed: swiftInstalled, version: swiftVersion },
      darwinSdk: { installed: darwinSdkInstalled, status: darwinSdkStatus },
      appleAuth: { loggedIn: appleAuthLoggedIn, status: appleAuthStatus },
      sideStore: { cached: sideStoreCached, path: sideStoreCached ? sideStorePath : null },
      readyForUsbPairing: Boolean(usbmuxInstalled && libimobiledeviceInstalled),
      readyToSideloadIpa: Boolean(usbmuxInstalled && xtoolInstalled && appleAuthLoggedIn),
      readyToBuildSwift: Boolean(xtoolInstalled && swiftInstalled && darwinSdkInstalled),
      readyFullDeploy: Boolean(usbmuxInstalled && xtoolInstalled && swiftInstalled && darwinSdkInstalled && appleAuthLoggedIn),
      nextSteps,
    };
  }

  function discoverDevices() {
    const state = loadState();
    const listRes = execRunner('idevice_id', ['-l']);
    const udids = listRes.status === 0
      ? listRes.stdout.split(/\r?\n/).map((s) => s.trim()).filter(Boolean)
      : [];

    const liveByUdid = new Map();

    for (const udid of udids) {
      const infoRes = execRunner('ideviceinfo', ['-s', '-u', udid]);
      const info = parseIdeviceInfoOutput(infoRes.stdout);
      const pairRes = execRunner('idevicepair', ['-u', udid, 'validate']);
      const paired = pairRes.status === 0 && /SUCCESS/i.test(pairRes.stdout + pairRes.stderr);

      let installedRobosApps = [];
      let sideStoreInstalled = false;
      let developerModeEnabled = null;
      if (paired) {
        const amfiRes = execRunner('pymobiledevice3', ['amfi', 'developer-mode-status', '--udid', udid]);
        if (amfiRes.status === 0) {
          const txt = `${amfiRes.stdout}\n${amfiRes.stderr}`.trim().toLowerCase();
          if (/\btrue\b/.test(txt)) developerModeEnabled = true;
          else if (/\bfalse\b/.test(txt)) developerModeEnabled = false;
        }
        const appsRes = execRunner('ideviceinstaller', ['-u', udid, 'list']);
        if (appsRes.status === 0) {
          const allApps = parseInstalledAppsCsv(appsRes.stdout);
          sideStoreInstalled = allApps.some((a) => /sidestore/i.test(a.bundleId) || /sidestore/i.test(a.name));
          installedRobosApps = allApps.filter((a) => /robos/i.test(a.bundleId) || /robos/i.test(a.name) || /sidestore/i.test(a.bundleId));
        }
      }

      const productType = info.ProductType || 'iPad';
      const device = {
        udid,
        name: info.DeviceName || 'iPad',
        deviceClass: info.DeviceClass || 'iPad',
        productType,
        modelName: IPAD_MODEL_NAMES[productType] || productType,
        osVersion: info.ProductVersion || '',
        buildVersion: info.BuildVersion || '',
        cpuArchitecture: info.CPUArchitecture || 'arm64',
        wifiMac: info.WiFiAddress || '',
        connected: true,
        transport: 'usb',
        paired,
        developerModeEnabled,
        sideStoreInstalled,
        installedRobosApps,
        lastSeenAt: new Date().toISOString(),
      };
      liveByUdid.set(udid, device);
    }

    // Merge with previously saved devices so unplugged iPads remain visible with their 7-day refresh countdown
    const merged = [];
    const seen = new Set();
    for (const [udid, live] of liveByUdid.entries()) {
      seen.add(udid);
      merged.push(live);
    }
    for (const saved of state.devices) {
      if (!saved || !saved.udid || seen.has(saved.udid)) continue;
      merged.push({
        ...saved,
        connected: false,
      });
    }

    // Persist updated known devices
    saveState({
      ...state,
      devices: merged.map((d) => ({
        udid: d.udid,
        name: d.name,
        deviceClass: d.deviceClass,
        productType: d.productType,
        modelName: d.modelName,
        osVersion: d.osVersion,
        buildVersion: d.buildVersion,
        cpuArchitecture: d.cpuArchitecture,
        wifiMac: d.wifiMac,
        paired: d.paired,
        developerModeEnabled: d.developerModeEnabled ?? null,
        sideStoreInstalled: Boolean(d.sideStoreInstalled),
        installedRobosApps: d.installedRobosApps || [],
        lastSeenAt: d.lastSeenAt,
      })),
    });

    // Fallback check: detect raw Apple USB iPad via lsusb if usbmuxd hasn't woken yet
    let rawUsbHint = null;
    if (udids.length === 0) {
      const usbRes = execRunner('lsusb', []);
      if (usbRes.status === 0 && /05ac:12a[0-9a-f]/i.test(usbRes.stdout)) {
        rawUsbHint = usbRes.stdout.split(/\r?\n/).find((l) => /05ac:12a/i.test(l))?.trim() || 'Apple iPad detected on USB bus';
      }
    }

    return {
      devices: merged,
      connectedCount: udids.length,
      rawUsbHint,
    };
  }

  function pairDevice(udid) {
    let targetUdid = udid;
    if (!targetUdid) {
      const found = discoverDevices();
      targetUdid = found.devices.find((d) => d.connected)?.udid || '';
    }
    if (!targetUdid) {
      return { ok: false, error: 'No USB-connected iPad detected. Plug in your iPad and unlock its screen.' };
    }
    const res = execRunner('idevicepair', ['-u', targetUdid, 'pair'], { timeout: 20000 });
    const combined = `${res.stdout}\n${res.stderr}`.trim();
    const ok = res.status === 0 && /SUCCESS/i.test(combined);
    discoverDevices();
    return {
      ok,
      udid: targetUdid,
      message: combined || (ok ? `Paired with ${targetUdid}` : 'Pairing failed — unlock your iPad and tap "Trust" when prompted.'),
    };
  }

  /**
   * Unhides the "Developer Mode" row in iPadOS Settings -> Privacy & Security
   * via Apple's com.apple.amfi.lockdown service (`pymobiledevice3 amfi reveal-developer-mode`).
   */
  function revealDeveloperMode(udid) {
    let targetUdid = udid;
    if (!targetUdid) {
      const found = discoverDevices();
      targetUdid = found.devices.find((d) => d.connected)?.udid || '';
    }
    if (!targetUdid) {
      return { ok: false, error: 'No USB-connected iPad detected. Plug in your iPad, unlock it, and tap Trust first.' };
    }
    const res = execRunner('pymobiledevice3', ['amfi', 'reveal-developer-mode', '--udid', targetUdid], { timeout: 20000 });
    const combined = `${res.stdout}\n${res.stderr}`.trim();
    const ok = res.status === 0;
    const statusRes = execRunner('pymobiledevice3', ['amfi', 'developer-mode-status', '--udid', targetUdid]);
    const developerModeEnabled = statusRes.status === 0 && /\btrue\b/i.test(`${statusRes.stdout}\n${statusRes.stderr}`);
    discoverDevices();
    return {
      ok,
      udid: targetUdid,
      developerModeEnabled,
      message: ok
        ? 'Revealed Developer Mode menu on your iPad! Close/back out of Settings, reopen Settings -> Privacy & Security, scroll to the bottom under Security, and toggle Developer Mode ON.'
        : (combined || 'Failed to reveal Developer Mode. Run `./scripts/setup-ipad-dev.sh` to ensure pymobiledevice3 is installed.'),
    };
  }

  function enrichLease(lease, accountType = 'free') {
    const now = Date.now();
    const expMs = Date.parse(lease.expiresAt || '') || now;
    const diffMs = expMs - now;
    const hoursRemaining = Math.max(0, Math.round(diffMs / 3600000));
    const daysRemaining = Number((Math.max(0, diffMs) / 86400000).toFixed(1));
    return {
      ...lease,
      accountType,
      expired: diffMs <= 0,
      expiringSoon: diffMs > 0 && diffMs < 48 * 3600000,
      hoursRemaining,
      daysRemaining,
    };
  }

  function getLeases(udid = '') {
    const state = loadState();
    const maxSlots = state.accountType === 'paid' ? 999 : FREE_APPLE_ID_MAX_SLOTS;
    const filtered = state.leases
      .filter((l) => !udid || !l.udid || l.udid === udid)
      .map((l) => enrichLease(l, state.accountType));
    const activeSlots = filtered.filter((l) => !l.expired).length;
    return {
      accountType: state.accountType,
      maxSlots,
      usedSlots: activeSlots,
      remainingSlots: Math.max(0, maxSlots - activeSlots),
      expiryDays: state.accountType === 'paid' ? PAID_APPLE_ID_EXPIRY_DAYS : FREE_APPLE_ID_EXPIRY_DAYS,
      leases: filtered,
    };
  }

  function recordInstallLease({ bundleId, appName, templateId, udid, deviceName }) {
    const state = loadState();
    const now = new Date();
    const days = state.accountType === 'paid' ? PAID_APPLE_ID_EXPIRY_DAYS : FREE_APPLE_ID_EXPIRY_DAYS;
    const expiresAt = new Date(now.getTime() + days * 86400000).toISOString();
    const others = state.leases.filter((l) => !(l.bundleId === bundleId && (l.udid || '') === (udid || '')));
    const entry = {
      bundleId,
      appName: appName || bundleId,
      templateId: templateId || null,
      udid: udid || '',
      deviceName: deviceName || 'iPad',
      installedAt: now.toISOString(),
      expiresAt,
    };
    const updated = saveState({
      ...state,
      leases: [entry, ...others],
    });
    return enrichLease(entry, updated.accountType);
  }

  function removeLease(bundleId, udid = '') {
    const state = loadState();
    saveState({
      ...state,
      leases: state.leases.filter((l) => !(l.bundleId === bundleId && (!udid || l.udid === udid))),
    });
    return getLeases(udid);
  }

  function generateXtoolProject(templateId = 'hub', opts = {}) {
    const tpl = IPAD_APP_TEMPLATES.find((t) => t.id === templateId);
    if (!tpl) {
      throw new Error(`Unknown iPad app template '${templateId}'. Valid ids: ${IPAD_APP_TEMPLATES.map((t) => t.id).join(', ')}`);
    }
    const state = loadState();
    const hostIp = opts.hostIp !== undefined
      ? String(opts.hostIp).trim()
      : String(state.hostIp || detectLanIp()).trim();
    const bundlePrefix = String(opts.bundlePrefix || state.bundlePrefix || 'com.robos.ipad').trim().replace(/\.+$/, '');
    const suffixMap = {
      'voice-assistant': 'assistant',
      hub: 'hub',
      'smart-home': 'smarthome',
      'movie-player': 'movieplayer',
      'audio-player': 'audioplayer',
      'ebook-reader': 'ebookreader',
      'media-reader': 'media',
      'nearby-flights': 'flights',
    };
    const suffix = suffixMap[tpl.id] || 'media';
    const bundleId = opts.bundleId || `${bundlePrefix}.${suffix}`;

    const projectDir = opts.outDir || path.join(projectsDir, tpl.packageName);
    const sourcesDir = path.join(projectDir, 'Sources', tpl.moduleName);
    const resourcesDir = path.join(projectDir, 'Resources');

    if (tpl.sourcePackageDir) {
      const repoSrcDir = path.resolve(__dirname, '..', tpl.sourcePackageDir);
      if (fs.existsSync(path.join(repoSrcDir, 'Package.swift'))) {
        fs.mkdirSync(projectDir, { recursive: true });
        for (const rel of ['Package.swift', 'Info.plist', '.gitignore']) {
          const srcFile = path.join(repoSrcDir, rel);
          if (fs.existsSync(srcFile)) {
            fs.copyFileSync(srcFile, path.join(projectDir, rel));
          }
        }
        fs.writeFileSync(
          path.join(projectDir, 'xtool.yml'),
          `version: 1\nproduct: ${tpl.moduleName}\nbundleID: ${bundleId}\ninfoPath: Info.plist\niconPath: Resources/AppIcon.png\n`,
          'utf8'
        );
        fs.mkdirSync(resourcesDir, { recursive: true });
        fs.writeFileSync(path.join(resourcesDir, 'AppIcon.png'), buildIpadAppIconPng(iconSize, tpl.accentRgb));

        const copyTree = (srcRoot, dstRoot) => {
          if (!fs.existsSync(srcRoot)) return;
          fs.mkdirSync(dstRoot, { recursive: true });
          for (const entry of fs.readdirSync(srcRoot, { withFileTypes: true })) {
            const s = path.join(srcRoot, entry.name);
            const d = path.join(dstRoot, entry.name);
            if (entry.isDirectory()) {
              copyTree(s, d);
            } else {
              let content = fs.readFileSync(s);
              if (entry.name === 'RobOSAssistantApp.swift') {
                const patched = content.toString('utf8').replace(
                  'AssistantCoordinator()',
                  `AssistantCoordinator(defaultHostIp: "${hostIp}")`
                );
                content = Buffer.from(patched, 'utf8');
              } else if (entry.name === 'RobOSFlightApp.swift' && hostIp) {
                const patched = content.toString('utf8').replace(
                  'FlightStore(defaultHostIp: "192.168.1.25")',
                  `FlightStore(defaultHostIp: "${hostIp}")`
                );
                content = Buffer.from(patched, 'utf8');
              }
              fs.writeFileSync(d, content);
            }
          }
        };
        copyTree(path.join(repoSrcDir, 'Sources'), path.join(projectDir, 'Sources'));
        copyTree(path.join(repoSrcDir, 'Tests'), path.join(projectDir, 'Tests'));

        const sideloadSh = `#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
SWIFTLY_ENV="\${SWIFTLY_HOME_DIR:-\$HOME/.local/share/swiftly}/env.sh"
[[ -f "\$SWIFTLY_ENV" ]] && . "\$SWIFTLY_ENV"
export PATH="\$HOME/.local/share/swiftly/bin:/usr/local/bin:\$PATH"
if [[ "\${1:-deploy}" == "build" ]]; then
  xtool dev build -c release --ipa
else
  xtool dev run \${ROBOS_IPAD_UDID:+-u "\$ROBOS_IPAD_UDID"}
fi
`;
        const scriptPath = path.join(projectDir, 'sideload-ipad.sh');
        fs.writeFileSync(scriptPath, sideloadSh, 'utf8');
        fs.chmodSync(scriptPath, 0o755);

        return {
          ok: true,
          templateId: tpl.id,
          packageName: tpl.packageName,
          displayName: tpl.displayName,
          bundleId,
          hostIp,
          projectDir,
          files: ['Package.swift', 'xtool.yml', 'Info.plist', 'Resources/AppIcon.png', 'Sources/RobOSAssistantCore/*', 'Sources/RobOSAssistant/*', 'sideload-ipad.sh'],
        };
      }
    }

    fs.mkdirSync(sourcesDir, { recursive: true });
    fs.mkdirSync(resourcesDir, { recursive: true });

    const packageSwift = `// swift-tools-version: 5.10

import PackageDescription

let package = Package(
    name: "${tpl.packageName}",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        // xtool requires a single library product representing the main iOS/iPadOS app.
        .library(
            name: "${tpl.moduleName}",
            targets: ["${tpl.moduleName}"]
        ),
    ],
    targets: [
        .target(
            name: "${tpl.moduleName}"
        ),
    ]
)
`;

    const xtoolYml = `version: 1
bundleID: ${bundleId}
infoPath: Info.plist
iconPath: Resources/AppIcon.png
`;

    const needsBgAudio = tpl.id === 'audio-player' || tpl.id === 'movie-player' || tpl.id === 'media-reader';
    const infoPlist = buildInfoPlist({ displayName: tpl.displayName, backgroundAudio: needsBgAudio });

    const appEntrySwift = `import SwiftUI

@main
struct ${tpl.moduleName}App: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
`;

    fs.writeFileSync(path.join(projectDir, 'Package.swift'), packageSwift, 'utf8');
    fs.writeFileSync(path.join(projectDir, 'xtool.yml'), xtoolYml, 'utf8');
    fs.writeFileSync(path.join(projectDir, 'Info.plist'), infoPlist, 'utf8');
    fs.writeFileSync(
      path.join(projectDir, '.gitignore'),
      '.DS_Store\n/.build\n/xtool\n',
      'utf8'
    );
    fs.writeFileSync(
      path.join(resourcesDir, 'AppIcon.png'),
      buildIpadAppIconPng(iconSize, tpl.accentRgb)
    );
    fs.writeFileSync(path.join(sourcesDir, `${tpl.moduleName}App.swift`), appEntrySwift, 'utf8');

    const writtenFiles = [
      'Package.swift',
      'xtool.yml',
      'Info.plist',
      'Resources/AppIcon.png',
      `Sources/${tpl.moduleName}/${tpl.moduleName}App.swift`,
    ];

    if (tpl.id === 'hub') {
      fs.writeFileSync(path.join(sourcesDir, 'ContentView.swift'), buildHubContentViewSwift(hostIp), 'utf8');
      fs.writeFileSync(path.join(sourcesDir, 'RobOSWebContainer.swift'), buildWebContainerSwift(), 'utf8');
      fs.writeFileSync(path.join(sourcesDir, 'SmartHomeLanView.swift'), buildSmartHomeLanSwift(), 'utf8');
      writtenFiles.push(
        `Sources/${tpl.moduleName}/ContentView.swift`,
        `Sources/${tpl.moduleName}/RobOSWebContainer.swift`,
        `Sources/${tpl.moduleName}/SmartHomeLanView.swift`
      );
    } else if (tpl.id === 'smart-home') {
      const standaloneSmartHome = `import SwiftUI

struct ContentView: View {
    var body: some View {
        NavigationStack {
            SmartHomeLanView()
        }
        .preferredColorScheme(.dark)
    }
}
`;
      fs.writeFileSync(path.join(sourcesDir, 'ContentView.swift'), standaloneSmartHome, 'utf8');
      fs.writeFileSync(path.join(sourcesDir, 'SmartHomeLanView.swift'), buildSmartHomeLanSwift(), 'utf8');
      writtenFiles.push(
        `Sources/${tpl.moduleName}/ContentView.swift`,
        `Sources/${tpl.moduleName}/SmartHomeLanView.swift`
      );
    } else if (tpl.id === 'movie-player') {
      fs.writeFileSync(path.join(sourcesDir, 'RobOSServerResolver.swift'), buildServerResolverSwift(), 'utf8');
      fs.writeFileSync(path.join(sourcesDir, 'ContentView.swift'), buildStandaloneServerAppContentViewSwift({
        defaultHostIp: hostIp,
        title: 'Movie Player',
        port: 19234,
        urlPath: '/movie-player/',
        accentColor: 'cyan',
        sfSymbol: 'film.fill',
        serverLabel: 'RobOS Media Server (Movies & TV)',
      }), 'utf8');
      fs.writeFileSync(path.join(sourcesDir, 'RobOSWebContainer.swift'), buildWebContainerSwift(), 'utf8');
      writtenFiles.push(
        `Sources/${tpl.moduleName}/RobOSServerResolver.swift`,
        `Sources/${tpl.moduleName}/ContentView.swift`,
        `Sources/${tpl.moduleName}/RobOSWebContainer.swift`
      );
    } else if (tpl.id === 'audio-player') {
      fs.writeFileSync(path.join(sourcesDir, 'RobOSServerResolver.swift'), buildServerResolverSwift(), 'utf8');
      fs.writeFileSync(path.join(sourcesDir, 'ContentView.swift'), buildStandaloneServerAppContentViewSwift({
        defaultHostIp: hostIp,
        title: 'Audio Player',
        port: 19234,
        urlPath: '/audio-player/',
        accentColor: 'pink',
        sfSymbol: 'music.note.list',
        serverLabel: 'RobOS Media Server (Music Library)',
      }), 'utf8');
      fs.writeFileSync(path.join(sourcesDir, 'RobOSWebContainer.swift'), buildWebContainerSwift(), 'utf8');
      writtenFiles.push(
        `Sources/${tpl.moduleName}/RobOSServerResolver.swift`,
        `Sources/${tpl.moduleName}/ContentView.swift`,
        `Sources/${tpl.moduleName}/RobOSWebContainer.swift`
      );
    } else if (tpl.id === 'ebook-reader') {
      fs.writeFileSync(path.join(sourcesDir, 'RobOSServerResolver.swift'), buildServerResolverSwift(), 'utf8');
      fs.writeFileSync(path.join(sourcesDir, 'ContentView.swift'), buildStandaloneServerAppContentViewSwift({
        defaultHostIp: hostIp,
        title: 'eBook Reader',
        port: 19236,
        urlPath: '/',
        accentColor: 'mint',
        sfSymbol: 'book.pages.fill',
        serverLabel: 'RobOS eBook Server (eReader & Calibre)',
      }), 'utf8');
      fs.writeFileSync(path.join(sourcesDir, 'RobOSWebContainer.swift'), buildWebContainerSwift(), 'utf8');
      writtenFiles.push(
        `Sources/${tpl.moduleName}/RobOSServerResolver.swift`,
        `Sources/${tpl.moduleName}/ContentView.swift`,
        `Sources/${tpl.moduleName}/RobOSWebContainer.swift`
      );
    } else {
      fs.writeFileSync(path.join(sourcesDir, 'RobOSServerResolver.swift'), buildServerResolverSwift(), 'utf8');
      fs.writeFileSync(path.join(sourcesDir, 'ContentView.swift'), buildMediaReaderContentViewSwift(hostIp), 'utf8');
      fs.writeFileSync(path.join(sourcesDir, 'RobOSWebContainer.swift'), buildWebContainerSwift(), 'utf8');
      writtenFiles.push(
        `Sources/${tpl.moduleName}/RobOSServerResolver.swift`,
        `Sources/${tpl.moduleName}/ContentView.swift`,
        `Sources/${tpl.moduleName}/RobOSWebContainer.swift`
      );
    }

    const sideloadSh = `#!/usr/bin/env bash
# Generated by RobOS iPad Studio for ${tpl.displayName} (${bundleId})
set -euo pipefail
cd "$(dirname "$0")"

SWIFTLY_ENV="\${SWIFTLY_HOME_DIR:-\$HOME/.local/share/swiftly}/env.sh"
if [[ -f "\$SWIFTLY_ENV" ]]; then
  . "\$SWIFTLY_ENV"
fi
export PATH="\$HOME/.local/share/swiftly/bin:/usr/local/bin:\$PATH"

ACTION="\${1:-deploy}"
UDID_ARG=()
if [[ -n "\${ROBOS_IPAD_UDID:-}" ]]; then
  UDID_ARG=(-u "\$ROBOS_IPAD_UDID")
fi

case "\$ACTION" in
  build)
    echo "Building ${tpl.packageName}.ipa with xtool..."
    xtool dev build --ipa
    ;;
  deploy|run)
    echo "Building, signing & sideloading ${tpl.displayName} (${bundleId}) to connected iPad..."
    xtool dev run "\${UDID_ARG[@]}"
    ;;
  *)
    echo "Usage: \$0 [deploy|build]" >&2
    exit 1
    ;;
esac
`;
    const scriptPath = path.join(projectDir, 'sideload-ipad.sh');
    fs.writeFileSync(scriptPath, sideloadSh, 'utf8');
    fs.chmodSync(scriptPath, 0o755);
    writtenFiles.push('sideload-ipad.sh');

    return {
      ok: true,
      templateId: tpl.id,
      packageName: tpl.packageName,
      displayName: tpl.displayName,
      bundleId,
      hostIp,
      projectDir,
      files: writtenFiles,
    };
  }

  function buildIpa(templateId = 'hub', opts = {}) {
    const gen = generateXtoolProject(templateId, opts);
    const args = ['dev', 'build', '--ipa'];
    if (opts.sign) args.push('--sign');
    const res = execRunner('xtool', args, { cwd: gen.projectDir, timeout: 300000 });
    const output = `${res.stdout}\n${res.stderr}`.trim();
    const xtoolOutDir = path.join(gen.projectDir, 'xtool');
    let ipaPath = null;
    if (fs.existsSync(xtoolOutDir)) {
      const ipaName = fs.readdirSync(xtoolOutDir).find((f) => f.endsWith('.ipa'));
      if (ipaName) ipaPath = path.join(xtoolOutDir, ipaName);
    }
    return {
      ok: res.status === 0,
      status: res.status,
      projectDir: gen.projectDir,
      bundleId: gen.bundleId,
      ipaPath,
      output,
      hint: res.status !== 0 ? diagnoseXtoolFailure(output) : null,
    };
  }

  function diagnoseXtoolFailure(output) {
    const text = String(output || '');
    if (/logged out|auth|login|AuthToken/i.test(text)) {
      return 'Run `xtool auth login` (or `xtool setup`) in a terminal to sign in with your Free Apple ID (choose [1] Password).';
    }
    if (/sdk|darwin|Xcode\.xip/i.test(text)) {
      return 'Darwin iOS SDK is not installed yet. Download Xcode.xip from https://developer.apple.com/download/all/?q=Xcode and run `xtool setup`.';
    }
    if (/Developer Mode|AMFI|0xe80000dd|0xe8008015/i.test(text)) {
      return 'Ensure Developer Mode is enabled on your iPad (Settings -> Privacy & Security -> Developer Mode -> ON) and trust your Apple ID in Settings -> General -> VPN & Device Management.';
    }
    if (/No device|Waiting for device|usbmux/i.test(text)) {
      return 'Connect your iPad via USB, unlock the screen, and pair it first (`robos-ipad pair`).';
    }
    return 'Check the xtool build output above or run `./packages/robos-cli/robos-ipad doctor` to verify all prerequisites.';
  }

  function deployToIpad(templateId = 'hub', opts = {}) {
    const gen = generateXtoolProject(templateId, opts);
    const found = discoverDevices();
    const targetDevice = opts.udid
      ? found.devices.find((d) => d.udid === opts.udid) || { udid: opts.udid, name: 'iPad' }
      : found.devices.find((d) => d.connected) || null;

    if (!targetDevice) {
      return {
        ok: false,
        projectDir: gen.projectDir,
        bundleId: gen.bundleId,
        error: 'No USB-connected iPad found. Plug in your iPad, unlock it, and tap Trust.',
      };
    }

    const leaseState = getLeases(targetDevice.udid);
    const alreadyLeased = leaseState.leases.some((l) => l.bundleId === gen.bundleId && !l.expired);
    if (leaseState.accountType === 'free' && !alreadyLeased && leaseState.remainingSlots <= 0) {
      return {
        ok: false,
        projectDir: gen.projectDir,
        bundleId: gen.bundleId,
        error: `Free Apple ID 3-app sideload limit reached (${leaseState.usedSlots}/${leaseState.maxSlots} active slots). Use the all-in-one 'hub' template, remove an old sideloaded app from your iPad, or switch Account Type to Paid.`,
      };
    }

    const args = ['dev', 'run'];
    if (targetDevice.udid) args.push('-u', targetDevice.udid);
    let res = execRunner('xtool', args, { cwd: gen.projectDir, timeout: 300000 });
    let output = `${res.stdout}\n${res.stderr}`.trim();
    let ok = res.status === 0;

    // Fallback when local Darwin iOS SDK (Xcode.xip) is not installed on Linux:
    // fetch the unsigned prebuilt .ipa from GitHub Releases (ipad-apps-latest) and
    // sign + install it locally on Linux using the user's own `xtool auth` Apple ID!
    if (!ok && opts.allowPrebuiltFallback !== false && /sdk|darwin|Xcode\.xip/i.test(output)) {
      fs.mkdirSync(cacheDir, { recursive: true });
      const cachedIpa = path.join(cacheDir, `${gen.packageName}.ipa`);
      const prebuiltUrl = `${PREBUILT_IPA_RELEASE_BASE}/${gen.packageName}.ipa?t=${Date.now()}`;
      const dlRes = execRunner('curl', ['-fL', '-sS', '-H', 'Cache-Control: no-cache', prebuiltUrl, '-o', cachedIpa], { timeout: 120000 });
      if (dlRes.status === 0 && fs.existsSync(cachedIpa) && fs.statSync(cachedIpa).size > 1024) {
        const instArgs = ['install', cachedIpa];
        if (targetDevice.udid) instArgs.push('-u', targetDevice.udid);
        const instRes = execRunner('xtool', instArgs, { timeout: 240000 });
        res = instRes;
        output = `[Fetched prebuilt unsigned ${gen.packageName}.ipa -> signing locally with xtool]\n${instRes.stdout}\n${instRes.stderr}`.trim();
        ok = instRes.status === 0;
      }
    }

    let lease = null;
    if (ok) {
      lease = recordInstallLease({
        bundleId: gen.bundleId,
        appName: gen.displayName,
        templateId: gen.templateId,
        udid: targetDevice.udid,
        deviceName: targetDevice.name,
      });
    }

    return {
      ok,
      status: res.status,
      udid: targetDevice.udid,
      deviceName: targetDevice.name,
      projectDir: gen.projectDir,
      bundleId: gen.bundleId,
      lease,
      output,
      hint: !ok ? diagnoseXtoolFailure(output) : null,
    };
  }

  function installCustomIpa(ipaPath, opts = {}) {
    const resolved = path.resolve(String(ipaPath || ''));
    if (!fs.existsSync(resolved)) {
      return { ok: false, error: `IPA file not found: ${resolved}` };
    }
    const found = discoverDevices();
    const targetDevice = opts.udid
      ? found.devices.find((d) => d.udid === opts.udid) || { udid: opts.udid, name: 'iPad' }
      : found.devices.find((d) => d.connected) || null;

    if (!targetDevice) {
      return { ok: false, error: 'No USB-connected iPad found. Plug in your iPad and unlock its screen.' };
    }

    const args = ['install', resolved];
    if (targetDevice.udid) args.push('-u', targetDevice.udid);
    const res = execRunner('xtool', args, { timeout: 240000 });
    const output = `${res.stdout}\n${res.stderr}`.trim();
    const ok = res.status === 0;
    let lease = null;
    if (ok) {
      const baseName = path.basename(resolved, '.ipa');
      const bundleId = opts.bundleId || (/sidestore/i.test(baseName) ? SIDESTORE_BUNDLE_ID : `custom.${baseName.toLowerCase()}`);
      lease = recordInstallLease({
        bundleId,
        appName: opts.appName || baseName,
        templateId: null,
        udid: targetDevice.udid,
        deviceName: targetDevice.name,
      });
    }
    return {
      ok,
      status: res.status,
      ipaPath: resolved,
      udid: targetDevice.udid,
      deviceName: targetDevice.name,
      lease,
      output,
      hint: !ok ? diagnoseXtoolFailure(output) : null,
    };
  }

  function downloadFile(url, destFile) {
    return new Promise((resolve, reject) => {
      fs.mkdirSync(path.dirname(destFile), { recursive: true });
      const request = (targetUrl, redirects = 0) => {
        if (redirects > 6) return reject(new Error('Too many redirects'));
        const mod = targetUrl.startsWith('https:') ? https : http;
        mod.get(targetUrl, { headers: { 'User-Agent': 'RobOS-iPad-Studio/1.0' } }, (res) => {
          if ([301, 302, 303, 307, 308].includes(res.statusCode) && res.headers.location) {
            res.resume();
            return request(new URL(res.headers.location, targetUrl).toString(), redirects + 1);
          }
          if (res.statusCode !== 200) {
            res.resume();
            return reject(new Error(`HTTP ${res.statusCode} downloading ${targetUrl}`));
          }
          const tmp = `${destFile}.part`;
          const out = fs.createWriteStream(tmp);
          res.pipe(out);
          out.on('finish', () => {
            out.close(() => {
              fs.renameSync(tmp, destFile);
              resolve(destFile);
            });
          });
          out.on('error', reject);
        }).on('error', reject);
      };
      request(url);
    });
  }

  async function ensureSideStoreIpa(opts = {}) {
    const dest = path.join(cacheDir, 'SideStore.ipa');
    if (fs.existsSync(dest) && !opts.forceDownload) {
      return { ok: true, cached: true, path: dest };
    }
    await downloadFile(opts.url || SIDESTORE_RELEASE_URL, dest);
    return { ok: true, cached: false, path: dest };
  }

  async function installSideStore(opts = {}) {
    const dl = await ensureSideStoreIpa(opts);
    return installCustomIpa(dl.path, {
      ...opts,
      bundleId: SIDESTORE_BUNDLE_ID,
      appName: 'SideStore',
    });
  }

  /**
   * Generates a zero-expiry Apple Configuration Profile (`.mobileconfig`) containing
   * full-screen Home Screen WebClips (`com.apple.webClip.managed`) for RobOS web services.
   * WebClips do NOT consume any of the 3 Free Apple ID `.ipa` slots and NEVER expire after 7 days.
   */
  function generateMobileConfig(opts = {}) {
    const state = loadState();
    const hostIp = opts.hostIp !== undefined
      ? String(opts.hostIp).trim()
      : String(state.hostIp || detectLanIp()).trim();
    const selectedIds = Array.isArray(opts.experienceIds) && opts.experienceIds.length
      ? new Set(opts.experienceIds)
      : null;
    const experiences = ROBOS_WEB_EXPERIENCES.filter((e) => !selectedIds || selectedIds.has(e.id));

    const payloadsXml = experiences.map((exp) => {
      const iconBase64 = buildIpadAppIconPng(180, exp.accentRgb).toString('base64');
      const clipUuid = crypto.createHash('sha256').update(`robos-webclip-${hostIp}-${exp.id}`).digest('hex').slice(0, 32).toUpperCase();
      const formattedUuid = `${clipUuid.slice(0, 8)}-${clipUuid.slice(8, 12)}-${clipUuid.slice(12, 16)}-${clipUuid.slice(16, 20)}-${clipUuid.slice(20, 32)}`;
      const url = `http://${hostIp}:${exp.port}${exp.path}`;
      return `    <dict>
      <key>FullScreen</key>
      <true/>
      <key>Icon</key>
      <data>${iconBase64}</data>
      <key>IsRemovable</key>
      <true/>
      <key>Label</key>
      <string>${escapeXml(exp.title)}</string>
      <key>PayloadDescription</key>
      <string>${escapeXml(exp.subtitle)}</string>
      <key>PayloadDisplayName</key>
      <string>${escapeXml(exp.title)} WebClip</string>
      <key>PayloadIdentifier</key>
      <string>com.robos.ipad.webclip.${escapeXml(exp.id)}</string>
      <key>PayloadType</key>
      <string>com.apple.webClip.managed</string>
      <key>PayloadUUID</key>
      <string>${formattedUuid}</string>
      <key>PayloadVersion</key>
      <integer>1</integer>
      <key>Precomposed</key>
      <true/>
      <key>URL</key>
      <string>${escapeXml(url)}</string>
    </dict>`;
    }).join('\n');

    const rootHash = crypto.createHash('sha256').update(`robos-profile-${hostIp}`).digest('hex').slice(0, 32).toUpperCase();
    const rootUuid = `${rootHash.slice(0, 8)}-${rootHash.slice(8, 12)}-${rootHash.slice(12, 16)}-${rootHash.slice(16, 20)}-${rootHash.slice(20, 32)}`;

    const xml = `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>PayloadContent</key>
  <array>
${payloadsXml}
  </array>
  <key>PayloadDescription</key>
  <string>Installs full-screen, zero-expiry Home Screen icons on your iPad for RobOS Media, eReader, Shopping Lists, Dashboards, Calendar, and Game Theater on ${escapeXml(hostIp)}.</string>
  <key>PayloadDisplayName</key>
  <string>RobOS Apps (${escapeXml(hostIp)})</string>
  <key>PayloadIdentifier</key>
  <string>com.robos.ipad.webclips</string>
  <key>PayloadOrganization</key>
  <string>RobOS</string>
  <key>PayloadRemovalDisallowed</key>
  <false/>
  <key>PayloadType</key>
  <string>Configuration</string>
  <key>PayloadUUID</key>
  <string>${rootUuid}</string>
  <key>PayloadVersion</key>
  <integer>1</integer>
</dict>
</plist>
`;

    if (opts.outFile) {
      fs.mkdirSync(path.dirname(path.resolve(opts.outFile)), { recursive: true });
      fs.writeFileSync(path.resolve(opts.outFile), xml, 'utf8');
    }
    return {
      hostIp,
      count: experiences.length,
      xml,
      outFile: opts.outFile ? path.resolve(opts.outFile) : null,
    };
  }

  function findBuiltIpas() {
    const ipas = [];
    if (fs.existsSync(projectsDir)) {
      for (const pkg of fs.readdirSync(projectsDir)) {
        const xtDir = path.join(projectsDir, pkg, 'xtool');
        if (!fs.existsSync(xtDir)) continue;
        for (const f of fs.readdirSync(xtDir)) {
          if (f.endsWith('.ipa')) {
            const full = path.join(xtDir, f);
            const st = fs.statSync(full);
            ipas.push({ name: f, packageName: pkg, path: full, sizeBytes: st.size });
          }
        }
      }
    }
    const sideStoreFile = path.join(cacheDir, 'SideStore.ipa');
    if (fs.existsSync(sideStoreFile)) {
      const st = fs.statSync(sideStoreFile);
      ipas.push({ name: 'SideStore.ipa', packageName: 'SideStore', path: sideStoreFile, sizeBytes: st.size });
    }
    return ipas;
  }

  function startCompanionServer(portOverride) {
    if (companionServer) {
      return Promise.resolve({
        running: true,
        port: companionPort,
        url: `http://${loadState().hostIp}:${companionPort}`,
      });
    }
    const targetPort = typeof portOverride === 'number' ? portOverride : companionPort;
    return new Promise((resolve, reject) => {
      const srv = http.createServer((req, res) => {
        const reqUrl = new URL(req.url || '/', `http://${req.headers.host || 'localhost'}`);
        const state = loadState();
        const hostIp = state.hostIp || detectLanIp();

        if (reqUrl.pathname === '/api/health') {
          res.writeHead(200, { 'Content-Type': 'application/json' });
          res.end(JSON.stringify({ ok: true, service: 'robos-ipad-companion', hostIp, port: companionPort }));
          return;
        }

        if (reqUrl.pathname === '/robos-apps.mobileconfig') {
          const profile = generateMobileConfig({ hostIp });
          res.writeHead(200, {
            'Content-Type': 'application/x-apple-aspen-config',
            'Content-Disposition': 'attachment; filename="robos-apps.mobileconfig"',
          });
          res.end(profile.xml);
          return;
        }

        if (reqUrl.pathname.startsWith('/ipa/')) {
          const requested = path.basename(decodeURIComponent(reqUrl.pathname.slice(5)));
          const match = findBuiltIpas().find((i) => i.name === requested);
          if (!match) {
            res.writeHead(404, { 'Content-Type': 'text/plain' });
            res.end('IPA not found');
            return;
          }
          res.writeHead(200, {
            'Content-Type': 'application/octet-stream',
            'Content-Length': match.sizeBytes,
            'Content-Disposition': `attachment; filename="${match.name}"`,
          });
          fs.createReadStream(match.path).pipe(res);
          return;
        }

        const ipas = findBuiltIpas();
        const ipaLinks = ipas.length
          ? ipas.map((i) => {
            const dlUrl = `http://${hostIp}:${companionPort}/ipa/${encodeURIComponent(i.name)}`;
            const sideUrl = `sidestore://install?url=${encodeURIComponent(dlUrl)}`;
            return `<div class="card"><strong>${escapeXml(i.name)}</strong> (${(i.sizeBytes / 1048576).toFixed(1)} MB)<div class="actions"><a class="btn" href="${escapeXml(sideUrl)}">Open in SideStore</a> <a class="btn secondary" href="${escapeXml(dlUrl)}">Download .ipa</a></div></div>`;
          }).join('\n')
          : '<p class="muted">No .ipa artifacts built yet. Build RobOSiPadHub in RobOS iPad Studio or run <code>robos-ipad deploy hub</code> over USB.</p>';

        const serviceLinks = ROBOS_WEB_EXPERIENCES.map((e) => (
          `<a class="card link" href="http://${escapeXml(hostIp)}:${e.port}${e.path}"><strong>${escapeXml(e.title)}</strong><span>:${e.port} — ${escapeXml(e.subtitle)}</span></a>`
        )).join('\n');

        const html = `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>RobOS iPad Companion (${escapeXml(hostIp)})</title>
<style>
  body { background:#0d1117; color:#e6edf3; font-family:-apple-system,BlinkMacSystemFont,sans-serif; margin:0; padding:24px; }
  .wrap { max-width:780px; margin:0 auto; }
  h1 { color:#00bcd4; margin:0 0 6px; }
  h2 { margin-top:28px; font-size:18px; color:#8b949e; text-transform:uppercase; letter-spacing:0.05em; }
  .card { background:#161b22; border:1px solid #30363d; border-radius:14px; padding:16px; margin-bottom:12px; display:block; color:#e6edf3; text-decoration:none; }
  .card span { display:block; color:#8b949e; font-size:14px; margin-top:4px; }
  .actions { margin-top:10px; display:flex; gap:10px; flex-wrap:wrap; }
  .btn { display:inline-block; background:#00bcd4; color:#061218; font-weight:700; padding:10px 16px; border-radius:10px; text-decoration:none; }
  .btn.secondary { background:#21262d; color:#e6edf3; border:1px solid #30363d; }
  .muted { color:#8b949e; }
  code { background:#21262d; padding:2px 6px; border-radius:6px; }
</style>
</head>
<body>
<div class="wrap">
  <h1>RobOS iPad Companion</h1>
  <p class="muted">RobOS Host: <code>${escapeXml(hostIp)}</code></p>
  <div class="card">
    <strong>Zero-Expiry Home Screen Apps (.mobileconfig)</strong>
    <span>Adds full-screen RobOS Media, eReader, Shopping Lists, Dashboards, Calendar &amp; Game Theater icons directly to your iPad Home Screen with no 7-day expiry and zero Free Apple ID slot usage.</span>
    <div class="actions">
      <a class="btn" href="/robos-apps.mobileconfig">Install RobOS Home Screen Profile</a>
    </div>
  </div>
  <h2>Sideloadable .ipa Packages (SideStore / Developer Mode)</h2>
  ${ipaLinks}
  <h2>Open Live RobOS Web Apps</h2>
  ${serviceLinks}
</div>
</body>
</html>`;
        res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
        res.end(html);
      });

      srv.once('error', reject);
      srv.listen(targetPort, '0.0.0.0', () => {
        companionServer = srv;
        const addr = srv.address();
        companionPort = typeof addr === 'object' && addr ? addr.port : targetPort;
        resolve({
          running: true,
          port: companionPort,
          url: `http://${loadState().hostIp}:${companionPort}`,
        });
      });
    });
  }

  function stopCompanionServer() {
    if (!companionServer) return Promise.resolve({ running: false });
    return new Promise((resolve) => {
      const s = companionServer;
      companionServer = null;
      s.close(() => resolve({ running: false }));
    });
  }

  function openInteractiveSetupTerminal(subcommand = 'setup') {
    const cmdStr = subcommand === 'auth' ? 'xtool auth login' : 'xtool setup';
    const bashCmd = `${cmdStr}; echo ""; read -rp "Press Enter to close..."`;
    const candidates = [
      ['tilix', ['-e', `bash -lc '${bashCmd}'`]],
      ['gnome-terminal', ['--', 'bash', '-lc', bashCmd]],
      ['x-terminal-emulator', ['-e', `bash -lc '${bashCmd}'`]],
      ['xterm', ['-e', `bash -lc '${bashCmd}'`]],
    ];
    for (const [bin, args] of candidates) {
      const check = execRunner('which', [bin]);
      if (check.status === 0) {
        try {
          const child = spawn(bin, args, {
            detached: true,
            stdio: 'ignore',
            env: buildAugmentedEnv(),
          });
          child.unref();
          return { ok: true, terminal: bin, command: cmdStr };
        } catch {}
      }
    }
    return {
      ok: false,
      command: cmdStr,
      error: `Could not detect a desktop terminal emulator. Run \`${cmdStr}\` in your terminal.`,
    };
  }

  function getOverview() {
    const state = loadState();
    const toolchain = inspectToolchain();
    const discovery = discoverDevices();
    const leases = getLeases();
    return {
      settings: {
        accountType: state.accountType,
        hostIp: state.hostIp,
        bundlePrefix: state.bundlePrefix,
        configDir,
        dataDir,
        projectsDir,
      },
      toolchain,
      discovery,
      leases,
      templates: IPAD_APP_TEMPLATES,
      webExperiences: ROBOS_WEB_EXPERIENCES,
      developerModeSteps: DEVELOPER_MODE_STEPS,
      builtIpas: findBuiltIpas(),
      companion: {
        running: Boolean(companionServer),
        port: companionPort,
        url: `http://${state.hostIp}:${companionPort}`,
      },
    };
  }

  return {
    configDir,
    dataDir,
    projectsDir,
    cacheDir,
    loadState,
    updateSettings,
    inspectToolchain,
    discoverDevices,
    pairDevice,
    revealDeveloperMode,
    getLeases,
    recordInstallLease,
    removeLease,
    generateXtoolProject,
    buildIpa,
    deployToIpad,
    installCustomIpa,
    ensureSideStoreIpa,
    installSideStore,
    generateMobileConfig,
    findBuiltIpas,
    startCompanionServer,
    stopCompanionServer,
    openInteractiveSetupTerminal,
    getOverview,
  };
}

module.exports = {
  DEFAULT_COMPANION_PORT,
  FREE_APPLE_ID_MAX_SLOTS,
  FREE_APPLE_ID_EXPIRY_DAYS,
  PAID_APPLE_ID_EXPIRY_DAYS,
  SIDESTORE_BUNDLE_ID,
  IPAD_MODEL_NAMES,
  IPAD_APP_TEMPLATES,
  ROBOS_WEB_EXPERIENCES,
  DEVELOPER_MODE_STEPS,
  detectLanIp,
  buildIpadAppIconPng,
  parseIdeviceInfoOutput,
  parseInstalledAppsCsv,
  createIpadEngine,
};
