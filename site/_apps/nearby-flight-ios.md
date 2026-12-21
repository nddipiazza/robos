---
title: "RobOS Flight Notifier for iPad"
package: nearby-flight-ios
category: household
icon: nearby-flight-notifier.svg
summary: "Native SwiftUI iPad & iOS companion app for RobOS Nearby Flight Service (:19240) with a live overhead radar Canvas, clickable flight telemetry + aircraft photos, red emergency banners, and Smart Speaker setup."
description: "Native SwiftUI iPadOS and iOS app sideloaded directly from Ubuntu Linux via xtool: displays live overhead radar, real-time FROM → TO flight routes, aircraft photos, typical seating capacity, API call usage, loud emergency alerts, and Smart Speaker controls."
permalink: /nearby-flight-ios/
redirect_from:
  - /apps/nearby-flight-ios/
landing: /nearby-flight-notifier/
---

**RobOS Flight Notifier for iPad** (`packages/nearby-flight-ios`) is the native SwiftUI iPadOS & iOS companion for [RobOS Nearby Flight Notifier](/nearby-flight-notifier/), built via GitHub Actions macOS CI and signed/sideloaded directly onto any Developer Mode iPad from Ubuntu Linux using [RobOS iPad Studio](/robos-ipad/) and `xtool`.

## What It Includes

- **Live Radar Tab**: Side-by-side iPad Pro layout with a native SwiftUI `Canvas` overhead radar scope (green dashed audible zone ring, compass rose, heading vectors, red emergency blips), live KPI cards (Audible Now, On Radar, API Calls Today + active adaptive cadence, Data Source), Pause/Resume, and Scan / Check & Alert controls.
- **Clickable Flight Details Sheet**: Tap any aircraft in **Live Radar** or **Alert History** to view its real aircraft photo (`adsbdb.com`), live `FROM → TO` airport banner, registered owner, estimated typical seating capacity, full ADS-B kinematics & signal diagnostics, **Announce** (or **Announce Emergency Loudly**), and deep links to `adsb.lol` and FlightAware.
- **Alert History & Setup Tabs**: Full timestamped smart-speaker announcement archive, street address geocoding (`My Location`), Smart Speaker picker + Test Announcement, audibility ceiling/radius steppers, Smart Adaptive Polling toggle, and quiet hours.

## Test & Sideload From Ubuntu Linux

```bash
cd packages/nearby-flight-ios
swift test

# Download latest unsigned CI .ipa, sign with your Apple ID via xtool, and sideload over USB
../../packages/robos-cli/robos-ipad deploy nearby-flights
```
