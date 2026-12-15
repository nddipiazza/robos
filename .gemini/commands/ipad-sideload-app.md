# Build, Sign & Sideload RobOS Apps to iPad from Linux

Generate, cross-compile, sign, and sideload native Swift 6 / SwiftUI RobOS apps (`RobOSiPadHub`, `RobOSSmartHome`, `RobOSMediaReader`) or `SideStore.ipa` directly from Linux to a Developer Mode iPad over USB (`xtool`), track Free Apple ID 3-slot / 7-day leases, and serve zero-expiry `.mobileconfig` WebClips (`:19238`).

## Usage
- Generate Swift 6 `xtool` projects: `./packages/robos-cli/robos-ipad generate all`
- Compile, sign & sideload `RobOSiPadHub` (1 Free slot): `./packages/robos-cli/robos-ipad deploy hub`
- Sideload `SideStore.ipa` for 7-day Wi-Fi auto-refresh: `./packages/robos-cli/robos-ipad sidestore`
- Check 3-slot & 7-day certificate leases: `./packages/robos-cli/robos-ipad leases`
- Export or serve zero-expiry Home Screen WebClips: `./packages/robos-cli/robos-ipad mobileconfig` or `./packages/robos-cli/robos-ipad serve`
- Run tests: `node --test packages/robos-lib/ipad-engine.test.cjs packages/robos-test/tests/robos-ipad/robos-ipad.test.js`
