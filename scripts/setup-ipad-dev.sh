#!/usr/bin/env bash
# scripts/setup-ipad-dev.sh
#
# Idempotent Linux (Ubuntu / Debian) setup script for building, signing, and
# sideloading native RobOS iPadOS apps directly over USB in Developer Mode
# using usbmuxd + libimobiledevice + xtool + Swift 6 (+ optional SideStore).
#
# Usage:
#   ./scripts/setup-ipad-dev.sh                  # Install core USB + xtool + Swift 6 toolchain
#   ./scripts/setup-ipad-dev.sh --check          # Non-mutating readiness check
#   ./scripts/setup-ipad-dev.sh --no-swift       # Skip Swiftly / Swift 6 toolchain install
#   ./scripts/setup-ipad-dev.sh --with-sidestore # Also cache SideStore.ipa + iloader AppImage
#   ./scripts/setup-ipad-dev.sh --pair           # Pair with the first USB-connected iPad

set -euo pipefail

XTOOL_VERSION="${ROBOS_XTOOL_VERSION:-1.26.0}"
SIDESTORE_VERSION="${ROBOS_SIDESTORE_VERSION:-0.6.4}"
ILOADER_VERSION="${ROBOS_ILOADER_VERSION:-v2.4.5}"
CACHE_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/robos/ipad/cache"

MODE="install"
WITH_SWIFT=1
WITH_SIDESTORE=0
DO_PAIR=0

for arg in "$@"; do
  case "$arg" in
    --check) MODE="check" ;;
    --install) MODE="install" ;;
    --no-swift) WITH_SWIFT=0 ;;
    --with-swift) WITH_SWIFT=1 ;;
    --with-sidestore) WITH_SIDESTORE=1 ;;
    --pair) DO_PAIR=1 ;;
    -h|--help)
      sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
  esac
done

SWIFTLY_ENV="${SWIFTLY_HOME_DIR:-$HOME/.local/share/swiftly}/env.sh"
if [[ -f "$SWIFTLY_ENV" ]]; then
  # shellcheck disable=SC1090
  . "$SWIFTLY_ENV"
fi
export PATH="$HOME/.local/share/swiftly/bin:/usr/local/bin:$PATH"

arch_uname="$(uname -m)"
case "$arch_uname" in
  x86_64|amd64) XTOOL_ARCH="x86_64"; ILOADER_ARCH="amd64" ;;
  aarch64|arm64) XTOOL_ARCH="aarch64"; ILOADER_ARCH="aarch64" ;;
  *) echo "Unsupported CPU architecture: $arch_uname" >&2; exit 1 ;;
esac

print_status() {
  echo "=== RobOS iPad Developer Mode — Linux Host Status ==="
  printf "  %-24s %s\n" "usbmuxd:" "$(command -v usbmuxd >/dev/null 2>&1 && echo "installed ($(systemctl is-active usbmuxd 2>/dev/null || echo 'socket-activated'))" || echo 'MISSING')"
  printf "  %-24s %s\n" "libimobiledevice:" "$(command -v ideviceinfo >/dev/null 2>&1 && echo "installed ($(command -v ideviceinfo))" || echo 'MISSING')"
  printf "  %-24s %s\n" "ideviceinstaller:" "$(command -v ideviceinstaller >/dev/null 2>&1 && echo "installed ($(command -v ideviceinstaller))" || echo 'MISSING')"
  printf "  %-24s %s\n" "xtool:" "$(command -v xtool >/dev/null 2>&1 && xtool --version 2>/dev/null || echo 'MISSING')"
  printf "  %-24s %s\n" "swift:" "$(command -v swift >/dev/null 2>&1 && swift --version 2>/dev/null | head -n 1 || echo 'MISSING')"
  if command -v xtool >/dev/null 2>&1; then
    printf "  %-24s %s\n" "Darwin iOS SDK:" "$(xtool sdk status 2>/dev/null | tr '\n' ' ' || echo 'Not installed')"
    printf "  %-24s %s\n" "Apple ID Auth:" "$(xtool auth status 2>/dev/null | tr '\n' ' ' || echo 'Logged out')"
  fi
  printf "  %-24s %s\n" "SideStore.ipa cache:" "$( [[ -f "$CACHE_DIR/SideStore.ipa" ]] && echo "$CACHE_DIR/SideStore.ipa" || echo 'not downloaded (optional)' )"
  echo ""
  echo "=== Connected USB iOS / iPadOS Devices ==="
  if command -v idevice_id >/dev/null 2>&1; then
    udids="$(idevice_id -l 2>/dev/null || true)"
    if [[ -n "$udids" ]]; then
      while IFS= read -r u; do
        [[ -z "$u" ]] && continue
        name="$(ideviceinfo -s -u "$u" -k DeviceName 2>/dev/null || echo 'iPad')"
        ver="$(ideviceinfo -s -u "$u" -k ProductVersion 2>/dev/null || echo '?')"
        prod="$(ideviceinfo -s -u "$u" -k ProductType 2>/dev/null || echo '?')"
        pair_msg="$(idevicepair -u "$u" validate >/dev/null 2>&1 && echo 'PAIRED' || echo 'NEEDS TRUST')"
        echo "  - $name ($prod, iPadOS $ver) [$pair_msg] UDID: $u"
      done <<< "$udids"
    else
      echo "  (No iPad detected over USB. Plug in your iPad and unlock the screen.)"
    fi
  fi
}

if [[ "$MODE" == "check" ]]; then
  print_status
  exit 0
fi

echo "[1/4] Installing Ubuntu/Debian USB, iOS lockdown & Swift build tools..."
if ! command -v ideviceinfo >/dev/null 2>&1 || ! command -v ideviceinstaller >/dev/null 2>&1 || ! command -v usbmuxd >/dev/null 2>&1; then
  sudo apt-get update -qq
  sudo apt-get install -y -qq usbmuxd libimobiledevice-utils ideviceinstaller python3-venv curl ca-certificates gnupg2 libcurl4-openssl-dev libxml2-dev libz3-dev pkg-config
fi
VENV_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/robos/ipad/venv"
if ! command -v pymobiledevice3 >/dev/null 2>&1; then
  sudo apt-get install -y -qq python3-venv >/dev/null 2>&1 || true
  python3 -m venv "$VENV_DIR"
  "$VENV_DIR/bin/pip" install -q --upgrade pip pymobiledevice3
  sudo ln -sf "$VENV_DIR/bin/pymobiledevice3" /usr/local/bin/pymobiledevice3
fi

echo "[2/4] Ensuring xtool ${XTOOL_VERSION} is installed at /usr/local/bin/xtool..."
current_xtool="$(command -v xtool >/dev/null 2>&1 && xtool --version 2>/dev/null || true)"
if [[ "$current_xtool" != *"${XTOOL_VERSION}"* ]]; then
  tmp_xt="$(mktemp -d)"
  curl -fL "https://github.com/xtool-org/xtool/releases/download/${XTOOL_VERSION}/xtool-${XTOOL_ARCH}.AppImage" \
    -o "$tmp_xt/xtool.AppImage"
  chmod +x "$tmp_xt/xtool.AppImage"
  (cd "$tmp_xt" && ./xtool.AppImage --appimage-extract >/dev/null)
  sudo rm -rf /opt/xtool
  sudo mv "$tmp_xt/squashfs-root" /opt/xtool
  sudo chmod -R a+rX /opt/xtool
  sudo ln -sf /opt/xtool/AppRun /usr/local/bin/xtool
  rm -rf "$tmp_xt"
fi

if [[ "$WITH_SWIFT" == "1" ]]; then
  echo "[3/4] Ensuring Swift 6 toolchain is installed via swiftly..."
  if ! command -v swift >/dev/null 2>&1; then
    tmp_sw="$(mktemp -d)"
    curl -fsSL "https://download.swift.org/swiftly/linux/swiftly-${XTOOL_ARCH}.tar.gz" -o "$tmp_sw/swiftly.tar.gz"
    tar -zxf "$tmp_sw/swiftly.tar.gz" -C "$tmp_sw"
    (
      cd "$tmp_sw"
      ./swiftly init --assume-yes --quiet-shell-followup \
        || ./swiftly init --assume-yes --quiet-shell-followup --platform ubuntu24.04
    )
    rm -rf "$tmp_sw"
    if [[ -x "$HOME/.local/share/swiftly/bin/swiftly" ]]; then
      "$HOME/.local/share/swiftly/bin/swiftly" link --assume-yes 2>/dev/null || true
    fi
    if [[ -f "$SWIFTLY_ENV" ]]; then
      # shellcheck disable=SC1090
      . "$SWIFTLY_ENV"
    fi
  fi
else
  echo "[3/4] Skipping Swift toolchain install (--no-swift)."
fi

if [[ "$WITH_SIDESTORE" == "1" ]]; then
  echo "[4/4] Caching SideStore ${SIDESTORE_VERSION} (7-day Free Apple ID on-device auto-refresh) & iloader ${ILOADER_VERSION}..."
  mkdir -p "$CACHE_DIR"
  if [[ ! -f "$CACHE_DIR/SideStore.ipa" ]]; then
    curl -fL "https://github.com/SideStore/SideStore/releases/download/${SIDESTORE_VERSION}/SideStore.ipa" \
      -o "$CACHE_DIR/SideStore.ipa"
  fi
  if [[ ! -f "$CACHE_DIR/iloader-linux-${ILOADER_ARCH}.AppImage" ]]; then
    curl -fL "https://github.com/nab138/iloader/releases/download/${ILOADER_VERSION}/iloader-linux-${ILOADER_ARCH}.AppImage" \
      -o "$CACHE_DIR/iloader-linux-${ILOADER_ARCH}.AppImage"
    chmod +x "$CACHE_DIR/iloader-linux-${ILOADER_ARCH}.AppImage"
  fi
else
  echo "[4/4] SideStore cache skipped (pass --with-sidestore to download SideStore.ipa & iloader)."
fi

if [[ "$DO_PAIR" == "1" ]] && command -v idevice_id >/dev/null 2>&1; then
  first_udid="$(idevice_id -l 2>/dev/null | head -n 1 || true)"
  if [[ -n "$first_udid" ]]; then
    echo "Pairing with iPad ($first_udid) — unlock your iPad and tap 'Trust' if prompted..."
    idevicepair -u "$first_udid" pair || true
  fi
fi

echo ""
print_status
echo ""
echo "Next interactive one-time steps (cannot be automated without your Apple ID + Xcode.xip):"
echo "  1. Enable Developer Mode on your iPad: Settings -> Privacy & Security -> Developer Mode -> ON (reboot & confirm)"
echo "  2. Download Xcode.xip from https://developer.apple.com/download/all/?q=Xcode using your free Apple ID"
echo "  3. Run 'xtool setup' in a terminal: choose [1] Password (free Apple ID) and point to your Xcode.xip"
echo "  4. Deploy RobOS iPad Hub directly to your iPad: ./packages/robos-cli/robos-ipad deploy hub"
