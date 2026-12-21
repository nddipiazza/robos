---
title: "RobOS Nearby Flight Notifier"
package: nearby-flight-notifier
category: "household"
component_type: app
permalink: /nearby-flight-notifier/
redirect_from:
  - /apps/nearby-flight-notifier/
summary: "Always-on overhead flight tracker (:19240) with live radar, FROM → TO routes, smart adaptive API budgeting, loud emergency alerts, Smart Speaker announcements, and a native SwiftUI iPad app."
description: "Detect overhead airline flights close enough to be heard near your home street address, resolve live origin/destination routes, inspect full ADS-B telemetry and aircraft photos, announce flights on your RobOS Smart Speaker, and manage everything from Ubuntu desktop or iPad."
icon: nearby-flight-notifier.svg
---

**RobOS Nearby Flight Notifier** pairs an always-on headless server daemon (`robos-nearby-flight.service`, port `:19240`), a desktop Electron manager app, and a [native SwiftUI iPad & iOS app](/nearby-flight-ios/) to detect aircraft flying close enough to be heard overhead and announce them on your configured **RobOS Smart Speaker**.

![RobOS Nearby Flight Notifier live desktop radar and nearby flights](/assets/blog/nearby-flight-notifier/desktop-radar.png)

## Architecture

![RobOS Nearby Flight Notifier system architecture](/assets/blog/nearby-flight-notifier/architecture.jpg)

```mermaid
flowchart LR
  subgraph APIs["Live Aviation & Geo APIs"]
    ADSB["ADS-B Feeds<br/>adsb.fi · adsb.lol · OpenSky"]
    ROUTE["Live Routes & Registry<br/>FR24 Zone Feed · adsbdb · hexdb"]
    GEO["Street Geocoder<br/>Nominatim · US Census"]
  end

  subgraph SVC["RobOS Nearby Flight Service (:19240)"]
    GATE["1. Setup Gate<br/>Idle until configured"]
    FILTER["2. Audibility & Adaptive Poll<br/>20s active / 60s idle / 90s quiet"]
    ENRICH["3. Route, Photo & Capacity<br/>Geo-validated FROM → TO"]
    EMERG["4. Emergency Detector<br/>Squawk 7700 / 7600 / 7500 → 95% Vol"]
    GATE --> FILTER --> ENRICH --> EMERG
  end

  subgraph CLIENTS["Clients & Smart Speakers"]
    SPK["RobOS Smart Speakers<br/>Google Cast & HA Voice PE (Kokoro/Piper TTS)"]
    DESK["Ubuntu Desktop App<br/>Electron Radar + Flight Details Modal"]
    IPAD["Native iPad / iOS App<br/>SwiftUI Radar Canvas (xtool sideload)"]
  end

  ADSB --> SVC
  ROUTE --> SVC
  GEO --> SVC
  SVC -->|"Spoken Alerts + 95% Emergency"| SPK
  SVC -->|"REST API :19240"| DESK
  SVC -->|"REST API :19240"| IPAD
```

## Key Features

1. **Idle until configured**: Fresh installs start in `UNCONFIGURED` state and make zero external API calls or speaker broadcasts until you enter your street address (`"My Location"`) and select a Smart Speaker.
2. **Natural `FROM → TO` Smart Speaker Announcements**: Resolves today's real-time origin and destination via Flightradar24's live zone feed (with geographically-validated `adsbdb.com` fallback) so your speaker says:
   > *"Flight overhead — United Airlines Flight 1108, Boeing 737, travelling from Denver to Madison."*
3. **Clickable Flight Details Modal**: Click any flight in **Nearby Flights** or **Alert History** to inspect full ADS-B kinematics (altitude, speed, vertical rate, track, squawk, RSSI, NIC/NACp/SIL), route endpoints, real aircraft photo & owner, typical seating capacity (with a note explaining live passenger counts are private airline data), and raw JSON payload.
4. **Loud Emergency Alerts**: Aircraft broadcasting **Squawk `7700`** (General Emergency), **`7600`** (Radio Failure), **`7500`** (Hijacking), or ADS-B emergency flags (`general`, `minfuel`, `lifeguard`, `downed`) bypass quiet hours, boost speaker volume to **95%** (auto-restoring afterward), and trigger red banners and blips across desktop and iPad.
5. **API Call Counter & Smart Adaptive Polling**: Defaults to `adsb.fi` (`~1 req/s`, ~86,400/day) with `adsb.lol` (500/day safety-capped at 450) and OpenSky as fallbacks. Adaptive polling runs every **60s** when the sky is empty, speeds up to **20s** when aircraft enter your 15-mile radar ring, slows to **90s** during quiet hours, tracks daily/lifetime API calls per provider, and automatically backs off on `x-ratelimit-remaining <= 15` or HTTP `429`.

## Install the Headless Service on a RobOS Server

```bash
bash packages/nearby-flight-notifier/bin/install-flight-service.sh
```

## Run the Desktop Client From Source

```bash
# Install "From Source" launcher shortcut on Ubuntu/Windows/macOS
node scripts/source-shortcuts/source-shortcuts.cjs install nearby-flight-notifier --desktop

# Or launch directly
cd packages/nearby-flight-notifier
npm install
npm start
```

## Install the Native iPad & iOS App

See [RobOS Flight Notifier for iPad](/nearby-flight-ios/) or sideload directly from Linux over USB:

```bash
./packages/robos-cli/robos-ipad deploy nearby-flights
```

## Source & Validation

- Desktop & Server package: [`packages/nearby-flight-notifier`](https://github.com/ndipiazza/robos/tree/main/packages/nearby-flight-notifier)
- Native iPad / iOS package: [`packages/nearby-flight-ios`](https://github.com/ndipiazza/robos/tree/main/packages/nearby-flight-ios)
- Engineering blog walkthrough: [Building RobOS Nearby Flight Notifier](/blog/nearby-flight-notifier-adsb-smart-speaker-ipad/)

```bash
node --test packages/nearby-flight-notifier/lib/flight-engine.test.cjs
cd packages/nearby-flight-ios && swift test
```
