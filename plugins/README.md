# RobOS Plugin Marketplace & AI Agent Skills

Welcome to the **RobOS Plugin Marketplace**, the standardized AI plugin and skill repository for the RobOS ecosystem.

This marketplace packages all RobOS development lifecycle tools, virtual machine management commands, Electron scaffolding workflows, DOM snapshot visual inspection tools, and testing utilities into standardized AI agent skills compatible across **Claude Code**, **OpenAI Codex**, **Google Antigravity**, **GitHub Copilot**, and **Gemini CLI**.

---

## Quick Start: Single-Command Installation

To install or synchronize all RobOS skills to your project or user environment, run the installer:

```bash
# Sync all skills and commands for all agents in this repo
./plugins/install.sh

# Install globally to your user profile (~/.claude, ~/.agents, ~/.antigravity)
./plugins/install.sh --global

# Install for a specific AI agent platform
./plugins/install.sh --target claude
./plugins/install.sh --target codex
./plugins/install.sh --target antigravity
./plugins/install.sh --target copilot
./plugins/install.sh --target gemini
```

---

## Agent Platform Setup Guide

### 1. Claude Code

#### Option A: Marketplace Plugin (Recommended)
Add the RobOS plugin marketplace to your Claude Code configuration:

```bash
claude plugin marketplace add ./plugins
claude plugin install robos
```

Or copy/link globally:
```bash
./plugins/install.sh --target claude --global
```

#### Option B: Repository Slash Commands
Running `./plugins/install.sh --target claude` populates `.claude/commands/`, enabling all slash commands (e.g. `/create-robos-app`, `/start-vm`, `/app-snapshot`, `/test-container`) directly in your Claude Code CLI sessions.

---

### 2. OpenAI Codex / ChatGPT CLI

OpenAI Codex and compatible coding agents discover skills via the standard `.agents/skills/` directory and `AGENTS.md`.

To enable:
```bash
./plugins/install.sh --target codex
```

This installs all skills with standard `SKILL.md` manifests under `.agents/skills/<skill-name>/SKILL.md`.

---

### 3. Google Antigravity

Antigravity natively loads skills from `.antigravity/commands/` and `.agents/skills/`.

To enable:
```bash
./plugins/install.sh --target antigravity
```

You can now use commands like `/create-robos-app`, `/deploy-to-vm`, `/test-container`, and invoke skills by name.

---

### 4. GitHub Copilot

GitHub Copilot accesses instructions via `AGENTS.md` and repository skills located in `.github/skills/`.

To enable:
```bash
./plugins/install.sh --target copilot
```

---

### 5. Gemini CLI

Gemini CLI loads slash commands and instructions from `.gemini/commands/` and `AGENTS.md`.

To enable:
```bash
./plugins/install.sh --target gemini
```

---

## Marketplace & Plugin Architecture

```
plugins/
├── README.md                      # Marketplace documentation (this file)
├── install.sh                     # Multi-agent installer and sync script
├── marketplace.json               # Universal marketplace registry manifest
└── robos/                         # The core RobOS developer plugin
    ├── README.md                  # Plugin documentation
    ├── plugin.json                # Standardized plugin manifest
    ├── codex-plugin.json          # OpenAI Codex manifest
    ├── antigravity-plugin.json    # Google Antigravity manifest
    ├── copilot-plugin.json        # GitHub Copilot manifest
    ├── .claude-plugin/
    │   └── plugin.json            # Claude Code native manifest
    ├── commands/                  # Slash command definitions (23 commands)
    └── skills/                    # Universal Agent Skills (23 skills)
        ├── add-ai-text-area-to-app/SKILL.md
        ├── add-install-step/SKILL.md
        ├── app-snapshot/SKILL.md
        ├── build-vm/SKILL.md
        ├── create-feature-spec/SKILL.md
        ├── create-robos-app/SKILL.md
        ├── create-test/SKILL.md
        ├── deploy-to-vm/SKILL.md
        ├── e2e-driven-dev/SKILL.md
        ├── install-desktop-app/SKILL.md
        ├── install-source-shortcuts/SKILL.md
        ├── install-dev-deps/SKILL.md
        ├── manage-robos-skill/SKILL.md
        ├── read-error-logs/SKILL.md
        ├── record-demo/SKILL.md
        ├── remove-robos-app/SKILL.md
        ├── rename-robos-app/SKILL.md
        ├── report-issue/SKILL.md
        ├── restart-taskbar/SKILL.md
        ├── start-vm/SKILL.md
        ├── stop-vm/SKILL.md
        ├── test-container/SKILL.md
        ├── update-app-icon/SKILL.md
        ├── vm-ssh/SKILL.md
        └── vm-status/SKILL.md
```

---

## Complete Skills Catalog

| Skill Name | Command | Description |
|------------|---------|-------------|
| `view-task-plan` | `/view-task-plan` | Read/list plans by task or plan identity |
| `update-project-plan` | `/update-project-plan` | Export, edit, refresh or restore through reviewed proposals |
| `remove-project-plan` | `/remove-project-plan` | Remove saved plan only; preserve project and issues |
| `kgraphit-start` | `/kgraphit-start` | Start a new app from an empty folder, with a small example that builds |
| `kgraphit-change` | `/kgraphit-change` | Add or change a feature in a kgraphit repository: which clauses to touch, in what order, and how to prove it |
| `kgraphit-entity` | `/kgraphit-entity` | Describe data: entities, enums, lifecycles and starting rows |
| `kgraphit-operation` | `/kgraphit-operation` | Describe behavior: an interface function, its steps, its grants and its HTTP address |
| `kgraphit-screen` | `/kgraphit-screen` | Describe what people see: a screen, its data, buttons, forms and words |
| `kgraphit-spec` | `/kgraphit-spec` | Write a promise as a scenario with the fixed step vocabulary |
| `kgraphit-commons` | `/kgraphit-commons` | Find a tested tool in the Skill Commons, link it and call it |
| `kgraphit-tool` | `/kgraphit-tool` | Make a new tool for the Skill Commons and get it through the admission gate |
| `kgraphit-review` | `/kgraphit-review` | Review a change, or answer a review, building on what earlier reviewers were asked, checked and found |
| `hoaac` | `/hoaac` | Prove the human origins of an AI-assisted piece: runs the five skills below and puts every prompt inside the finished document |
| `hoaac-draft` | `/hoaac-draft` | Draft a document from a person’s own notes, answers and corrections |
| `hoaac-collect` | `/hoaac-collect` | Copy what a person typed in Codex and Claude Code sessions into a record, without private data |
| `hoaac-trace` | `/hoaac-trace` | Tie each prompt to its section, the commit it led to and the text before and after |
| `hoaac-review` | `/hoaac-review` | Record where each section started and which ones a person has checked |
| `hoaac-publish` | `/hoaac-publish` | Put labels, notes, prompts and a “Prove human origins” button inside the finished HTML document |
| **`add-ai-text-area-to-app`** | `/add-ai-text-area-to-app` | Embed `<robos-ai-textarea>` with streaming and `@mention` typeahead |
| **`add-install-step`** | `/add-install-step` | Add a step to cloud-init provisioning and ASCII splash screen |
| **`app-snapshot`** | `/app-snapshot` | Capture DOM text/JSON/screenshot snapshots from running apps |
| **`build-vm`** | `/build-vm` | Build QEMU VM disk image and cloud-init ISO |
| **`create-feature-spec`** | `/create-feature-spec` | Convert raw ideas into structured specifications in `docs/ideas/specs/` |
| **`create-robos-app`** | `/create-robos-app` | Scaffold a new Electron app with full registry and icon setup |
| **`create-test`** | `/create-test` | Generate unit/E2E tests using `robos-test` framework |
| **`deploy-to-vm`** | `/deploy-to-vm` | Deploy packages and apps to the running RobOS VM |
| **`e2e-driven-dev`** | `/e2e-driven-dev`, `/do-e2e-driven-dev` | Perform task development driven by narrated E2E tests and video generation |
| **`import-company-kgraph`** | `/import-company-kgraph` | Import tracked local sources with provenance into an explicit workspace; review and refine revisions iteratively |
| **`ide-java`** | `/ide-java` | Automate Java in IntelliJ IDEA via port 63343 IPC & MCP: secret run configs, breakpoints, thread inspection, ephemeral workspaces |
| **`install-desktop-app`** | `/install-desktop-app` | Install .desktop entries, icons, desktop shortcuts, and GNOME Shell favorites |
| **`install-source-shortcuts`** | `/install-source-shortcuts` | Run apps from a git clone; add "RobOS <App> (From Source)" (dependencies installed on first launch) Start menu / app grid / Applications entries and desktop icons with correct taskbar, dock and window icons on Windows, Linux and macOS |
| **`install-dev-deps`** | `/install-dev-deps` | Audit and install host dev dependencies (QEMU, Electron, Java, Node) |
| **`manage-robos-skill`** | `/manage-robos-skill` | Add, update, or remove a RobOS skill in the marketplace |
| **`manage-agent-personas`** | `/manage-agent-personas` | Add, customize, and configure Developer Agent Personas, execution modes (Xvfb ephemeral GUI vs desktop session), and token-saving IDE refactoring suites |
| **`read-error-logs`** | `/read-error-logs` | Inspect centralized RobOS error stream and system crashes |
| **`record-demo`** | `/record-demo` | Capture narrated video walkthrough with neural TTS (Piper) and WebVTT |
| **`remove-robos-app`** | `/remove-robos-app` | Safely remove an Electron app and deregister across manifests |
| **`rename-robos-app`** | `/rename-robos-app` | Rename an Electron app with all manifest/icon/desktop file updates |
| **`report-issue`** | `/report-issue` | Convert raw bug reports into structured issue specs in `docs/issues/` |
| **`restart-taskbar`** | `/restart-taskbar` | Restart `robos-desktop` taskbar dock and `desktop-manager` service |
| **`start-vm`** | `/start-vm` | Start QEMU virtual machine with GTK, VNC, SPICE, or headless mode |
| **`stop-vm`** | `/stop-vm` | Gracefully shut down or terminate the RobOS virtual machine |
| **`sync-kgraph-docs`** | `/sync-kgraph-docs` | Inspect RobOS Knowledge Graph object updates, discern documentation impacts, and synchronize living docs |
| **`test-container`** | `/test-container` | Run headless containerized E2E tests in Docker + Xvfb |
| **`update-app-icon`** | `/update-app-icon` | Replace 48x48 Lucide SVG icon and sync to icon registries |
| **`vm-ssh`** | `/vm-ssh` | Execute shell commands on the RobOS VM via SSH (port 2224) |
| **`vm-status`** | `/vm-status` | Check VM running state, SSH connectivity, memory, and disk usage |
| **`send-email-thunderbird`** | `/send-email-thunderbird` | Send email through Mozilla Thunderbird with the user's Gmail account via the RobOS Thunderbird Bridge add-on (MailExtension compose API over native messaging) |
| **`vpn-sandbox`** | `/vpn-sandbox` | Configure OpenVPN accounts/servers, launch apps inside isolated `ip netns` namespaces, and run the 5-step live E2E kill-switch proof |
| **`publish-blog-post`** | `/publish-blog-post` | Write and publish a new Engineering Blog post as its own page in `site/_blog/` with E2E screenshots and commit references |
| **`robos-blog`** | `/robos-blog`, `/blog` | Write and publish a new Engineering Blog post as its own page in `site/_blog/` with E2E screenshots, reproducible CLI commands, and commit references |
| **`jrpg-parse-assets`** | `/jrpg-parse-assets` | Parse folders of classic JRPG resources a person collected into a kgraph with the JRPG schema, and report what is missing. |
| **`jrpg-generate-art`** | `/jrpg-generate-art` | Generate maps, dungeons, battle backdrops, character sprites and menu screens for a parsed JRPG with a Gemini image model. |
| **`media-watch-status`** | `/media-watch-status` | Where did we leave off? Show / season / episode watch status across all your computers (synced through the RobOS backup vault on Google Drive), movie status, continue watching, history, mark watched, play next episode. MCP server: `node packages/movie-player/bin/media-mcp.js` |
| **`movie-watchlist`** | `/movie-watchlist` | Manage your RobOS Movie Player Watchlist & episode cursor via CLI, MCP, or RobOS Voice Assistant: add/remove shows & movies, mark all episodes as new/unwatched, or say *"my/our current episode of {show} is {ep}"* to mark prior episodes watched and `{ep}+` unwatched (`./packages/robos-cli/robos-movie-watchlist`) |
| **`fix-media-metadata`** | `/fix-media-metadata` | Inspect, extract, enrich, and write media metadata and cover art across all known formats using open-source tools (`music-metadata`, `ffmpeg`/`ffprobe`, MusicBrainz CC0, Cover Art Archive, LRCLIB) |
| **`shopping-lists`** | `/shopping-lists` | Manage Household Shopping Lists (Grocery, Target, Costco) via CLI, natural-language text commands, Smart Multi-Store paste syntax (`@grocery`, `@target`, `@costco`), printable checklists, and two-way Google Docs / Google Drive sync (`node packages/shopping-lists/bin/shopping-lists.js`) |
| **`install-daw-instruments`** | `/install-daw-instruments` | Download and manage open-source drum kits (`gm-rock-kit`, `virtuosity-cc0`, `tr-808-kit`, `sfzinstruments/*`) and Linux LV2/VST studio plugins for RobOS DAW Studio into `~/.local/share/robos/daw-studio/instruments/` without committing audio samples to Git (`node packages/daw-studio/bin/daw-instruments.js`) |
| **`robos-users`** | `/robos-users` | Manage RobOS Users (`~/.config/robos/people/`), active user identity (`whoami` / `switch`), rich user profile & fact queries (email, birthday, role, hobbies, music rules, RPG/BG3 characters, gamer tag), Voice Assistant commands, and RobOS Services sync (`./packages/robos-cli/robos-users`) |
| **`robos-groups`** | `/robos-groups` | Manage RobOS Groups (`~/.config/robos/groups/`), household/family/kids/team memberships, group email rosters, atomic two-way user-group sync, Voice Assistant commands, and RobOS Services sync (`./packages/robos-cli/robos-groups`) |
| **`ipad-developer-mode`** | `/ipad-developer-mode` | Set up Ubuntu/Debian Linux for iPadOS USB development (`usbmuxd`, `libimobiledevice`, `pymobiledevice3`, `xtool`, `Swift 6`), pair an iPad over USB, unhide the hidden iPadOS **Developer Mode** switch (`amfi reveal-developer-mode`), verify `DevMode: ON`, and configure `xtool` + `Xcode.xip` Darwin iOS SDK (`./scripts/setup-ipad-dev.sh`, `./packages/robos-cli/robos-ipad`) |
| **`ipad-sideload-app`** | `/ipad-sideload-app` | Cross-compile, sign, and sideload native Swift 6 / SwiftUI RobOS apps (`RobOSiPadHub`, `RobOSSmartHome`, `RobOSMediaReader`) or `SideStore.ipa` directly from Linux to a Developer Mode iPad over USB (`xtool`), manage Free Apple ID 3-slot / 7-day leases, and serve zero-expiry `.mobileconfig` Home Screen WebClips on `:19238` (`packages/robos-ipad`, `packages/robos-lib/ipad-engine.js`) |

---

## Managing Skills with `manage-robos-skill`

Use the `manage-robos-skill` skill or slash command to maintain the marketplace:

### Adding a New Skill
```bash
/manage-robos-skill add <skill-name> "<description>"
```
This automatically scaffolds `plugins/robos/skills/<skill-name>/SKILL.md`, creates `plugins/robos/commands/<skill-name>.md`, registers it in `plugin.json`, and synchronizes across all agent directories.

### Updating a Skill
```bash
/manage-robos-skill update <skill-name>
```

### Removing a Skill
```bash
/manage-robos-skill remove <skill-name>
```
# Linked project planning

`plan-before-implement` creates standard project plans with GitHub feature/task
links and reviewed graph persistence. See
[`PROJECT-PLANS.md`](../packages/task-planner/PROJECT-PLANS.md) for the input format,
Task Planner workflow, KGraph Project Plan tab, and read-only task lookup.
