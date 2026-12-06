---
title: "RobOS eReader"
package: ereader
category: core-desktop
component_type: app
landing: /ereader/
icon: ereader.svg
summary: "eBook, PDF & Amazon Kindle (AZW3, MOBI, AZW, KFX) library and reader sharing the warm theater theme of RobOS Audio Player and Movie Player, with Calibre SDK, OPDS 1.2, Series Navigator, and RobOS Server installation."
description: "Package reference for RobOS eReader (packages/ereader): multi-format EPUB, PDF, Amazon Kindle KF8/HUFF-CDIC/MOBI & M4B audiobook reader, Calibre CLI/SQLite SDK, OPDS 1.2 (:19236), SSH host:/path sync, and RobOS Voice Read-Aloud."
permalink: /ereader/reference/
---

> **Full Interactive Walkthrough & Book Theater Tour:** See the flagship landing page at [`/ereader/`](https://rowbose.com/ereader/).

**RobOS eReader** (`packages/ereader`) is the eBook, PDF, Amazon Kindle, and audiobook companion to [RobOS Audio Player]({{ '/audio-player/' | relative_url }}) and [RobOS Movie Player]({{ '/movie-player/' | relative_url }}). Sharing the exact warm dark theater palette (`#15120f`, `#1c1814`, `#26211b`, `#e8a33d`, `#f1e9dc`) and multi-pane architecture, it turns any local directory, remote SSH `host:/path` folder, [RobOS Media Server]({{ '/media-server/' | relative_url }}) (`:19234`), or Calibre `metadata.db` library into a self-hosted book library.

![RobOS eReader architecture from local folders, SSH, Media Server, and Calibre to desktop, browser, OPDS reading apps, and USB Kindle.]({{ '/assets/blog/ereader/ereader-source-to-reader.png' | relative_url }})

RobOS eReader indexes and decodes books for desktop and browser reading. Calibre supplies catalog and conversion tools for OPDS browsing and Kindle USB transfer.

{% comment %}
```mermaid
flowchart TD
    subgraph LibraryAndScanner["1. Multi-Format Library & Scanner"]
        Sources["Local Folders, SSH host:/path &\nRobOS Media Server (:19234)"] --> Scanner["BookLibrary & SSH Sync\n(book-library.js, ssh-books-fs.js)"]
        Scanner --> Parsers["EPUB, PDF & Kindle Parser\n(ebook-formats.js, amazon-ebook.js)"]
        Parsers --> Covers["PDF Page-1 & KF8 Cover Extractor\n(pdftoppm + EXTH 201 / Open Library)"]
        Parsers --> Index[("Books Catalog & Progress\nbooks-library.json")]
        Covers --> ArtCache[("Content-Addressed Cover Cache\n~/.cache/robos/ereader/art")]
    end

    subgraph CalibrePipeline["2. Calibre SDK & Format Pipeline"]
        CalibreBridge["Calibre CLI & SQLite Bridge\n(calibre-sdk.js, metadata.db)"]
        Converter["Cross-Format Converter\n(ebook-convert: EPUB, AZW3, MOBI, PDF)"]
        KindleUSB["Kindle USB Sideload &\nEXTH 113/504 ASIN Support"]
        CalibreBridge --> Converter
        Converter --> KindleUSB
    end

    subgraph ReaderStage["3. Reader Stage, Themes & Voice"]
        SpreadView["2-Page Spread, Scroll & PDF Viewer\n(ReaderView.jsx)"]
        KindleEngine["Native PalmDOC LZ77 &\nHUFF/CDIC Kindle Decoder"]
        Themes["4 Reading Themes\n(Theater, Sepia, Paper, OLED)"]
        VoiceAndAI["AI Reading Lists & RobOS Voice\nRead-Aloud + Soundscapes"]
        KindleEngine --> SpreadView
        Themes --> SpreadView
        VoiceAndAI --> SpreadView
    end

    subgraph EreaderServer["4. RobOS eReader & OPDS Server (:19236)"]
        WebUI["Web Book Theater &\nHTTP 206 Byte-Range Streamer (/stream/:id)"]
        CalibreAPI["Calibre Content Server REST API\n(/calibre/ajax/books)"]
        OPDS["OPDS 1.2 Catalog Feed (/opds)\nKOReader, Foliate & E-Ink Readers"]
    end

    Index --> SpreadView
    ArtCache --> WebUI
    Index --> CalibreBridge
    Index --> WebUI
    CalibreBridge --> CalibreAPI
    WebUI --> OPDS
```
{% endcomment %}

## Features

### 1. Book Library & Series Navigator
- **Library Home & Cover Grid**: Featured Book Hero Spotlight banner, horizontal **Continue Reading** and **Recently Added** shelves, virtualized 2:3 book cover wall, format badges (`EPUB`, `PDF`, `AZW3`, `MOBI`, `M4B`), reading progress bars, and `✓ READ` completion badges.
- **Book Series & Author Navigator (`lib/library-index.js`)**: Automatically parses OPF `calibre:series` / `calibre:series_index`, EXTH records, and folder/filename conventions (`Book 01`, `[#2.5]`) into ordered multi-volume reading lists with volume counts and one-click **Continue Series**.
- **Noise-Free Filesystem Ingestion (`lib/book-library.js`)**: Walks nested book directories directly from disk or SSH (`host:/downloads/books`) while filtering out non-book promotional `.txt` / `.url` clutter.

### 2. Multi-Format Native Reader & Audiobook Stage
- **EPUB 2 & EPUB 3 (`lib/ebook-formats.js`)**: Zero-dependency ZIP/OPF/NCX/XHTML spine parser with sanitized chapter rendering, embedded images, internal TOC navigation, and full-text chapter search.
- **Amazon Kindle Native Decoder (`lib/amazon-ebook.js`)**: Pure-JavaScript PalmDB container parser supporting `.azw3` (KF8), `.mobi`, `.azw`, `.azw4` (Print Replica PDF extraction), `.prc`, and `.kfx` metadata, with both **PalmDOC LZ77** and **HUFF/CDIC Huffman** decompression plus `EXTH 201` cover extraction.
- **PDF & Print Replica**: Crisp Page-1 cover thumbnails via `pdftoppm`, embedded native page viewer, and dark-mode text reflow.
- **M4B / MP3 Audiobooks**: Dedicated audiobook stage with cover artwork, variable playback speed (`0.85x`–`2x`), and chapter controls.
- **Reader Comfort & Typography (`src/ReaderView.jsx`)**: Switch between **2-Page Book Spread** and **Continuous Scroll**, 4 reading themes (**Theater**, **Warm Sepia**, **Paper Light**, **Midnight OLED**), font family (`Literata` / serif, sans-serif, monospace), font size, bookmarks, notes, **RobOS Voice Read-Aloud**, and procedural **Soundscapes** (*Library Fireplace*, *Rain on Windowpane*, *Midnight Study*, *Quiet Bookshop Ambience*).

### 3. Calibre SDK, OPDS 1.2 & RobOS Server (`:19236`)
- **Calibre CLI & SQLite SDK (`lib/calibre-sdk.js`)**: Wraps `ebook-convert`, `ebook-meta`, `calibredb`, and direct read-only SQLite `metadata.db` import, plus Open Library metadata/cover enrichment.
- **Always-On RobOS eReader Server (`server.js`, `:19236`)**: Installs on any Linux / RobOS Server via `packages/ereader/bin/install-ereader-server.sh` (`systemd --user` `robos-ereader-server.service`), serving the full browser Book Theater UI, `HTTP 206 Partial Content` streaming (`/stream/:id`), Calibre Content Server JSON endpoints (`/calibre/ajax/*`), and an **OPDS 1.2** catalog (`/opds`) for KOReader, Foliate, Moon+ Reader, and e-ink tablets.

## Configuration & Storage

- **App directory**: `packages/ereader/`
- **Book catalog**: `~/.config/robos/books-library.json`
- **Configured folders & servers**: `~/.config/robos/ereader-folders.json` & `~/.config/robos/media-servers.json`
- **Reading progress & shelves (synced)**: `~/.config/robos/ereader-stats.json`, `~/.config/robos/ereader-shelves.json`, and `~/.config/robos/media-history/ereader.json`
- **Cover art cache**: `~/.cache/robos/ereader/art/`
- **Control & debug ports**: `~/.config/robos/ereader-control.json`, server port `:19236`, DOM snapshot port `:19235`
