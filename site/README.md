# Front site (rowbose.com)

The single Jekyll site served at `https://rowbose.com/`. Build it with `scripts/build-docs.sh`.

Release labels and download URLs come from `VERSION`. `node scripts/stage-release-data.cjs`
updates `site/_data/release.json` and pins the website's Windows bootstrap to that tag.
The local build and Pages workflow run this automatically. Use `site.data.release` in Liquid
instead of hardcoding versions. Native Windows setup assets are linked directly; Linux distro
downloads lead to the release asset list so pending image builds do not produce broken links.

`.github/workflows/windows-release.yml` builds a clean native suite, bundles portable and
NSIS EXEs with `scripts/windows/build-release.cjs`, tests the packaged apps, and publishes
both EXEs, checksums and source provenance. It runs on version tags; its manual dispatch
can add EXEs to an existing release matching `VERSION`. These EXEs are separate from
the Linux-distro USB flasher built by `release.yml`.

## Books (`/books/`)

`site/_data/books.yml` supplies the HTML and PDF links for the Books catalog,
homepage, and Games page. Edit the Starfall Command manuscript and labs in
[`games/robos-rts/book/`](../games/robos-rts/book/RELEASE.md) on `main`.
Published editions have their own directories under `site/books/`.
Book cards link to `reader_alias` when it is set. For Starfall Command,
`/books/starfall-command/` redirects to the edition selected by `reader` in
`site/_data/books.yml`. Source links open `main`.
The setup chapter uses the `starfall-command-book-v0.1.0-unit-controls-checkpoints`
Git tag for the exercise checkout.

## App and component pages (`/<package>/`)

Every package in `packages/` has a tracked source page in `site/_apps/<package>.md`.
Run `node scripts/sync-app-docs.js` to create missing pages, or pass `--check` to verify coverage.
Libraries, CLIs and services are included, alongside desktop apps. Set `category:` from
`site/_data/app_categories.yml`, and write the usage guide in the body. The shared app layout
provides the current navigation, theme, source link, related pages and responsive styles.

Pages publish at `https://rowbose.com/<package>/`. If a detailed hand-written guide already
owns that URL (for example `/point-of-sale/`), it stays there, and the package reference uses
`/<package>/reference/`. `landing:` can link to an additional walkthrough, such as `/tv/`;
the app directory still links to the package's root URL. Link directly to these root URLs.

`docs/` retains generated references, screenshot sources and internal project notes.
`scripts/stage-site-data.sh` stages public reference pages into gitignored `site/_guides/`,
converts their links, applies the current guide layout and copies their assets. Project
plans, issues and idea inbox notes are excluded. There is no separate docs theme or v1 build.
The Pages workflow runs the same staging and rendered-page checks as the local build.

## Engineering blog (`/blog/`)

Each post is its own file, `_blog/<slug>.html`, published at `/blog/<slug>/` with the `blog-post` layout.
`blog/index.html` lists the posts newest first by their `date` front matter (a time of day orders posts
from the same day) and has no post content of its own. Old `/blog/#<slug>` links are forwarded to the
post's page by a script on the index. The `robos-blog` skill describes the front matter.

Posts include article and breadcrumb structured data. Set `last_modified_at:` only when a post's
content changes significantly; it updates the article metadata and `/blog/sitemap.xml` without
pretending every deployment rewrote every post. The main sitemap also includes all posts.
Submit both `/sitemap.xml` and `/blog/sitemap.xml` in Google Search Console; the latter lets you
check blog indexing separately. The home page's verification tag comes from
`google_site_verification` in `_config.yml` and must stay in place to retain verification.

## Home page vision (`/#vision`) and share card

The home page leads with the two-move plan: **Move 1**, one open-source suite that replaces the apps people
pay for, one at a time (ships today); **Move 2**, keep and reuse what AI produces so each new app needs less
AI and less electricity (the Skill Commons on `/commons/`: a first few tools exist, the assembler does not). Keep that split honest in
copy: Move 2 claims must say what exists today. App counts come from `site.apps | size`, so they track
`site/_apps` automatically.

`assets/landing/vision-roadmap.jpg` is an AI-generated illustration in the same style as the whitepaper
figures. Its exact content, for regenerating or redrawing it:

```mermaid
flowchart LR
  subgraph M1["Move 1 · Replace everything, slowly"]
    P1[Paid app] --> POS[Point of Sale]
    P2[Paid app] --> AC[Auto Center]
    P3[Paid app] --> HH[Household finances]
    P4[Paid app] --> AMP["Audio & Movie Player"]
    P5[Paid app] --> DEV[Developer tools]
    NEXT["+ the next app you describe"]
  end
  subgraph M2["Move 2 · Need less AI over time"]
    S1["1. AI solves a task once"] --> S2["2. Output is stored: code, graph, tests"]
    S2 --> S3["3. Next time, reuse it, no AI call"]
    S3 --> S4["4. AI only for what is truly new"]
    S4 --> S1
    LOCAL["Small AI on your own computer"]
  end
  M1 -- "every app built once, kept forever" --> M2
```

`assets/og.png` (1200×630) is rendered from `scripts/site-og-card.html`: copy it into the built site, open it
in a 1200×630 viewport (it loads `/assets/logo-mark.png`) and screenshot it.

## Human origin share cards

The 1200×630 cards in `assets/human-origin/` are rendered from HTML in `scripts/`:
`human-origin-main-og-card.html` makes `show-the-prompts-og.jpg` for the main page,
`human-origin-book-og-card.html` makes `starfall-book-og.jpg` for the book, and
`human-origin-og-card.html` makes `starfall-chapter-3-og.jpg` for the old chapter address, which now redirects
into the book. Open a card straight from the repository in a 1200×630 viewport and screenshot it. The notes on
them are quoted from the book's record, [`hoaac.json`](../games/robos-rts/book/hoaac.json).

## Quick start wizard (`/using-robos-wizard/`)

The home page hero links here ("New here? Click here for a quick start"), and so does the footer. A short
decision tree ends in a guide built for the visitor: the RobOS feature most likely to impress them, install
steps for their OS (plain words for non-technical visitors, source and agent setup for developers), the apps
to try first, the app suites, and what to read next. Every path includes the suites and how to install them.

All questions, personas, app cards and links live in `_data/quickstart.yml`; `assets/quickstart.js` only
walks the tree and renders. Answers are kept in the URL hash (`#tech=0&dev_goal=0&...`), so the back button
works and a finished guide can be shared. When you add or rename an app or page, update its entry there and
keep "Preview" on apps that still show sample data.

```mermaid
flowchart TD
  T{"Do you work in tech?"}
  T -- "I write software" --> DG{"What should RobOS do for you?"}
  T -- "I run systems" --> OPS["Which consoles do you juggle? (multi)"]
  T -- "Handy, but I don't code" --> G{"What brings you here?"}
  T -- "Keep it simple" --> G
  DG -- "Ship code with agents" --> AG{"Which coding agent?"}
  DG -- "Bring agents to my team" --> AG
  DG -- "Make games" --> CR{"How do you want to make it?"}
  DG -- "Play games" --> GK["What do you play? (multi)"]
  AG --> TM{"Alone or with a team?"}
  G -- "Home and family" --> HA["What do you need help with? (multi)"]
  G -- "Shop or business" --> BK{"What kind of business?"}
  G -- "Games to play" --> GK
  G -- "Make my own game" --> CR
  TM --> OS{"Which computer?"}
  OPS --> OS
  HA --> OS
  BK --> OS
  GK --> OS
  CR --> OS
  OS --> R["Guide: highlight, install, apps for you, suites, read next"]
```

![The quick start decision tree](assets/quickstart/decision-tree.jpg)

Personas at the end: `dev` (SDLC workflow), `lead` (governed agents), `ops` (consolidated consoles), `home`,
`business`, `gamer` and `creator`.

## Hero video

The hero on the home page is a recording of the real apps. Regenerate it with the steps in
`packages/robos-test/lib/lifecycle/README.md`; `publish-hero.js` writes `assets/hero/*` and
`_data/hero.json` (the step list and start times).

## Build apps guides (`/build-apps/`)

`build-apps/index.html` is the overview of the Task Planner, Task Implementer and Agent Code Review loop;
`solo.html` and `teams.html` are the two step-by-step guides. Their screenshots, `assets/build-apps/shots/*.jpg`,
are clean captures of the real apps driven through the same sample project as the hero recording, so regenerate
them rather than editing them by hand:

```bash
Xvfb :99 -screen 0 1920x1080x24 &
DISPLAY=:99 node packages/robos-test/demos/build-apps-guide-shots.js /tmp/guide --world=/home/dana/src
node packages/robos-test/demos/build-apps-guide-shots.js --publish /tmp/guide   # PNG -> site JPGs (needs Pillow)
```

`--only=agents,servers,gitprojects,planner,devcentral,implementer,review,reviewer` reruns part of the set, and
`--world` picks the folder the sample clone lives in, which shows in Git Projects. When an app's layout changes,
check the guide captions still match. The home-page tile image, `assets/build-apps/planner-tile.jpg`, is a crop of
the hero slide `03-planner-generated.jpg`.

## Godot 4 JRPG development course

The [Quest: Warrior Dragon course](https://rowbose.com/games/quest-warrior-dragon/development-guide/) reads the native RobOS eLearning lesson records from the learning package.
The site build stages those records with `scripts/stage-godot-jrpg-course.cjs`.
Edit the course in the learning package and keep the compatibility graph synchronized.

To refresh the downloadable PDF, build and serve the site, then run
`node scripts/print-godot-jrpg-guide.cjs http://127.0.0.1:4000`.
The script uses Playwright Chromium. Set `CHROME_BIN` to use an existing Chromium browser.

## The Commons (`/commons/`) and its whitepaper

`commons/index.html` is the page. Its tools come from `packages/kgraphit/commons`: `scripts/stage-kgraphit-petstore.cjs`
writes them to `kgraphit/commons/`, which is the address `kgbuild` downloads from, so those files must stay there. `/future/` and
`/kgraphit/commons/` redirect to the page.

`future/whitepaper.md` is the whitepaper, and
`future/skill-commons-whitepaper.pdf` is its PDF edition. The page and the PDF are built from the same
`whitepaper.md`, so edit that file and regenerate rather than touching the PDF.

```bash
scripts/build-future-whitepaper.sh   # figures (site/assets/future/*.svg) + the PDF
```

The figures are drawn by `scripts/future/figures.mjs` (a dark palette for the site, a light one,
`*-light.svg`, for print), so each diagram is a small diff when its claim changes. Needs node, pandoc and the
Playwright Chromium. Commit the regenerated SVGs and PDF (`.gitignore` allows this one PDF). When a figure
changes, update its `robos:FlowDiagram` Mermaid text in the `documentation` KGraph package as well.

## Contributor recruitment poster (`/contribute/poster/`)

`contribute/poster/index.html` (styled by `assets/contribute-poster.css`) is the printable US Letter (8.5×11 in)
flyer linked from `/contribute/`. It leads with a QR code for `https://rowbose.com/contribute/` and carries vector
QR codes for the six featured app suites on the landing page. Regenerate the QR SVGs, the print-ready PDF, the
high-resolution PNG and the Open Graph share card from that single source page:

```bash
node scripts/build-recruitment-poster.mjs
```

Needs `node` (20+), `qrencode` and headless Chrome (`CHROME_BIN` overrides `/usr/bin/google-chrome`). Commit the
regenerated `site/assets/contribute/**` assets and `site/contribute/poster/robos-recruitment-poster.pdf`.

## Web analytics

All pages using the shared site layout load `assets/analytics.js`. It installs
Cloudflare Web Analytics only on `rowbose.com` and `www.rowbose.com`; local previews
do not send analytics. The token is a public site identifier, not an API key.

View visits, page views and referrers in [Cloudflare Web Analytics](https://dash.cloudflare.com/?to=/:account/web-analytics).
Select `rowbose.com`. New traffic can take a few minutes to appear; traffic from
before installation is not recovered.

To replace the token, open **Manage site**, copy the `token` value from the JS
snippet into `assets/analytics.js`, and deploy. An empty token disables tracking.
Use manual JavaScript installation if the domain is proxied through Cloudflare
to avoid counting visits twice through automatic injection.
