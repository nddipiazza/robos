#!/usr/bin/env bash
set -euo pipefail
package_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
runtime_dir="$HOME/.local/share/robos/game-host-services"
export PATH="$HOME/.local/share/robos/node/bin:$PATH"
node -e 'process.exit(Number(process.versions.node.split(".")[0]) < 20 ? 1 : 0)'
if ! test -x "$runtime_dir/bin/godot"; then
  case "$(uname -m)" in
    x86_64) arch=x86_64; sha=fd52bb4ba8acc30ca5accd1c566d470ad7282f891ccc0995dfafabcf92bcf76280ce182bf9d80ebd885f3ed2165d01e1fc3f2928436b15498dfbd98656c2a45a ;;
    aarch64) arch=arm64; sha=bf559c7d24f2a7c8980d021c9e8c54baa66c5f3a1a0c1fb6fe73586eca63417fd365adf2e6c8be0b5944ab80da800fe4aa3a9024f58363f5dc3962e6127c0dc6 ;;
    *) echo 'Set up a Godot 4.3 runtime for this architecture first.' >&2; exit 1 ;;
  esac
  mkdir -p "$runtime_dir/bin"
  temp_dir="$(mktemp -d)"
  trap 'rm -f -- "$temp_dir/godot.zip" "$temp_dir/godot"; rmdir -- "$temp_dir"' EXIT
  release="Godot_v4.3-stable_linux.$arch"
  curl --fail --silent --show-error --location --max-time 150 "https://github.com/godotengine/godot-builds/releases/download/4.3-stable/$release.zip" -o "$temp_dir/godot.zip"
  printf '%s  %s\n' "$sha" "$temp_dir/godot.zip" | sha512sum --check --status
  unzip -p "$temp_dir/godot.zip" "$release" > "$temp_dir/godot"
  chmod 0700 "$temp_dir/godot"
  "$temp_dir/godot" --headless --version
  install -m 0700 "$temp_dir/godot" "$runtime_dir/bin/godot"
fi
cd "$package_dir"
npm ci --omit=dev --no-audit --no-fund
ROBOS_GAME_SERVER_ISOLATED=1 node cli.cjs install game-server
