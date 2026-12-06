#!/usr/bin/env bash
set -euo pipefail
umask 077

package_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
config_dir="${ROBOS_CONFIG_DIR:-$HOME/.config/robos}"
install_dir="$HOME/.local/share/robos/remote-access"
unit_dir="$HOME/.config/systemd/user"
node_bin="${ROBOS_NODE_BIN:-$(command -v node || true)}"
if [[ ! -x "$node_bin" && -x "$HOME/.local/share/robos/node/bin/node" ]]; then
  node_bin="$HOME/.local/share/robos/node/bin/node"
fi
if [[ ! -x "$node_bin" ]]; then
  echo 'Node.js 20 or newer is required on the RobOS server.' >&2
  exit 1
fi
"$node_bin" -e 'if (Number(process.versions.node.split(".")[0]) < 20) process.exit(1)'

mkdir -p "$install_dir" "$unit_dir" "$config_dir/remote-access"
chmod 700 "$config_dir/remote-access"
if [[ ! -e "$config_dir/remote-access/shopping-gateway.key" ]]; then
  "$node_bin" -e 'require("node:fs").writeFileSync(process.argv[1], require("node:crypto").randomBytes(32).toString("hex") + "\n", {flag:"wx",mode:0o600})' \
    "$config_dir/remote-access/shopping-gateway.key"
fi
if [[ "$package_dir" != "$install_dir" ]]; then
  mkdir -p "$install_dir/lib" "$install_dir/renderer"
  install -m 644 "$package_dir/server.cjs" "$package_dir/package.json" "$install_dir/"
  install -m 644 "$package_dir"/lib/*.cjs "$install_dir/lib/"
  install -m 644 "$package_dir"/renderer/* "$install_dir/renderer/"
fi

cat >"$unit_dir/robos-services-remote-access.service" <<UNIT
[Unit]
Description=RobOS Remote Access
After=network-online.target

[Service]
Type=simple
Environment="ROBOS_CONFIG_DIR=$config_dir"
Environment="ROBOS_SHARED_LIB=${ROBOS_SHARED_LIB:-/usr/local/share/robos/robos-lib}"
ExecStart="$node_bin" "$install_dir/server.cjs"
Restart=on-failure
RestartSec=3
UMask=0077
NoNewPrivileges=true

[Install]
WantedBy=default.target
UNIT
systemctl --user daemon-reload
systemctl --user enable robos-services-remote-access.service
systemctl --user restart robos-services-remote-access.service
systemctl --user is-active robos-services-remote-access.service
