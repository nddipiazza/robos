---
name: ipad-developer-mode
description: Set up a Linux (Ubuntu/Debian) host for iPadOS development, pair a USB-connected iPad via usbmuxd and libimobiledevice, unhide the hidden iPadOS Developer Mode toggle via pymobiledevice3 AMFI, verify DevMode status, and configure xtool + Swift 6 + Xcode.xip Darwin iOS SDK.
---

# iPadOS Developer Mode & Linux USB Host Setup

Configure an Ubuntu/Debian Linux machine to communicate with a physical iPad over USB, unhide and verify **iPadOS Developer Mode** (which Apple hides by default on consumer iPads), and complete one-time `xtool` + Swift 6 + Darwin iOS SDK (`Xcode.xip`) setup — with no Mac required.

## Input

`$ARGUMENTS` — Optional subcommand (`doctor`, `setup-host`, `pair`, `reveal-dev-mode`, `xtool-setup`):
- `doctor` *(default)* — Inspect all Linux host prerequisites, USB pairing, and live iPad `Developer Mode` ON/OFF status
- `setup-host` — Install `usbmuxd`, `libimobiledevice-utils`, `ideviceinstaller`, `pymobiledevice3`, `xtool`, `Swift 6`, and cache `SideStore.ipa`
- `pair [udid]` — Pair with a USB-connected iPad ("Trust This Computer")
- `reveal-dev-mode [udid]` — Unhide the hidden `Developer Mode` row inside iPad **Settings → Privacy & Security**
- `xtool-setup` — Guide interactive Free/Paid Apple ID sign-in and `Xcode.xip` Darwin SDK import

## How It Works & Critical Linux / iPadOS Gotchas

1. **Linux USB Lockdown Layer (`usbmuxd` + `libimobiledevice-utils`)**:
   - When an iPad is plugged into USB (`lsusb` shows `05ac:12ab Apple, Inc. iPad`), `systemd` socket-activates `usbmuxd`.
   - Before pairing, `/var/lib/lockdown/<UDID>.plist` does not exist yet. Run `ideviceinfo -s -u <UDID>` (`-s` simple mode works before pairing) to read basic device facts, and `idevicepair -u <UDID> pair` while the iPad screen is unlocked so the user can tap **Trust** and enter their passcode.
   - On `ideviceinstaller 1.2+` (Ubuntu 26.04+), use subcommands (`ideviceinstaller -u <UDID> list`), **not** the legacy `-l` flag.

2. **Why "Developer Mode" Is Missing on the iPad (AMFI Reveal Gotcha)**:
   - Starting in iPadOS 16 through iPadOS 26+, Apple **hides** the `Developer Mode` switch in **Settings → Privacy & Security** on consumer devices until either Xcode pairs, a first dev-signed `.ipa` is installed, or Apple's `com.apple.amfi.lockdown` service is instructed to reveal it.
   - From Linux, `pymobiledevice3` (installed in `~/.local/share/robos/ipad/venv` and symlinked to `/usr/local/bin/pymobiledevice3` so Ubuntu PEP 668 system Python is untouched) reveals and queries it directly:
     ```bash
     # Check live status (returns true or false)
     pymobiledevice3 amfi developer-mode-status --udid <UDID>

     # Force iPadOS to unhide Settings -> Privacy & Security -> Developer Mode
     pymobiledevice3 amfi reveal-developer-mode --udid <UDID>
     ```
   - **Settings UI Cache Gotcha**: If the iPad **Settings** app was already open on *Privacy & Security* when `reveal-developer-mode` ran, iPadOS keeps rendering the old cached table! Always instruct the user to **swipe Settings closed in the iPad App Switcher**, reopen **Settings → Privacy & Security**, and scroll to the very bottom under **Security** (near *Lockdown Mode*).
   - If the iPad has a passcode set, `enable-developer-mode` cannot bypass physical confirmation: the user must toggle **Developer Mode → ON**, tap **Restart**, unlock after reboot, and tap **Turn On** in the system prompt.

3. **Ubuntu 24.04 / 26.04 `xtool` AppImage & `swiftly` Toolchain Gotchas**:
   - Ubuntu 24.04/26.04 restricts unprivileged user namespaces / `libfuse2` for raw AppImages. Always extract `xtool-x86_64.AppImage` (`--appimage-extract`) into `/opt/xtool` (`chmod -R a+rX /opt/xtool`) and symlink `/usr/local/bin/xtool -> /opt/xtool/AppRun` (handled automatically by `scripts/setup-ipad-dev.sh`).
   - Always pass `--no-wait` when probing `xtool devices --no-wait` in scripts or tests; without `--no-wait`, `xtool devices` blocks indefinitely when no iPad is plugged in.
   - When installing Swift 6 via `swiftly`, run `swiftly init --assume-yes --quiet-shell-followup` inside a **temporary directory** (`cd "$(mktemp -d)"`), NOT inside the git repository (otherwise `swiftly` writes an untracked `.swift-version` file in `cwd`), and run `~/.local/share/swiftly/bin/swiftly link --assume-yes` so `~/.local/share/swiftly/bin/swift` symlinks are activated.
   - Desktop Electron apps launched from GNOME `.desktop` files do not source `~/.bashrc`; `packages/robos-lib/ipad-engine.js` prepends `~/.local/share/robos/ipad/venv/bin` and `~/.local/share/swiftly/bin` to `PATH` automatically.

## Procedure

1. **Install / Verify Linux Host Dependencies**:
   ```bash
   ./scripts/setup-ipad-dev.sh --with-sidestore
   ./packages/robos-cli/robos-ipad doctor
   ```

2. **Pair USB iPad & Unhide Developer Mode**:
   ```bash
   # Pair ("Trust This Computer" on unlocked iPad)
   ./packages/robos-cli/robos-ipad pair

   # Unhide Settings -> Privacy & Security -> Developer Mode
   ./packages/robos-cli/robos-ipad reveal-dev-mode
   ```
   Have the user force-close **Settings**, reopen **Settings → Privacy & Security → Developer Mode → ON**, reboot, tap **Turn On**, then confirm `DevMode: ON` via:
   ```bash
   ./packages/robos-cli/robos-ipad doctor
   ```

3. **Complete One-Time Apple ID Auth & Darwin iOS SDK (`Xcode.xip`) Setup**:
   - Have the user download **`Xcode.xip`** from `https://developer.apple.com/download/all/?q=Xcode` in their browser using a Free or Paid Apple ID.
   - Run interactive `xtool` setup in a real terminal (requires Apple 2FA prompt):
     ```bash
     xtool setup
     # [1] Password -> works with any Free Apple ID (or [0] API Key for Paid Developer Program)
     # Path to Xcode.xip -> e.g. ~/Downloads/Xcode_27.1.xip
     ```
   - *(Shortcut for pre-built `.ipa`s like `SideStore.ipa` before `Xcode.xip` finishes downloading)*: Run `xtool auth login` alone — signing and installing existing `.ipa` files via `xtool install` does not require the Darwin Swift compiler SDK.

## Validation

- `./packages/robos-cli/robos-ipad doctor` reports `✔` for `usbmuxd`, `libimobiledevice`, `ideviceinstaller`, `pymobiledevice3`, `xtool`, and `Swift 6`, and lists the iPad as `[USB CONNECTED & PAIRED | DevMode: ON]`.
- Once `xtool setup` is run, `xtool auth status` and `xtool sdk status` both report active/installed.
