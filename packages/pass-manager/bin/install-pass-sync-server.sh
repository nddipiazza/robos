#!/usr/bin/env bash
# Installs the RobOS Pass Sync server on a RobOS Server (e.g. 192.168.1.25):
#   1. Copies packages/pass-manager/server to ~/.local/share/robos/pass-sync-server
#   2. Creates the pairing token (~/.config/robos/pass-sync-server/server-token, mode 0600)
#   3. Enables the always-on `robos-pass-sync-server.service` systemd --user unit (:19237)
#   4. Installs `~/.local/bin/robos-pass-sync-server` (run with --print-token to pair a device)
#
# Environment:
#   ROBOS_PASS_SYNC_PORT   listen port            (default 19237)
#   ROBOS_PASS_SYNC_HOST   listen address         (default 0.0.0.0 so LAN devices can sync;
#                                                   use 127.0.0.1 behind App Mesh / a tunnel)
#   ROBOS_PASS_SYNC_TLS_CERT / ROBOS_PASS_SYNC_TLS_KEY   serve HTTPS with this cert and key
#   ROBOS_PASS_SYNC_MAX_REVISIONS                        revisions kept per vault (default 25)
#   ROBOS_PASS_SYNC_DRIVE_POLL_SECONDS                   how often mirrored Google Drive files are
#                                                        checked for phone edits (default 60)
#
# Google Drive mirroring uses a Google account signed in on this server in RobOS Preferences →
# Cloud Suite Accounts (with Google Drive access), through robos-lib (ROBOS_SHARED_LIB).
set -euo pipefail
umask 077

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PKG="$(cd "$HERE/.." && pwd)"
PORT="${ROBOS_PASS_SYNC_PORT:-19237}"
HOST="${ROBOS_PASS_SYNC_HOST:-0.0.0.0}"
CONFIG_DIR="${ROBOS_CONFIG_DIR:-$HOME/.config/robos}"
DATA_DIR="${ROBOS_PASS_SYNC_DATA_DIR:-$CONFIG_DIR/pass-sync-server}"
INSTALL_DIR="$HOME/.local/share/robos/pass-sync-server"
UNIT_DIR="$HOME/.config/systemd/user"
BIN_DIR="$HOME/.local/bin"

NODE_BIN="${ROBOS_NODE_BIN:-}"
if [ -z "$NODE_BIN" ]; then
  if [ -x "$HOME/.local/share/robos/node/bin/node" ]; then
    NODE_BIN="$HOME/.local/share/robos/node/bin/node"
  else
    NODE_BIN="$(command -v node || true)"
  fi
fi
if [ -z "$NODE_BIN" ] || [ ! -x "$NODE_BIN" ]; then
  echo "Error: Node.js 20+ is required on the RobOS Server." >&2
  exit 1
fi
"$NODE_BIN" -e 'if (Number(process.versions.node.split(".")[0]) < 20) process.exit(1)' || {
  echo "Error: Node.js 20+ is required on the RobOS Server." >&2
  exit 1
}

mkdir -p "$INSTALL_DIR" "$UNIT_DIR" "$BIN_DIR" "$DATA_DIR"
chmod 700 "$DATA_DIR"
install -m 644 "$PKG/server/vault-store.cjs" "$PKG/server/sync-server.cjs" "$PKG/server/drive-mirror.cjs" "$INSTALL_DIR/"

# robos-lib provides Cloud Accounts (Google sign-in) and the Google Drive client.
SHARED_LIB="${ROBOS_SHARED_LIB:-}"
if [ -z "$SHARED_LIB" ]; then
  if [ -f "$PKG/../robos-lib/cloud-accounts.js" ]; then
    SHARED_LIB="$(cd "$PKG/../robos-lib" && pwd)"
  else
    SHARED_LIB="/usr/local/share/robos/robos-lib"
  fi
fi
if [ ! -f "$SHARED_LIB/cloud-accounts.js" ]; then
  echo "Note: robos-lib not found at $SHARED_LIB; Google Drive mirroring stays off until it is installed." >&2
fi
DRIVE_POLL="${ROBOS_PASS_SYNC_DRIVE_POLL_SECONDS:-60}"

TLS_ENV=""
if [ -n "${ROBOS_PASS_SYNC_TLS_CERT:-}" ] && [ -n "${ROBOS_PASS_SYNC_TLS_KEY:-}" ]; then
  TLS_ENV="Environment=\"ROBOS_PASS_SYNC_TLS_CERT=${ROBOS_PASS_SYNC_TLS_CERT}\"
Environment=\"ROBOS_PASS_SYNC_TLS_KEY=${ROBOS_PASS_SYNC_TLS_KEY}\""
fi

cat > "$BIN_DIR/robos-pass-sync-server" <<EOF
#!/usr/bin/env bash
export ROBOS_PASS_SYNC_PORT="\${ROBOS_PASS_SYNC_PORT:-${PORT}}"
export ROBOS_PASS_SYNC_DATA_DIR="\${ROBOS_PASS_SYNC_DATA_DIR:-${DATA_DIR}}"
export ROBOS_SHARED_LIB="\${ROBOS_SHARED_LIB:-${SHARED_LIB}}"
exec "${NODE_BIN}" "${INSTALL_DIR}/sync-server.cjs" "\$@"
EOF
chmod 755 "$BIN_DIR/robos-pass-sync-server"

# Create the pairing token now so it can be shown below.
ROBOS_PASS_SYNC_DATA_DIR="$DATA_DIR" "$NODE_BIN" "$INSTALL_DIR/sync-server.cjs" --print-token >/dev/null

cat > "$UNIT_DIR/robos-pass-sync-server.service" <<EOF
[Unit]
Description=RobOS Pass Sync Server — KeePassXC (.kdbx) vault sync (:${PORT})
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
Environment="ROBOS_PASS_SYNC_PORT=${PORT}"
Environment="ROBOS_PASS_SYNC_HOST=${HOST}"
Environment="ROBOS_PASS_SYNC_DATA_DIR=${DATA_DIR}"
Environment="ROBOS_SHARED_LIB=${SHARED_LIB}"
Environment="ROBOS_PASS_SYNC_DRIVE_POLL_SECONDS=${DRIVE_POLL}"
${TLS_ENV}
ExecStart="${NODE_BIN}" "${INSTALL_DIR}/sync-server.cjs"
Restart=on-failure
RestartSec=3
UMask=0077
NoNewPrivileges=true

[Install]
WantedBy=default.target
EOF

systemctl --user daemon-reload
systemctl --user enable robos-pass-sync-server.service
systemctl --user restart robos-pass-sync-server.service
loginctl enable-linger "${USER:-$(id -un)}" 2>/dev/null || sudo -n loginctl enable-linger "${USER:-$(id -un)}" 2>/dev/null || true

echo "✓ RobOS Pass Sync Server active on ${HOST}:${PORT} (data: ${DATA_DIR})"
echo "  Pair Pass Manager: open Sync, enter this server's address and the token from:"
echo "    robos-pass-sync-server --print-token"
echo "  Google Drive: sign in with Google on this server (RobOS Preferences → Cloud Suite Accounts),"
echo "  then use ☁ Drive next to a vault in Pass Manager's Sync panel."
systemctl --user status robos-pass-sync-server.service --no-pager | head -n 10 || true
