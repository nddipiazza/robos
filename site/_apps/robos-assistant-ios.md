---
title: "RobOS Assistant for iPad"
package: robos-assistant-ios
category: household
icon: voice-prompt.svg
summary: "Native Swift 6 / SwiftUI iPadOS Developer Mode app that turns an iPad into an always-on 24/7 audio + offline text surveillance recorder and RobOS Voice room assistant (:19188)."
description: "Exact iPadOS native SwiftUI counterpart to RobOS Assistant for Android: listens 24/7 with circular pre-roll WAV + offline Apple Neural Engine speech recognition, serves a LAN web console and /audio.wav stream on :8090, and executes 'Commander' skills when connected to a RobOS Voice Server (:19188)."
permalink: /robos-assistant-ios/
redirect_from:
  - /apps/robos-assistant-ios/
landing: /ipad/
---

**RobOS Assistant for iPad** (`packages/robos-assistant-ios`) is the native Swift 6 / SwiftUI iPadOS counterpart to [RobOS Assistant for Android](/robos-assistant-android/), sideloaded directly onto any Developer Mode iPad via [RobOS iPad Studio](/robos-ipad/).

## What It Does

- **4 Tabs + OLED Blackout Wall-Mount Mode (1-for-1 parity with Android):**
  - **Listen:** Live 16-bar microphone waveform & dBFS telemetry, RobOS Server connection gate banner (`RobOS Server Connected` vs `Recorder Mode Only`), streaming offline on-device speech words (`SFSpeechRecognizer`), direct **Ask RobOS** prompt bar & 9 Cinema/TV quick chips, latest captured `.wav` clip, and **OLED Blackout** wall-mount mode.
  - **Recordings:** Searchable, filterable chronological archive of every utterance saved as both a playable `.wav` clip and transcribed text (`All`, `Identified Voices`, `Wake Word`, `Actions Run`, `Offline Recorded`), with WeSpeaker CAM++ voiceprint enrollment.
  - **Assistant:** Assistant name & Smart Home room, `"Commander"` wake-word toggle, Kokoro/Edge-TTS reply playback with acoustic echo suppression, Authorized Users Only speaker gate, VAD sensitivity, silence hang-time, and automatic MB/clip retention pruning.
  - **Server:** Auto-discover or pair a **RobOS Voice Server** (`:19188`) across your `/24` Wi-Fi subnet, and configure the iPad's built-in LAN HTTP surveillance console (`:8090`, `/audio.wav`, `/api/stream`) with iOS Keychain-encrypted HTTP Basic Auth.

## Test & Sideload from Linux

```bash
cd packages/robos-assistant-ios
swift test

# Sign with your Free or Paid Apple ID and install directly onto your USB-connected iPad
../../packages/robos-cli/robos-ipad deploy voice-assistant
```
