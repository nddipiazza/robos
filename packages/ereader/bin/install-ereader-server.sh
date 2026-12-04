#!/usr/bin/env bash
# Installs and enables RobOS eReader on a RobOS Server (e.g. 192.168.1.25):
#   1. Always-on headless RobOS eReader Web + Calibre/OPDS Server (:19236) via systemd --user (`robos-ereader-server.service`)
#   2. Auto-indexes `/downloads/books` (or $ROBOS_BOOKS_DIR) on the filesystem
#   3. Installs CLI shims (`~/.local/bin/robos-ereader`, `~/.local/bin/robos-ereader-server`)
#   4. Installs GNOME Desktop & App Launcher `.desktop` entry when an Electron runtime is available
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
EREADER_PKG="$(cd "$HERE/.." && pwd)"
ROBOS_ROOT="$(cd "$EREADER_PKG/../.." && pwd)"
PORT="${ROBOS_EREADER_PORT:-19236}"
BOOKS_DIR="${ROBOS_BOOKS_DIR:-/downloads/books}"

NODE_BIN="${ROBOS_NODE_BIN:-}"
if [ -z "$NODE_BIN" ]; then
  if [ -x "$HOME/.local/share/robos/node/bin/node" ]; then
    NODE_BIN="$HOME/.local/share/robos/node/bin/node"
  else
    NODE_BIN="$(command -v node || true)"
  fi
fi

if [ -z "$NODE_BIN" ] || [ ! -x "$NODE_BIN" ]; then
  echo "Error: Node.js 20+ binary not found." >&2
  exit 1
fi

UNIT_DIR="$HOME/.config/systemd/user"
BIN_DIR="$HOME/.local/bin"
APPS_DIR="$HOME/.local/share/applications"
mkdir -p "$UNIT_DIR" "$BIN_DIR" "$APPS_DIR" "$HOME/.config/robos"

chmod +x "$EREADER_PKG/server.js" "$EREADER_PKG/bin/robos-ereader.js" || true
ln -sf "$EREADER_PKG/bin/robos-ereader.js" "$BIN_DIR/robos-ereader-cli"

cat > "$BIN_DIR/robos-ereader-server" <<EOF
#!/usr/bin/env bash
export PATH="\$HOME/.local/bin:\$HOME/.local/share/robos/node/bin:/usr/local/bin:/usr/bin:/bin"
export ROBOS_EREADER_PORT="\${ROBOS_EREADER_PORT:-${PORT}}"
exec "${NODE_BIN}" "${EREADER_PKG}/server.js" "\$@"
EOF
chmod +x "$BIN_DIR/robos-ereader-server"

# Find shared or local Electron binary for GUI launches
ELECTRON_BIN=""
for cand in \
  "$EREADER_PKG/node_modules/.bin/electron" \
  "$ROBOS_ROOT/packages/movie-player/node_modules/.bin/electron" \
  "$ROBOS_ROOT/packages/audio-player/node_modules/.bin/electron" \
  "$ROBOS_ROOT/packages/app-launcher/node_modules/.bin/electron" \
  "$(command -v electron || true)"; do
  if [ -n "$cand" ] && [ -x "$cand" ]; then
    ELECTRON_BIN="$cand"
    break
  fi
done

if [ -n "$ELECTRON_BIN" ]; then
  cat > "$BIN_DIR/robos-ereader" <<EOF
#!/usr/bin/env bash
set -e
export PATH="\$HOME/.local/bin:\$HOME/.local/share/robos/node/bin:\$PATH"
export XDG_RUNTIME_DIR="/run/user/\$(id -u)"
export DBUS_SESSION_BUS_ADDRESS="\${DBUS_SESSION_BUS_ADDRESS:-unix:path=\$XDG_RUNTIME_DIR/bus}"
if [ -z "\$DISPLAY" ]; then
  GPID="\$(pgrep -u "\$(id -u)" gnome-shell 2>/dev/null | head -n 1 || true)"
  if [ -n "\$GPID" ] && [ -r "/proc/\$GPID/environ" ]; then
    GDISP="\$(tr '\0' '\n' < "/proc/\$GPID/environ" | sed -n 's/^DISPLAY=//p' | head -n 1)"
    GAUTH="\$(tr '\0' '\n' < "/proc/\$GPID/environ" | sed -n 's/^XAUTHORITY=//p' | head -n 1)"
    [ -n "\$GDISP" ] && export DISPLAY="\$GDISP"
    [ -n "\$GAUTH" ] && [ -f "\$GAUTH" ] && export XAUTHORITY="\$GAUTH"
  fi
fi
export DISPLAY="\${DISPLAY:-:0}"
export CHROME_DESKTOP="robos-ereader.desktop"
cd "${EREADER_PKG}"
exec "${ELECTRON_BIN}" "${EREADER_PKG}" --no-sandbox --disable-gpu --disable-dev-shm-usage "\$@"
EOF
  chmod +x "$BIN_DIR/robos-ereader"

  cat > "$APPS_DIR/robos-ereader.desktop" <<EOF
[Desktop Entry]
X-RobOS-App=true
Version=1.0
Type=Application
Name=RobOS eReader
Comment=Plex-like eBook, PDF & Amazon Kindle reader with Calibre SDK, OPDS 1.2 & RobOS Server sync
Exec=$BIN_DIR/robos-ereader
Icon=$EREADER_PKG/icon.svg
Path=$EREADER_PKG
Terminal=false
Categories=Office;Viewer;Literature;
Keywords=ebook;epub;pdf;kindle;azw3;mobi;calibre;opds;ereader;books;plex;robos;
X-RobOS-Category=Tools
StartupWMClass=robos-ereader
StartupNotify=true
EOF
  chmod +x "$APPS_DIR/robos-ereader.desktop"
  if [ -d "$HOME/Desktop" ]; then
    cp "$APPS_DIR/robos-ereader.desktop" "$HOME/Desktop/robos-ereader.desktop"
    chmod +x "$HOME/Desktop/robos-ereader.desktop"
    gio set "$HOME/Desktop/robos-ereader.desktop" metadata::trusted true 2>/dev/null || true
  fi
  update-desktop-database "$APPS_DIR" 2>/dev/null || true
fi

# Ensure `/downloads/books` (if present) is registered in `~/.config/robos/ereader-folders.json`
if [ -d "$BOOKS_DIR" ]; then
  "$NODE_BIN" "$EREADER_PKG/bin/robos-ereader.js" add-folder "$BOOKS_DIR" || true
fi

cat > "$UNIT_DIR/robos-ereader-server.service" <<EOF
[Unit]
Description=RobOS eReader Web, Calibre Content Server & OPDS 1.2 (:${PORT})
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
Environment="ROBOS_EREADER_PORT=${PORT}"
Environment="ROBOS_EREADER_HOST=0.0.0.0"
Environment="PATH=%h/.local/bin:%h/.local/share/robos/node/bin:/usr/local/bin:/usr/bin:/bin"
ExecStart="${NODE_BIN}" "${EREADER_PKG}/server.js"
Restart=always
RestartSec=3
UMask=0022
NoNewPrivileges=true

[Install]
WantedBy=default.target
EOF

systemctl --user daemon-reload
systemctl --user enable robos-ereader-server.service
systemctl --user restart robos-ereader-server.service
loginctl enable-linger "$USER" 2>/dev/null || sudo -n loginctl enable-linger "$USER" 2>/dev/null || true

echo "✓ RobOS eReader Server active on 0.0.0.0:${PORT} (OPDS: http://127.0.0.1:${PORT}/opds)"
systemctl --user status robos-ereader-server.service --no-pager | head -n 14 || true
