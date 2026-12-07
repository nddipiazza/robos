# RobOS App Manager distribution

Windows NSIS, Ubuntu `.deb`, Linux AppImage and macOS DMG package the same `packages/app-manager` application. The base download contains the manager and one Electron runtime. Apps, their libraries and game assets are separate downloads. The build enforces a 150 MiB base artifact budget.

## Set up a new computer from a Rowbose server

App Manager opens after the desktop installer. Choose **Use a Rowbose server**, enter the HTTPS setup address from your administrator, and choose **Sign in with Google**. The system browser returns to App Manager after the server checks the verified Google email against its list of trusted users. Review the profile, then choose **Install and configure**.

The profile can select apps from the release catalog, set shared preferences, and register a media server for Audio Player, Movie Player, and eReader. A web app link opens in your browser and uses the app’s own login. For a broader collection of shared settings, publish a Config Sync share and add its Drive folder link to the profile. On the new computer, use **Copy share link**, then open **RobOS Preferences → Config Sync & Sharing → Shared with me** to join it using your own Drive access.

### Configure the setup server

On a Linux RobOS server with Node.js 20 or later, OpenSSL and user systemd, install the client setup service as the RobOS hosting account.

```sh
bash packages/app-manager/server/install.sh 192.168.1.25
```

Edit `~/.config/robos/client-setup/profile.json` to set the profile name, catalog app IDs, shared settings, and optional services. Increment its revision when it changes. Supported settings include the desktop theme, toast notifications, notification sounds, and the initial Do Not Disturb preference. For example, the profile can include:

```json
{
  "schema": 1,
  "name": "Home",
  "revision": 1,
  "apps": ["robos-preferences", "audio-player", "movie-player", "ereader"],
  "settings": { "theme": "dark" },
  "services": [
    { "type": "media", "name": "Home library", "url": "http://192.168.1.25:19234" },
    { "type": "web", "name": "Shopping Lists", "url": "https://shopping.example.com/" },
    { "type": "config-share", "name": "Household settings", "url": "https://drive.google.com/drive/folders/FOLDER_ID" }
  ]
}
```

Media clients must be able to reach the media endpoint, for example over the home LAN or a private network. The profile accepts HTTPS media origins and private IPv4 HTTP media origins. Use HTTPS for browser links and provide stable URLs without embedded credentials.

To enable Google onboarding:

1. In Google Auth Platform, create a **Web application** OAuth client and register the exact callback URI, for example `https://setup.example.com/v1/google/callback`. The setup server requests `openid email`.
2. Create `~/.config/robos/client-setup/google.json` as a private file with the setup `origin`, `clientId` and `clientSecret`. For example, use `"origin": "https://setup.example.com"`. Give people the origin only.
3. Create `~/.config/robos/client-setup/trusted-emails.json` as a JSON array such as `["person@gmail.com"]`. Use exact Gmail or Google Workspace account addresses.
4. Restart with `systemctl --user restart robos-client-setup.service`. Publish the setup hostname through a named Cloudflare Tunnel pointing to `http://127.0.0.1:19409`. Keep the HTTP Host Header override empty. The public listener is bound to loopback and the tunnel connector must run on this host. Publish only the setup hostname.

**Check for updates** retrieves the current server profile. Remove an email from the trusted list to end that account’s setup access, or use `devices` and `revoke DEVICE_ID` to revoke one computer. App Manager keeps its per-device credential in the OS credential store. Service access follows each app’s own permissions.

### Pair an older LAN-only server

Without `google.json`, the service accepts one-time pairing codes on TCP 19406 at the configured LAN address. Each code expires after 15 minutes and includes the server certificate fingerprint. Share it with the installer operator privately.

```sh
setup="$HOME/.local/share/robos/client-setup"
"$setup/node" "$setup/server/setup-server.cjs" invite
```

In **Server setup**, open **Local server with a pairing code**, enter the address and code, then review and apply the profile. **Forget server on this PC** clears the saved pairing. Installed apps and applied settings remain on the computer.

```sh
cd packages/app-manager
npm install
cd ../..
node --test packages/app-manager/test/*.test.cjs
node scripts/app-manager/build.cjs
node scripts/app-manager/publish-catalog.cjs
```

Run builds on the target platform so native npm dependencies match the platform and CPU. `build.cjs --linux` requests the `.deb` and AppImage explicitly. `.github/workflows/app-manager.yml` builds the Windows EXE, Ubuntu `.deb`, Linux AppImage, and separate Intel and Apple Silicon macOS DMGs, together with independent app archives and catalogs for each OS/CPU. It replaces the automatic monolithic Windows EXE release workflow. The old PowerShell suite setup and scripts/windows build scripts remain development/legacy tools.

Stable publication requires the core unit suite, Windows app-suite regression workflow and every platform build to pass. The publishing job combines the platform artifacts, verifies every archive against its catalog, and writes SHA256SUMS and a source-pinned release manifest. A matching version tag publishes after these gates pass. A `codex/release-*` branch runs the same gates, then uploads everything as invisible drafts with `--draft-only`, so a release can be inspected on GitHub before it goes public. **Resume verified app release**, given that run's ID and with **publish** turned on, then publishes the verified drafts without rebuilding. With **publish** off, it only verifies them. Merge the version bump to `main` straight after, because the site's links follow `VERSION`. Optional appliance/VM images have a separate manual workflow, `appliance-release.yml`.

Release uploads run serially, pause between writes, honor GitHub rate-limit backoff, and reuse assets only when their size and SHA-256 digest match. Package releases are marked as prereleases so they never become Latest. A draft becomes public only after every release's complete remote asset set verifies, with the main release going public last. Existing tags and releases cannot be repointed to another source revision.

If publication is interrupted after all build/test gates pass, run **Resume verified app release** in GitHub Actions with the original Modular RobOS apps run ID. Recovery checks every original gate, checks out that exact tested source, verifies its saved artifacts again, and uploads only missing files. It does not rebuild binaries or bypass a failed regression check.

`publish-catalog.cjs --apps notifications,point-of-sale` builds a limited catalog for distribution debugging. The default builds the catalog from the desktop app declarations, with explicit shared-library dependencies and per-game data archives. App dependency installation occurs on the build worker. End users do not need npm or Git to install apps. Features which invoke external tools still require those tools through Software Center or the operating system.

The version in `VERSION` and `packages/app-manager/package.json` must match. Catalogs and archives are pinned to their own release for that version, OS and CPU, such as `apps-v0.0.10-linux-x64`. GitHub release assets cannot hold folders, so these releases act as folders and keep the main `v0.0.10` release down to the installers, setup scripts and checksums. Its description links each installer directly. Each archive records its SHA-256, compressed and unpacked sizes and dependency IDs. Publishing replaces hard links with regular files and applies the installer's own archive validation, so an archive the manager would refuse cannot be released. Publish each catalog together with all its archives. Release URLs are restricted to this repository, so a remote catalog cannot redirect installation to an arbitrary publisher. The first installation needs access to GitHub Releases. A saved catalog and installed apps remain available offline.

The component manager downloads and verifies each archive, rejects links and traversal entries, extracts into staging, checks free space, and replaces directories using a recovery journal. Shortcuts and installed state participate in recovery. Cancellation happens between components or before committing the current download. Completed components are retained and reusable after cancellation. Shared components are reclaimed after the final dependent app is removed.

Selection supports one app, multiple apps across groups, or the complete library. Bulk uninstall validates the entire selection before deletion, removes dependents before their prerequisites, retains components required by remaining apps, and uses one confirmation for the batch. Cancellation is handled between component removals, with completed changes saved. **Uninstall all apps** keeps the manager, saved catalog and personal settings; **Uninstall RobOS** removes the manager and all managed apps together. Installed apps can be selected and removed without a catalog or network connection.

Windows payloads live in `%LOCALAPPDATA%\RobOS\app-manager`; shortcuts live in the current user's `RobOS Apps` Start menu folder. NSIS removes both on uninstall, preserving them on upgrades. Linux uses `~/.local/share/robos/app-manager` and `~/.local/share/applications/robos-managed-*.desktop`. The manager's uninstall action removes these owned paths, retaining personal app settings.

The `.deb` is the Ubuntu install. It places the manager in `/opt/RobOS`, its menu entry and sized icons under `/usr/share`, and an AppArmor profile that allows Chromium's sandbox on Ubuntu 24.04 and later. It needs no FUSE. Dock and app-grid state belongs to each user, so the manager applies it on first launch: it pins `robos-app-manager.desktop` once, recording `~/.local/share/robos/dock-pinned` so a later unpin is respected, and places each app it installs in a **RobOS Apps** app-grid folder, listed by app ID because GNOME refreshes category folders from a stale list of new apps. Later launches rewrite entries without touching the folder, so an app the user moves out stays out. These `gsettings` updates never block installation, and they are skipped outside GNOME. **Uninstall RobOS** removes all of this, then uses `pkexec apt-get remove` for the package. If the package is removed with `apt` instead, `TryExec` hides the per-user entries.

Each managed window must match its entry for GNOME to show the right dock icon. `app-host.cjs` therefore fixes the app name as `robos-<id>` before the app's `main.js` runs, which sets the window's class to the entry's `StartupWMClass`, and it ignores any name the app sets later.

The AppImage is the alternative for other Linux desktops. Ubuntu does not ship the FUSE 2 library it needs, so it does not start on a stock Ubuntu without `libfuse2t64`. It copies itself to `~/.local/share/robos/RobOS.AppImage` and writes its own entry. Deleting an AppImage directly cannot invoke an uninstall hook.

macOS payloads live in `~/Library/Application Support/RobOS/app-manager`. Individual launchers are small `.app` bundles in `~/Applications/RobOS Apps`, sharing the manager's Electron runtime. Running the manager from a mounted DMG copies it to `~/Applications/RobOS.app` so these launchers continue to work after ejecting the DMG. The manager's uninstall action removes the managed apps and moves its own application bundle to Trash. Personal settings remain under `~/.config/robos`.

Knowledge Graph Explorer is an app component (`knowledge-graph-explorer`) with source in `packages/robos-graph`. The graph library remains a separate shared component (`robos-graph`), so an app needing graph APIs does not install the Explorer UI.

The packaged smoke test, run on Windows and macOS, exercises the real downloader, extraction, renderer, app launcher and Start menu integration against local fixture downloads. On macOS it also proves the manager copies itself out of the disk image and that app launchers use that copy:

```sh
node scripts/app-manager/smoke.cjs
```

It uses an isolated profile and verifies one app, multiple apps, the complete library, and full RobOS removal, including one confirmation per batch and native shortcut cleanup. Screenshots and a result record are saved to `run/app-manager-smoke/`.

`test-ubuntu-install.sh` proves the Ubuntu result end to end. It installs the built `.deb` in a clean Ubuntu container (`ROBOS_UBUNTU_VERSION`, default 26.04), starts a real headless GNOME Shell with the Ubuntu dock, and drives `smoke-gnome.cjs`. That asks the Shell itself whether App Manager is pinned, whether each app is in the app grid and search with its own icon, whether each running window belongs to its dock entry, and whether uninstalling removes everything. Screenshots are saved to `run/app-manager-gnome-smoke/`. Nothing touches the desktop running the test. It needs Docker and app payloads built with `publish-catalog.cjs`.

`audit-apps.cjs` is the release gate for the real apps on Windows, macOS and Linux. It installs every catalog app for the platform through the real manager into an isolated home and starts each one from its managed location, failing if its window has no content, has page errors or misses local resources. On Linux it also validates each desktop entry and icon, and checks the window class. Reports and screenshots are saved to `run/app-audit/`.

```sh
xvfb-run -a -s "-screen 0 1440x900x24" node scripts/app-manager/audit-apps.cjs
```

The graph node is `urn:robos:desktop-app:app-manager`, applied with `kgraph propose` and `kgraph apply` from `.robos/proposals/app-manager.registration.json` after `.robos/proposals/repair-validation-errors.refinement.json` cleared the repository graph's existing validation errors. The package registry, icon registry, diagnostics and app documentation register App Manager independently.
