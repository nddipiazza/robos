---
title: "RobOS Nearby Flight Notifier"
package: nearby-flight-notifier
category: "household"
component_type: app
permalink: /nearby-flight-notifier/
redirect_from:
  - /apps/nearby-flight-notifier/
summary: "Detect overhead airline flights close enough to be heard near your home address and announce them on your RobOS Smart Speaker"
description: "Detect overhead airline flights close enough to be heard near your home address and announce them on your RobOS Smart Speaker"
icon: nearby-flight-notifier.svg
---

**RobOS Nearby Flight Notifier** pairs an always-on headless server daemon (`robos-nearby-flight.service`, port `:19240`) with an Electron client app that lets you manage it from any RobOS desktop.

## How it works

1. **Idle until configured**: Fresh installations start unconfigured and make zero flight API requests or speaker announcements until you configure your address and smart speaker in the client app.
2. **Street address as "My Location"**: Enter your home street address in **Setup & Settings** and resolve it via OpenStreetMap Nominatim (with US Census fallback).
3. **Audible overhead detection**: The service polls live ADS-B flight feeds (`adsb.lol`, `adsb.fi`, OpenSky fallback) with route enrichment and evaluates horizontal distance, altitude ceiling/floor, ground status, quiet hours, and per-aircraft repeat cooldowns.
4. **Smart Speaker announcements**: When an audible flight passes overhead, the service speaks a natural alert (airline, flight number, aircraft type, route, distance, direction, and altitude) through your configured RobOS Home Speaker (Google Cast or Home Assistant Voice PE).

## Install the headless service on a RobOS Server

```bash
bash packages/nearby-flight-notifier/bin/install-flight-service.sh
```

## Source and integration

The component lives in [`packages/nearby-flight-notifier`](https://github.com/nddipiazza/robos/tree/main/packages/nearby-flight-notifier).

Its entry point is [`main.js`](https://github.com/nddipiazza/robos/tree/main/packages/nearby-flight-notifier/main.js).

## Run from source

From `packages/nearby-flight-notifier`, install the dependencies and run:

```bash
npm install
npm start
```

## Validation

Run `npm test` from `packages/nearby-flight-notifier`. The command is defined in the [package manifest](https://github.com/nddipiazza/robos/tree/main/packages/nearby-flight-notifier/package.json).
