# OpenClaw Setup & Fixes

Configuration scripts and notes for my personal [OpenClaw](https://openclaw.ai) assistant
(WhatsApp channel, gateway on `localhost:18789`), running a local model via Ollama with
Claude as the primary backend.

> **Note:** This repo contains **only sanitized setup scripts and documentation**.
> No auth tokens, API keys, private keys, phone numbers, or chat data are included.
> The live config (`~/.openclaw/openclaw.json`), state DB, and keys are intentionally
> excluded — see `.gitignore`.

## What's here

| Path | Purpose |
|------|---------|
| `scripts/ollama-context.sh` | Sets Ollama's default context window at login so OpenClaw's system prompt fits. |
| `launchagents/ai.outcast.ollama-context.plist` | macOS LaunchAgent that runs the script at every login (persistence). |

## Background: two problems and their fixes

### 1. Assistant went silent on Qwen — context overflow

**Symptom:** Messages arrived but no reply was ever sent. Logs showed a loop of:

```
context overflow detected (attempt 1/3); attempting auto-compaction for ollama/qwen3:8b
```

**Root cause:** OpenClaw's system prompt + tools is ~8,190 tokens. Ollama serves models
with a **default context window of 4,096 tokens** unless told otherwise. So every turn
overflowed *before the user's message was even considered* — even though the stored chat
history was only ~10% full. (The config claims `contextWindow: 40960`, but Ollama ignores
that unless `OLLAMA_CONTEXT_LENGTH` is set.)

This also created a deadlock: the "switch model" command is itself a chat message, and the
model was too overflowed to read it — so it had to be fixed from the server side.

**Fix:** Raise Ollama's served context to **16,384** via `OLLAMA_CONTEXT_LENGTH`, and make
it survive reboots with a LaunchAgent (the macOS Ollama.app has no native setting for this).

```sh
launchctl setenv OLLAMA_CONTEXT_LENGTH 16384   # apply now
# + the LaunchAgent in this repo re-applies it at every login
```

Verify the loaded model's context:

```sh
curl -s localhost:11434/api/ps   # look for "context_length": 16384
```

### 2. Qwen replies truncated to one word

**Symptom:** After the overflow was fixed, Qwen replied with just the first token
(e.g. "The") and stopped. Logs showed `fetch timeout reached` / idle watchdog aborts and
`stuck session recovery → aborted`.

**Root cause:** `qwen3:8b` is a reasoning model (`reasoning: true`) and slow on this
hardware (18 GB Mac) with an 8k-token system prompt. It emitted the first token, stalled
while computing, and a timeout cut the stream — delivering only the partial reply.

**Fix:** Switched the **default model to Claude** (`anthropic/claude-opus-4-8`, run via the
`claude-cli` runtime), which returns full, fast replies. Qwen stays available as an
on-command alias for lightweight/local use.

```sh
openclaw config set agents.defaults.model anthropic/claude-opus-4-8
launchctl kickstart -k gui/$(id -u)/ai.openclaw.gateway   # restart gateway to apply
```

## Install (on a fresh machine)

```sh
# 1. Ollama context persistence
cp scripts/ollama-context.sh ~/.openclaw/scripts/
cp launchagents/ai.outcast.ollama-context.plist ~/Library/LaunchAgents/
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/ai.outcast.ollama-context.plist

# 2. Default model
openclaw config set agents.defaults.model anthropic/claude-opus-4-8
launchctl kickstart -k gui/$(id -u)/ai.openclaw.gateway
```

## Model reference

| Model | Use |
|-------|-----|
| `anthropic/claude-opus-4-8` (default) | Everyday replies — full, fast, reliable. |
| `ollama/qwen3:8b` (alias `qwen`) | Free/local fallback; slower, weaker, needs the 16k context fix above. |

## Troubleshooting

- **No replies at all** → check `curl -s localhost:11434/api/ps`. If context is `4096`, the
  env didn't apply; restart Ollama so it inherits `OLLAMA_CONTEXT_LENGTH`.
- **Replies cut off mid-sentence on Qwen** → expected on this hardware; use Claude for
  anything non-trivial.
- **Watch live logs** → `tail -f ~/Library/Logs/openclaw/gateway.log`
- **Overflow events** → `grep "context overflow" /tmp/openclaw/openclaw-*.log`
