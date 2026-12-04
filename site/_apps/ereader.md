---
title: "RobOS eReader"
package: ereader
category: core-desktop
component_type: app
permalink: /ereader/
redirect_from:
  - /apps/ereader/
summary: "Plex-like eBook, PDF & Amazon Kindle (AZW3, MOBI, AZW, KFX) library and reader sharing the warm theater theme of RobOS Audio Player and Movie Player, with Calibre SDK, OPDS 1.2, Series Navigator, and RobOS Server installation."
description: "Plex-like eBook, PDF & Amazon Kindle reader with native KF8/HUFF-CDIC & EPUB/PDF engine, Calibre SDK, OPDS 1.2 (:19236), SSH host:/path filesystem sync, Series Navigator, and RobOS Voice Read-Aloud."
icon: ereader.svg
---

**RobOS eReader** (`packages/ereader`) is the eBook, PDF, and Amazon Kindle companion to [RobOS Audio Player]({{ '/audio-player/' | relative_url }}) and [RobOS Movie Player]({{ '/movie-player/' | relative_url }}). Sharing the exact warm dark theater palette (`#15120f`, `#1c1814`, `#26211b`, `#e8a33d`, `#f1e9dc`), it turns any local folder, SSH `host:/path` share (such as `192.168.1.25:/downloads/books`), [RobOS Media Server]({{ '/media-server/' | relative_url }}) (`:19234`), or Calibre library into a Plex-style book theater.

## Key Capabilities

- **Multi-Format Native + Calibre Engine**: Reads **EPUB** (`.epub`, `.epub3`), **PDF** (`.pdf` with Page-1 cover rendering via `pdftoppm`, embedded page view, and dark-mode text reflow), **Amazon Kindle** (`.azw3` KF8, `.mobi`, `.azw`, `.azw4`, `.prc`, `.kfx` including native PalmDOC LZ77 & HUFF/CDIC decompression), **Comics** (`.cbz`), **FictionBook** (`.fb2`), **Markdown/Text**, and **M4B Audiobooks**.
- **Filesystem & `host:/path` Sync**: Works directly from local directories (`/downloads/books`), remote SSH folders (`192.168.1.25:/downloads/books`), Calibre `metadata.db` folders, and RobOS Media Server (`:19234`).
- **Calibre SDK & OPDS 1.2 Server (`:19236`)**: Integrates `ebook-convert`, `ebook-meta`, `calibredb`, and direct SQLite `metadata.db` inspection, while serving a Calibre Content Server REST API (`/calibre/ajax/*`) and OPDS 1.2 feed (`/opds`) for KOReader, Foliate, Moon+ Reader, and e-ink devices.
- **Reader Comfort, Voice & Optional AI**: Paginated 2-page book spread or continuous scroll, 4 reading themes (Theater, Sepia, Paper, OLED), bookmarks & highlights, Read-Aloud with RobOS Voice, procedural reading soundscapes, and an optional AI Reading List Curator.

## Install on RobOS Server

```bash
bash packages/ereader/bin/install-ereader-server.sh
```

## Run Desktop Client from Source

```bash
cd packages/ereader
npm install
npm start
```
