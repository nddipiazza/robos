/**
 * RobOS Built-in App Icon Registry
 *
 * Each entry: { appId, label, category, iconSvg }
 * Icons are 48x48 SVG in Lucide style with RobOS color palette.
 *
 * Color palette:
 *   Cyan accent:  #00bcd4
 *   Teal:         #14b8a6
 *   Green:        #22c55e
 *   Blue:         #3b82f6
 *   Purple:       #7c3aed
 *   Pink:         #ec4899
 *   Orange:       #f97316
 *   Yellow:       #eab308
 *   Red:          #ef4444
 *   Gray:         #8b949e
 */

const BUILTIN_APPS = [
  {"appId":"remote-access","label":"Remote Access","category":"Security","iconSvg":"<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 48 48\" fill=\"none\" stroke=\"#00bcd4\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"M24 5 9 11v11c0 9 6 16 15 21 9-5 15-12 15-21V11L24 5Z\"/><path d=\"M21 20a5 5 0 0 1 7-7l3 3a5 5 0 0 1 0 7l-3 3m-1 2a5 5 0 0 1-7 7l-3-3a5 5 0 0 1 0-7l3-3m-1 7 10-10\"/></svg>"},
  { appId: 'app-manager', label: 'App Manager', category: 'System', iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 48 48" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect x="5" y="5" width="38" height="38" rx="8"/><rect x="12" y="12" width="9" height="9" rx="2"/><rect x="27" y="12" width="9" height="9" rx="2"/><rect x="12" y="27" width="9" height="9" rx="2"/><path d="M27 32h10m-5-5v10"/></svg>' },
  { appId: 'hardware-keys', label: 'RobOS Hardware Keys', category: 'Security', iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 48 48" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect x="13" y="12" width="22" height="30" rx="4"/><path d="M19 6h10v6H19z"/><line x1="22" y1="9" x2="22" y2="12"/><line x1="26" y1="9" x2="26" y2="12"/><circle cx="24" cy="25" r="6" stroke="#eab308"/><circle cx="24" cy="25" r="2" fill="#eab308"/><circle cx="24" cy="37" r="1.5"/><path d="M38 19a7 7 0 0 1 0 12"/><path d="M41 16a11 11 0 0 1 0 18"/></svg>' },
  { appId: 'app-mesh', label: 'RobOS App Mesh', category: 'Security', iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 48 48" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M24 6 10 12v11c0 9.5 6 17.5 14 19 8-1.5 14-9.5 14-19V12L24 6Z"/><circle cx="24" cy="17" r="2.5"/><circle cx="17" cy="27" r="2.5"/><circle cx="31" cy="27" r="2.5"/><path d="m22.2 19-3.5 6m7.1-6 3.5 6M19.5 27h9"/></svg>' },
  {"appId": "auto-center", "label": "Auto Center", "category": "Auto", "iconSvg": "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 48 48\" fill=\"none\" stroke=\"#00bcd4\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"m10 23 4-11h20l4 11M7 23h34v14H7zM7 30h34M12 37v5m24-5v5\"/><circle cx=\"14\" cy=\"27\" r=\"2\"/><circle cx=\"34\" cy=\"27\" r=\"2\"/><path d=\"M17 35h14\"/></svg>"},
  {"appId": "point-of-sale", "label": "Point of Sale", "category": "Retail", "iconSvg": "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 48 48\" fill=\"none\" stroke=\"#22c55e\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><rect x=\"15\" y=\"6\" width=\"18\" height=\"9\" rx=\"1.5\"/><path d=\"M11 21h26l3 6H8z\"/><rect x=\"8\" y=\"27\" width=\"32\" height=\"13\" rx=\"2\"/><path d=\"M14 33h4m4 0h4m4 0h4M16 40v3m16-3v3\"/></svg>"},
  {
    appId: 'app-launcher',
    label: 'App Launcher',
    category: 'System',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="3" width="7" height="7" rx="1.5"/><rect x="14" y="3" width="7" height="7" rx="1.5"/><rect x="3" y="14" width="7" height="7" rx="1.5"/><rect x="14" y="14" width="7" height="7" rx="1.5"/></svg>'
  },
  {
    appId: 'dev-central',
    label: 'Dev Central',
    category: 'Development',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="3" width="18" height="18" rx="2"/><path d="M3 9h18"/><path d="M9 21V9"/><circle cx="6" cy="6" r="1" fill="#00bcd4"/></svg>'
  },
  {
    appId: 'agent-chat',
    label: 'Agent Chat',
    category: 'RobOS AI',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"/><path d="m10 8-3 3 3 3"/><path d="m14 8 3 3-3 3"/></svg>'
  },
  {
    appId: 'ai-prompt',
    label: 'AI Prompt',
    category: 'RobOS AI',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M12 2L2 7l10 5 10-5-10-5z"/><path d="M2 17l10 5 10-5"/><path d="M2 12l10 5 10-5"/><circle cx="18" cy="18" r="3"/><path d="M18 16v2l1 1"/></svg>'
  },
  {
    appId: 'voice-prompt',
    label: 'RobOS Voice',
    category: 'RobOS AI',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M12 2a3 3 0 0 0-3 3v7a3 3 0 0 0 6 0V5a3 3 0 0 0-3-3Z"/><path d="M19 10v2a7 7 0 0 1-14 0v-2"/><line x1="12" x2="12" y1="19" y2="22"/><line x1="8" x2="16" y1="22" y2="22"/></svg>'
  },
  {
    appId: 'agents-manager',
    label: 'Agents Manager',
    category: 'RobOS AI',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M12 8V4H8"/><rect width="16" height="12" x="4" y="8" rx="2"/><path d="M2 14h2"/><path d="M20 14h2"/><path d="M15 13v2"/><path d="M9 13v2"/></svg>'
  },
  {
    appId: 'app-wizard',
    label: 'App Wizard',
    category: 'Development',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="m19 11-8-8-8.5 8.5a2.12 2.12 0 0 0 3 3L12 8l6.5 6.5a2.12 2.12 0 0 0 3-3L19 11Z"/><path d="m5 2 5 5"/><path d="M2 5l5 5"/><path d="M22 19l-3-3"/><path d="m19 22 3-3"/><circle cx="19" cy="5" r="2"/></svg>'
  },
  {
    appId: 'audio-player',
    label: 'Audio Player',
    category: 'Tools',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M3 18v-6a9 9 0 0 1 18 0v6"/><path d="M21 19a2 2 0 0 1-2 2h-1a2 2 0 0 1-2-2v-3a2 2 0 0 1 2-2h3zM3 19a2 2 0 0 0 2 2h1a2 2 0 0 0 2-2v-3a2 2 0 0 0-2-2H3z"/><polygon points="10 10 15 12 10 14 10 10" fill="#00bcd4"/></svg>'
  },
  {
    appId: 'media-server',
    label: 'RobOS Media Server',
    category: 'System',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 48 48" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect x="6" y="7" width="36" height="11" rx="2.5"/><rect x="6" y="21" width="36" height="11" rx="2.5"/><circle cx="12" cy="12.5" r="1.5" fill="#00bcd4"/><circle cx="12" cy="26.5" r="1.5" fill="#22c55e" stroke="#22c55e"/><line x1="18" y1="12.5" x2="26" y2="12.5"/><line x1="18" y1="26.5" x2="24" y2="26.5"/><polygon points="32 23.5 37 26.5 32 29.5 32 23.5" fill="#00bcd4"/><path d="M14 38h20"/><path d="M24 32v6"/><circle cx="24" cy="38" r="2" fill="#00bcd4"/></svg>'
  },
  {
    appId: 'automation-studio',
    label: 'Automation Studio',
    category: 'Development',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M12 2L2 7l10 5 10-5-10-5z"/><path d="M2 17l10 5 10-5"/><path d="M2 12l10 5 10-5"/></svg>'
  },
  {
    appId: 'camera-watch',
    label: 'RobOS Camera Watch',
    category: 'Security',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 48 48" fill="none" stroke="#14b8a6" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M8 15l25-7 3.5 11.5-25 7z" fill="#14b8a6" fill-opacity="0.18"/><path d="M33 8l6.5-1.5 3 10.5-6 2.5"/><circle cx="30" cy="15.5" r="2.5" stroke="#00bcd4"/><circle cx="13.5" cy="17" r="1" fill="#ef4444" stroke="#ef4444"/><path d="M19 24.5V35H10"/><rect x="6" y="29" width="4" height="12" rx="1"/></svg>'
  },
  {
    appId: 'ci-monitor',
    label: 'CI Monitor',
    category: 'Development',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M22 12h-4l-3 9L9 3l-3 9H2"/></svg>'
  },
  {
    appId: 'cloud-accounts',
    label: 'RobOS Cloud Accounts',
    category: 'System',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M17.5 19H9a7 7 0 1 1 6.71-9h1.79a4.5 4.5 0 1 1 0 9Z"/><circle cx="12" cy="13" r="2.2"/><path d="M9.2 17.5a3.3 3.3 0 0 1 5.6 0"/></svg>'
  },
  {
    appId: 'google-calendar',
    label: 'RobOS Google Calendar',
    category: 'Internet',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#3b82f6" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="4" width="18" height="18" rx="2" ry="2"/><line x1="16" y1="2" x2="16" y2="6"/><line x1="8" y1="2" x2="8" y2="6"/><line x1="3" y1="10" x2="21" y2="10"/><path d="m9 16 2 2 4-4"/></svg>'
  },
  {
    appId: 'crpg-editor',
    label: 'RobOS cRPG Editor',
    category: 'Game Development',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 48 48" width="48" height="48" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect x="6" y="6" width="36" height="36" rx="4" stroke="#00bcd4" stroke-width="2"/><line x1="18" y1="6" x2="18" y2="42" stroke="#00bcd4" stroke-width="1.5" stroke-dasharray="2 2" stroke-opacity="0.6"/><line x1="6" y1="18" x2="42" y2="18" stroke="#00bcd4" stroke-width="1.5" stroke-dasharray="2 2" stroke-opacity="0.6"/><circle cx="12" cy="11" r="2.5" fill="#00bcd4" fill-opacity="0.3" stroke="#00bcd4" stroke-width="1.2"/><path d="M8.5 16c0-1.8 1.5-3 3.5-3s3.5 1.2 3.5 3" stroke="#00bcd4" stroke-width="1.2"/><path d="M26 10h8v6h-8z" fill="#00bcd4" fill-opacity="0.2" stroke="#00bcd4" stroke-width="1.2"/><path d="M28 10V8a2 2 0 0 1 4 0v2" stroke="#00bcd4" stroke-width="1.2"/><path d="M9 25h6a2 2 0 0 1 2 2v10a2 2 0 0 1-2-2H9" stroke="#00bcd4" stroke-width="1.4"/><line x1="11" y1="28" x2="15" y2="28" stroke="#00bcd4" stroke-width="1.2"/><line x1="11" y1="32" x2="15" y2="32" stroke="#00bcd4" stroke-width="1.2"/><rect x="23" y="23" width="14" height="14" rx="2" fill="#00bcd4" fill-opacity="0.15" stroke="#00bcd4" stroke-width="1.5"/><line x1="30" y1="23" x2="30" y2="37" stroke="#00bcd4" stroke-width="1" stroke-dasharray="2 2"/><line x1="23" y1="30" x2="37" y2="30" stroke="#00bcd4" stroke-width="1" stroke-dasharray="2 2"/><circle cx="30" cy="30" r="1.5" fill="#00bcd4"/></svg>'
  },
  {
    appId: 'robos-tabletop',
    label: 'RobOS Tabletop Studio',
    category: 'Game Development',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 48 48" fill="none" stroke="#00bcd4" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M24 4 L40 10 V24 C40 33 33 41 24 44 C15 41 8 33 8 24 V10 Z" /><rect x="18" y="16" width="12" height="12" rx="2" /><circle cx="21" cy="19" r="1" fill="#00bcd4" /><circle cx="27" cy="19" r="1" fill="#00bcd4" /><circle cx="24" cy="22" r="1" fill="#00bcd4" /><circle cx="21" cy="25" r="1" fill="#00bcd4" /><circle cx="27" cy="25" r="1" fill="#00bcd4" /><line x1="24" y1="28" x2="24" y2="38" /><line x1="16" y1="38" x2="32" y2="38" /></svg>'
  },
  {
    appId: 'tabletop-blockmap-creator',
    label: 'Tabletop Blockmap Creator',
    category: 'Game Development',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 48 48" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect x="5" y="5" width="38" height="38" rx="3" stroke="#00bcd4" stroke-width="1.8" /><path d="M5 17 H43 M5 29 H43 M17 5 V43 M29 5 V43" stroke="#00bcd4" stroke-dasharray="2 2" stroke-opacity="0.45" /><rect x="17" y="17" width="12" height="12" rx="1" fill="#00bcd4" fill-opacity="0.2" stroke="#00bcd4" stroke-width="2" /><path d="M33 7 L41 15 M36 10 L38 8 M38 12 L40 10" stroke="#f59e0b" stroke-width="1.8" /></svg>'
  },
  {
    appId: 'job-interview',
    label: 'Job Interview',
    category: 'Game Development',
    iconSvg: `<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 48 48" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect x="6" y="15" width="36" height="25" rx="5"/><path d="M17 15v-3a4 4 0 0 1 4-4h6a4 4 0 0 1 4 4v3M6 25h13m10 0h13"/><rect x="19" y="22" width="10" height="7" rx="2"/></svg>`
  },
  {
    appId: 'game-playthrough',
    label: 'Game Playthrough',
    category: 'Game Development',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 48 48" fill="none" stroke="#ec4899" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M15 14h18a9 9 0 0 1 8.8 10.9l-1.9 8.6A5 5 0 0 1 35 37.5c-1.6 0-3-.8-3.9-2L28 31h-8l-3.1 4.5a4.9 4.9 0 0 1-3.9 2 5 5 0 0 1-4.9-4l-1.9-8.6A9 9 0 0 1 15 14z"/><path d="M14 20v6m-3-3h6"/><path d="m27 19.5 6 3.5-6 3.5z"/></svg>'
  },
  {
    appId: 'tabletop-quest-editor',
    label: 'Tabletop Quest Map Editor',
    category: 'Game Development',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 48 48" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect x="6" y="6" width="36" height="36" rx="4" /><path d="M18 6v36" stroke-dasharray="2 3" opacity="0.4" /><path d="M30 6v36" stroke-dasharray="2 3" opacity="0.4" /><path d="M6 18h36" stroke-dasharray="2 3" opacity="0.4" /><path d="M6 30h36" stroke-dasharray="2 3" opacity="0.4" /><rect x="15" y="16" width="6" height="4" fill="#00bcd4" fill-opacity="0.3" stroke="#00bcd4" stroke-width="1.5" /><circle cx="24" cy="24" r="3" fill="#00bcd4" /><path d="M24 19v2" /><path d="M24 27v2" /><path d="M19 24h2" /><path d="M27 24h2" /><path d="M32 36v-3h3v-3h3" /></svg>'
  },
  {
    appId: 'party-game',
    label: 'RobOS Party Game',
    category: 'Party Games',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#ec4899" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M5.8 11.3 2 22l10.7-3.79"/><path d="M4 3h.01"/><path d="M22 8h.01"/><path d="M15 2h.01"/><path d="M22 20h.01"/><path d="m22 2-2.24.75a2.9 2.9 0 0 0-1.96 3.12c.1.86-.57 1.63-1.45 1.63h-.38c-.86 0-1.6.6-1.76 1.44L14 10"/><path d="m22 13-.82-.33c-.86-.34-1.82.2-1.98 1.11c-.11.7-.72 1.22-1.43 1.22H17"/><path d="m11 2 .33.82c.34.86-.2 1.82-1.11 1.98C9.52 4.9 9 5.52 9 6.23V7"/><path d="M11 13c1.93 1.93 2.83 4.17 2 5-.83.83-3.07-.07-5-2-1.93-1.93-2.83-4.17-2-5 .83-.83 3.07.07 5 2Z"/></svg>'
  },
  {
    appId: 'game-theater',
    label: 'RobOS AI Multiplayer Game Theater',
    category: 'Party Games',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 48 48" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect x="5" y="8" width="38" height="28" rx="4" /><path d="M5 15c6 3 10 3 14 0" stroke="#7c3aed" /><path d="M43 15c-6 3-10 3-14 0" stroke="#7c3aed" /><rect x="15" y="19" width="18" height="11" rx="5.5" /><path d="M19.5 24.5h3" /><path d="M21 23v3" /><circle cx="27.5" cy="23.5" r="1" fill="#00bcd4" /><circle cx="29.5" cy="25.5" r="1" fill="#ec4899" stroke="#ec4899" /><path d="M16 41h16" /><path d="M24 36v5" /><path d="M36 6l1.2 2.6L40 9.8l-2.8 1.2L36 13.6l-1.2-2.6L32 9.8l2.8-1.2z" stroke="#eab308" /></svg>'
  },
  {
    appId: 'personality',
    label: 'RobOS Personality',
    category: 'RobOS AI',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#ec4899" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M12 8V4H8"/><rect width="16" height="12" x="4" y="8" rx="2"/><path d="M2 14h2"/><path d="M20 14h2"/><path d="M15 13v2"/><path d="M9 13v2"/></svg>'
  },
  {
    appId: 'context-manager',
    label: 'Context Manager',
    category: 'RobOS AI',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#7c3aed" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M12 18V5"/><path d="M15 13a4.17 4.17 0 0 1-3-4 4.17 4.17 0 0 1-3 4"/><path d="M17.598 6.5A3 3 0 1 0 12 5a3 3 0 1 0-5.598 1.5"/><path d="M17.997 5.125a4 4 0 0 1 2.526 5.77"/><path d="M18 18a4 4 0 0 0 2-7.464"/><path d="M19.967 17.483A4 4 0 1 1 12 18a4 4 0 1 1-7.967-.517"/><path d="M6 18a4 4 0 0 1-2-7.464"/><path d="M6.003 5.125a4 4 0 0 0-2.526 5.77"/></svg>'
  },
  {
    appId: 'daw-studio',
    label: 'RobOS DAW Studio',
    category: 'Tools',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 48 48" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect x="5" y="7" width="38" height="34" rx="5"/><path d="M5 17h38"/><circle cx="11" cy="12" r="2" fill="#ef4444" stroke="#ef4444"/><path d="M17 12h8"/><path d="M31 12l2-2.5 2.5 5 2.5-5 2 2.5" stroke="#22c55e"/><line x1="13" y1="22" x2="13" y2="36"/><rect x="10.5" y="25" width="5" height="3.5" rx="1" fill="#00bcd4"/><line x1="24" y1="22" x2="24" y2="36"/><rect x="21.5" y="29" width="5" height="3.5" rx="1" fill="#00bcd4"/><line x1="35" y1="22" x2="35" y2="36"/><rect x="32.5" y="23.5" width="5" height="3.5" rx="1" fill="#ef4444" stroke="#ef4444"/></svg>'
  },
  {
    appId: 'data-sources',
    label: 'Data Sources',
    category: 'Development',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><ellipse cx="12" cy="5" rx="9" ry="3"/><path d="M3 5v14c0 1.66 4 3 9 3s9-1.34 9-3V5"/><path d="M3 12c0 1.66 4 3 9 3s9-1.34 9-3"/></svg>'
  },
  {
    appId: 'db-manager',
    label: 'Relational DB Manager',
    category: 'Development',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><ellipse cx="12" cy="5" rx="9" ry="3"/><path d="M3 5v14c0 1.66 4 3 9 3s9-1.34 9-3V5"/><path d="M3 12c0 1.66 4 3 9 3s9-1.34 9-3"/><line x1="12" y1="8" x2="12" y2="12"/><line x1="12" y1="15" x2="12" y2="19"/></svg>'
  },
  {
    appId: 'nosql-manager',
    label: 'NoSQL DB Manager',
    category: 'Development',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M13 2L3 14h9l-1 8 10-12h-9l1-8z"/></svg>'
  },
  {
    appId: 'grpc-client',
    label: 'gRPC Client',
    category: 'Development',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="10"/><line x1="2" y1="12" x2="22" y2="12"/><path d="M12 2a15.3 15.3 0 0 1 4 10 15.3 15.3 0 0 1-4 10 15.3 15.3 0 0 1-4-10 15.3 15.3 0 0 1 4-10z"/></svg>'
  },
  {
    appId: 'graphql-client',
    label: 'GraphQL Client',
    category: 'Development',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#e535ab" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><polygon points="12 2 22 8.5 22 15.5 12 22 2 15.5 2 8.5 12 2"/><circle cx="12" cy="12" r="3"/><line x1="12" y1="2" x2="12" y2="9"/><line x1="12" y1="15" x2="12" y2="22"/><line x1="2" y1="8.5" x2="9.5" y2="12"/><line x1="14.5" y1="12" x2="22" y2="8.5"/></svg>'
  },
  {
    appId: 'desktop-customizer',
    label: 'Desktop Customizer',
    category: 'System',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#8b5cf6" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect x="2" y="3" width="20" height="14" rx="2" ry="2"/><line x1="8" y1="21" x2="16" y2="21"/><line x1="12" y1="17" x2="12" y2="21"/><path d="M7 8l3 3-3 3"/><line x1="13" y1="14" x2="17" y2="14"/></svg>'
  },
  {
    appId: 'dev-discussions',
    label: 'Dev Discussions',
    category: 'Development',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"/><line x1="8" y1="9" x2="16" y2="9"/><line x1="8" y1="13" x2="14" y2="13"/></svg>'
  },
  {
    appId: 'desktop-manager',
    label: 'Desktop Manager',
    category: 'System',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect x="2" y="3" width="20" height="14" rx="2" ry="2"/><line x1="8" y1="21" x2="16" y2="21"/><line x1="12" y1="17" x2="12" y2="21"/><circle cx="12" cy="10" r="3"/></svg>'
  },
  {
    appId: 'desktop-widgets',
    label: 'Desktop Widgets',
    category: 'System',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#14b8a6" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="3" width="7" height="7"/><rect x="14" y="3" width="7" height="7"/><rect x="14" y="14" width="7" height="7"/><rect x="3" y="14" width="7" height="7"/></svg>'
  },
  {
    appId: 'issue-manager',
    label: 'Issue Manager',
    category: 'Development',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="10"/><line x1="12" y1="8" x2="12" y2="12"/><line x1="12" y1="16" x2="12.01" y2="16"/></svg>'
  },
  {
    appId: 'kube-studio',
    label: 'Kube Studio',
    category: 'Development',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#3b82f6" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><polygon points="12 2 2 8.5 2 15.5 12 22 22 15.5 22 8.5 12 2"/><circle cx="12" cy="12" r="4"/><path d="M12 2v6"/><path d="M12 16v6"/><path d="M2 8.5l5.2 3"/><path d="M16.8 12.5l5.2 3"/><path d="M22 8.5l-5.2 3"/><path d="M7.2 12.5L2 15.5"/></svg>'
  },
  {
    appId: 'group-manager',
    label: 'Group Manager',
    category: 'People',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M17 21v-2a4 4 0 0 0-4-4H5a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M23 21v-2a4 4 0 0 0-3-3.87"/><path d="M16 3.13a4 4 0 0 1 0 7.75"/></svg>'
  },
  {
    appId: 'git-login-manager',
    label: 'Git Login Manager',
    category: 'Security',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#3b82f6" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round">\n  <path d="M15 22v-4a4.8 4.8 0 0 0-1-3.5c3 0 6-2 6-5.5.08-1.25-.27-2.48-1-3.5.28-1.15.28-2.35 0-3.5 0 0-1 0-3 1.5-2.64-.5-5.36-.5-8 0C6 2 5 2 5 2c-.3 1.15-.3 2.35 0 3.5A5.403 5.403 0 0 0 4 9c0 3.5 3 5.5 6 5.5-.39.49-.68 1.05-.85 1.65-.17.6-.22 1.23-.15 1.85v4"/>\n  <path d="M9 18c-4.51 2-5-2-7-2"/>\n</svg>'
  },
  {
    appId: 'git-projects',
    label: 'Git Projects',
    category: 'Development',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M6 3v12"/><circle cx="6" cy="18" r="3"/><circle cx="18" cy="6" r="3"/><path d="M18 9v6a3 3 0 0 1-3 3H9"/></svg>'
  },
  {
    appId: 'home-speaker',
    label: 'Home Speaker',
    category: 'Tools',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect x="6" y="8" width="12" height="13" rx="3"/><ellipse cx="12" cy="8" rx="6" ry="2"/><circle cx="12" cy="8" r="0.8" fill="#00bcd4"/><line x1="9" y1="13" x2="15" y2="13"/><line x1="8" y1="16" x2="16" y2="16"/><path d="M19 5a5 5 0 0 1 0 6"/><path d="M21 2a9 9 0 0 1 0 12"/><path d="M5 5a5 5 0 0 0 0 6"/><path d="M3 2a9 9 0 0 0 0 12"/></svg>'
  },
  {
    appId: 'mcp-manager',
    label: 'MCP Manager',
    category: 'RobOS AI',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect width="18" height="18" x="3" y="3" rx="2"/><path d="M7 12h10"/><path d="M12 7v10"/><circle cx="8" cy="8" r="1.5" fill="#00bcd4"/><circle cx="16" cy="16" r="1.5" fill="#00bcd4"/></svg>'
  },
  {
    appId: 'notifications',
    label: 'Notifications',
    category: 'System',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M6 8a6 6 0 0 1 12 0c0 7 3 9 3 9H3s3-2 3-9"/><path d="M10.3 21a1.94 1.94 0 0 0 3.4 0"/></svg>'
  },
  {
    appId: 'pass-manager',
    label: 'Pass Manager',
    category: 'Security',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round">\n  <rect width="18" height="11" x="3" y="11" rx="2" ry="2"/>\n  <path d="M7 11V7a5 5 0 0 1 10 0v4"/>\n  <circle cx="12" cy="16" r="1"/>\n</svg>'
  },
  {
    appId: 'pass-unlock',
    label: 'Pass Unlock',
    category: 'Security',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#22c55e" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round">\n  <rect width="18" height="11" x="3" y="11" rx="2" ry="2"/>\n  <path d="M7 11V7a5 5 0 0 1 9.9-1"/>\n  <circle cx="12" cy="16" r="1"/>\n</svg>'
  },
  {
    appId: 'people-directory',
    label: 'People Directory',
    category: 'People',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.87"/><path d="M16 3.13a4 4 0 0 1 0 7.75"/></svg>'
  },
  {
    appId: 'workflow-studio',
    label: 'Workflow Studio',
    category: 'Development',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="3" width="8" height="8" rx="2"/><rect x="13" y="13" width="8" height="8" rx="2"/><path d="M7 11v2a2 2 0 0 0 2 2h2"/><path d="M17 7h-2a2 2 0 0 0-2 2v2"/></svg>'
  },
  {
    appId: 'task-board',
    label: 'Task Board',
    category: 'Development',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="3" width="18" height="18" rx="2"/><line x1="9" y1="3" x2="9" y2="21"/><line x1="15" y1="3" x2="15" y2="21"/></svg>'
  },
  {
    appId: 'task-implementer',
    label: 'Task Implementer',
    category: 'AI',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#3b82f6" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><polyline points="16 18 22 12 16 6"/><polyline points="8 6 2 12 8 18"/></svg>'
  },
  {
    appId: 'task-explorer',
    label: 'RobOS Task Explorer',
    category: 'Development',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#22c55e" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M9 11l3 3L22 4"/><path d="M21 12v7a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h11"/></svg>'
  },
  {
    appId: 'task-planner',
    label: 'RobOS Task Explorer',
    category: 'Development',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#22c55e" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M9 11l3 3L22 4"/><path d="M21 12v7a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h11"/></svg>'
  },
  {
    appId: 'task-servers',
    label: 'Task Servers',
    category: 'Development',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect width="20" height="8" x="2" y="2" rx="2" ry="2"/><rect width="20" height="8" x="2" y="14" rx="2" ry="2"/><line x1="6" x2="6.01" y1="6" y2="6"/><line x1="6" x2="6.01" y1="18" y2="18"/></svg>'
  },
  {
    appId: 'pr-review',
    label: 'PR Review Board',
    category: 'Development',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><circle cx="18" cy="18" r="3"/><circle cx="6" cy="6" r="3"/><path d="M6 21V9a9 9 0 0 0 9 9"/><line x1="18" y1="9" x2="18" y2="15"/></svg>'
  },
  {
    appId: 'rest-client',
    label: 'REST API Client (Bruno)',
    category: 'RobOS Dev',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#f59e0b" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><polygon points="13 2 3 14 12 14 11 22 21 10 12 10 13 2"/></svg>'
  },
  {
    appId: 'robos-onboarding',
    label: 'RobOS Setup Wizard',
    category: 'RobOS Security',
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#00bcd4\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"M4.5 16.5c-1.5 1.26-2 5-2 5s3.74-.5 5-2c.71-.84.7-2.13-.09-2.91a2.18 2.18 0 0 0-2.91-.09z\"/><path d=\"m12 15-3-3a22 22 0 0 1 2-3.95A12.88 12.88 0 0 1 22 2c0 2.72-.78 7.5-6 11a22.35 22.35 0 0 1-4 2z\"/><path d=\"M9 12H4s.55-3.03 2-4c1.62-1.08 5 0 5 0\"/><path d=\"M12 15v5s3.03-.55 4-2c1.08-1.62 0-5 0-5\"/></svg>"
  },
  {
    appId: 'robos-preferences',
    label: 'RobOS Preferences',
    category: 'System',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#8b949e" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 0 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 0 1-2.83-2.83l.06-.06A1.65 1.65 0 0 0 4.68 15a1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 0 1 2.83-2.83l.06.06A1.65 1.65 0 0 0 9 4.68a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 0 1 2.83 2.83l-.06.06A1.65 1.65 0 0 0 19.4 9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 0 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/></svg>'
  },
  {
    appId: 'robos-toast',
    label: 'Toast Daemon',
    category: 'System',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#f97316" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M6 8a6 6 0 0 1 12 0c0 7 3 9 3 9H3s3-2 3-9"/><path d="M10.3 21a1.94 1.94 0 0 0 3.4 0"/><path d="M2 8c0-3.5 2.5-6.5 6-7"/><path d="M22 8c0-3.5-2.5-6.5-6-7"/></svg>'
  },
  {
    appId: 'schema-studio',
    label: 'Schema Studio & Registry',
    category: 'Development',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect x="9" y="2" width="6" height="5" rx="1"/><rect x="2" y="16" width="6" height="5" rx="1"/><rect x="9" y="16" width="6" height="5" rx="1"/><rect x="16" y="16" width="6" height="5" rx="1"/><path d="M12 7v4"/><path d="M5 11h14"/><path d="M5 11v5"/><path d="M12 11v5"/><path d="M19 11v5"/><circle cx="12" cy="11" r="1" fill="#00bcd4"/></svg>'
  },
  {
    appId: 'search-index',
    label: 'Search Index',
    category: 'System',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#3b82f6" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><circle cx="11" cy="11" r="8"/><line x1="21" y1="21" x2="16.65" y2="16.65"/><line x1="11" y1="8" x2="11" y2="14"/><line x1="8" y1="11" x2="14" y2="11"/></svg>'
  },
  {
    appId: 'stage-demo',
    label: 'Stage Demo Viewer',
    category: 'Development',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect x="2" y="3" width="20" height="14" rx="2" ry="2"/><line x1="8" y1="21" x2="16" y2="21"/><line x1="12" y1="17" x2="12" y2="21"/><polygon points="10,7 10,13 15,10"/></svg>'
  },
  {
    appId: 'security-setup',
    label: 'Security Setup',
    category: 'Security',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#14b8a6" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round">\n  <path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/>\n  <path d="m9 12 2 2 4-4"/>\n</svg>'
  },
  {
    appId: 'skills-manager',
    label: 'Skills Manager',
    category: 'RobOS AI',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="3"/><circle cx="4" cy="6" r="2"/><circle cx="20" cy="6" r="2"/><circle cx="4" cy="18" r="2"/><circle cx="20" cy="18" r="2"/><line x1="6" y1="6" x2="10" y2="10.5"/><line x1="18" y1="6" x2="14" y2="10.5"/><line x1="6" y1="18" x2="10" y2="13.5"/><line x1="18" y1="18" x2="14" y2="13.5"/></svg>'
  },
  {
    appId: 'robos-desktop',
    label: 'RobOS Desktop',
    category: 'RobOS System',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect x="2" y="3" width="20" height="14" rx="2"/><line x1="2" y1="20" x2="22" y2="20"/><line x1="9" y1="17" x2="9" y2="20"/><line x1="15" y1="17" x2="15" y2="20"/></svg>'
  },
  {
    appId: 'remote-execution-studio',
    label: 'Remote Execution Studio',
    category: 'Development',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect x="2" y="2" width="6" height="6" rx="1"/><rect x="16" y="2" width="6" height="6" rx="1"/><rect x="9" y="16" width="6" height="6" rx="1"/><path d="M5 8v3a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8"/><path d="M12 13v3"/><circle cx="12" cy="7" r="1"/></svg>'
  },
  {
    appId: 'robos-documentation',
    label: 'RobOS Documentation',
    category: 'Development',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M4 19.5v-15A2.5 2.5 0 0 1 6.5 2H20v20H6.5a2.5 2.5 0 0 1-2.5-2.5Z"/><path d="M6 6h10"/><path d="M6 10h10"/><path d="M6 14h6"/><path d="M18 18h.01"/></svg>'
  },
  {
    appId: 'robos-elearning',
    label: 'RobOS eLearning',
    category: 'Education',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M22 10v6M2 10l10-5 10 5-10 5z"/><path d="M6 12v5c3 3 9 3 12 0v-5"/></svg>'
  },
  {
    appId: 'kgraph-parse-portal',
    label: 'KGraph Parse Portal',
    category: 'Development',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="3"/><circle cx="8" cy="10" r="1.5"/><circle cx="16" cy="10" r="1.5"/><circle cx="12" cy="17" r="1.5"/><line x1="12" y1="9" x2="12" y2="3"/><line x1="12" y1="15" x2="12" y2="21"/><line x1="8" y1="10" x2="12" y2="12"/><line x1="16" y1="10" x2="12" y2="12"/><line x1="12" y1="12" x2="12" y2="17"/></svg>'
  },
  {
    appId: 'adapter-studio',
    label: "Adapter Studio",
    category: "apis-testing",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#00bcd4\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><rect x=\"2\" y=\"4\" width=\"6\" height=\"6\" rx=\"1.5\"/><rect x=\"16\" y=\"14\" width=\"6\" height=\"6\" rx=\"1.5\"/><path d=\"M8 7h7a2 2 0 0 1 2 2v2\"/><path d=\"m15 9 2 2 2-2\"/><path d=\"M16 17H9a2 2 0 0 1-2-2v-2\"/><path d=\"m9 15-2-2-2 2\"/></svg>"
  },
  {
    appId: 'agent-autoconfig',
    label: "Agent Autoconfig",
    category: "services",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#14b8a6\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><rect x=\"3\" y=\"7\" width=\"12\" height=\"10\" rx=\"2\"/><path d=\"M9 7V4\"/><circle cx=\"9\" cy=\"3\" r=\"1\"/><path d=\"M7 11v2\"/><path d=\"M11 11v2\"/><circle cx=\"18\" cy=\"16\" r=\"3\"/><path d=\"M18 11.5V13\"/><path d=\"M18 19v1.5\"/><path d=\"m14.1 13.7 1.3.8\"/><path d=\"m20.6 17.5 1.3.8\"/><path d=\"m14.1 18.3 1.3-.8\"/><path d=\"m20.6 14.5 1.3-.8\"/></svg>"
  },
  {
    appId: 'agent-sidebar',
    label: "Agent Sidebar",
    category: "ai-agents",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#7c3aed\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><rect x=\"3\" y=\"3\" width=\"18\" height=\"18\" rx=\"2\"/><line x1=\"14\" y1=\"3\" x2=\"14\" y2=\"21\"/><line x1=\"16.5\" y1=\"8\" x2=\"18.5\" y2=\"8\"/><line x1=\"16.5\" y1=\"12\" x2=\"18.5\" y2=\"12\"/><line x1=\"16.5\" y1=\"16\" x2=\"18.5\" y2=\"16\"/><path d=\"m6.5 10 1.5 1.5 3-3\"/></svg>"
  },
  {
    appId: 'ci-monitor-mcp',
    label: "CI Monitor MCP Server",
    category: "services",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#22c55e\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><rect x=\"3\" y=\"4\" width=\"18\" height=\"16\" rx=\"2\"/><path d=\"M6 12h3l2-4 2 8 2-4h3\"/><circle cx=\"6\" cy=\"7\" r=\"0.8\" fill=\"#22c55e\"/><circle cx=\"9\" cy=\"7\" r=\"0.8\" fill=\"#22c55e\"/></svg>"
  },
  {
    appId: 'contract-studio',
    label: "Contract Studio",
    category: "apis-testing",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#f97316\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z\"/><polyline points=\"14 2 14 8 20 8\"/><path d=\"m9 15 2 2 4-4\"/><line x1=\"8\" y1=\"10\" x2=\"12\" y2=\"10\"/></svg>"
  },
  {
    appId: 'crpg-game-builder-elearning',
    label: "cRPG Game Builder Academy",
    category: "learning",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#eab308\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"M2 8l10-5 10 5-10 5-10-5z\"/><path d=\"M20 8v5\"/><path d=\"M12 13l5 3v4l-5 2-5-2v-4l5-3z\"/><line x1=\"12\" y1=\"13\" x2=\"12\" y2=\"22\"/></svg>"
  },
  {
    appId: 'deploy-tracker',
    label: "Deploy Tracker",
    category: "devops-cloud",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#14b8a6\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\">  <path d=\"M12 2L2 7l10 5 10-5-10-5z\"/>  <path d=\"M2 17l10 5 10-5\"/>  <path d=\"M2 12l10 5 10-5\"/>  <circle cx=\"12\" cy=\"12\" r=\"2\" fill=\"#14b8a6\"/></svg>"
  },
  {
    appId: 'desktop-agents',
    label: "Desktop Agents Viewer",
    category: "ai-agents",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#3b82f6\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><rect x=\"2\" y=\"3\" width=\"9\" height=\"7\" rx=\"1.5\"/><rect x=\"13\" y=\"3\" width=\"9\" height=\"7\" rx=\"1.5\"/><rect x=\"2\" y=\"14\" width=\"9\" height=\"7\" rx=\"1.5\"/><rect x=\"13\" y=\"14\" width=\"9\" height=\"7\" rx=\"1.5\"/><circle cx=\"6.5\" cy=\"6.5\" r=\"1\" fill=\"#3b82f6\"/><circle cx=\"17.5\" cy=\"6.5\" r=\"1\" fill=\"#3b82f6\"/><circle cx=\"6.5\" cy=\"17.5\" r=\"1\" fill=\"#3b82f6\"/><circle cx=\"17.5\" cy=\"17.5\" r=\"1\" fill=\"#3b82f6\"/></svg>"
  },
  {
    appId: 'desktop-dashboard',
    label: "Desktop Dashboard",
    category: "core-desktop",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#3b82f6\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\">  <rect x=\"3\" y=\"3\" width=\"18\" height=\"18\" rx=\"2\"/>  <rect x=\"5\" y=\"5\" width=\"6\" height=\"5\" rx=\"1\"/>  <rect x=\"13\" y=\"5\" width=\"6\" height=\"8\" rx=\"1\"/>  <rect x=\"5\" y=\"12\" width=\"6\" height=\"7\" rx=\"1\"/>  <rect x=\"13\" y=\"15\" width=\"6\" height=\"4\" rx=\"1\"/></svg>"
  },
  {
    appId: 'dev-tools-mcp',
    label: "Dev Tools MCP Server",
    category: "services",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#00bcd4\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><rect x=\"3\" y=\"3\" width=\"18\" height=\"18\" rx=\"2\"/><path d=\"m7 9 3 3-3 3\"/><line x1=\"12\" y1=\"15\" x2=\"17\" y2=\"15\"/><circle cx=\"16\" cy=\"8\" r=\"1.5\"/></svg>"
  },
  {
    appId: 'docu-vault-desktop',
    label: "DocuVault Desktop",
    category: "security-vault",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#7c3aed\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z\"/><polyline points=\"14 2 14 8 20 8\"/><rect x=\"9\" y=\"13\" width=\"6\" height=\"5\" rx=\"1\"/><path d=\"M10.5 13v-1.5a1.5 1.5 0 0 1 3 0V13\"/></svg>"
  },
  {
    appId: 'ekgraph-mcp',
    label: "Engineering Knowledge Graph MCP Server",
    category: "services",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#7c3aed\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><circle cx=\"12\" cy=\"6\" r=\"2.5\"/><circle cx=\"6\" cy=\"17\" r=\"2.5\"/><circle cx=\"18\" cy=\"17\" r=\"2.5\"/><line x1=\"10.5\" y1=\"8\" x2=\"7.2\" y2=\"15\"/><line x1=\"13.5\" y1=\"8\" x2=\"16.8\" y2=\"15\"/><line x1=\"8.5\" y1=\"17\" x2=\"15.5\" y2=\"17\"/><circle cx=\"12\" cy=\"13\" r=\"1\" fill=\"#7c3aed\"/></svg>"
  },
  {
    appId: 'gitea-browser',
    label: "Gitea Browser",
    category: "code-review",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#22c55e\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><rect x=\"2\" y=\"3\" width=\"20\" height=\"18\" rx=\"2\"/><line x1=\"2\" y1=\"8\" x2=\"22\" y2=\"8\"/><circle cx=\"5.5\" cy=\"5.5\" r=\"0.8\" fill=\"#22c55e\"/><circle cx=\"8.5\" cy=\"5.5\" r=\"0.8\" fill=\"#22c55e\"/><circle cx=\"9\" cy=\"13\" r=\"1.5\"/><circle cx=\"15\" cy=\"13\" r=\"1.5\"/><circle cx=\"12\" cy=\"17.5\" r=\"1.5\"/><path d=\"M9 14.5v1a2 2 0 0 0 2 2h2a2 2 0 0 0 2-2v-1\"/></svg>"
  },
  {
    appId: 'household',
    label: "RobOS Household",
    category: "household",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#14b8a6\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"M3 10.5 12 3l9 7.5\"/><path d=\"M5 9v11a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1V9\"/><path d=\"M9 14h6\"/><path d=\"M9 17h4\"/><circle cx=\"12\" cy=\"10\" r=\"1.5\"/></svg>"
  },
  {
    appId: 'shopping-lists',
    label: "RobOS Shopping Lists",
    category: "household",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 48 48\" fill=\"none\" stroke=\"#10b981\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"M6 8h5l4.4 20.2a3 3 0 0 0 2.93 2.36h17.84a3 3 0 0 0 2.9-2.22L42 15H13\"/><circle cx=\"19\" cy=\"38\" r=\"3\"/><circle cx=\"35\" cy=\"38\" r=\"3\"/><path d=\"m22 22 3 3 6-6\" stroke=\"#00bcd4\"/></svg>"
  },
  {
    appId: 'icon-manager',
    label: "Icon Manager",
    category: "core-desktop",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#ec4899\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\">  <!-- palette base -->  <ellipse cx=\"12\" cy=\"13.5\" rx=\"9\" ry=\"7\" fill=\"none\"/>  <!-- color dots -->  <circle cx=\"7.5\" cy=\"14\" r=\"1.5\" fill=\"#ef4444\" stroke=\"none\"/>  <circle cx=\"11\" cy=\"16\" r=\"1.5\" fill=\"#22c55e\" stroke=\"none\"/>  <circle cx=\"15\" cy=\"14\" r=\"1.5\" fill=\"#3b82f6\" stroke=\"none\"/>  <circle cx=\"13\" cy=\"11\" r=\"1.5\" fill=\"#f97316\" stroke=\"none\"/>  <circle cx=\"9\" cy=\"11\" r=\"1.5\" fill=\"#7c3aed\" stroke=\"none\"/>  <!-- thumb hole -->  <circle cx=\"17\" cy=\"17.5\" r=\"1.5\"/>  <!-- brush -->  <line x1=\"18\" y1=\"7\" x2=\"10\" y2=\"15\" stroke=\"#00bcd4\" stroke-width=\"2\"/>  <ellipse cx=\"19\" cy=\"6\" rx=\"1.5\" ry=\"2.5\" transform=\"rotate(-45 19 6)\" fill=\"#00bcd4\" stroke=\"none\"/></svg>"
  },
  {
    appId: 'ide-bridge-mcp',
    label: "IDE Bridge MCP Server",
    category: "services",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#ec4899\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"M4 15c0-4.4 3.6-8 8-8s8 3.6 8 8\"/><line x1=\"2\" y1=\"15\" x2=\"22\" y2=\"15\"/><line x1=\"6\" y1=\"15\" x2=\"6\" y2=\"19\"/><line x1=\"18\" y1=\"15\" x2=\"18\" y2=\"19\"/><line x1=\"12\" y1=\"7\" x2=\"12\" y2=\"15\"/><circle cx=\"12\" cy=\"5\" r=\"1.5\"/></svg>"
  },
  {
    appId: 'intellij-idea',
    label: "IntelliJ IDEA Bridge",
    category: "code-review",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#f97316\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><rect x=\"3\" y=\"3\" width=\"18\" height=\"18\" rx=\"2\"/><line x1=\"3\" y1=\"8\" x2=\"21\" y2=\"8\"/><circle cx=\"7\" cy=\"12\" r=\"1.5\" fill=\"#ef4444\" stroke=\"#ef4444\"/><line x1=\"11\" y1=\"12\" x2=\"18\" y2=\"12\"/><line x1=\"11\" y1=\"16\" x2=\"16\" y2=\"16\"/><polygon points=\"6.5 15 9 16.5 6.5 18 6.5 15\" fill=\"#f97316\"/></svg>"
  },
  {
    appId: 'manager-dashboard',
    label: "Manager Dashboard",
    category: "core-desktop",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#7c3aed\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\">  <path d=\"M3 3v18h18\"/>  <path d=\"M7 16l4-8 4 4 4-8\"/>  <circle cx=\"7\" cy=\"16\" r=\"1.5\" fill=\"#7c3aed\"/>  <circle cx=\"11\" cy=\"8\" r=\"1.5\" fill=\"#7c3aed\"/>  <circle cx=\"15\" cy=\"12\" r=\"1.5\" fill=\"#7c3aed\"/>  <circle cx=\"19\" cy=\"4\" r=\"1.5\" fill=\"#7c3aed\"/></svg>"
  },
  {
    appId: 'package-manager',
    label: "Package Manager",
    category: "core-desktop",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#00bcd4\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"M21 8a2 2 0 0 0-1-1.73l-7-4a2 2 0 0 0-2 0l-7 4A2 2 0 0 0 3 8v8a2 2 0 0 0 1 1.73l7 4a2 2 0 0 0 2 0l7-4A2 2 0 0 0 21 16Z\"/><path d=\"m3.3 7 8.7 5 8.7-5\"/><path d=\"M12 22V12\"/><path d=\"m7.5 4.27 9 5.15\"/></svg>"
  },
  {
    appId: 'people-manager',
    label: "People Manager",
    category: "arch-planning",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#14b8a6\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><circle cx=\"8\" cy=\"8\" r=\"3\"/><path d=\"M3 19v-1.5A3.5 3.5 0 0 1 6.5 14h3A3.5 3.5 0 0 1 13 17.5V19\"/><rect x=\"14\" y=\"5\" width=\"7\" height=\"6\" rx=\"1.5\"/><circle cx=\"16.2\" cy=\"8\" r=\"0.6\" fill=\"#14b8a6\"/><circle cx=\"18.8\" cy=\"8\" r=\"0.6\" fill=\"#14b8a6\"/><path d=\"M15 15h5\"/><path d=\"M15 18h3\"/></svg>"
  },
  {
    appId: 'report-builder',
    label: "Report Builder",
    category: "devops-cloud",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#f97316\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\">  <path d=\"M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z\"/>  <polyline points=\"14 2 14 8 20 8\"/>  <line x1=\"8\" y1=\"13\" x2=\"16\" y2=\"13\"/>  <line x1=\"8\" y1=\"17\" x2=\"12\" y2=\"17\"/>  <path d=\"M10 9l2 2 4-4\"/></svg>"
  },
  {
    appId: 'robos-agent-session',
    label: "Agent Session Library",
    category: "services",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#3b82f6\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><rect x=\"2\" y=\"4\" width=\"20\" height=\"16\" rx=\"2\"/><path d=\"m6 10 3 2.5L6 15\"/><line x1=\"11\" y1=\"15\" x2=\"15\" y2=\"15\"/><circle cx=\"17.5\" cy=\"9.5\" r=\"2\"/><path d=\"M17.5 11.5v2\"/></svg>"
  },
  {
    appId: 'robos-agentd',
    label: "Agent Daemon (agentd)",
    category: "services",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#7c3aed\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><rect x=\"8\" y=\"8\" width=\"8\" height=\"8\" rx=\"2\"/><circle cx=\"10.5\" cy=\"11.5\" r=\"0.8\" fill=\"#7c3aed\"/><circle cx=\"13.5\" cy=\"11.5\" r=\"0.8\" fill=\"#7c3aed\"/><path d=\"M10 14h4\"/><circle cx=\"4\" cy=\"4\" r=\"1.5\"/><circle cx=\"20\" cy=\"4\" r=\"1.5\"/><circle cx=\"4\" cy=\"20\" r=\"1.5\"/><circle cx=\"20\" cy=\"20\" r=\"1.5\"/><path d=\"m5.2 5.2 2.8 2.8\"/><path d=\"m18.8 5.2-2.8 2.8\"/><path d=\"m5.2 18.8 2.8-2.8\"/><path d=\"m18.8 18.8-2.8-2.8\"/></svg>"
  },
  {
    appId: 'robos-cli',
    label: "RobOS CLI Tools",
    category: "services",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#22c55e\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><rect x=\"2\" y=\"4\" width=\"20\" height=\"16\" rx=\"2.5\"/><polyline points=\"7 9 11 12 7 15\"/><line x1=\"13\" y1=\"15\" x2=\"17\" y2=\"15\"/></svg>"
  },
  {
    appId: 'robos-crpg-elearning',
    label: "cRPG Masterclass",
    category: "learning",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 48 48\" width=\"48\" height=\"48\" fill=\"none\" stroke=\"#00bcd4\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\">  <!-- d20 icosahedron contour -->  <polygon points=\"24,6 40,15 40,33 24,42 8,33 8,15\" />  <!-- Inner triangulation edges -->  <line x1=\"24\" y1=\"6\" x2=\"24\" y2=\"42\" />  <line x1=\"24\" y1=\"6\" x2=\"16\" y2=\"24\" />  <line x1=\"24\" y1=\"6\" x2=\"32\" y2=\"24\" />  <line x1=\"8\" y1=\"15\" x2=\"16\" y2=\"24\" />  <line x1=\"40\" y1=\"15\" x2=\"32\" y2=\"24\" />  <line x1=\"16\" y1=\"24\" x2=\"32\" y2=\"24\" />  <line x1=\"16\" y1=\"24\" x2=\"8\" y2=\"33\" />  <line x1=\"32\" y1=\"24\" x2=\"40\" y2=\"33\" />  <line x1=\"16\" y1=\"24\" x2=\"24\" y2=\"42\" />  <line x1=\"32\" y1=\"24\" x2=\"24\" y2=\"42\" />  <!-- Graduation / nerd tassel badge at top right -->  <circle cx=\"24\" cy=\"24\" r=\"2.5\" fill=\"#00bcd4\" /></svg>"
  },
  {
    appId: 'robos-graph',
    label: "Knowledge Graph Explorer",
    category: "arch-planning",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#00bcd4\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><circle cx=\"6\" cy=\"6\" r=\"2.5\"/><circle cx=\"18\" cy=\"6\" r=\"2.5\"/><circle cx=\"12\" cy=\"12\" r=\"3\"/><circle cx=\"6\" cy=\"18\" r=\"2.5\"/><circle cx=\"18\" cy=\"18\" r=\"2.5\"/><line x1=\"8\" y1=\"7.5\" x2=\"9.8\" y2=\"10\"/><line x1=\"16\" y1=\"7.5\" x2=\"14.2\" y2=\"10\"/><line x1=\"8\" y1=\"16.5\" x2=\"9.8\" y2=\"14\"/><line x1=\"16\" y1=\"16.5\" x2=\"14.2\" y2=\"14\"/><line x1=\"8.5\" y1=\"6\" x2=\"15.5\" y2=\"6\" stroke-dasharray=\"2 2\"/></svg>"
  },
  {
    appId: 'robos-logs',
    label: "System Logs Viewer",
    category: "core-desktop",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\"  stroke=\"#00bcd4\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\">  <!-- Log/file lines -->  <rect x=\"3\" y=\"3\" width=\"18\" height=\"18\" rx=\"2\"/>  <line x1=\"7\" y1=\"8\" x2=\"17\" y2=\"8\"/>  <line x1=\"7\" y1=\"12\" x2=\"17\" y2=\"12\"/>  <line x1=\"7\" y1=\"16\" x2=\"13\" y2=\"16\"/>  <!-- Dot indicator (event dot) -->  <circle cx=\"16\" cy=\"16\" r=\"2.5\" fill=\"#00bcd4\" stroke=\"none\"/></svg>"
  },
  {
    appId: 'robos-mcp-lib',
    label: "MCP Server Framework",
    category: "services",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#14b8a6\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><rect x=\"4\" y=\"4\" width=\"16\" height=\"5\" rx=\"1\"/><rect x=\"4\" y=\"11\" width=\"16\" height=\"5\" rx=\"1\"/><path d=\"M8 16v4\"/><path d=\"M12 16v4\"/><path d=\"M16 16v4\"/><circle cx=\"7\" cy=\"6.5\" r=\"0.8\" fill=\"#14b8a6\"/><circle cx=\"7\" cy=\"13.5\" r=\"0.8\" fill=\"#14b8a6\"/></svg>"
  },
  {
    appId: 'robos-mcp-router',
    label: "MCP Router",
    category: "services",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#00bcd4\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><circle cx=\"5\" cy=\"12\" r=\"2.5\"/><circle cx=\"19\" cy=\"5\" r=\"2\"/><circle cx=\"19\" cy=\"12\" r=\"2\"/><circle cx=\"19\" cy=\"19\" r=\"2\"/><path d=\"M7.5 12h4.5\"/><path d=\"M12 12l5-6\"/><path d=\"M12 12h5\"/><path d=\"M12 12l5 6\"/><circle cx=\"12\" cy=\"12\" r=\"1.5\" fill=\"#00bcd4\"/></svg>"
  },
  {
    appId: 'robos-profiled',
    label: "Agent Profile Daemon",
    category: "services",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#eab308\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"M12 2 4 5v6c0 5.5 3.4 10.3 8 11 4.6-.7 8-5.5 8-11V5l-8-3z\"/><circle cx=\"12\" cy=\"10\" r=\"2.2\"/><path d=\"M8.5 16c.6-1.8 2-2.8 3.5-2.8s2.9 1 3.5 2.8\"/></svg>"
  },
  {
    appId: 'robos-dashboards',
    label: 'RobOS Dashboards',
    category: 'Tools',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 48 48" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect x="6" y="6" width="16" height="20" rx="2.5" fill="#00bcd4" fill-opacity="0.15"/><rect x="26" y="6" width="16" height="12" rx="2.5"/><rect x="26" y="22" width="16" height="20" rx="2.5" fill="#00bcd4" fill-opacity="0.15"/><rect x="6" y="30" width="16" height="12" rx="2.5"/><line x1="10" y1="12" x2="18" y2="12"/><line x1="10" y1="16" x2="18" y2="16"/><line x1="10" y1="20" x2="15" y2="20"/><polyline points="30 34 33 30 36 33 39 27"/></svg>'
  },
  {
    appId: 'robos-tv',
    label: 'RobOS Smart TV Studio',
    category: 'System',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 48 48" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect x="4" y="10" width="40" height="26" rx="3"/><polyline points="17 4 24 10 31 4"/><line x1="16" y1="42" x2="32" y2="42"/><line x1="24" y1="36" x2="24" y2="42"/><polygon points="21 18 29 23 21 28 21 18" fill="#00bcd4" fill-opacity="0.25"/></svg>'
  },
  {
    appId: 'smart-home',
    label: 'RobOS Smart Home',
    category: 'Tools',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 48 48" fill="none" stroke="#eab308" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M18 34h12" stroke="#00bcd4"/><path d="M20 40h8" stroke="#00bcd4"/><path d="M24 6v3M9 21H6M42 21h-3M12.5 9.5l2.2 2.2M35.5 9.5l-2.2 2.2"/><path d="M17 29c-2.8-2.1-4.5-5.3-4.5-9a11.5 11.5 0 0 1 23 0c0 3.7-1.7 6.9-4.5 9l-1.5 5h-11L17 29Z" fill="#eab308" fill-opacity="0.22"/><path d="M21 23l3-4 3 4" stroke="#00bcd4"/></svg>'
  },
  {
    appId: 'software-center',
    label: "Software Center",
    category: "core-desktop",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#f97316\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"M14.7 6.3a1 1 0 0 0 0 1.4l1.6 1.6a1 1 0 0 0 1.4 0l3.77-3.77a6 6 0 0 1-7.94 7.94l-6.91 6.91a2.12 2.12 0 0 1-3-3l6.91-6.91a6 6 0 0 1 7.94-7.94l-3.76 3.76z\"/><line x1=\"18\" y1=\"2\" x2=\"22\" y2=\"6\"/></svg>"
  },
  {
    appId: 'system-mcp',
    label: "System MCP Server",
    category: "services",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#00bcd4\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><rect x=\"6\" y=\"6\" width=\"12\" height=\"12\" rx=\"2\"/><rect x=\"9\" y=\"9\" width=\"6\" height=\"6\" rx=\"1\"/><path d=\"M9 2v4\"/><path d=\"M15 2v4\"/><path d=\"M9 18v4\"/><path d=\"M15 18v4\"/><path d=\"M2 9h4\"/><path d=\"M2 15h4\"/><path d=\"M18 9h4\"/><path d=\"M18 15h4\"/></svg>"
  },
  {
    appId: 'task-manager-mcp',
    label: "Task Manager MCP Server",
    category: "services",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#22c55e\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><rect x=\"5\" y=\"4\" width=\"14\" height=\"17\" rx=\"2\"/><path d=\"M9 2h6v3H9z\"/><path d=\"m8.5 11 1.5 1.5 3-3\"/><line x1=\"15\" y1=\"11\" x2=\"16.5\" y2=\"11\"/><path d=\"m8.5 16 1.5 1.5 3-3\"/><line x1=\"15\" y1=\"16\" x2=\"16.5\" y2=\"16\"/></svg>"
  },
  {
    appId: 'topology-manager',
    label: "System Topology Studio",
    category: "arch-planning",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#3b82f6\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><rect x=\"8\" y=\"2\" width=\"8\" height=\"5\" rx=\"1\"/><rect x=\"2\" y=\"15\" width=\"7\" height=\"6\" rx=\"1\"/><rect x=\"15\" y=\"15\" width=\"7\" height=\"6\" rx=\"1\"/><path d=\"M12 7v4\"/><path d=\"M5.5 15v-4h13v4\"/><circle cx=\"12\" cy=\"11\" r=\"1.2\" fill=\"#3b82f6\"/></svg>"
  },
  {
    appId: 'vpn-sandbox',
    label: 'RobOS VPN Sandbox',
    category: 'Security',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 48 48" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M24 4L8 11v12c0 11.2 6.8 20.6 16 23 9.2-2.4 16-11.8 16-23V11L24 4z"/><rect x="17" y="21" width="14" height="11" rx="2"/><path d="M20 21v-3a4 4 0 0 1 8 0v3"/><circle cx="24" cy="26" r="1.5" fill="#00bcd4"/><path d="M24 27.5V30"/></svg>'
  },
  {
    appId: 'vpn-servers',
    label: 'RobOS VPN Servers',
    category: 'Security',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 48 48" fill="none" stroke="#14b8a6" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><circle cx="24" cy="24" r="18"/><path d="M6 24h36"/><path d="M24 6a28 28 0 0 1 8 18 28 28 0 0 1-8 18 28 28 0 0 1-8-18 28 28 0 0 1 8-18z"/><circle cx="24" cy="24" r="3" fill="#14b8a6"/></svg>'
  },
  {
    appId: 'workspace-manager-mcp',
    label: "Workspace Manager MCP Server",
    category: "services",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#f97316\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"M3 6a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V6z\"/><circle cx=\"9\" cy=\"13\" r=\"1.5\"/><circle cx=\"15\" cy=\"11\" r=\"1.5\"/><circle cx=\"15\" cy=\"16\" r=\"1.5\"/><path d=\"M10.5 13h2l1-2\"/><path d=\"M12.5 13l1 3\"/></svg>"
  },
  {
    appId: 'workspace-manager',
    label: "Workspace Manager",
    category: "core-desktop",
    iconSvg: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"48\" height=\"48\" viewBox=\"0 0 24 24\" fill=\"none\" stroke=\"#00bcd4\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"M12.83 2.18a2 2 0 0 0-1.66 0L2.6 6.08a1 1 0 0 0 0 1.83l8.58 3.91a2 2 0 0 0 1.66 0l8.58-3.9a1 1 0 0 0 0-1.83z\"/><path d=\"M2 12a1 1 0 0 0 .58.91l8.6 3.91a2 2 0 0 0 1.65 0l8.58-3.9A1 1 0 0 0 22 12\"/><path d=\"M2 17a1 1 0 0 0 .58.91l8.6 3.91a2 2 0 0 0 1.65 0l8.58-3.9A1 1 0 0 0 22 17\"/></svg>"
  },
  {
    appId: 'movie-player',
    label: 'RobOS Movie Player',
    category: 'Tools',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 24 24" fill="none" stroke="#e8a33d" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><rect x="2" y="3" width="20" height="18" rx="2.5" fill="#e8a33d" fill-opacity="0.12" stroke="#e8a33d"/><line x1="6.5" y1="3" x2="6.5" y2="21"/><line x1="17.5" y1="3" x2="17.5" y2="21"/><line x1="2" y1="8" x2="6.5" y2="8"/><line x1="2" y1="12" x2="6.5" y2="12"/><line x1="2" y1="16" x2="6.5" y2="16"/><line x1="17.5" y1="8" x2="22" y2="8"/><line x1="17.5" y1="12" x2="22" y2="12"/><line x1="17.5" y1="16" x2="22" y2="16"/><polygon points="10.2,9.2 10.2,14.8 15,12" fill="#e8a33d" stroke="#e8a33d" stroke-width="1.2"/></svg>'
  },
  {
    appId: 'ereader',
    label: 'RobOS eReader',
    category: 'Tools',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 48 48" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M6 10c5.5 0 11 1.4 18 5 7-3.6 12.5-5 18-5v28c-5.5 0-11 1.4-18 5-7-3.6-12.5-5-18-5V10Z" fill="#00bcd4" fill-opacity="0.1"/><line x1="24" y1="15" x2="24" y2="43"/><path d="M31 11v12l3.5-2.5L38 23V11" stroke="#eab308" fill="#eab308" fill-opacity="0.22"/><line x1="11" y1="18" x2="19" y2="19.5"/><line x1="11" y1="24" x2="19" y2="25.5"/><line x1="11" y1="30" x2="17" y2="31"/></svg>'
  },
  {
    appId: 'robos-ipad',
    label: 'RobOS iPad Studio',
    category: 'System',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 48 48" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect x="7" y="9" width="34" height="30" rx="4" fill="#00bcd4" fill-opacity="0.1"/><line x1="36.5" y1="22" x2="36.5" y2="26"/><polyline points="18 20 14 24 18 28"/><polyline points="26 20 30 24 26 28"/><line x1="23.5" y1="18.5" x2="20.5" y2="29.5" stroke="#22c55e"/></svg>'
  },
  {
    appId: 'nearby-flight-notifier',
    label: 'RobOS Nearby Flight Notifier',
    category: 'Tools',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 48 48" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><circle cx="24" cy="24" r="19" stroke-opacity="0.35" stroke-dasharray="3 3"/><circle cx="24" cy="24" r="11" stroke-opacity="0.55"/><path d="M24 7v4M24 37v4M7 24h4M37 24h4" stroke-opacity="0.45"/><path d="M33.5 14.5 25 20l-8.5-3.5-2.5 2.5 6.5 5-3.5 4.5-3.5-.5-1.5 1.5 4.5 2 2 4.5 1.5-1.5-.5-3.5 4.5-3.5 5 6.5 2.5-2.5L28 23l5.5-8.5Z" fill="#00bcd4" fill-opacity="0.18"/><path d="M35 33a5 5 0 0 1 0 7" stroke="#22c55e"/><path d="M38 30.5a8.5 8.5 0 0 1 0 12" stroke="#22c55e"/></svg>'
  },
  {
    appId: 'private-networks',
    label: 'RobOS Private Networks',
    category: 'Infrastructure & Cloud',
    iconSvg: '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 48 48" width="48" height="48" fill="none" stroke="#00bcd4" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="14" r="5"/><circle cx="36" cy="14" r="5"/><circle cx="24" cy="36" r="5"/><path d="M16.5 16.5L21 31.5"/><path d="M31.5 16.5L27 31.5"/><path d="M17 14h14" stroke-dasharray="2 2"/><rect x="20" y="9" width="8" height="7" rx="1.5" fill="#0d1117"/><path d="M22 9V7a2 2 0 0 1 4 0v2"/></svg>'
  }
];

function getIcon(appId) {
  const entry = BUILTIN_APPS.find(a => a.appId === appId);
  return entry ? entry.iconSvg : null;
}

function getAllIcons() {
  return BUILTIN_APPS;
}

module.exports = { BUILTIN_APPS, getIcon, getAllIcons };
