#!/usr/bin/env bash
# Installs and signs in Gemini on a RobOS Voice Server so unrecognized voice commands
# automatically send their raw WAV audio snippet to Gemini to identify the likely command.
#
# Usage:
#   ./setup-gemini-voice.sh                     # Install @google/gemini-cli + Google OAuth sign-in
#   ./setup-gemini-voice.sh --api-key <KEY>     # Configure direct Gemini REST API key (fastest, ~1-2s)
#   ./setup-gemini-voice.sh --status            # Print current Gemini audio fallback auth status
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
VOICE_PKG="$(cd "$HERE/.." && pwd)"
export PATH="$HOME/.local/bin:$HOME/.local/share/robos/node/bin:/usr/local/bin:/usr/bin:/bin:$PATH"
NODE_BIN="${ROBOS_NODE_BIN:-$(command -v node || echo "$HOME/.local/share/robos/node/bin/node")}"
NPM_BIN="${ROBOS_NPM_BIN:-$(command -v npm || echo "$HOME/.local/share/robos/node/bin/npm")}"

show_status() {
  "$NODE_BIN" -e "
    const g = require('${VOICE_PKG}/lib/gemini-audio-fallback');
    console.log(JSON.stringify(g.getGeminiAuthStatus(), null, 2));
  "
}

if [ "${1:-}" = "--status" ]; then
  show_status
  exit 0
fi

if [ "${1:-}" = "--api-key" ]; then
  KEY="${2:-}"
  if [ -z "$KEY" ]; then
    echo "Usage: $0 --api-key <GEMINI_API_KEY>" >&2
    exit 1
  fi
  "$NODE_BIN" -e "
    const g = require('${VOICE_PKG}/lib/gemini-audio-fallback');
    g.saveConfig({ enabled: true, backend: 'api', apiKey: process.argv[1] });
    console.log(JSON.stringify(g.getGeminiAuthStatus(), null, 2));
  " "$KEY"
  if systemctl --user is-active --quiet robos-voice-server.service 2>/dev/null; then
    systemctl --user restart robos-voice-server.service
    echo "Restarted robos-voice-server.service."
  fi
  exit 0
fi

# 1. Ensure @google/gemini-cli is installed
if ! command -v gemini >/dev/null 2>&1; then
  echo "Installing @google/gemini-cli..."
  "$NPM_BIN" install -g @google/gemini-cli
fi

GEMINI_BIN="$(command -v gemini)"
echo "Found Gemini CLI: $GEMINI_BIN ($("$GEMINI_BIN" --version 2>/dev/null || echo 'installed'))"

# 2. Check if already signed in
ALREADY_READY="$("$NODE_BIN" -e "
  const g = require('${VOICE_PKG}/lib/gemini-audio-fallback');
  const st = g.getGeminiAuthStatus();
  console.log(st.backends.geminiCli.signedIn ? 'yes' : 'no');
")"

if [ "$ALREADY_READY" = "yes" ] && [ "${1:-}" != "--relogin" ]; then
  echo "Gemini CLI is already signed in on this RobOS server:"
  show_status
else
  echo ""
  echo "=================================================================="
  echo "  Sign in to Google for RobOS Voice Server Gemini Audio Fallback"
  echo "=================================================================="
  echo "Choose 'Login with Google' in Gemini CLI."
  echo "Over SSH, open the printed Google sign-in URL in any browser,"
  echo "approve access, paste the authorization code back here, then"
  echo "exit Gemini CLI (/quit or Ctrl+C) once signed in."
  echo ""
  if [ -n "${SSH_CONNECTION:-}" ] || [ -z "${DISPLAY:-}" ]; then
    NO_BROWSER=true "$GEMINI_BIN"
  else
    "$GEMINI_BIN"
  fi
fi

echo ""
echo "Verifying Gemini audio fallback status..."
show_status

if systemctl --user is-active --quiet robos-voice-server.service 2>/dev/null; then
  systemctl --user restart robos-voice-server.service
  echo "Restarted robos-voice-server.service."
fi
