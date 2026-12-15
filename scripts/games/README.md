# Standalone game distribution

`site/_data/games.json` maps public pages to Godot projects and executable names.
The shared download includes add direct Windows, Linux and macOS downloads to
each game page. `game-downloads.js` selects the visitor's OS, preserves explicit
platform links and checks release availability. Mobile visitors see desktop choices.
Party Game uses App Manager because its TV and agent integrations require RobOS.

The `Standalone game downloads` workflow verifies official Godot downloads,
imports a clean copy of each project, exports native games, and starts the native
Windows and Linux exports headlessly. It publishes the complete set to
`games-v<VERSION>` only when all builds pass. Published assets are immutable:
bump `VERSION` for a different build. Logs and build provenance are retained.

Local Windows build (set `NSIS_BIN` to an installed NSIS compiler for the installer):

```powershell
node scripts/games/setup.cjs
$env:GODOT_BIN = '<path printed by setup>'
$env:NSIS_BIN = 'C:/Program Files (x86)/NSIS/makensis.exe'
node scripts/games/build.cjs quest-warrior-dragon windows
node --test scripts/games/*.test.cjs
```

Outputs are in `release/games/`. The installer runs per user, adds launchers and
an uninstall entry, and offers to play after installation. Uninstall removes only
packaged files and leaves Godot user saves intact. Portable ZIPs include the game
runtime and data; no editor or developer tools are needed.

For itch.io, create a free downloadable project, mark its actual development
status and AI disclosure, upload the same installers/ZIPs, add real gameplay
screenshots and player instructions, and publish. Set `itch_url` only after
verifying that the public storefront works. Keep platform tags accurate.
Existing itch.io projects can also be updated with
`butler push <game.zip> nddipiazza/<slug>:windows --userversion <VERSION>`.
See https://itch.io/docs/butler/pushing.html for authentication and channel names.

## Standalone campaign editions

A game entry in `site/_data/games.json` may set `cartridge` to stage the Tabletop
engine as a standalone edition of one campaign: staging sets the product title
and default cartridge, retains that cartridge's movies and excludes other
campaigns. `release_prefix` puts it in its own immutable release group (set
`GAME_RELEASE_PREFIX` when running `build-all.cjs` or `publish.cjs` locally),
and `web: true` adds a Web package. An optional `version` pins a product
independently of the app suite's `VERSION`. All games within one release group
must use the same version. No standalone edition is currently published.

The Web ZIP has `index.html` at its root and uses Godot's single-threaded
Compatibility renderer. Native TCP telemetry is disabled on Web. It runs
without a server-side AI service or cross-origin isolation headers. Upload it
as an HTML game on itch.io, mark the ZIP as playable in-browser and use a
click-to-launch fullscreen player. Keep desktop downloads as platform-tagged
files. Desktop browsers with mouse and keyboard are the supported web target.

For the Rowbose browser player, copy `web_embed_url` from itch.io's
**Distribute → Embed game** code generator. Use its `itch.io/embed-upload/…`
URL; the raw `html-classic.itch.zone` asset URL rejects external hotlinks.

Verification: open the exported HTML through an HTTP server, commence the quest,
complete spell selection, roll movement dice and move a hero. Check browser
errors, and check the final itch.io player after publishing.

Cutscenes use the bundled 720p Ogg Theora movies on desktop and Web. Only a real
headless display skips playback; exported-template status is not a headless
signal. Existing skip/finish callbacks resume the campaign. Plain ASCII `X`
labels are used for dialog close buttons and the canvas-drawn close control.

Standalone campaign menus hide the full Tabletop quest selector and reject quest
switches before changing campaign state or saved progress. Each build checks
that a rejected switch preserves an isolated save and that the save can reload.
Native builds also send an intentionally fragmented UTF-8 HTTP request to the
exported game's control server, verifying that it waits for the complete body.
The packaged Windows campaign was checked through all three Hydra victories
and quest completion with the existing autonomous campaign test. This headless
check verifies game state; it does not replace browser cutscene and input checks.
