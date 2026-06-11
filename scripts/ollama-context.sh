#!/bin/sh
# Persist Ollama's default context window so OpenClaw's ~8k-token system prompt
# fits (Ollama otherwise defaults to 4096, which causes context-overflow loops).
# Installed as a login LaunchAgent. Only restarts Ollama if it came up WITHOUT
# the env, so normal logins don't cause an unnecessary restart.

CTX=16384

launchctl setenv OLLAMA_CONTEXT_LENGTH "$CTX"

# Give the Ollama login item a moment in case it is still starting.
sleep 3

PID=$(pgrep -f "Resources/ollama serve" | head -1)
if [ -n "$PID" ]; then
  if ! ps eww "$PID" 2>/dev/null | grep -q "OLLAMA_CONTEXT_LENGTH=$CTX"; then
    # Server is running without the new context -> bounce it so it inherits.
    pkill -f "Ollama.app/Contents/MacOS/Ollama" 2>/dev/null
    pkill -f "Resources/ollama serve" 2>/dev/null
    sleep 2
    open -a Ollama
  fi
fi
