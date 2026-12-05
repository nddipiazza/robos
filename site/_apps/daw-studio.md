---
title: "RobOS DAW Studio"
package: daw-studio
category: "core-desktop"
component_type: app
permalink: /daw-studio/
redirect_from:
  - /apps/daw-studio/
landing: /daw/
summary: "Record multitrack audio on Linux, edit and audition takes, mix with channel effects, and export audio or video."
description: "RobOS DAW Studio reference for Linux audio devices, session files, supported media, keyboard shortcuts, and source setup."
icon: daw-studio.svg
---

Use the [DAW Studio User Guide]({{ '/daw/' | relative_url }}) to record a first take, edit a performance, and export a mix. This page lists the controls and files you’ll use most often.

## Workflow reference

| Task | DAW Studio control |
| --- | --- |
| Set up devices and monitoring | **File → Audio Device Preferences** (`Ctrl+,`) for PipeWire/ALSA input and output, sample rate, and quantum. Use **Headphone Mix** for supported Scarlett headphone routing. |
| Create and record an audio track | **Track → Add Blank Audio Track** (`Ctrl+T`), then assign **IN** and confirm the track is armed. Record with `Ctrl+R` and stop with `Space`. |
| Import media | **File → Import Audio / Video File(s)** (`Ctrl+Shift+I`) or drag a file into the arrangement. Common inputs include WAV, FLAC, MP3, MP4, and WebM. |
| Loop and audition a passage | Drag a time selection on the ruler, turn on **Loop** (`L`), then record. Expand **TAKES** on a track to audition the recorded passes. |
| Edit a region | Use `S` to split at the playhead, `[` or `]` to trim to it, and `G` to toggle magnetic snap. Press `?` for the in-app keyboard and mouse reference. |
| Mix and process audio | Use track gain, fader, pan, mute, and solo. Open the **Channel Insert & Trigger Rack** (`I`) for built-in effects and drum replacement. |
| Render audio | **File → Export Audio Mixdown** (`Ctrl+Shift+E`) renders the full session or a time selection as stereo WAV, FLAC, AIFF, MP3, M4A, Ogg, or Opus. |
| Deliver video | **Video Out** (`V`) offers MP4 export with a stereo mix. **File → Save to Kdenlive Project** (`Ctrl+Alt+K`) passes the mix and aligned video tracks to Kdenlive. |

## Session files and instruments

By default, projects live under `~/.local/share/robos/daw-studio/projects/<project-id>/`. Keep `project.json` with its sibling `takes/` directory when moving or backing up a project. **Open Saved Session** can browse directly to a copied `project.json`. The project root can be overridden with `ROBOS_DAW_PROJECTS_DIR`.

Use **VST & Sample Directories** to index local plug-in bundles and WAV/FLAC sample folders. The **Channel Insert & Trigger Rack** provides DAW Studio’s built-in effects and sample-based drum replacement. To list or install drum sample packs from the repository root, run:

```bash
node packages/daw-studio/bin/daw-instruments.js list
node packages/daw-studio/bin/daw-instruments.js install gm-rock-kit
```

Installed packs are stored under `~/.local/share/robos/daw-studio/instruments/`.

## Run from source

On Linux, use PipeWire and ALSA for studio devices and make FFmpeg available for media import and export. Run these commands from the repository root:

```bash
npm install --prefix scripts/source-shortcuts
scripts/source-shortcuts/node_modules/.bin/electron --no-sandbox scripts/source-shortcuts/source-host.cjs --app=daw-studio
npm test --prefix packages/daw-studio
```

The source package contains the Electron entry point, renderer, and session and media modules. [Browse the source](https://github.com/nddipiazza/robos/tree/main/packages/daw-studio).
