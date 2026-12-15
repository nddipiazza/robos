# iPadOS Developer Mode & Linux USB Host Setup

Set up Ubuntu/Debian Linux to talk to a physical iPad over USB (`usbmuxd`, `libimobiledevice`, `pymobiledevice3`, `xtool`, `Swift 6`), unhide the hidden iPadOS **Developer Mode** switch, verify `DevMode: ON`, and configure `xtool` Apple ID signing + `Xcode.xip` Darwin iOS SDK.

## Usage
- Install/verify Linux toolchain: `./scripts/setup-ipad-dev.sh --with-sidestore`
- Check device, pairing & live `DevMode` status: `./packages/robos-cli/robos-ipad doctor`
- Pair USB iPad: `./packages/robos-cli/robos-ipad pair`
- Unhide hidden Developer Mode menu in iPad Settings: `./packages/robos-cli/robos-ipad reveal-dev-mode`
- Launch RobOS iPad Studio GUI: `electron packages/robos-ipad`
