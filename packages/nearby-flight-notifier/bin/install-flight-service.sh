#!/usr/bin/env bash
# Installs and enables the headless RobOS Nearby Flight Service (:19240) via systemd --user
# on a RobOS Server (e.g. 192.168.1.25).
# The service starts completely idle/unconfigured until configured from the client app.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
PKG_DIR="$(cd "$HERE/.." && pwd)"
PORT="${ROBOS_NEARBY_FLIGHT_PORT:-19240}"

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
mkdir -p "$UNIT_DIR" "$BIN_DIR" "$HOME/.config/robos"

chmod +x "$PKG_DIR/server.js" || true

cat > "$BIN_DIR/robos-nearby-flight-service" <<EOF
#!/usr/bin/env bash
export PATH="\$HOME/.local/bin:\$HOME/.local/share/robos/node/bin:/usr/local/bin:/usr/bin:/bin"
export ROBOS_NEARBY_FLIGHT_PORT="\${ROBOS_NEARBY_FLIGHT_PORT:-${PORT}}"
export ROBOS_NEARBY_FLIGHT_HOST="\${ROBOS_NEARBY_FLIGHT_HOST:-0.0.0.0}"
exec "${NODE_BIN}" "${PKG_DIR}/server.js" "\$@"
EOF
chmod +x "$BIN_DIR/robos-nearby-flight-service"

cat > "$UNIT_DIR/robos-nearby-flight.service" <<EOF
[Unit]
Description=RobOS Nearby Flight Service & Smart Speaker Overhead Notifier (:${PORT})
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
Environment="ROBOS_NEARBY_FLIGHT_PORT=${PORT}"
Environment="ROBOS_NEARBY_FLIGHT_HOST=0.0.0.0"
Environment="PATH=%h/.local/bin:%h/.local/share/robos/node/bin:/usr/local/bin:/usr/bin:/bin"
ExecStart="${NODE_BIN}" "${PKG_DIR}/server.js"
Restart=always
RestartSec=3
UMask=0022
NoNewPrivileges=true

[Install]
WantedBy=default.target
EOF

systemctl --user daemon-reload
systemctl --user enable robos-nearby-flight.service
systemctl --user restart robos-nearby-flight.service
loginctl enable-linger "$USER" 2>/dev/null || sudo -n loginctl enable-linger "$USER" 2>/dev/null || true

sleep 1
echo "✓ RobOS Nearby Flight Service active on 0.0.0.0:${PORT}"
curl -sS "http://127.0.0.1:${PORT}/api/health" || true
echo ""
systemctl --user status robos-nearby-flight.service --no-pager | head -n 14 || true
