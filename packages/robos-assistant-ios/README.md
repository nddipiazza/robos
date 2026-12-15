# RobOS Voice Assistant for iPadOS (`packages/robos-assistant-ios`)

Native Swift 6 / SwiftUI iPadOS port of **RobOS Assistant for Android** (`packages/robos-assistant-android`). Turns an iPad in **Developer Mode** into an always-on 24/7 audio surveillance recorder + **RobOS Voice** room assistant (`packages/voice-prompt`) with zero cloud relay.

| Tab | What it does |
|---|---|
| **Listen** | Live 16-bar microphone waveform & dBFS telemetry, RobOS Server connection gate banner (`RobOS Server Connected` vs `Recorder Mode Only`), streaming on-device offline speech words (`SFSpeechRecognizer`), direct **Ask RobOS** prompt bar & 9 Cinema/TV quick chips, latest captured `.wav` clip, and **OLED Blackout** wall-mount mode. |
| **Recordings** | Searchable, filterable chronological log of every spoken utterance recorded as **both** a playable `.wav` audio clip and transcribed text (`All`, `Identified Voices`, `Wake Word`, `Actions Run`, `Offline Recorded`), plus WeSpeaker voiceprint enrollment. |
| **Assistant** | Assistant name & Smart Home room, `"Commander"` wake-word toggle, spoken Kokoro/Piper/Edge-TTS reply playback with acoustic echo suppression, Authorized Users Only speaker gate, VAD sensitivity, silence hang-time, and automatic MB/clip storage retention. |
| **Server** | Connect or auto-discover a **RobOS Voice Server** (`:19188`) across your `/24` Wi-Fi subnet to arm server-side Whisper transcription and `"Commander"` voice actions, and configure the iPad's built-in LAN HTTP surveillance console (`:8090`) with iOS Keychain-encrypted HTTP Basic Auth. |

## Build, Test & Sideload to iPad from Linux

```bash
# Run cross-platform Swift 6 core unit tests on Linux or macOS
cd packages/robos-assistant-ios
swift test

# Sign with your Free or Paid Apple ID and sideload directly to your USB-connected iPad
../../packages/robos-cli/robos-ipad deploy voice-assistant
```
