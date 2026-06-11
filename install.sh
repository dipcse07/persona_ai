#!/usr/bin/env bash
#
# OpenClaw setup — one-command installer
#
#   • Persists Ollama's context window (fixes the context-overflow silence)
#   • Installs a login LaunchAgent so the fix survives reboots
#   • Sets Claude as the default model (full, fast replies)
#   • Restarts Ollama + the OpenClaw gateway and verifies
#
# Usage:
#   ./install.sh                      # install with defaults
#   OLLAMA_CONTEXT_LENGTH=32768 ./install.sh
#   OPENCLAW_DEFAULT_MODEL=ollama/qwen3:8b ./install.sh
#
set -euo pipefail

# ── Config (override via env) ────────────────────────────────────────────────
CTX="${OLLAMA_CONTEXT_LENGTH:-16384}"
MODEL="${OPENCLAW_DEFAULT_MODEL:-anthropic/claude-opus-4-8}"

OPENCLAW_HOME="$HOME/.openclaw"
SCRIPT_DST="$OPENCLAW_HOME/scripts/ollama-context.sh"
LA_LABEL="ai.outcast.ollama-context"
LA_DST="$HOME/Library/LaunchAgents/$LA_LABEL.plist"
GW_LABEL="ai.openclaw.gateway"
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
UID_NUM="$(id -u)"

# ── Pretty output ────────────────────────────────────────────────────────────
log()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m  ✓\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m  !\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

wait_for() { # wait_for <url> <seconds>
  local url="$1" secs="$2" i
  for i in $(seq 1 "$secs"); do
    curl -s --max-time 2 "$url" >/dev/null 2>&1 && return 0
    sleep 1
  done
  return 1
}

echo
printf '\033[1;36m  OpenClaw setup installer\033[0m\n'
printf '  context=%s  model=%s\n\n' "$CTX" "$MODEL"

# ── 1. Prerequisites ─────────────────────────────────────────────────────────
log "Checking prerequisites"
[[ "$(uname)" == "Darwin" ]] || die "This installer targets macOS (launchd/launchctl)."
command -v openclaw >/dev/null 2>&1 || die "openclaw CLI not found in PATH. Install OpenClaw first."
command -v ollama   >/dev/null 2>&1 || warn "ollama CLI not found — install from https://ollama.com (continuing)."
[[ -f "$REPO_DIR/scripts/ollama-context.sh" ]] || die "Missing scripts/ollama-context.sh — run from the repo root."
ok "Environment looks good"

# ── 2. Persist the Ollama context window ─────────────────────────────────────
log "Setting Ollama context window to $CTX"
launchctl setenv OLLAMA_CONTEXT_LENGTH "$CTX"
ok "OLLAMA_CONTEXT_LENGTH=$CTX set for this login session"

# ── 3. Install context script + LaunchAgent (reboot persistence) ─────────────
log "Installing login LaunchAgent for persistence"
mkdir -p "$OPENCLAW_HOME/scripts"
install -m 0755 "$REPO_DIR/scripts/ollama-context.sh" "$SCRIPT_DST"
# Render the plist with this machine's $HOME instead of the author's path.
sed "s#/Users/outcast#$HOME#g" "$REPO_DIR/launchagents/$LA_LABEL.plist" > "$LA_DST"
launchctl bootout "gui/$UID_NUM/$LA_LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$UID_NUM" "$LA_DST"
ok "LaunchAgent installed → $LA_DST"

# ── 4. Set the default model ─────────────────────────────────────────────────
log "Setting default model"
openclaw config set agents.defaults.model "$MODEL" >/dev/null
ok "agents.defaults.model = $(openclaw config get agents.defaults.model 2>/dev/null | tail -1)"

# ── 5. Restart Ollama so it inherits the new context ─────────────────────────
log "Restarting Ollama"
if pgrep -f "Resources/ollama serve" >/dev/null 2>&1; then
  pkill -f "Ollama.app/Contents/MacOS/Ollama" 2>/dev/null || true
  pkill -f "Resources/ollama serve" 2>/dev/null || true
  sleep 2
fi
open -a Ollama 2>/dev/null || warn "Could not auto-launch Ollama.app — start it manually."
wait_for "http://127.0.0.1:11434/api/tags" 20 && ok "Ollama is up" || warn "Ollama did not come up in time."

# ── 6. Restart the OpenClaw gateway ──────────────────────────────────────────
log "Restarting OpenClaw gateway"
launchctl kickstart -k "gui/$UID_NUM/$GW_LABEL" 2>/dev/null || warn "Gateway service '$GW_LABEL' not found — start OpenClaw manually."
wait_for "http://127.0.0.1:18789/" 30 && ok "Gateway is up" || warn "Gateway did not respond in time."

# ── 7. Verify ────────────────────────────────────────────────────────────────
log "Verifying"
ACTIVE_MODEL="$(grep 'agent model:' "$HOME/Library/Logs/openclaw/gateway.log" 2>/dev/null | tail -1 | sed 's/.*agent model: //')"
CTX_LOADED="$(curl -s --max-time 5 http://127.0.0.1:11434/api/ps 2>/dev/null | grep -o '"context_length":[0-9]*' | head -1 | grep -o '[0-9]*' || true)"
echo
ok "Default model     : ${ACTIVE_MODEL:-unknown}"
ok "Ollama context    : ${CTX_LOADED:-not loaded yet (will use $CTX on first call)}"
echo
printf '\033[1;32m  Done.\033[0m Send your assistant a message to test it.\n\n'
