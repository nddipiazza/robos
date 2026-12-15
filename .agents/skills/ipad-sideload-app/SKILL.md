---
name: ipad-sideload-app
description: Generate, cross-compile, sign, and sideload native Swift 6 / SwiftUI RobOS apps (RobOSiPadHub, RobOSSmartHome, RobOSMediaReader) or custom .ipa packages (SideStore) onto a Developer Mode iPad directly from Linux via xtool, manage Free Apple ID 3-slot / 7-day leases, and serve zero-expiry .mobileconfig Home Screen WebClips (:19238).
---

# Build, Sign & Sideload RobOS Apps to iPad from Linux

Cross-compile Swift 6 / SwiftUI RobOS iPadOS applications on Linux with `xtool`, sign and deploy them over USB with a Free or Paid Apple ID (`packages/robos-ipad`, `packages/robos-lib/ipad-engine.js`, `packages/robos-cli/robos-ipad`), manage Free Apple ID 3-app / 7-day certificate limits with `SideStore`, and publish zero-expiry `.mobileconfig` Home Screen WebClips (`:19238`).

## Input

`$ARGUMENTS` — Action and template/target:
- `deploy [voice-assistant|hub|smart-home|media-reader]` — Generate SwiftPM project, cross-compile (or download verified unsigned CI `.ipa` if local `Xcode.xip` Darwin SDK is not installed), sign locally with the user's Apple ID, and sideload over USB
- `generate [voice-assistant|hub|smart-home|media-reader|all]` — Write valid `xtool` Swift 6 project(s) into `~/.local/share/robos/ipad/projects/`
- `build [voice-assistant|hub|smart-home|media-reader]` — Compile `.ipa` artifact into `<projectDir>/xtool/` (`xtool dev build --ipa`)
- `install-ipa <path.ipa>` — Sign and sideload any pre-built `.ipa` onto the connected iPad (`xtool install`)
- `sidestore` — Ensure `SideStore.ipa` is cached and sideload it for on-device 7-day Wi-Fi auto-refresh
- `mobileconfig [--out robos-apps.mobileconfig]` — Generate zero-expiry Home Screen WebClips profile (or serve on `:19238`)

## Architecture & Critical `xtool` / Apple Signing Rules

1. **Free Apple ID 3-Slot & 7-Day Expiry Strategy**:
   - Personal (Free) Apple IDs allow **at most 3 active sideloaded `.ipa` bundle IDs per device** and issue **7-day provisioning profiles**.
   - **Never burn a separate `.ipa` slot per RobOS web app**:
     - **Slot 1 — `RobOSiPadHub` (`com.robos.ipad.hub`)**: Consolidates all RobOS iPad apps into **one** native SwiftUI `NavigationSplitView` app (`RobOS Media :19234`, `RobOS eReader :19236`, **offline native Wi-Fi Smart Home** via `Network.NWConnection` UDP `:38899` WiZ + HTTP `:80` WLED, `Shopping Lists :19225`, `Dashboards :19210`, `Calendar :19226`, `Game Theater :19228`).
     - **Slot 2 *(Optional)* — `SideStore` (`com.SideStore.SideStore`)**: Re-signs `RobOSiPadHub` directly on the iPad over Wi-Fi so apps never expire after 7 days.
     - **Slot 3 *(Optional)* — `RobOSSmartHome` or `RobOSMediaReader`**: Dedicated standalone native app or custom dev slot.
     - **0 Slots / Never Expires — `.mobileconfig` WebClips (`com.apple.webClip.managed`)**: Served from `http://<HOST-IP>:19238/robos-apps.mobileconfig` to place full-screen chromeless icons directly on the iPad Home Screen with zero expiry and zero slot cost.
   - Note: `xtool` automatically prefixes bundle IDs with a team-unique prefix (e.g. `XTL-XXXX.com.robos.ipad.hub`) when signing for Free Apple IDs so global App ID collisions never occur.

2. **`xtool 1.24+` SwiftPM Project Contract (`packages/robos-lib/ipad-engine.js`)**:
   - **`Package.swift` MUST declare a single `.library` product — NOT `.executableTarget`**:
     ```swift
     // swift-tools-version: 6.0
     import PackageDescription
     let package = Package(
         name: "RobOSiPadHub",
         platforms: [.iOS(.v17), .macOS(.v14)],
         products: [
             .library(name: "RobOSiPadHub", targets: ["RobOSiPadHub"]),
         ],
         targets: [
             .target(name: "RobOSiPadHub"),
         ]
     )
     ```
     `xtool`'s `Planner`/`Packer` wraps that single library target (which contains `@main struct RobOSiPadHubApp: App`) into the iOS `.app` / `.ipa` bundle.
   - **`xtool.yml` Schema**:
     ```yaml
     version: 1
     bundleID: com.robos.ipad.hub
     infoPath: Info.plist
     iconPath: Resources/AppIcon.png
     ```
   - **Opaque 24-Bit RGB App Icon Requirement**: Apple rejects iOS primary icons that contain an alpha channel (RGBA). `buildIpadAppIconPng()` in `packages/robos-lib/ipad-engine.js` generates a pure 24-bit opaque RGB PNG (`IHDR` color type `2`) at `1024x1024`.
   - **iPadOS Multitasking & Local LAN `Info.plist` Keys**:
     - Include all 4 orientations in both `UISupportedInterfaceOrientations` and `UISupportedInterfaceOrientations~ipad`, plus `UIRequiresFullScreen = false` so iPad Split View and Stage Manager work.
     - Include `NSLocalNetworkUsageDescription` and `NSAppTransportSecurity` (`NSAllowsLocalNetworking = true`, `NSAllowsArbitraryLoads = true`, `NSAllowsArbitraryLoadsInWebContent = true`) so `WKWebView` and `URLSession` can reach `http://192.168.x.x:<port>` on the local network.
   - **Swift 6 Concurrency Hygiene**: Use `// swift-tools-version: 5.10` when mixing Objective-C callback APIs (`AVAudioEngine.installTap`, `SFSpeechRecognizer`, `NWConnection`, `AVAudioPlayerDelegate`), split pure cross-platform logic (`Foundation` + POSIX sockets) into a `*Core` target with `XCTest` unit tests runnable on Ubuntu Linux via `swift test`, and guard iOS-only imports with `#if canImport(UIKit)` / `#if os(iOS)`.

3. **Zero-`Xcode.xip` Hybrid Unsigned `.ipa` CI + Local Linux Apple ID Signing**:
   - Downloading a 12 GB `Xcode.xip` onto a Linux workstation is optional!
   - `.github/workflows/ipad-apps.yml` runs on `macos-15`, executes `swift test` on `packages/robos-assistant-ios`, compiles unsigned `arm64-apple-ios` `.ipa` packages (`xtool dev build -c release --ipa` — zero Apple credentials in CI!) via `scripts/ipad/build-and-stage-ipas.cjs`, and publishes `RobOSAssistant.ipa`, `RobOSiPadHub.ipa`, `RobOSSmartHome.ipa`, and `RobOSMediaReader.ipa` to the `ipad-apps-latest` GitHub Release (`scripts/ipad/publish-ipas.cjs`).
   - When `robos-ipad deploy <template>` runs on Linux and `Darwin iOS SDK` is not installed locally, `packages/robos-lib/ipad-engine.js` automatically downloads the unsigned `.ipa` into `~/.local/share/robos/ipad/cache/` and invokes `xtool install <cached.ipa> -u <UDID>`, which signs the Mach-O binary **locally on Linux** using the user's own `xtool auth` Apple ID and installs it straight onto the USB-connected iPad!

## Procedure

1. **Check Readiness (`DevMode: ON`, `xtool` Auth & Darwin SDK)**:
   ```bash
   ./packages/robos-cli/robos-ipad doctor
   ```
   *(If `DevMode: OFF` or `xtool` is logged out, follow the `ipad-developer-mode` skill first.)*

2. **Deploy `RobOS Voice` (`voice-assistant`) or `RobOSiPadHub` (`hub`) Over USB**:
   ```bash
   # Sign locally with your Apple ID and install RobOS Voice Assistant onto the connected iPad
   ./packages/robos-cli/robos-ipad deploy voice-assistant

   # Or generate & deploy RobOSiPadHub / RobOSSmartHome / RobOSMediaReader
   ./packages/robos-cli/robos-ipad generate all
   ./packages/robos-cli/robos-ipad deploy hub
   ```
   - **First-Install Developer Certificate Trust on iPad**: Before launching the sideloaded app the very first time, open **Settings → General → VPN & Device Management** on the iPad, tap your Apple ID under **Developer App**, and tap **Trust**.
   - **Free Apple ID `XTL-<TEAM_ID>.` Bundle ID Prefix & `.app` Folder Display Name**: When `xtool install` provisions an `.ipa` under a Free Apple ID, it prefixes the bundle identifier with `XTL-<TEAM_ID>.` (for example `XTL-96DC322WXJ.com.robos.ipad.assistant`). Because SwiftPM module names cannot contain spaces, `scripts/ipad/build-and-stage-ipas.cjs` renames `Payload/<Module>.app` to `Payload/<DisplayName>.app` (e.g. `Payload/RobOS Voice Assistant.app`) and injects `en.lproj/InfoPlist.strings` so both the Home Screen and **Settings → General → VPN & Device Management** display `RobOS Voice Assistant` instead of CamelCase `RobOSAssistant`.
   - **Updating an App Currently Open in the Foreground (`installcoordinationd` Hold vs `0xe8008025` Trust Desync)**:
     - On iPadOS 17+ / 26+, running `xtool install` while the app is open in the foreground pauses at `[Installing] 100%` waiting for the foreground app to close — simply ask the user to **return to the Home Screen (or swipe the app closed)** so `xtool install` upgrades in-place while preserving certificate trust and permissions.
     - **NEVER `ideviceinstaller uninstall` the last/only app signed by a Free Apple ID certificate just to push an update**: deleting the last app for a certificate causes `libmis.dylib` to reset trust (`0xe8008025: Needs Explicit User Trust`) while `profiled` / `Settings` still caches the certificate as already trusted (hiding the blue **Trust** button until the iPad is rebooted via `pymobiledevice3 diagnostics restart`).
     - **Zero-Touch Hot-Reload Over USB (`dvt pkill` → `xtool install` → `dvt launch`)**: Once the Personalized Developer Disk Image is mounted (`pymobiledevice3 mounter auto-mount --udid <UDID>`), you can hot-reload an open foreground app in ~12 seconds **without** touching the iPad screen, resetting developer trust, or wiping permissions/data:
       1. `pymobiledevice3 developer dvt pkill <ExecutableName> --udid <UDID>` (closes the foreground process so `installcoordinationd` never blocks at `[Installing] 100%`)
       2. `./packages/robos-cli/robos-ipad deploy <template> --udid <UDID>` (upgrades in-place via `xtool install`)
       3. `pymobiledevice3 developer dvt launch XTL-<TEAM_ID>.<bundleID> --udid <UDID>` (relaunches the updated app straight onto the iPad screen)

3. **Optional — Install `SideStore` or Zero-Expiry Home Screen WebClips**:
   ```bash
   # Sideload SideStore.ipa for on-device 7-day Wi-Fi auto-refresh
   ./packages/robos-cli/robos-ipad sidestore

   # Inspect Free Apple ID 3-slot usage & 7-day countdowns
   ./packages/robos-cli/robos-ipad leases

   # Serve zero-expiry WebClips & SideStore links on http://<HOST-IP>:19238
   ./packages/robos-cli/robos-ipad serve
   ```

4. **Extending RobOS iPad Apps & Cross-Platform Swift Concurrency Rules**:
   - To add a new RobOS web service tile to both `RobOSiPadHub` and the `.mobileconfig` WebClips profile, add an entry to `ROBOS_WEB_EXPERIENCES` in `packages/robos-lib/ipad-engine.js`.
   - For full multi-target apps like `packages/robos-assistant-ios`, keep platform-neutral core logic (`RobOSAssistantCore`) testable on Linux via `swift test`, and guard Apple frameworks (`SwiftUI`, `AVFoundation`, `Speech`, `Network`, `Security`) with `#if canImport(...)`.
   - **`@MainActor` + Realtime Audio / `NWListener` Isolation Rule (Xcode 16 / Swift 6)**: When an `@MainActor` `ObservableObject` coordinator bridges to `nonisolated` `NWListener` HTTP handlers or `AVAudioEngine` tap callbacks, never read `@MainActor` `var` properties from `nonisolated` methods. Encapsulate shared snapshots and echo-gate timestamps in a `private final class SnapshotBox: @unchecked Sendable` protected by `NSLock`, store it as `nonisolated private let snapshotBox`, and mark cross-actor completion closures `@Sendable`.
   - **iPadOS `AVAudioSession`, `SFSpeechRecognizer` & Local Network Gotchas**:
     - Never use `AVAudioSession.Mode.measurement` for voice dictation on iPad — it disables Apple's MEMS microphone pre-amp and 4-mic beamforming (~24 dB drop, idle `maxAbs: 9`). Use `mode: .default` with soft-clipped pre-gain.
     - Do not force `SFSpeechAudioBufferRecognitionRequest.requiresOnDeviceRecognition = true`; `supportsOnDeviceRecognition` reflects chip capability even before the 150 MB offline Siri/Dictation MobileAsset finishes downloading, causing immediate `kAFAssistantErrorDomain` failure. Leave `requiresOnDeviceRecognition = false` and auto-restart `recognitionTask` on `isFinal` or transient errors.
     - On first launch, iPadOS blocks LAN sockets until the user taps **Allow** on the Local Network prompt — always re-trigger Wi-Fi subnet discovery from a background heartbeat whenever `serverState != .CONNECTED` so the app self-heals to the RobOS Server (e.g. `192.168.1.25:19188`) automatically.
   - **Primary App Icons & `CFBundleDisplayName` Length (`<= 15` chars)**:
     - Primary app icons (`Resources/AppIcon.png`) must be opaque 24-bit RGB PNG (color type `2`, no alpha channel).
     - Keep `CFBundleDisplayName` `<= 15` characters (for example `Voice Assistant`) if you want spaces preserved under the 68pt iPad Home Screen icon: iOS/iPadOS SpringBoard (`SBIconLabelImageParametersBuilder`) automatically strips spaces from wider strings (and even a 15-character label temporarily loses its space while the blue "recently updated" dot `•` is shown next to it — launching the app once via `dvt launch` clears the blue dot and restores `"Voice Assistant"` with its space; verify visually anytime with `pymobiledevice3 developer dvt screenshot /tmp/ipad.png --udid <UDID>`).

## Validation

- Run unit and registration tests:
  ```bash
  node --test packages/robos-lib/ipad-engine.test.cjs packages/robos-test/tests/robos-ipad/robos-ipad.test.js
  ```
- Verify generated SwiftPM manifest validity under Swift 6:
  ```bash
  (cd ~/.local/share/robos/ipad/projects/RobOSiPadHub && ~/.local/share/swiftly/bin/swift package describe)
  ```
- Confirm installed app appears on the physical iPad via `ideviceinstaller -u <UDID> list` and `./packages/robos-cli/robos-ipad leases`.
