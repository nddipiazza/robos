---
title: "RobOS iPad Studio"
package: robos-ipad
category: "core-desktop"
landing: /ipad/
icon: robos-ipad.svg
summary: "Pair USB-connected iPads on Linux, build & sideload native Swift 6 Developer Mode iPadOS apps via xtool + Free Apple ID, auto-refresh with SideStore, and serve zero-expiry WebClips (:19238)."
description: "First-class iPadOS Developer Mode integration for RobOS on Linux: USB pairing via usbmuxd and libimobiledevice, Swift 6 + Darwin iOS SDK + xtool Apple ID code signing, Free Apple ID 3-slot & 7-day lease management, SideStore bootstrap, native SwiftUI iPad Hub, and zero-expiry .mobileconfig Home Screen WebClips."
related:
  - /ipad/
  - /robos-tv/
  - /media-server/
  - /ereader/
  - /smart-home/
permalink: /robos-ipad/
redirect_from:
  - /apps/robos-ipad/
---

**RobOS iPad Studio** (`packages/robos-ipad`) lets you build, sign, and sideload native Swift 6 / SwiftUI RobOS apps directly onto a physical iPad in **Developer Mode** from Ubuntu Linux — no Mac required.

![RobOS iPad Developer Mode Architecture]({{ '/assets/images/ipad/robos-ipad-architecture.png' | relative_url }})

## Key Capabilities

1. **Direct Linux USB Discovery & Pairing (`usbmuxd` + `libimobiledevice`)**:
   - Automatically detects USB-connected iPads (`idevice_id`, `ideviceinfo`, `idevicepair`), validates Trust status, and inspects installed RobOS and SideStore bundles (`ideviceinstaller`).
2. **Native Swift 6 Cross-Compilation & Apple ID Signing (`xtool`)**:
   - Generates ready-to-compile `xtool` SwiftPM projects (`Package.swift`, `xtool.yml`, `Info.plist`, opaque 24-bit RGB `AppIcon.png`, and SwiftUI + WebKit + `Network.framework` sources):
     - **`RobOSiPadHub` (`com.robos.ipad.hub`)** — Recommended for **Free Apple IDs** (uses **1 of 3 slots**): native SwiftUI `NavigationSplitView` app uniting **RobOS Media** (`:19234`), **RobOS eReader** (`:19236`), **offline LAN Wi-Fi Smart Home** (Philips WiZ UDP `:38899` & WLED HTTP `:80`), **Shopping Lists** (`:19225`), **Dashboards** (`:19210`), **Calendar** (`:19226`), and **Game Theater** (`:19228`).
     - **`RobOSSmartHome` (`com.robos.ipad.smarthome`)** — Standalone native SwiftUI local Wi-Fi bulb and scene controller.
     - **`RobOSMediaReader` (`com.robos.ipad.media`)** — Dedicated warm-theater cinema & 2-page book spread client.
3. **Free Apple ID 3-Slot & 7-Day Refresh Management (`SideStore` + WebClips)**:
   - Tracks active Free Apple ID sideload slots (`0/3`) and 7-day provisioning expiry countdowns.
   - 1-click **`SideStore.ipa`** sideloading for on-device Wi-Fi auto-refresh.
   - Built-in **Companion LAN Server (`:19238`)** and **`.mobileconfig` WebClip exporter** for full-screen Home Screen icons with **zero 7-day expiry** and **zero slot usage**.

## Run It

```bash
# One-time host setup (Ubuntu / Debian)
./scripts/setup-ipad-dev.sh --with-sidestore

# Check connected iPad & toolchain status
./packages/robos-cli/robos-ipad doctor

# Launch RobOS iPad Studio desktop app
electron packages/robos-ipad
```
