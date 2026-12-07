---
title: "RobOS Voice"
package: voice-prompt
category: ai-agents
icon: voice-prompt.svg
summary: "Dictation, spoken replies, and Commander voice commands with local speech and speaker recognition."
description: "RobOS Voice can use Moonshine or Whisper for local speech recognition and CAM++ to recognize speakers with enrolled voice profiles."
related:
  - /voice-prompt/
permalink: /voice-prompt/
redirect_from:
  - /apps/voice-prompt/
---

RobOS Voice transcribes speech, speaks replies, and runs voice commands. The 2026 assistant update adds support for Moonshine speech recognition on the RobOS server, with Whisper as a fallback, and CAM++ speaker recognition for enrolled voice profiles.

On a connected Android phone in Assistant mode, say “Commander, we’re out of eggs” to add eggs to a shopping list and hear a spoken confirmation. See the [Commander walkthrough]({{ '/blog/commander-voice-assistant-android-and-whisper/' | relative_url }}) for the phone setup, or the [RobOS Voice reference](/voice-prompt/reference/) for the desktop app and its API.

## The window

The tabs are **Dictation & Context**, **Outgoing Voice (Natural TTS)** and **RobOS Desktop Assistant**.

- **Dictation & Context.** **Activate Microphone** starts recording. Recognized text streams into the panel, and **Save Voice Prompt** stores it. A context panel shows the focused app, window title, running apps and the active workspace and branch. The default push-to-talk hotkey is `Super+V`, set by `pushToTalkKey` in the voice preferences.
- **Outgoing Voice.** Choose the engine (Kokoro-82M, Edge-TTS, Piper or Speech Dispatcher), a voice, speed, pitch and volume, and preview with **Speak Out Loud**. "RobOS" is spoken as "Row Bose".
- **RobOS Desktop Assistant.** The code can detect the wake word `"Commander"` followed by a question and send the question, with the active window and workspace as context, to the AI agent library. Connected **RobOS Assistant** Android phones also send recorded utterances to `/api/assistant/process-audio` for local server transcription and `"Commander"` command execution. See [RobOS Voice](/voice-prompt/reference/).

A floating HUD window shows speech bubbles and command results, and a commands dialog lists the spoken commands that map to RobOS apps and skills.

## What it needs

| Part | Requirement |
|---|---|
| Speech-to-text | `@xenova/transformers` with the `Xenova/whisper-tiny.en` model, run on the machine. A microphone, captured with `pw-record` (PipeWire) or `arecord` (ALSA). |
| Kokoro voices | The model file `~/.local/share/kokoro/kokoro-v1.0.onnx` and `python3`. |
| Edge-TTS voices | The `edge-tts` command, which calls an online Microsoft service. |
| Piper voices | A `piper` binary and voices in `~/.local/share/piper/voices`. |
| Assistant answers | An AI provider configured for `robos-lib/ai-agent`: an agent CLI set as active in RobOS Agents. See [AI agents and API mode](/ai-providers/). |

## Files and ports

- Saved prompts: `~/.config/robos/voice-prompts.json`.
- HTTP API: `http://localhost:19188` (change it with `ROBOS_VOICE_PORT`). Routes include `/api/status`, `/api/stream` (server-sent events), `/api/activate`, `/api/deactivate`, `/api/dictate`, `/api/context`, `/api/prompts`, `/api/speak` and `/api/assistant/chat`.
- Command line: `packages/voice-prompt/bin/robos-voice-prompt`, and the `robos-voice` script in `packages/robos-cli`.

## Run it

Launch **RobOS Voice** from the app launcher, or run `npm start` in `packages/voice-prompt`. Set `ROBOS_TEST=1` to start it without microphone hardware.
