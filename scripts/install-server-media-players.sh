#!/usr/bin/env bash
# Install & enable persistent systemd user services on a RobOS Server (e.g. plexbigass)
# so RobOS Audio Player, RobOS Movie Player, and RobOS eBook Server (eReader :19236)
# stay running 24/7 and respond immediately to Voice ("Commander") & Cast commands.
set -euo pipefail

ROBOS_ROOT="${ROBOS_ROOT:-$HOME/source/robos}"
ELECTRON_BIN="${ELECTRON_BIN:-$ROBOS_ROOT/packages/app-launcher/node_modules/electron/dist/electron}"
NODE_BIN="${NODE_BIN:-$HOME/.local/share/robos/node/bin/node}"
SYSTEMD_USER_DIR="$HOME/.config/systemd/user"
WRAPPER_BIN="$HOME/.local/bin/robos-server-electron-launch.sh"

if [[ ! -x "$ELECTRON_BIN" ]]; then
  echo "ERROR: Electron binary not found at $ELECTRON_BIN" >&2
  exit 1
fi
if [[ ! -x "$NODE_BIN" ]]; then
  NODE_BIN="$(command -v node)"
fi

mkdir -p "$SYSTEMD_USER_DIR" "$HOME/.local/bin"

# Ensure movie-player can resolve castv2-client & music-metadata (reuse audio-player node_modules if missing)
if [[ ! -d "$ROBOS_ROOT/packages/movie-player/node_modules" && -d "$ROBOS_ROOT/packages/audio-player/node_modules" ]]; then
  ln -s "$ROBOS_ROOT/packages/audio-player/node_modules" "$ROBOS_ROOT/packages/movie-player/node_modules"
fi

# Shared launcher wrapper that resolves the server's active GNOME/X11 DISPLAY & XAUTHORITY
cat > "$WRAPPER_BIN" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
APP_DIR="$1"
APP_ID="$2"
ELECTRON_BIN="${ELECTRON_BIN:-$HOME/source/robos/packages/app-launcher/node_modules/electron/dist/electron}"

SHELL_PID="$(pgrep -u "$USER" gnome-shell | head -n 1 || true)"
DISP=""
XAUTH=""
if [[ -n "$SHELL_PID" && -r "/proc/$SHELL_PID/environ" ]]; then
  DISP="$(tr '\0' '\n' < "/proc/$SHELL_PID/environ" | grep '^DISPLAY=' | cut -d= -f2 || true)"
  XAUTH="$(tr '\0' '\n' < "/proc/$SHELL_PID/environ" | grep '^XAUTHORITY=' | cut -d= -f2 || true)"
fi
export DISPLAY="${DISP:-:1}"
export XAUTHORITY="${XAUTH:-/run/user/$(id -u)/gdm/Xauthority}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=/run/user/$(id -u)/bus}"

exec "$ELECTRON_BIN" \
  "$APP_DIR" \
  --no-sandbox \
  --disable-gpu \
  --disable-dev-shm-usage \
  --user-data-dir="$HOME/.config/robos/electron/$APP_ID"
EOF
chmod +x "$WRAPPER_BIN"

cat > "$SYSTEMD_USER_DIR/robos-audio-player.service" <<EOF
[Unit]
Description=RobOS Audio Player Server & Google Cast Engine
After=graphical-session.target network-online.target robos-media-server.service
Wants=network-online.target robos-media-server.service

[Service]
Type=simple
Environment="ELECTRON_BIN=$ELECTRON_BIN"
Environment="PATH=%h/.local/bin:%h/.local/share/robos/node/bin:/usr/local/bin:/usr/bin:/bin"
ExecStart=$WRAPPER_BIN $ROBOS_ROOT/packages/audio-player audio-player
Restart=always
RestartSec=4

[Install]
WantedBy=default.target
EOF

cat > "$SYSTEMD_USER_DIR/robos-movie-player.service" <<EOF
[Unit]
Description=RobOS Movie Player Server & Cinema Cast Engine
After=graphical-session.target network-online.target robos-media-server.service
Wants=network-online.target robos-media-server.service

[Service]
Type=simple
Environment="ELECTRON_BIN=$ELECTRON_BIN"
Environment="PATH=%h/.local/bin:%h/.local/share/robos/node/bin:/usr/local/bin:/usr/bin:/bin"
ExecStart=$WRAPPER_BIN $ROBOS_ROOT/packages/movie-player movie-player
Restart=always
RestartSec=4

[Install]
WantedBy=default.target
EOF

# Ensure eBook / eReader Server (:19236) unit exists and is enabled
if [[ ! -f "$SYSTEMD_USER_DIR/robos-ereader-server.service" ]]; then
  cat > "$SYSTEMD_USER_DIR/robos-ereader-server.service" <<EOF
[Unit]
Description=RobOS eReader Web, Calibre Content Server & OPDS 1.2 (:19236)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
Environment="ROBOS_EREADER_PORT=19236"
Environment="ROBOS_EREADER_HOST=0.0.0.0"
Environment="PATH=%h/.local/bin:%h/.local/share/robos/node/bin:/usr/local/bin:/usr/bin:/bin"
ExecStart="$NODE_BIN" "$ROBOS_ROOT/packages/ereader/server.js"
Restart=always
RestartSec=3
UMask=0022
NoNewPrivileges=true

[Install]
WantedBy=default.target
EOF
fi

systemctl --user daemon-reload
systemctl --user enable --now robos-audio-player.service robos-movie-player.service robos-ereader-server.service robos-media-server.service
echo "Enabled and started: robos-audio-player.service, robos-movie-player.service, robos-ereader-server.service, robos-media-server.service"
