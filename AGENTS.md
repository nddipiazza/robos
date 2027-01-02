# AGENTS.md

This file provides guidance to AI coding agents (Claude Code, OpenAI Codex, Google Antigravity, GitHub Copilot, Gemini CLI, Cursor, etc.) when working with code in this repository.

# RobOS — App Suite You Can Customize and Build On (KGraph & Context Engineering)

RobOS is an app suite built on a knowledge graph (KGraph). Users do three things with it: **use** the ready-made suites (Point of Sale, Auto Center, Household, games, Audio Player, developer tools), **customize** any existing app by describing the change, and **build** new apps from context engineering principles: describe it, model it in the KGraph, let routed agents build it, and keep the proof (tests and a narrated walkthrough). Separately, actions inside the apps have optional AI-powered features; for example, the Audio Player can run a Virtual DJ or build an AI Playlist. The apps work fully without AI.

The same platform carries the developer lifecycle that builds the suites: planning, agent implementation, Code Review Theater with recorded evidence, semantic blast-radius diffs, disposable sandboxes and IDE review. It works with the agents users already run (Claude Code, OpenAI Codex, GitHub Copilot, Gemini CLI / Google Antigravity) or with local Ollama models.

## Vision

Software should bend to the person using it. Every RobOS app is a starting point: because each one is described in the KGraph, a change is a request rather than a rewrite. The request becomes an edit to the app's KGraph, an agent implements it on a branch, and tests plus a narrated walkthrough prove it before the user keeps it. New apps are built the same way. Because the context is written down once, building and rebuilding is cheap work that routed, lower-cost models can carry. Inside the apps, AI features are optional extras grounded in the user's data and the app's KGraph slice. Humans decide what they want and review the evidence; agents do the labor.

## Major Components

### 1. App Suites: Use, Customize, Build

End-user suites, each modeled in the KGraph, built by agents and verified by browser or gameplay tests:
- **Point of Sale**: retail, café and bar register with self-checkout, scanning, prep queues, tabs and an open checkout-session API.
- **Auto Center**: repair-shop front desk, mechanic bench with Bluetooth OBD-II, estimates and checkout, plus owner vehicle care.
- **Household**: statement imports, reconciliation, spending categories, a local tax estimate (`packages/household`, `packages/robos-tax`), and **RobOS Shopping Lists** (`packages/shopping-lists`) with Grocery, Target and Costco lists, mobile form controls, and two-way Google Docs / Google Drive sync.
- **Games**: Realm of Heroes cRPG, a HeroQuest-inspired Tabletop RPG, the Starfall Command RTS (`games/`), and the Job Interview practice game (`packages/job-interview`).
- **Party Games**: RobOS Party Game (`packages/party-game`): an AI host face runs survey-powered mini games on one or more RobOS TVs while guests play on their phones. Unlike other apps, it requires an AI agent: the agent writes the show from the guests' answers and the party host's house survey. New mini games plug into a shared template (`packages/party-game/lib/minigames/template.js`). **RobOS AI Multiplayer Game Theater** (`packages/game-theater`) dynamically generates and evolves authoritative multiplayer game servers (`server.js`) and **Godot 4 HTTPS Web Clients** (`client.gd`) on the fly using the RobOS Agent, with a dedicated 1-button Google Doc launcher per player that authenticates them into the lobby as a RobOS Game User.
- **Audio Player & Home Speaker**: a large music library with lyrics and zero-cloud Google Cast streaming, plus optional AI features: **AI Playlists** (describe a mood, the agent picks and orders songs) and a **Virtual DJ** (the agent writes short song intros a few songs ahead, spoken with RobOS Voice).
- **Developer suite**: planning, Code Review Theater, git, issues, databases, API clients and the KGraph tools (see App Suite below).
- **App Wizard**: build a new app from a description or by importing existing repositories into the KGraph.

Any of these apps can be customized by describing the change (KGraph edit → agent implementation → tests and walkthrough). AI features inside the apps are always optional (see **Optional AI in every app** under Conventions).

### 2. Autonomous Agent Governance Harness & Sandboxes

The core execution and verification fabric:
- **Video Proof-of-Work Engine**: Autonomous headless execution in virtual framebuffers generating 1080p narrated video walkthroughs and Piper TTS audio.
- **Dual-State Knowledge Graph**: Live blast-radius diffing between `main` and feature branches before code is written.
- **Ephemeral In-Memory Sandboxes (`tmpfs`)**: Zero-pollution Linux accounts and virtual X11 displays preventing machine clutter and credential leaks.
- **Bring-Your-Own Agent CLIs**: Users install and sign in to the coding-agent CLIs they already use (GitHub Copilot, Claude Code, Codex, Gemini CLI / Antigravity) and RobOS runs them directly. There is no router layer: task apps spawn their CLI, and one-shot requests go through `robos-lib/ai-agent` with the CLI set as active in RobOS Agents. An optional, off-by-default API mode (`robos-llm`, LangChain.js) can answer one-shot requests with Anthropic, OpenAI, Gemini or local Ollama instead.
- **Zero-Data-Leak Prompt Security Guard (Gitleaks, TruffleHog, Presidio, OWASP LLM01)**: Built-in pre-flight prompt security engine protecting agents against sensitive data leakage, credentials exposure, PII violations, and prompt injections. Intercepts prompts at the UI `<robos-ai-textarea>`, in `robos-lib/ai-agent` (before any CLI or API call) and in `robos-llm`. Supports 5 policy modes (`redact`, `block`, `warn`, `audit-only`, `off`), Shannon entropy checks, Luhn checksums, and audit logging to `~/.config/robos/prompt-security-audit.json`.

### 3. Optional Dedicated Appliance OS & Virtual Machine

For teams requiring total physical isolation or air-gapped workstations, RobOS provides a turnkey Ubuntu 26.04 LTS OS image and QEMU/KVM virtual machine:

**OS Stack:**
- Ubuntu 26.04 LTS base (QEMU/KVM virtual machine, cloud-init provisioned)
- GNOME desktop environment
- LightDM auto-login, Tilix terminal, zsh + oh-my-zsh
- Custom dark navy/cyan theme throughout

**Desktop Components:**
- **App Launcher** — searchable icon grid of all RobOS applications
- **Desktop Panels** — GNOME panel with RobOS app launchers and systray widgets
- **Custom Desktop Widgets** — sprint status, PR health, calendar, blocker radar
- **Background Tasks** — agent scheduler, toast daemon, clipboard sync, notification engine
- **Suite of Apps** — the generative app suites and the developer apps (see App Suite below)

**VM Specs:**
- 16 GB RAM, all host CPUs, 100 GB sparse qcow2 disk
- SSH (port 2224), VNC (port 5910), SPICE (port 5932)
- Fully reproducible via cloud-init (stateless first-boot provisioning)

### 4. RobOS IDE & PR Review Integration

RobOS seamlessly integrates with existing developer IDEs (IntelliJ IDEA, VS Code):

**Autonomous Agent Execution & Breakpoint Debugging:**
- When an AI agent investigates a task or builds a feature, it provisions the workspace, checks out the branch, and implements changes.
- RobOS provides a breakpoint feature that allows agents to run a reproduction test and stop at a breakpoint for interactive debugging inspection when needed.

**Pull Request Review in the IDE:**
- The primary developer touchpoint in the workflow is the **PR Review Process**.
- From the **RobOS Agent Code Review Platform**, developers can **optionally open the project in their IDE** (IntelliJ IDEA or VS Code) using RobOS.
- Reviewing in the IDE provides all rich IDE context in tow: full AST/symbol navigation, type checking, local test execution, and native pull request tools (JetBrains Pull Request tool window or VS Code's `GitHub.vscode-pull-request-github` extension).
- Developers can review diffs, leave inline comments, step through code, and submit approvals with full project awareness.

**IDE Bridges & Plugins:**
- **IntelliJ IDEA Plugin**: Port 63343 IPC server integration, native Pull Request review tool window, breakpoint debugger, and workspace run configurations (`.idea/runConfigurations/` XML generation)
- **VS Code Pull Request Plugin**: Deep integration with `GitHub.vscode-pull-request-github` (`vscode://github.vscode-pull-request-github/open-pr`) for in-editor PR reviews, comments, and approvals
- Task server integration (Jira, GitHub Issues)
- AI context injection (MCP-powered)
- Workspace provisioning automation
- Agent session management within the IDE

## App Suite

All apps are Electron + vanilla JavaScript (no React/Vue/Angular framework overhead). They require `--no-sandbox --disable-gpu --disable-dev-shm-usage` flags in the QEMU VM.

### Core Apps (panel-visible)
| App | Purpose |
|-----|---------|
| **App Launcher** | Searchable grid of all installed RobOS apps |
| **App Manager** | Shared Windows, Ubuntu GNOME and macOS launcher and app installer, with grouped selection, independent downloads, native launchers (Ubuntu: `.deb`, dock pin, app-grid folder, per-app dock icons) and removal |
| **Dev Central** | Daily dashboard: sprint board, PR health, calendar, AI standup, blocker radar |
| **Issue Manager** | GitHub Issues client with Kanban board, AI issue breakdown |
| **Git Projects** | Repo manager with AI dev-setup generation, Monaco editor, terminal/IDE runners |
| **Agents Manager** | Manage Copilot CLI / Gemini / Claude / AI agent sessions |
| **Agent Chat** | VS Code-like conversational agent chat, code refactoring, and multi-app orchestration |
| **Dev Discussions** | Discord/Slack-like work-item & PR review discussion threads (Projects -> Features -> Tasks/PRs) with smart caching |

### Supporting Apps
| App | Purpose |
|-----|---------|
| **Software Center** | Install and manage IDEs, CLI tools, and cloud SDKs |
| **Workspace Manager** | Discover and open local workspaces in any IDE |
| **Lang Manager** | Language runtime management (Node, Python, Java, Go, Rust) |
| **Context Manager** | Curate AI context sources (files, URLs, repos, tickets) |
| **Tech Workbench** | Technical spike research with AI assistance |
| **Work Journal** | Git-backed developer journal with AI activity feed |
| **Group Manager** | Manage organizations, teams, enterprise directory sync (Okta, Azure AD SCIM, LDAP), company bootstrap, and Team Topologies |
| **App Wizard** | Greenfield application scaffolding and brownfield codebase ingestion wizard across 9 multi-app archetypes |
| **Pass Manager** | KeePassXC (`.kdbx`) vault with YubiKey FIDO2 touch unlock, Quick Import All from another `.kdbx` (`keepassxc-cli merge`, dry-run preview), and RobOS Server sync: the RobOS Pass Sync CRUD service (`:19237`, `packages/pass-manager/server`) stores encrypted `.kdbx` revisions and desktops merge concurrent edits (`robos-lib/kdbx-sync.js`). The server can also mirror each vault to a `.kdbx` in Google Drive for phone KeePass apps (`server/drive-mirror.cjs`, using the Cloud Accounts Google sign-in on the server). It imports phone edits and leaves diverged copies for a desktop to merge |
| **Workflow Studio** | Workflow and issue lifecycle management |
| **Agent Scheduler** | Background cron-based AI agent jobs |
| **Task Servers** | Jira / GitHub task server configuration |
| **Task Planner** | AI task plan generator and issue creator with interactive template web forms and custom template builder |
| **Kube Studio** | Multi-cluster Kubernetes, Helm, ArgoCD GitOps, and Vercel infrastructure navigator |
| **REST API Client** | Git-backed REST API client, collection runner, and microservice verifier |
| **Data Sources** | Knowledge Graph data sources explorer, database schema inspector, and interactive query console |
| **Relational DB Manager** | DBeaver & DataGrip-inspired SQL database manager, schema explorer, and query console |
| **NoSQL DB Manager** | MongoDB Compass & RedisInsight-inspired NoSQL document and key-value store manager |
| **gRPC Client** | BloomRPC & Kreya-inspired Protobuf gRPC microservice testing client |
| **GraphQL Client** | GraphiQL & Altair-inspired GraphQL schema explorer, query editor, and variables runner |
| **MCP Manager** | Discover, configure, and test Model Context Protocol servers |
| **Agent Code Review Platform** | Autonomous AI pull request auditor, semantic diffs, security audits, and IDE review bridge (IntelliJ IDEA & VS Code PR plugins) |
| **Knowledge Graph Explorer** | Dual-state OSLC JSON-LD knowledge graph browser, SHACL validator, eLearning generator, and living documentation sync |
| **Schema Studio & Registry** | Schema.org ontology explorer, TypeSpec domain modeling, W3C SHACL shape generation, and live JSON-LD validator |
| **KGraph Parse Portal** | Heavy-scale resource ingestion gateway fronting Luxir C++ search index, contextual MIME disambiguation, and Tika 4.0 gRPC |
| **Remote Execution Studio** | REAPI v2 distributed build clusters, Bazel (`.bazelrc`), Buck2 (`.buckconfig`), and Buildbarn / NativeLink configuration manager |
| **RobOS eLearning** | Interactive eLearning player, hands-on lab runner, and Knowledge Graph completion certificate hub |
| **RobOS Documentation** | Living documentation hub, selective KGraph asset discovery, persistent artifact maintainer, and static site exporter |
| **Claude Console** | Enhanced Claude Code GUI |
| **File Explorer** | Dark-themed file browser |
| **Icon Manager** | Manage and customize RobOS app icons |
| **Notifications** | Notification history viewer |
| **RobOS Voice** | Bi-directional voice assistant: natural Kokoro/Edge-TTS speech, continuous stream listening, wake-word detection, Whisper STT, and desktop assistant |
| **Toast Daemon** | System-wide overlay toast notifications |
| **Security Setup** | First-run GPG + SSH key initialization |
| **Search Index** | File system indexer for @-search in AI textareas |
| **RobOS Preferences** | System-wide settings (credentials, AI model prefs) and **Config Sync & Sharing**: back up `~/.config/robos` + `~/.robos` to a Google Drive (or synced) folder, load it on another machine, and share chosen categories with family, new teammates or coworkers (`robos-lib/config-sync.js`). **Back up to my Google Drive** does it in one step on each computer: sign in with Google (adds the Drive data source), then find the vault another computer made or create one. App Manager installs Preferences on first launch |
| **RobOS cRPG Editor** | Unified cRPG game editor for campaign management, character sheets, party inventory, and 5-ft blockmap level design |
| **Tabletop Blockmap Creator** | Visual calibration tool for dungeon board images: tile size, offset X/Y, static corridor draw tool, and room boundary authoring |
| **Tabletop Quest Map Editor** | Layer 2 quest scenario designer on blockmaps: doors, monsters, furniture, traps, stairs, and playable cartridge export |
| **RobOS Game Playthrough** | Run and watch the Quest: Warrior Dragon end-to-end AI playthrough: start, resume or replay runs, live game state, per-milestone videos and checkpoints, run history |
| **Job Interview** | Practice a fictional job interview with live voice, Antigravity-generated jobs, and a scored debrief. Includes scripted practice. |
| **RobOS Audio Player** | Open-source Howler.js audio player with a 100,000-song library (local, Google Drive, OneDrive), AI Playlists, a Virtual DJ spoken with RobOS Voice, lyrics, procedural focus soundscapes, and zero-cloud Google Home / Cast smart speaker streaming |
| **RobOS DAW Studio** | Linux PipeWire Pro-Audio & ALSA (`snd_usb_audio`) Digital Audio Workstation and hardware interface studio with native Focusrite Scarlett / Clarett+ USB discovery, preamp controls (`+48V`, `Air`, `Pad`, `Inst` Hi-Z), quantum/buffer latency tuning, and signal testing (`packages/daw-studio`, `packages/robos-lib/audio-devices.js`) |
| **RobOS Movie Player** | Cinema & video player sharing the exact warm theater theme and architecture of RobOS Audio Player: 100,000-movie library (RobOS Media Service, local, Google Drive, OneDrive, Dropbox, S3), AI Watchlists, a Virtual Cinema Host spoken with RobOS Voice, synced `.srt`/`.vtt` subtitles & dialogue, scene-release metadata/poster fixer (`ffprobe`/`ffmpeg`), procedural theater soundscapes, frame snapshot capture, PiP, and zero-cloud Google TV / Chromecast LAN streaming (`packages/movie-player`) |
| **RobOS eReader** | Plex-like eBook, PDF & Amazon Kindle (`AZW3`, `MOBI`, `AZW`, `KFX`, `PRC`, `EPUB`, `PDF`, `CBZ`, `FB2`, `M4B`) library and reader sharing the exact warm theater theme and architecture of RobOS Audio Player & Movie Player: works from local or `host:/path` SSH filesystems (e.g. `192.168.1.25:/downloads/books`), RobOS Media Server (`:19234`), and Calibre (`metadata.db`, `calibredb`, `ebook-convert`, `ebook-meta`), includes an installable RobOS Server Web + Calibre Content Server + OPDS 1.2 service (`:19236`), Series & Author Navigator, 2-page book spread & 4 reading themes, bookmarks/highlights, optional AI Reading Lists, procedural soundscapes, and RobOS Voice Read-Aloud (`packages/ereader`) |
| **RobOS Media Server** | Always-on web media streaming service (`:19234`), live FFmpeg H.264/AAC remux & transcode engine, WebVTT subtitle extractor, built-in EPUB, PDF & Amazon Kindle book reader with Calibre/OPDS feeds, and Model Context Protocol (MCP HTTP `/mcp` & stdio) server across Movies, TV Shows, Music, Books, and Courses — automatically synced to Movie Player, Audio Player, RobOS eReader, and MCP Manager across every RobOS machine by RobOS Preferences (`packages/media-server`, `packages/robos-lib/media-service-client.js`) |
| **RobOS Home Speaker** | Smart speaker intercom, push-to-talk voice notes, neural TTS broadcast, custom audio streaming, and soundboard controller |
| **RobOS Nearby Flight Notifier** | Headless RobOS Nearby Flight Service (`:19240`, installed via systemd on a RobOS Server like `192.168.1.25`) + Electron client app: stays idle until configured with your street address ("My Location") and target Smart Speaker, polls free live ADS-B flight APIs (`adsb.lol`, `adsb.fi`, OpenSky) with route enrichment to detect flights close enough to be heard overhead, displays a live radar scope, and announces audible flights on your configured RobOS Smart Speaker (`packages/nearby-flight-notifier`) |
| **RobOS Point of Sale** | Open-source cash register for retail, cafés and bars: touchscreen worker order entry, self-checkout kiosk, inventory and menu input, cash drawer administration, tabs/tips/split payments, prep queue, and an open checkout-session API. Barcode and QR scanning by gun or webcam. Sample businesses: retail store, coffee shop, bar (`packages/point-of-sale`) |
| **GNOME Desktop App Installer** | Install, manage, and repair GNOME Desktop shortcuts (`~/Desktop`), App Grid `.desktop` launchers, multi-scale hicolor icons, and GNOME Dock favorites for all RobOS apps |
| **RobOS VPN Sandbox** | Zero-leak OpenVPN provider & account manager (IPVanish built-in) that sandbox-launches executables inside isolated Linux network namespaces (`ip netns`) with dual-layer `iptables` / `ip6tables` kill-switch enforcement (`packages/vpn-sandbox`) |
| **RobOS VPN Servers** | Manage OpenVPN providers (IPVanish built-in), VPN accounts, and server locations (`.ovpn` profiles) (`packages/vpn-servers`) |
| **RobOS App Mesh** | Provider-agnostic Zero-Trust App & IPC Port Mesh that securely bridges all RobOS application IPC/snapshot ports (`19100–19231`) and service ports (`:3410`, `:19210`, `:19213`, `:63343`) across RobOS machines on the same or different networks using built-in Mutual TLS 1.3 peer pinning, OpenZiti, Tailscale/Headscale, NetBird, or WireGuard (`packages/app-mesh`) |
| **RobOS Remote Access** | Permanent browser links and server-managed app invitations with optional Google Drive file sharing (`packages/remote-access`) |
| **RobOS Private Networks** | Cross-Network Zero-Trust P2P & Relay Mesh for linking RobOS machines across separate networks/NAT/CGNAT via Mutual TLS 1.3 (`robos-net://`), bidirectional Reverse-Mux tunneling, and cross-machine **RobOS Video / Movie Player** (`:19215`) streaming (`packages/private-networks`) |
| **RobOS Smart TV Studio** | Pair Smart TVs on the LAN, build & sideload Developer Mode TV apps (LG webOS `.ipk`, Samsung Tizen `.wgt`, Google TV/Android TV ADB Leanback, Roku OS), auto-renew LG webOS 1,000-hour dev timers, serve the 10-foot D-Pad/Gamepad TV Portal (`:19210`), and stream 4K 120Hz desktops/games via Moonlight & Sunshine (`packages/robos-tv`) |
| **RobOS iPad Studio** | Pair USB-connected iPads on Linux (`usbmuxd` + `libimobiledevice`), build & sideload native Swift 6 / SwiftUI Developer Mode iPadOS apps (`RobOSiPadHub`, `RobOSSmartHome`, `RobOSMediaReader`) directly from Ubuntu via `xtool` with a Free or Paid Apple ID, track Free Apple ID 3-app slots and 7-day certificate leases, install `SideStore` for on-device Wi-Fi auto-refresh, and serve zero-expiry Home Screen WebClips (`.mobileconfig`) on `:19238` (`packages/robos-ipad`, `packages/robos-lib/ipad-engine.js`, `packages/robos-cli/robos-ipad`) |
| **RobOS Cloud Accounts** | Unified Cloud Suite account manager (Google Workspace, Microsoft 365/OneDrive, Nextcloud, Dropbox, S3) that auto-imports Data Sources logins and shares credentials across Drive, Calendar, Contacts, Gmail, and Audio Player (`packages/cloud-accounts`) |
| **RobOS Google Calendar** | Automatically installs Mozilla Thunderbird and configures Google Calendar (CalDAV), Google Contacts (CardDAV), and optional Gmail (IMAP/SMTP) using your logged-in RobOS Google Cloud Account (`packages/google-calendar`) |
| **RobOS Smart Home** | Local-network light control (Philips WiZ UDP `:38899`, WLED HTTP `:80`, TP-Link Kasa XOR `:9999`, Philips Hue Bridge REST, LIFX UDP `:56700`, Govee LAN `:4003`, Elgato Key Light `:9123`, Shelly, Yeelight, Home Assistant, and Feit Electric / Smart Life / Tuya TCP `:6668` after a one-time key import from a Tuya cloud project), an Add-light wizard with each brand's setup steps, room & mood scenes, optional AI Lighting Designer, 24-hour Circadian Daylight curves, sunrise schedules, Dev/CI Build Status Light Bar sync, and read-only LG ThinQ washer, dryer and refrigerator status through LG's cloud (`packages/smart-home`) |
| **RobOS Smart Home for Android** | Native Kotlin phone app that controls the same lights directly over Wi-Fi with no RobOS computer: scan and Hue pairing, Feit / Smart Life (Tuya) lights after the same one-time key import as the desktop, rooms, scenes, live ONVIF / RobOS IP Camera discovery and monitoring, schedules with fades that run while the app is closed, read-only LG ThinQ status, and a settings provider that takes lights, rooms, scenes, cameras and schedules restored by RobOS Preferences for Android. Not an Electron app, so it is built with Gradle and is not in the desktop app registries (`packages/smart-home-android`) |
| **RobOS IP Camera for Android** | Native Kotlin always-on phone surveillance camera for RobOS Camera Watch and Smart Home: off-screen Camera2 foreground service (`foregroundServiceType="camera"`) with CPU, low-latency Wi-Fi and multicast locks so the stream stays live with the screen off or in OLED Blackout mode, ONVIF WS-Discovery (`239.255.255.250:3702`) and SOAP (`/onvif/device_service`), solid-state sensor PTZ + flashlight presets, main/sub MJPEG streams (`/video`, `/sub`), snapshots (`/snapshot.jpg`), on-camera luma motion detection, Keystore-encrypted auth, and boot/Wi-Fi self-recovery (`packages/ip-camera-android`) |
| **RobOS Assistant for Android** | Native Kotlin always-on 24/7 audio surveillance recorder and RobOS Voice room assistant (`foregroundServiceType="microphone"`) with CPU and low-latency Wi-Fi locks, circular pre-roll `.wav` clip + text recording, LAN surveillance web console & `/audio.wav` stream (`:8090`), OLED Blackout wall-mount mode, and a strict RobOS Voice Server (`:19188`) action gate: when a RobOS Server is connected, `.wav` utterances are processed by server-side OpenAI Whisper (`whisper-base.en`) and `"Commander"` commands execute RobOS skills and speak natural neural TTS replies; when disconnected, it falls back to 100% offline on-device Vosk (`vosk-model-small-en-us-0.15`) and purely listens and records audio + text like a surveillance camera (`packages/robos-assistant-android`) |
| **RobOS Assistant for iPad** | Native Swift 6 / SwiftUI iPadOS Developer Mode counterpart to RobOS Assistant for Android: 24/7 background `AVAudioEngine` 16 kHz mono `.wav` + circular pre-roll VAD surveillance recorder, offline on-device `SFSpeechRecognizer` Neural STT, embedded `NWListener` LAN web console & `/audio.wav` stream (`:8090`) with iOS Keychain Basic Auth, OLED Blackout wall-mount mode, and the same RobOS Voice Server (`:19188`) Whisper + `"Commander"` authorized-speaker action gate (`packages/robos-assistant-ios`, sideloaded via `robos-ipad deploy voice-assistant`) |
| **RobOS Preferences for Android** | Native Kotlin phone app that signs in to Google in the phone's browser (the desktop's sign-in, loopback redirect), finds the Config Sync backups in Google Drive, opens passphrase backups (scrypt, AES-256-GCM, ported from `robos-lib/config-sync.js`), shows what each holds, and restores the parts phone apps use: Smart Home's lights, rooms, scenes and schedules go to RobOS Smart Home through a provider guarded by the signature permission `com.robos.permission.MANAGE_SETTINGS` (`packages/robos-preferences-android`) |
| **RobOS Home for Android** | Home screen for the RobOS phone image in `infra/android`: the time, the date, and every app on the phone, RobOS apps first. Apps such as Firefox are added with `adb install` as needed (`packages/robos-launcher-android`) |
| **RobOS Camera Watch** | iSpy-style local network video recorder: ONVIF camera discovery (WS-Discovery) and stream/snapshot/PTZ through the open-source `onvif` package, live grid of any RTSP or MJPEG camera via ffmpeg, on-machine motion detection with zones, motion-triggered and manual MP4 recording, motion event log, camera motion alarms, PTZ presets, recording retention, local webcams, and sharing chosen cameras with another RobOS machine (same or different network) through a scoped App Mesh invite that grants only the camera share. Video stays on the machines (`packages/camera-watch`) |
| **RobOS Personality** | Talk to an AI personality built from parts: a **face** (animated robot or cartoon face whose mouth moves with the voice, shown in the app, in a desktop window on any monitor, or cast to a TV paired in Smart TV Studio), a **voice** (RobOS Voice's Kokoro/Piper/Edge TTS on a chosen sound device, with word-by-word captions), **ears** (a chosen microphone, Whisper speech recognition, heard words shown on the face), **eyes** (a Camera Watch camera with a picture-in-picture; the model gets the latest picture) and a **model** (the shared agent selector). Type or talk; several personalities each keep their own conversation (`packages/personality`) |
| **RobOS Shopping Lists** | Household shopping lists pre-seeded with **Grocery**, **Target**, and **Costco**: form-driven item entry with `−`/`+` quantity steppers, auto-detected aisles, 1-tap staple chips, remove/undo/clear-checked buttons, Household CSV export, a live mobile web companion with QR code (`:19225`), and two-way native Google Docs & Google Drive synchronization plus an optional serverless Google Drive Apps Script mobile form (`packages/shopping-lists`) |
| **RobOS Party Game** | First game in the **Party Games** category: an animated AI host face runs survey-powered mini games (Who Said That?, Most Likely To, House Quest, Nerd Alert Trivia, Two Truths & a Bot) on one or more RobOS TVs (stage, scoreboard and spotlight screens; Roku via live frames) with phones as controllers. Guests get roles from their answers, the party host describes the house, and the required AI agent writes the show in a background writers' room. Mini games share a reusable template (`packages/party-game`) |
| **RobOS AI Multiplayer Game Theater** | Dynamic multiplayer game studio & live stage: runs a Node.js HTTP/HTTPS/WSS game server (`:19228` / `:19229`) and **Godot 4 HTTPS Web Client**, creates a personal Google Doc per player with a 1-click launch button (`?auth=<256-bit-token>`) that authenticates them into the lobby as a RobOS Game User, and lets any player dynamically generate new multiplayer games or modify active games live with the RobOS Agent (`packages/game-theater`) |
| **RobOS Dashboards** | Graphical KGraph dashboard studio where every widget is a composable RobOS component (`<robos-widget-git-commits>`, `<robos-widget-calendar-today>`, `<robos-widget-agent-sessions>`, or any `<robos-...>` element) arranged in KGraph card layouts (`robos:DashboardLayout`), embeddable via `<robos-dashboard>` (`packages/robos-ui/robos-dashboard.js`), and castable to RobOS Smart TV Studio (`:19210/dashboard`) (`packages/robos-dashboards`) |
| **RobOS Hardware Keys** | Physical YubiKey & FIDO2/U2F push-to-approve security studio: live USB/HID & CTAP2 hardware inspector, interactive physical capacitive touch verifier, hardware-backed OpenSSH keys (`ed25519-sk` / `ecdsa-sk`), FIDO2 PIN & Resident Passkeys manager, Linux PAM U2F (`pamu2fcfg`), Git SSH hardware commit signing, and RobOS Pass Store / Agent push-confirmation guards (`packages/hardware-keys`) |
| **kgraphit** | Version control for contracts instead of source code (`packages/kgraphit`), plain Node.js with no dependencies. `kgraphit` is the git-like client (clause-level commits, diffs and merges), `kgbuild` the Bazel-like builder (targets derived from `.kgraph/`, sandboxed specs, signed receipts, `--mode=js`; `native` is not built), and `kgforge` the Gitea-like forge. `kgraphit review` keeps the review of a change (passes, prompts, points, issues, decisions) in `.kgraph/reviews/`. Contracts live in an ordinary Git repository: clause merges (`kgraphit git setup`), signed receipts in `.kgraph/.proof/` that a Git host checks (`kgraphit git trust`, `git verify`, `examples/git-hosts/`) and reviews all work there (`lib/git.js`, `lib/core/git-repo.js`). The native repository and `kgforge` are optional; docs never ask anyone to replace Git, and name a problem before they offer a tool for it. The example is `examples/petstore`. After changing `toolchain/`, `lib/graph/` or `lib/build/`, run `kgbuild lock` there. A kgraphit `.kgraph/` folder is separate from the `.robos/` SDLC graph |

## Shared Libraries

Libraries are **NOT npm dependencies** — they are deployed to `/usr/local/share/robos/` on the VM and consumed via absolute path requires:
```js
const { registerSnapshotIPC, startDebugServer } = require('/usr/local/share/robos/robos-lib/dom-snapshot');
```
Always wrap these requires in try/catch for dev-harness compatibility (libs may not be installed locally).

- **robos-lib** — `.desktop` file parsing (`parseDesktopFile`, `loadRobOSApps`, `groupByCategory`), app categories, DOM snapshot debug server, and **Prompt Security Guard** (`packages/robos-lib/prompt-security.js`: zero-dependency OSS-standard secret detection [AWS, GitHub, tokens, private keys], Presidio PII recognition [Luhn-validated cards, SSN], OWASP LLM01 injection defense, Shannon entropy, and auto-redaction)
- **robos-lib/config-sync** — Config Sync & Sharing engine behind RobOS Preferences and `config-sync-cli.js`. A *vault* (full backup, three-way sync per file with conflicts and restore points) or a *share* (read-only bundle that recipients merge into their lists by id) lives in one cloud folder as `robos-config.json` + content-addressed `blobs/`. What is copied, never copied, and machine-local is declared in `config-sync-catalog.js`: when a new app stores config under `~/.config/robos`, it is backed up under "Other app settings" automatically; give it a category there if it should be shareable, and list runtime-state keys in `LOCAL_KEYS` so machines do not conflict over them. Credentials are stripped by key name and never uploaded. Files matched by `MERGE_RULES` (the players' watch history, `config/media-history/*.json`) are merged entry by entry when both sides changed, never a conflict; `planVaultSync`/`applyVaultSync` take `categories` to sync only some categories. Desktop Manager keeps a connected vault synced in the background (`config-sync-auto.js`: at login, on `vault.auto.intervalMinutes`, and after edits; on Windows and macOS, Preferences does it while open); it applies only conflict-free plans and otherwise raises a "Config Sync needs you" notification that opens Preferences on the Backup vault tab (`robos-lib/open-request.js`).
- **robos-lib/media-history**, **media-cloud-sync**, **media-watch** — the Movie Player and Audio Player keep a portable watch/play history keyed by what the media is (`tv:<show>:s<n>:e<n>`, `movie:<title>:<year>`, `audio:<artist>:<album>:<title>`), not by file path, so it means the same thing on every computer; each player syncs its Config Sync category (folders, playlists, history) with the vault while it runs (`media-cloud-sync`); `media-watch` answers "where did we leave off" for the CLI, the `robos-media` MCP server and RobOS Voice.
- **robos-lib/ai-agent** — the shared one-shot AI call (`ask(prompt)`). It runs the user's active coding-agent CLI (Claude Code, Codex, Gemini CLI / Antigravity, GitHub Copilot) from `~/.config/robos/ai-provider.json`. `robos-lib/quick-ask` uses it to answer the `<robos-ai-textarea>` **?** button.
- **robos-lib/ai-image** — `generateImage({ prompt, references, outFile })`: one image from a Gemini model through the Antigravity CLI (`agy`) and its existing sign-in, with reference images. Used by `packages/robos-jrpg-parser`.
- **robos-llm** — optional API mode, **off by default**. When the user turns it on in RobOS Preferences, `ai-agent.ask()` calls without a `providerId` go to Anthropic, OpenAI, Google Gemini or local Ollama through LangChain.js, and fall back to the CLI on failure. It also powers opt-in semantic KGraph search (`store.semanticSearchNodes()`, `kgraph search --engine semantic`, MCP `robos_kgraph_semantic_search`). The LangChain packages are not installed with RobOS: Preferences installs them into `~/.local/share/robos/llm-deps`. API keys live only in `pass` (`robos/ai/<provider>-key`). Never make a feature depend on API mode; agent tasks always use the CLIs.
- **robos-icons** — Icon registry: `BUILTIN_APPS` array, `getIcon()`, `getAllIcons()`. Format: `{ appId, label, category, iconSvg }`

## Development & Testing

### Prerequisites
- QEMU/KVM with `/dev/kvm` access
- Node.js 20+ and npm
- For IntelliJ plugin: JDK 17+ and Gradle

### Containerized Headless E2E Testing (Primary Feedback Mechanism)
Run isolated E2E tests in a Docker container with Xvfb virtual framebuffer and Picom/Mutter compositor:
```bash
./scripts/e2e-container.sh                        # Run full test suite in Docker
./scripts/e2e-container.sh --build                # Rebuild container image and run
./scripts/e2e-container.sh -i                      # Drop into interactive container shell
```

### Keep tests away from the tracked graph and docs
Suites in `packages/robos-test` must not change `.robos/` or `docs/`, because a change left by a local run can get committed. Opening a graph store and saving through it rewrites package files and the aggregate, and several generators write relative to the current directory. Use `lib/repo-fixture.js`: `createRepoFixture()` for a throwaway copy of the real graph or docs, `enterCwd()` around code that writes relative to the current directory, the harness `cwd` scenario option for apps that do the same, and `docScreenshotDir()` for documentation screenshots (`ROBOS_UPDATE_DOC_SCREENSHOTS=1` refreshes the tracked images). `npm run test:repo-isolation` checks this.

### Keep test windows off the desktop
Apps started by a test open on a virtual display. The harness does this through `lib/headless.js`, which reuses the current display when it is already Xvfb and otherwise starts a private one. A suite that starts Electron without the harness must call `require('../../lib/headless').ensureHeadless()` first. Set `ROBOS_DEMO_SHOW=1` in the shell to watch a run on the desktop.

### cRPG game (`games/crpg-realm`)

The cRPG has its own [AGENTS.md](games/crpg-realm/AGENTS.md): the e2e test pyramid (headless Infinity AI scenario engine at the base, long real-player playthroughs at the top), how to set up game state as `robos:CRPGTestScenario` KGraph nodes, how to direct the Infinity AI, and how to assert outcomes.

### Running Apps
Launch any application from the **RobOS App Launcher** (the searchable application grid in the panel/dock) or run it directly from the terminal via Electron:
```bash
electron packages/<app-id>
```

### Building & Resetting the VM
```bash
infra/desktop/clean.sh        # Stops VM & removes previous build artifacts
infra/desktop/build.sh        # Creates disk image + cloud-init ISO
infra/desktop/run.sh           # Starts VM (automatically detects first boot & attaches cloud-init ISO)
```

### Deploying to VM
```bash
# Full install
ssh -p 2224 robos@localhost 'bash -s' < packages/desktop-shell/install.sh

# Single app update
scp -P 2224 -r packages/<app-id>/* robos@localhost:/tmp/<app-id>/
ssh -p 2224 robos@localhost "sudo rm -rf /usr/local/share/robos/<app-id> && sudo cp -r /tmp/<app-id> /usr/local/share/robos/<app-id> && sudo chmod -R a+rX /usr/local/share/robos/<app-id> && cd /usr/local/share/robos/<app-id> && sudo rm -rf node_modules && sudo npm install --quiet"
```

VM credentials: `robos` / `robos` (SSH port 2224).

### DOM Snapshot Debugging
Each app has a unique debug port for DOM snapshots (defined in `packages/robos-lib/snapshot-cli.js`):
```bash
node packages/robos-lib/snapshot-cli.js <app-id> --text    # Text snapshot
node packages/robos-lib/snapshot-cli.js <app-id> --json    # JSON DOM tree
node packages/robos-lib/snapshot-cli.js <app-id> --screenshot  # PNG screenshot
```
Port range: 19100–19121 (e.g., app-launcher=19100, dev-central=19101). See `PORT_REGISTRY` in snapshot-cli.js.

## Plugin Marketplace & AI Agent Skills

RobOS includes a cross-agent plugin marketplace and standard skills under `plugins/robos/skills/` (and `.agents/skills/`).

### Available Skills
- `view-task-plan`, `update-project-plan`, `remove-project-plan` — Read, edit/refresh/restore, or remove saved plans without deleting tracker issues.
- `plan-before-implement` — Create a reviewed GitHub-linked project plan in Task Planner and view it by task from KGraph Explorer.
- `add-ai-text-area-to-app` — Add `<robos-ai-textarea>` widget to a RobOS app
- `add-install-step` — Add cloud-init provisioning steps
- `app-snapshot` — Capture DOM snapshot from a running app
- `build-vm` — Build QEMU disk image + cloud-init ISO
- `create-feature-spec` — Convert a raw idea note or prompt into a structured feature specification in `docs/ideas/specs/`
- `create-robos-app` — Create a new Electron app with full registration across all required files
- `create-test` — Create a test file using the robos-test framework
- `deploy-to-vm` — Deploy packages to running VM
- `e2e-driven-dev` — Execute task development using text-narrated E2E tests and video generation
- `generate-app-docs` — Inspect an application/project in KGraph, synthesize living Markdown architecture documentation and Mermaid FlowDiagram, and link to docs package
- `generate-app-elearning` — Inspect an application/project in KGraph, synthesize interactive eLearning curriculum, scaffold standalone Electron app, and issue verified completion certificates
- `import-company-kgraph` — Ingest company/organization repository catalogs from HTTP, FileSystem, AWS S3, or Git forges into RobOS Knowledge Graph package files
- `ide-java` — Automate Java in IntelliJ IDEA via port 63343 IPC & MCP: secret run configs, breakpoints, thread inspection, ephemeral workspaces
- `install-desktop-app` — Install .desktop entries, icons, desktop shortcuts with GIO trust, and GNOME Shell favorites
- `install-source-shortcuts` — Run apps from a git clone and add "RobOS <App> (From Source)" Start menu / GNOME app grid / macOS Applications entries and desktop icons, with each app's own icon on the taskbar, dock and window (`scripts/source-shortcuts/`)
- `install-dev-deps` — Audit and install all dev machine dependencies for all RobOS components
- `kgraph-delete` — Safely remove an entity node from the Knowledge Graph with optional cascade reference pruning
- `kgraph-diff` — Semantic blast radius diff comparing World 1 (main) against World 2 (feature branch)
- `kgraph-export` — Export Knowledge Graph to standard RDF formats (JSON-LD 1.1, Turtle .ttl, N-Triples)
- `kgraph-impact-analysis` — Trace transitive blast radius and dependent nodes before code or schema changes
- `jrpg-parse-assets` — Parse folders of classic JRPG resources a person collected into a kgraph with the JRPG schema, and report what is missing
- `jrpg-generate-art` — Generate maps, dungeons, battle backdrops, character sprites and menu screens for a parsed JRPG with a Gemini image model
- `kgraph-insert` — Insert or register a new architectural node with W3C SHACL shape validation gate
- `kgraph-query` — Query Knowledge Graph nodes by RDF type or trace multi-hop connection paths between entities
- `kgraphit-start` — Start a new app from an empty folder, with a small example that builds
- `kgraphit-change` — Add or change a feature in a kgraphit repository: which clauses to touch, in what order, and how to prove it
- `kgraphit-entity` — Describe data: entities, enums, lifecycles and starting rows
- `kgraphit-operation` — Describe behavior: an interface function, its steps, its grants and its HTTP address
- `kgraphit-screen` — Describe what people see: a screen, its data, buttons, forms and words
- `kgraphit-spec` — Write a promise as a scenario with the fixed step vocabulary
- `kgraphit-commons` — Find a tested tool in the Skill Commons, link it and call it
- `kgraphit-tool` — Make a new tool for the Skill Commons and get it through the admission gate
- `kgraphit-review` — Review a change, or answer a review, building on what earlier reviewers were asked, checked and found
- `hoaac` — Prove the human origins of an AI-assisted piece: runs the five skills below and puts every prompt inside the finished document
- `hoaac-draft` — Draft a document from a person’s own notes, answers and corrections
- `hoaac-collect` — Copy what a person typed in Codex and Claude Code sessions into a record, without private data
- `hoaac-trace` — Tie each prompt to its section, the commit it led to and the text before and after
- `hoaac-review` — Record where each section started and which ones a person has checked
- `hoaac-publish` — Put labels, notes, prompts and a “Prove human origins” button inside the finished HTML document
- `kgraph-search` — Semantic search across all Modular KGraph Packages by text, type, or tags
- `kgraph-update` — Update properties on existing Knowledge Graph nodes with automatic SHACL re-validation
- `kgraph-validate` — Run full W3C SHACL shape validation across all Modular KGraph Packages
- `kgraph-visualize` — Generate executable Mermaid diagram syntax or C4 component dependency visualizations
- `manage-robos-skill` — Add, update, or remove a RobOS skill in the plugin marketplace
- `manage-agent-personas` — Add, customize, and configure Developer Agent Personas, execution modes (Xvfb ephemeral GUI vs desktop session), and token-saving IDE refactoring suites
- `pr-review-theater` — Inspect and orchestrate the full-featured PR Review Theater with training knowledge checks, living documentation, in-app file diffs, and IDE branch comparisons
- `read-error-logs` — Inspect RobOS failure logs and Electron errors
- `record-demo` — Record text-narrated video walkthrough script
- `remove-robos-app` — Remove an app and deregister everywhere
- `rename-robos-app` — Rename an app with all registration updates
- `report-issue` — Convert raw issue reports or prompts into structured issue specifications in `docs/issues/reported/`
- `restart-taskbar` — Restart the `robos-desktop` taskbar dock and `desktop-manager`
- `start-vm`, `stop-vm`, `vm-status`, `vm-ssh` — VM lifecycle management
- `sync-kgraph-docs` — Inspect RobOS Knowledge Graph object updates, discern documentation impacts, and synchronize living docs
- `test-container` — Run containerized headless E2E tests in Docker + Xvfb
- `update-app-icon` — Update an app's SVG icon
- `vpn-sandbox` — Configure OpenVPN accounts/servers, launch apps inside isolated `ip netns` namespaces, and run the live 5-step E2E mid-session VPN drop kill-switch proof
- `publish-blog-post`, `robos-blog` (`/blog`) — Write and publish a new Engineering Blog post as its own page, `site/_blog/<slug>.html`, with E2E visual evidence, docs links, and commit hashes
- `send-email-thunderbird` — Send email through Mozilla Thunderbird with the user's Gmail account (RobOS Cloud Accounts) via the RobOS Thunderbird Bridge add-on and Thunderbird's MailExtension compose API (CLI `packages/robos-lib/thunderbird-mail.js`)
- `media-watch-status` — Where did we leave off? Show/season/episode watch status, movie status, continue watching and play history from Movie Player and Audio Player, the same on every computer (CLI `packages/movie-player/bin/watch-status.js`, MCP server `packages/movie-player/bin/media-mcp.js`)
- `movie-watchlist` — Manage your RobOS Movie Player Watchlist and episode cursor via CLI, MCP, or RobOS Voice Assistant: add/remove shows and movies, mark all episodes as new/unwatched, or set *"my/our current episode of {show} is {ep}"* so prior episodes are marked watched and `{ep}` onward unwatched (CLI `./packages/robos-cli/robos-movie-watchlist`, MCP server `packages/movie-player/bin/media-mcp.js`)
- `fix-media-metadata` — Inspect, extract, enrich, and write media metadata and cover art across all known formats using open-source tools (`music-metadata`, `ffmpeg`/`ffprobe`, MusicBrainz CC0, Cover Art Archive, LRCLIB)
- `install-daw-instruments` — Download and manage open-source studio drum kits (`gm-rock-kit`, `virtuosity-cc0`, `tr-808-kit`, `sfzinstruments/*`) and Linux LV2/VST plugins for RobOS DAW Studio Sound Replacement into `~/.local/share/robos/daw-studio/instruments/` without committing `.wav`/`.flac` samples to Git (CLI `packages/daw-studio/bin/daw-instruments.js`)
- `robos-users` — Manage RobOS Users (`~/.config/robos/people/`), active user identity (`whoami` / `switch`), rich profile & fact lookup (email, birthday, age, role, personality, hobbies, music likes/dislikes, RPG/BG3 characters, Party Game profiles), RobOS Voice Assistant commands, and RobOS Services sync (CLI `./packages/robos-cli/robos-users`)
- `robos-groups` — Manage RobOS Groups (`~/.config/robos/groups/`), household/family/kids/team memberships, group email rosters, two-way user-group synchronization, RobOS Voice Assistant commands, and RobOS Services sync (CLI `./packages/robos-cli/robos-groups`)
- `ipad-developer-mode` — Set up Ubuntu/Debian Linux for iPadOS USB development (`usbmuxd`, `libimobiledevice`, `pymobiledevice3`, `xtool`, `Swift 6`), pair a physical iPad over USB, unhide the hidden iPadOS **Developer Mode** switch (`amfi reveal-developer-mode`), verify `DevMode: ON`, and configure `xtool` Apple ID auth + `Xcode.xip` Darwin iOS SDK (`./scripts/setup-ipad-dev.sh`, `./packages/robos-cli/robos-ipad`)
- `ipad-sideload-app` — Generate, cross-compile, sign, and sideload native Swift 6 / SwiftUI RobOS apps (`RobOSiPadHub`, `RobOSSmartHome`, `RobOSMediaReader`) or `SideStore.ipa` directly from Linux to a Developer Mode iPad over USB (`xtool`), manage Free Apple ID 3-slot / 7-day leases, and serve zero-expiry `.mobileconfig` Home Screen WebClips (`:19238`) (`packages/robos-ipad`, `packages/robos-lib/ipad-engine.js`)

See [plugins/README.md](plugins/README.md) for full installation and usage instructions across Claude, Codex, Antigravity, Copilot, and Gemini.

## Conventions

- **Commits**: Conventional Commits (`feat:`, `fix:`, `chore:`, `docs:`, `refactor:`)
- **Git Commit & Push After Tasks**: Always create a Conventional Commit and push to `origin <branch>` after completing tasks, unless there is a specific, sound reason not to (e.g., purely investigatory tasks with no code changes, work in progress explicitly requested to be uncommitted, or failing tests). Always stage only task-relevant files and never touch unrelated working tree changes.
- **No root package.json**: Each package has independent `node_modules`
- **IPC**: All Electron apps use `contextBridge` in `preload.js` + `ipcRenderer.invoke()` / `ipcMain.handle()` (never `nodeIntegration: true`)
- **Config storage**: All persistent data in `~/.config/robos/`
- **Icons**: 48×48 SVG, Lucide style, `stroke="#00bcd4"`, `stroke-width="1.5"`, `stroke-linecap="round"`, `stroke-linejoin="round"`
- **Documentation Diagrams & Visuals**: When creating RobOS documentation diagrams, always generate and include Gemini 3.8 AI-generated images/illustrations alongside Mermaid syntax. Diagrams must be very professional, developer-friendly, clean, functional, and extremely easy to read (no chaotic AI "wow bling" or cluttered decorative fluff; focus on crisp, structured technical architecture, clear flow schematics, and legible labels).
- **Website (`site/`, published to rowbose.com)**: Every app, library, CLI and service in `packages/` has a tracked page in `site/_apps/<package>.md`, published at `/<package>/` with the current app/guide layout. Run `node scripts/sync-app-docs.js` after adding a package. A hand-written guide already at that URL stays canonical; the package reference uses `/<package>/reference/`. Set `category:` from `site/_data/app_categories.yml`. `docs/` holds generated references, screenshot sources and internal notes; `scripts/stage-site-data.sh` stages public references with the current layout. There is one site and no separate v1/docs tab or build. Use root app/component URLs in new links. Don't state totals of things that grow. The Commons page is `site/commons/index.html`. Its whitepaper lives in `site/future/` and is rebuilt with `scripts/build-future-whitepaper.sh` (see `site/README.md`).
- **Optional AI in every app**: AI features are opt-in additions, never requirements (exception: RobOS Party Game, whose AI host is the game; it still never blocks on a live agent call and falls back to stock material). An app must stay fully usable with no agent configured. Put AI behind an explicit action (a `<robos-ai-textarea>` with an adjacent `✦` button that starts disabled), let the user pick the agent with the shared `<robos-agent-selector>` (`packages/robos-lib/agent-selector.js`), send one-shot requests through `robos-lib/ai-agent` (which applies the Prompt Security Guard), and ground the prompt in the app's own data and KGraph slice rather than generic text. Never make a feature depend on the opt-in API mode. Audio Player's AI Playlists and Virtual DJ are the reference implementation.
- **Logging**: `pino` JSON logging
- **Walkthrough Archives**: All text-narrated demo recordings, WebVTT captions, and step-by-step markdown summaries are automatically archived to `~/.robos/development/walkthroughs/<slug>/` (with timestamped historical snapshots under `history/<timestamp>/`).

### Knowledge Graph (KGraph), Multi-Package Architecture, Multi-Repo Dependencies & Living Docs Sync
RobOS maintains a modular, packaged Dual-State SDLC Knowledge Graph. Rather than storing the universe in a single monolithic file, the Knowledge Graph is organized into namespaced, multi-file packages under `.robos/kgraphs/<package-id>/package.jsonld` indexed by `.robos/kgraph.yaml` (while maintaining backwards-compatible aggregated synchronization to `.robos/knowledge-graph.jsonld`). After editing a package file by hand, run `node packages/crpg-builder/scripts/sync-aggregate.js`; managed apps crash on startup if the aggregate and packages disagree, and `packages/robos-test/tests/kgraph-aggregate/unit.test.js` fails in CI.

**Standard RobOS Packages & Namespaces**:
- **`core-platform`** (`robos.core`): System architecture, C4 topology, microservices, relational and NoSQL databases (`robos:Database`, `robos:NoSQLDatabase`), search indices (`robos:SearchIndex`: Luxir, Solr, Elasticsearch, OpenSearch), Kafka message brokers (`robos:MessageBroker`), Model Context Protocol servers (`robos:MCPServer`), AI context sources (`robos:ContextSource`), polyglot and monorepo build systems (`robos:BuildSystem`: Bazel, Buck2, Maven, Gradle, Cargo, Go Modules, pnpm, CMake, and `robos:RemoteExecutionCluster`), and prompt optimization strategies (`robos:PromptStrategy` [Caveman], `robos:PromptOptimizer` [DSPy]).
- **`organization`** (`robos.org`): Team Topologies, human architects, AI agent personas (`robos:AgentPersona`), Git project organizations (`robos:GitProjectOrganization`), Task servers (`robos:TaskServer`), and enterprise directory sync.
- **`services`** (`robos.services`): Microservices, OpenAPI 3.1 contracts, Protobuf gRPC stubs (`robos:ProtobufContract`), GraphQL schemas (`robos:GraphQLContract`), and consumer-driven contract tests.
- **`applications`** (`robos.apps`): Client applications, frontend SPAs, desktop apps, mobile apps, PC/mobile games, and CLI tools.
- **`devops`** (`robos.devops`): Connected cloud providers, Kubernetes clusters (`robos:KubernetesCluster`), environments (`robos:Environment`), GitOps deployments (`robos:GitOpsDeployment`), CI/CD pipelines (`robos:CICDPipeline`), container registries, OAuth apps, DNS domains, and secure GPG pass credentials.
- **`learning`** (`robos.learning`): Interactive developer eLearning courses, labs, and architectural knowledge modules.
- **`documentation`** (`robos.docs`): Living documentation pages (`robos:DocumentationPage`), visual flow diagrams (`robos:FlowDiagram`) with dual Mermaid text and AI illustrations, Architecture Decision Records (`robos:ArchitectureDecisionRecord` / `robos:ADR`), interactive guided walkthroughs (`robos:InteractiveWalkthrough`), and verified code snippets (`robos:CodeSnippet`).
- **`testing`** (`robos.testing`): Behavior-Driven Development (BDD) Gherkin grammar (`robos:GherkinFeature`, `robos:GherkinBackground`, `robos:GherkinRule`, `robos:Scenario`, `robos:ScenarioOutline`, `robos:ExamplesTable`, `robos:StepDefinition`, `robos:DataTable`, `robos:DocString`), quality assurance test plans (`robos:TestPlan`), test suites (`robos:TestSuite`), execution records (`robos:TestExecutionRecord`), and 16+ major testing frameworks (`robos:TestingLibrary`).

**Upstream Schema Provenance & Agent Code Generation (`robos:refersFrom`)**:
All 98 W3C SHACL constraint shapes in RobOS are formally annotated with their upstream canonical schema basis (`robos:refersFrom` / `rdfs:isDefinedBy`), pointing to standards such as Schema.org, OASIS OSLC (Requirements Management, Quality Management, Change Management, Architecture Management), C4 Model, or Cucumber. When autonomous agents generate or extend KGraph schemas, they MUST base their output on this referred object and expand upon it with domain-specific SDLC properties.

**Source-Backed Graph Workspaces & Iterative Reviewed Imports (`ROBOS_GRAPH_ROOT`)**:
RobOS supports external, source-backed knowledge graph workspaces with two-phase reviewed import and refinement workflows:
- **ACID Graph Workspace & Crash Recovery** (`GraphWorkspace`): Managed via `packages/robos-graph/lib/graph-workspace.js`. Guarantees ACID multi-file writes across `.robos/kgraphs/<pkg>/package.jsonld` and `knowledge-graph.jsonld` with atomic hardlink locking (`write.lock`), write-ahead journal preflights (`pending-import.json`), and crash recovery (`kgraph recover`).
- **Two-Phase Review Cycle (`propose` → `apply`)**: Graph modifications (imports, agent brief refinements, migrations) generate hash-addressed proposals with 3-way conflict detection, property-level diffs, and validation gates before commit. Canonical graph files are never mutated directly without review.
- **Evidence-Backed Source Extractor** (`source-extractor.js`): Inspects local Git checkouts hermetically without executing code, importing modules, or running Git hooks. Attaches cryptographic `robos:evidence` (repository, relative path, line number, revision, and SHA-256) to all extracted nodes.
- **Built-in Source Declaration Shapes**: Includes 6 lightweight source declaration shapes (`SourceArtifact`, `CurriculumDefinition`, `AgentSkill`, `DataStore`, `BrokerDefinition`, `EnvironmentProfile`) representing source-level declarations before live runtime facts or deployment endpoints are known.
- **Source-Only Companion App Guard**: Desktop apps (`data-sources`, `kube-studio`, `remote-execution-studio`) honor `ROBOS_GRAPH_ROOT` in a source-only read mode, blocking unverified mutation probes and simulated endpoints.
- **Workspace CLI & MCP Tools**: Workspaces can be operated via CLI (`init`, `inspect`, `context`, `propose`, `apply`, `recover`) or the Model Context Protocol (`robos_sdlc_inspect`, `robos_sdlc_query`, `robos_sdlc_propose`, `robos_sdlc_apply`).

**Universal Knowledge Graph Data Backing (All RobOS Apps)**:
All operational data across the 30+ RobOS desktop applications is backed by the SDLC Knowledge Graph (`SDLCKnowledgeGraphStore`). Applications maintain local fast mirrors in `~/.config/robos/` while ensuring that all datastores (`db-manager`, `nosql-manager`, `data-sources`), AI components (`mcp-manager`, `agents-manager`, `context-manager`), cloud infrastructure (`kube-studio`), and issue tracking (`task-servers`) are registered as validated nodes conforming to W3C SHACL shapes with zero plaintext secrets (all credentials strictly link to UNIX `pass` GPG URNs via `robos:hasCredential`).


**Hierarchical Agent Context & Agent Rules Inheritance (`robos:GitProjectOrganization`)**:
RobOS eliminates duplicate skills, prompt instructions, and `.cursorrules` files across repositories by organizing agent context into 5 hierarchical levels: Global/Workstation (`robos.core`), Company/Enterprise (`robos:Company`), Git Project Organization (`robos:GitProjectOrganization`), Team/Squad (`robos:Team`), and Repository/Component (`robos:Microservice`, `robos:FrontEndApp`). Git forge organizations (e.g. `https://github.com/apache`) track forge metadata (`robos:orgName`, `robos:forgeType`, `robos:hasRepository`), living documentation context (`robos:documentation`), and organization-wide agent rules (`robos:agentRules`). All AI agents working on any member repository automatically inherit and obey these organization-wide rules and architectural guidelines via `store.getEffectiveAgentRulesForRepository()` and `store.getEffectiveDocumentationForRepository()`.

**Multi-Repo Knowledge Graph Dependencies & Git-Tag Versioning**:
RobOS supports multi-repo knowledge graph composition. In addition to the local workspace repository (`local`), developers can register external GitHub/Git repositories with semantic versioning tied to Git tags (e.g. `v1.2.0`). External KGraph repositories are cloned and cached into `~/.robos/cache/kgraphs/<repo-id>@<git-tag>/` with on-demand synchronization.

**DevOps Account Integrations & GPG Password Store (`pass`)**:
RobOS provides interactive onboarding wizards across 7 categories (Source Control, Cloud Infrastructure, CI/CD & GitOps, Package & Artifact Registries, Containers & Virtualization, OAuth & Identity, Domains & DNS Providers) covering 25+ providers (GitHub, GitLab, Bitbucket, AWS, GCP, Azure, OpenShift, Jenkins, Artifactory, Docker, Podman, Kubernetes, VMware, Okta, GoDaddy).
- **Zero Plaintext Credentials in KGraph**: Sensitive API tokens, private keys, and passwords are never written to the Knowledge Graph.
- **GPG Password Store Integration**: Secrets are encrypted and saved directly into the local UNIX password store (`pass`) at `~/.password-store/devops/<category>/<provider>/<account-slug>/<key>.gpg`.
- **First-Class Reference Nodes**: The KGraph stores first-class `robos:PassCredential` reference nodes declaring the `robos:passPath`, linked to `robos:DevOpsIntegration` nodes via `robos:hasCredential`.

**Zero-Data-Leak Prompt Security Guard & LLM Defense (`robos:PromptSecurityGuard`)**:
RobOS incorporates an open-source-standard prompt security guard (`urn:robos:security:prompt-security-guard`) directly within the `core-platform` package:
- **Rule Catalogs**: Integrates Gitleaks & TruffleHog secret detection patterns (AWS, GitHub PATs, private keys, database URIs with password masking, JWTs), Microsoft Presidio PII recognizers (Luhn-validated credit cards, US SSNs, phone numbers, personal emails, private IPs), and OWASP LLM01 prompt injection & system prompt override defenses.
- **Interception Points**: Intercepts input in real time across the `<robos-ai-textarea>` web component, `robos-lib/ai-agent` `ask()`, `robos-llm`, `ai-prompt`, and `agent-chat`.
- **Enforcement Modes**: Configurable via `robos-preferences` across `redact` (default, in-place masking), `block` (raises `PromptSecurityError`), `warn`, `audit-only`, and `off`.
- **Audit Logging & Entropy**: Logs all scan and redaction events to `~/.config/robos/prompt-security-audit.json`, calculating mathematical Shannon entropy to detect high-entropy credentials without vendor prefixes.

**Multi-App Archetypes**:
- **Microservices & Web APIs** (`robos:Microservice`): Backend services implementing OpenAPI 3.1 YAML, Protobuf gRPC, or GraphQL contracts.
- **Front End Applications** (`robos:FrontEndApp` / `schema:WebApplication`): Single-page and SSR web client applications (React, Vite, Next.js, Vue, Svelte) running in modern browsers.
- **Desktop Applications** (`robos:DesktopApp`): Workstation desktop programs (Electron, Qt, GTK, Tauri) running locally on developer or end-user machines.
- **PC Games** (`robos:PCGame` / `schema:VideoGame`): Interactive desktop video games (Unreal Engine 5, Unity 6, Godot, Bevy) targeting Windows, Linux, and macOS with DirectX 12 and Vulkan graphics.
- **Mobile Games** (`robos:MobileGame` / `schema:VideoGame` + `schema:MobileApplication`): Mobile video games (Unity, Unreal, Godot) targeting iOS and Android devices.
- **Console & CLI Tools** (`robos:ConsoleApp`): Command-line terminal utilities (Go Cobra, Rust Clap, Python Click, Node Commander) with subcommands and flag specifications.
- **Mobile Applications** (`robos:MobileApp`): iOS, Android, React Native, and Flutter mobile clients.
- **Data Pipelines & Workers** (`robos:DataPipeline`): Stream and batch processing jobs (Kafka Streams, Celery, Spark).
- **Libraries & SDKs** (`robos:Library`): Reusable client SDKs, common modules, and packages.

**Child Schema Elements & Entity Hierarchies**:
RobOS enforces granular W3C SHACL shape validation (79 shapes) across full parent-child architectural trees:
- **Work Items & Agile Tracking** (`robos.org`): `Feature` (`robos:inEpic`, `robos:inProject`), `UserStory` (`robos:inFeature`, `robos:inEpic`), `Task` (`robos:inStory`, `robos:inSprint`), `Subtask` (`robos:parentTask`), `Bug` (`robos:affectsService`, `robos:inSprint`), `Sprint` (`robos:inProject`), `Milestone` (`robos:inProject`).
- **Source Control Topology** (`robos.org`): `GitRepository` (`robos:inOrganization`), `GitBranch` (`robos:inRepository`), `PullRequest` (`robos:targetBranch`, `robos:resolvesIssue`), `GitCommit` (`robos:inRepository`), `GitTag` (`robos:inRepository`).
- **API & Data Contracts** (`robos.services`): `APIEndpoint` (`robos:endpointOf`), `DataModel` (`robos:definedInContract`).
- **Databases & Event Streams** (`robos.core`): `DatabaseSchema` (`robos:schemaOf`), `DatabaseTable` (`robos:tableOfSchema`), `DatabaseColumn` (`robos:columnOfTable`), `DatabaseIndex` (`robos:indexOfTable`), `NoSQLCollection` (`robos:collectionOfDatabase`), `MessageTopic` (`robos:topicOfBroker`), `ConsumerGroup` (`robos:subscribesTo`).
- **MCP & Cloud Infrastructure** (`robos.core`, `robos.devops`): `MCPTool`/`MCPResource`/`MCPPrompt` (`robos:toolOfServer`), `KubernetesNamespace` (`robos:namespaceOfCluster`), `KubernetesDeployment`/`KubernetesService`/`KubernetesIngress` (`robos:inNamespace`), `PipelineStage`/`PipelineJob`/`PipelineStep` (`robos:stageOfPipeline`).
- **eLearning, Docs & App Routing** (`robos.learning`, `robos.docs`, `robos.apps`): `LearningModule`/`LearningLesson`/`HandsOnLab`/`QuizAssessment`, `DocSection`/`ADROption`/`Scenario`/`ScenarioStep`, `WebRoute`/`CLICommand`/`CLIFlag`.
- **Graph Traversal APIs** (`SDLCKnowledgeGraphStore`): `store.getChildNodes(parentId)`, `store.getWorkItemsForProject(projectId)` (transitive closure across epics, features, stories, tasks, bugs, subtasks), `store.getTasksForSprint(sprintId)`, `store.getEndpointsForService(serviceId)`, and `store.getTablesForDatabase(dbId)`.

**Git Projects Auto-Synchronization**:
Every repository registered in RobOS Git Projects (`~/.config/robos/git-projects.json`) is automatically ingested into the Knowledge Graph upon addition and continuously updated on `git pull` on the `main` branch.

**Cardinal Rule for KGraph Updates & Documentation Sync**:
Whenever Knowledge Graph objects are updated (added, altered, or deleted), the AI must be prompted to discern any noticeable updates to system documentation and to update the documentation accordingly:
1. **Analyze Graph Deltas**: Inspect newly added or modified nodes (Microservices, Desktop Apps, Console Apps, Mobile Apps, Data Pipelines, Libraries, Contracts, Requirements, eLearning courses, Teams, Projects, DevOps Integrations).
2. **Discern Noticeable Documentation Impacts**: Check user-facing documentation (`docs/why-robos.md`, `README.md`, `docs/project-plan/`, API specs, and feature specs) for any necessary updates reflecting the changed architecture or capabilities.
3. **Synchronize Living Docs**: Automatically apply the corresponding documentation updates so that documentation and the Knowledge Graph remain in continuous lockstep.

### CSS Theme Variables
All apps share a consistent dark theme:
- `--bg-primary: #0d1117` — main background
- `--bg-card: #161b22` — card/panel background
- `--accent: #00bcd4` — primary accent (cyan)

## Web App Launch Kit (`nextjs-vercel-web` template)

Every new public web app (`robos:FrontEndApp`, Next.js, Vercel) starts from
`packages/app-wizard/templates/nextjs-vercel-web`, generated by `packages/app-wizard/lib/generate-app.js`
(App Wizard → Front End App, or `node -e "require('./packages/app-wizard/lib/generate-app').generateNewApp({...}, {robosRoot: '.'})"`).
It is the production launch kit distilled from getemgigs.com. Agents building or reviewing a web app MUST keep
these in place (or record a reason in the app's KGraph node):

1. **Data & auth** — Neon Postgres via `DATABASE_URL` (PGlite locally/tests, no setup), idempotent `src/lib/schema.js`,
   email + password with server-side hashed sessions, account deletion that cascades user data.
2. **Abuse controls** — Postgres-backed rate limits, honeypot + form timing, disposable-email block, password rules,
   same-origin (CSRF) checks, CSP/HSTS headers, audit log. reCAPTCHA v3 stays wired but disabled until keys are set.
3. **Search & AI-agent discoverability** — `src/app/robots.js` (search engines, AI search/agents such as OAI-SearchBot,
   ChatGPT-User, Claude-SearchBot, ClaudeBot, PerplexityBot, and link-preview bots allowed on public pages; private
   paths disallowed), `sitemap.js` with dynamic public URLs, `public/llms.txt`, canonical + Open Graph/Twitter metadata,
   generated OG image and PNG icons, web manifest, schema.org JSON-LD for every public entity (e.g. `MusicEvent`,
   `Product`), `noindex` on private pages. All site facts live in `src/lib/site.js`.
4. **Mobile-first UI** — design at 375px first, bottom tab bar when signed in, 16px inputs, safe-area insets.
5. **Proof of work** — Cucumber + Playwright scenarios in `tests/e2e`; each actor is a separate recorded phone
   (CDP screencast with wall-clock timestamps, fake camera for QR flows); `npm run evidence` renders the Cucumber
   splash intro, step HUD and multi-phone timeline; `scripts/make-hero-gif.sh` makes the landing hero GIF.
   Run the suite against production (`npm run e2e:live`) before calling a feature done.
6. **KGraph** — the app's `robos:FrontEndApp` node (applications package) records `robos:appTemplate`,
   `robos:productionUrl`, `robos:hostingPlatform`, `robos:databaseEngine`, `robos:authStrategy`,
   `robos:abuseControls`, `robos:captchaProvider`, `robos:crawlerPolicy`, `robos:sitemapUrl`, `robos:llmsTxtUrl`,
   `robos:structuredData` and `robos:e2eEvidence` (optional properties on `FrontEndAppShape`).

When a real app improves the kit (a new header, a better crawler rule, a new evidence feature), port it back into
the template, bump `TEMPLATE_VERSION` in `generate-app.js`, and keep `packages/robos-test/tests/app-wizard/generate-app.test.js` green.

## App Registration Checklist

When adding, renaming, or removing an app, update ALL of these locations. Use the `create-robos-app`, `remove-robos-app`, or `rename-robos-app` skills which handle this automatically:

1. `packages/<app-id>/` — the app directory
2. `packages/desktop-manager/main.js` — `APP_REGISTRY` and `APP_BINS`
3. `packages/robos-icons/builtin-apps.js` — `BUILTIN_APPS` array (alphabetical)
4. `packages/robos-icons/builtin-apps-browser.js` — `ROBOS_BUILTIN_APPS` array
5. `packages/icon-lib/builtin-apps.js` — must match #3 exactly
6. `packages/task-manager/main.js` — `KNOWN_APPS` map
7. `packages/desktop-shell/install.sh` — install block
8. `<app-id>.desktop` file
9. `AGENTS.md` App Suite table
10. **Modular KGraph Packages** (`.robos/kgraphs/` & `.robos/kgraph.yaml`) and `.robos/packages.yaml` — Register or update the application node in the dual-state SDLC knowledge graph and GitOps tree, and prompt documentation synchronization.

**Note:** Some checklist targets (desktop-manager, icon-lib, task-manager, desktop-shell) may not exist yet. Only update files that exist.

## Technical Gotchas

- **Electron in QEMU**: `--disable-dev-shm-usage` is critical or renderer windows go blank
- **Deploy permissions**: After `sudo cp -r` to `/usr/local/share/robos/`, always `sudo chmod -R a+rX` or Electron can't read the files
- **Deploy symlinks**: `scp -r` dereferences symlinks (e.g. `node_modules/.bin/electron`). Always `sudo rm -rf node_modules && sudo npm install` after deploy to regenerate correct symlinks
- **cloud-init**: `write_files` does NOT create parent dirs — always `mkdir -p` in `runcmd`; only runs once per `instance-id`
- **Monaco editors**: Call `ed.layout()` when tab becomes visible (initializing while hidden renders at 0×0)
- **Shell vars in JS**: Escape `$(...)` and `${VAR}` in template literals to avoid JS interpolation
- **Process management in VM**: `pkill`/`killall` unavailable — use `kill <PID>` with explicit PIDs
- **IntelliJ plugin path (Linux)**: `~/.local/share/JetBrains/IdeaIC<Version>/robos/`
- **Shared lib requires**: Wrap `/usr/local/share/robos/robos-lib/...` requires in try/catch — they're unavailable outside the VM

## Source Projects

This repo consolidates work from:
- [`robos-gnome`](https://github.com/nddipiazza/robos-gnome) — VM infrastructure, desktop shell, cloud-init provisioning
- [`roboto-os`](https://github.com/nddipiazza/roboto-os) — Electron desktop applications, shared libraries
