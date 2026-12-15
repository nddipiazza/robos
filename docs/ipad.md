---
title: iPad Studio & Developer Mode Sideloading
layout: default
nav_order: 8
permalink: /ipad/
description: "Pair USB-connected iPads on Linux, build & sideload native Swift 6 Developer Mode iPadOS apps with xtool + Free Apple ID, auto-refresh with SideStore, and serve zero-expiry WebClips (:19238)."
---

# RobOS on Your iPad (Developer Mode)
{: .no_toc }

Build, sign, and sideload native Swift 6 / SwiftUI RobOS apps directly from Ubuntu Linux onto any iPad in **Developer Mode** over USB (`usbmuxd` + `libimobiledevice` + `xtool`), manage **Free Apple ID** 3-slot / 7-day leases, install **SideStore** for Wi-Fi auto-refresh, or add zero-expiry Home Screen WebClips (`.mobileconfig`).
{: .fs-6 .fw-300 }

<details open markdown="block">
  <summary>Table of contents</summary>
  {: .text-delta }
- TOC
{:toc}
</details>

---

## Architecture Overview

**RobOS iPad Studio** (`packages/robos-ipad`), the shared iPad engine (`packages/robos-lib/ipad-engine.js`), and the CLI (`packages/robos-cli/robos-ipad`) let any Linux workstation compile and deploy native iPadOS `.ipa` apps without needing a Mac.

![RobOS iPad Developer Mode Architecture]({{ '/assets/images/ipad/robos-ipad-architecture.png' | relative_url }})

```mermaid
flowchart LR
  subgraph HOST["RobOS Linux Host (Ubuntu 26.04 LTS)"]
    STUDIO["RobOS iPad Studio<br/>packages/robos-ipad (:19237)"]
    ENGINE["iPad Sideload Engine & CLI<br/>robos-lib/ipad-engine.js · robos-ipad"]
    SWIFT["Swift 6.4 + Darwin iOS SDK<br/>swiftly + Xcode.xip"]
    XTOOL["xtool 1.24 Builder & Signer<br/>Free or Paid Apple ID"]
    USBMUX["usbmuxd + libimobiledevice<br/>idevicepair · ideviceinstaller"]
    COMP["Companion LAN Server<br/>http://HOST-IP:19238"]

    STUDIO --> ENGINE
    ENGINE --> SWIFT
    ENGINE --> XTOOL
    ENGINE --> USBMUX
    ENGINE --> COMP
  end

  subgraph TRANSPORT["USB & Local LAN Transport"]
    PAIR["USB Lockdown Pairing<br/>Trust This Computer"]
    FREE["Free Apple ID Provisioning<br/>3 Active Slots · 7-Day Refresh"]
    SIDE["SideStore.ipa Bootstrap<br/>On-Device Wi-Fi Auto-Refresh"]
    CLIP["Zero-Expiry WebClips<br/>robos-apps.mobileconfig"]

    USBMUX --> PAIR
    XTOOL --> FREE
    XTOOL --> SIDE
    COMP --> CLIP
  end

  subgraph IPAD["iPadOS 17+ / 26+ (Developer Mode ON)"]
    HUB["RobOS iPad Hub (1 Free Slot)<br/>Native SwiftUI Split-View App"]
    HOME["Native LAN Smart Home<br/>WiZ UDP :38899 · WLED HTTP :80"]
    MEDIA["Media (:19234) & eReader (:19236)<br/>Fullscreen PiP & 2-Page Spread"]
    APPS["Shopping (:19225) · Dashboards (:19210)<br/>Calendar (:19226) · Game Theater (:19228)"]

    PAIR --> HUB
    FREE --> HUB
    SIDE --> HUB
    CLIP --> APPS
    HUB --> HOME
    HUB --> MEDIA
    HUB --> APPS
  end
```

## Free Apple ID Smart Packaging (3-Slot Strategy)

Apple restricts **Free Apple ID** personal development teams to **3 active sideloaded `.ipa` bundle IDs** per device and **7-day provisioning certificates**. RobOS iPad Studio works cleanly within those rules:

| Slot | Package | Bundle ID | Purpose |
|:---|:---|:---|:---|
| **Slot 1** | **RobOS iPad Hub** (`RobOSiPadHub`) | `com.robos.ipad.hub` | Unified native SwiftUI `NavigationSplitView` app hosting Media (`:19234`), eReader (`:19236`), native offline Wi-Fi Smart Home light control, Shopping Lists (`:19225`), Dashboards (`:19210`), Calendar (`:19226`), and Game Theater (`:19228`) in **1 slot**. |
| **Slot 2** *(Optional)* | **SideStore** (`SideStore.ipa`) | `com.SideStore.SideStore` | Re-signs `RobOS iPad Hub` directly on the iPad over Wi-Fi so it never expires after 7 days. |
| **Slot 3** *(Optional)* | **RobOS Smart Home** or **RobOS Theater** | `com.robos.ipad.smarthome` / `com.robos.ipad.media` | Optional dedicated standalone native SwiftUI app, or keep Slot 3 free for your own experiments. |
| **0 Slots (Unlimited)** | **RobOS Home Screen WebClips** | `com.robos.ipad.webclips` (`.mobileconfig`) | Zero-expiry full-screen Home Screen icons served from `:19238/robos-apps.mobileconfig` that never expire and consume **0 slots**. |

## End-to-End Setup on Ubuntu Linux

### 1. Install Linux Host Toolchain & Pair USB iPad

```bash
# Installs usbmuxd, libimobiledevice-utils, ideviceinstaller, xtool 1.24, Swift 6, and caches SideStore.ipa
./scripts/setup-ipad-dev.sh --with-sidestore --pair

# Verify toolchain and connected iPad
./packages/robos-cli/robos-ipad doctor
```

### 2. Reveal & Enable Developer Mode on Your iPad

Apple hides the **Developer Mode** switch by default on consumer iPads until `com.apple.amfi.lockdown` (`pymobiledevice3 amfi reveal-developer-mode`) unhides it:

1. Connect your iPad via USB, unlock it, and tap **Trust** when prompted.
2. Unhide the **Developer Mode** menu from Linux:
   ```bash
   ./packages/robos-cli/robos-ipad reveal-dev-mode
   ```
   *(Or click **Reveal Developer Mode in iPad Settings** on your iPad card inside **RobOS iPad Studio**.)*
3. Close/back out of the Settings app on your iPad, reopen **Settings → Privacy & Security**, scroll all the way to the bottom under **Security**, toggle **Developer Mode ON**, and tap **Restart**.
4. After reboot, unlock the iPad and tap **Turn On** in the Developer Mode confirmation sheet.

### 3. Authenticate `xtool` & Import `Xcode.xip` (One-Time)

1. Sign in at [developer.apple.com/download/all/?q=Xcode](https://developer.apple.com/download/all/?q=Xcode) with your Free Apple ID and download **`Xcode.xip`**.
2. Run interactive `xtool` setup once in your terminal:
   ```bash
   xtool setup
   # Select [1] Password (works with any Free Apple ID)
   # Provide the path to ~/Downloads/Xcode_*.xip to build the Darwin iOS Swift SDK
   ```
   *(Note: To sideload a pre-built `.ipa` such as `SideStore.ipa` before `Xcode.xip` finishes downloading, run `xtool auth login` and `./packages/robos-cli/robos-ipad sidestore`.)*

### 4. Build, Sign & Sideload RobOS iPad Hub

```bash
# Generates RobOSiPadHub SwiftPM project, compiles arm64 iOS binary, signs with your Apple ID, and installs via USB
./packages/robos-cli/robos-ipad deploy hub
```

On the very first sideload, open **Settings → General → VPN & Device Management** on your iPad, tap your Apple ID under **Developer App**, and tap **Trust**.

### 5. Launch RobOS iPad Studio GUI

```bash
electron packages/robos-ipad
```
