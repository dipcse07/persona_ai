<div align="center">

# 🐾 persona_ai — OpenClaw Setup

**One-command setup & repair for a personal [OpenClaw](https://openclaw.ai) assistant on macOS.**

Fixes the two issues that take a fresh OpenClaw + Ollama install from *silent* to *snappy*:
a too-small Ollama context window, and slow local-model reply truncation.

<br>

![Platform](https://img.shields.io/badge/platform-macOS-000000?logo=apple&logoColor=white)
![Shell](https://img.shields.io/badge/shell-bash-4EAA25?logo=gnubash&logoColor=white)
![Backend](https://img.shields.io/badge/model-Claude%20Opus%204.8-D97757)
![Local](https://img.shields.io/badge/local-Ollama%20qwen3%3A8b-0A0A0A?logo=ollama&logoColor=white)
![Status](https://img.shields.io/badge/status-working-2ea44f)

</div>

---

## ✨ TL;DR

```bash
git clone https://github.com/dipcse07/persona_ai.git
cd persona_ai
./install.sh
```

That's it. The installer sets the Ollama context window, installs a login agent so it
survives reboots, makes Claude the default model, restarts both services, and verifies.
Then just message your assistant. 🎉

> **Safe by design.** This repo ships **only** sanitized scripts and docs — no auth tokens,
> API keys, private keys, phone numbers, or chat data. The live config, state DB, and keys
> are excluded via [`.gitignore`](.gitignore).

---

## 📑 Contents

- [What it fixes](#-what-it-fixes)
- [Quick start](#-quick-start)
- [What the installer does](#-what-the-installer-does)
- [Configuration](#-configuration)
- [Manual install](#-manual-install)
- [Model reference](#-model-reference)
- [Troubleshooting](#-troubleshooting)
- [Repo layout](#-repo-layout)

---

## 🔧 What it fixes

### 1. The assistant goes silent (context overflow)

Messages arrive but no reply is ever sent. The log loops on:

```
context overflow detected (attempt 1/3); attempting auto-compaction for ollama/qwen3:8b
```

**Why:** OpenClaw's system prompt + tools is **~8,190 tokens**, but Ollama serves models
with a **default context window of just 4,096 tokens**. Every turn overflows *before your
message is even read* — even when the stored chat history is nearly empty. (The config's
`contextWindow: 40960` is ignored unless `OLLAMA_CONTEXT_LENGTH` is set.)

It's also a deadlock: the "switch model" command is itself a chat message the overflowed
model can't read — so it must be fixed from the server side. ✅ The installer does that.

### 2. Replies get cut off after one word

After the overflow fix, `qwen3:8b` (a `reasoning: true` model) replies with just the first
token — e.g. `"The"` — then stops. On modest hardware it emits one token, stalls while
"thinking," and a stream timeout aborts it.

**Fix:** default to **Claude** (`anthropic/claude-opus-4-8`) for full, fast replies. Qwen
stays available as an on-command local fallback.

---

## 🚀 Quick start

**Requirements**

| Tool | Notes |
|------|-------|
| macOS | Uses `launchd` / `launchctl`. |
| [OpenClaw](https://openclaw.ai) | `openclaw` CLI on your `PATH`. |
| [Ollama](https://ollama.com) | Only needed if you'll use the local Qwen model. |

```bash
git clone https://github.com/dipcse07/persona_ai.git
cd persona_ai
./install.sh
```

---

## ⚙️ What the installer does

`install.sh` is idempotent — safe to re-run. Step by step:

1. **Checks prerequisites** (macOS, `openclaw`, optionally `ollama`).
2. **Sets** `OLLAMA_CONTEXT_LENGTH` (default **16384**) for the current login.
3. **Installs** the context script + a **LaunchAgent** so the setting re-applies on every
   reboot.
4. **Sets** `agents.defaults.model` to Claude.
5. **Restarts Ollama** so it serves the larger context.
6. **Restarts the OpenClaw gateway** to apply the model change.
7. **Verifies** the active model and the loaded Ollama context.

---

## 🎛️ Configuration

Override defaults with environment variables:

```bash
# Use a bigger context window (more RAM, longer conversations)
OLLAMA_CONTEXT_LENGTH=32768 ./install.sh

# Keep the local model as default instead of Claude
OPENCLAW_DEFAULT_MODEL=ollama/qwen3:8b ./install.sh
```

| Variable | Default | Description |
|----------|---------|-------------|
| `OLLAMA_CONTEXT_LENGTH` | `16384` | Ollama context window. ~8k is needed for the system prompt; the rest is conversation room. |
| `OPENCLAW_DEFAULT_MODEL` | `anthropic/claude-opus-4-8` | The default agent model. |

> 💡 Sizing tip: budget ~8k tokens for the system prompt. `16384` leaves ~8k for the
> conversation; raise it for longer threads if you have the RAM (KV cache grows with context).

---

## 🛠️ Manual install

Prefer to do it by hand?

```bash
# 1. Ollama context window + persistence
launchctl setenv OLLAMA_CONTEXT_LENGTH 16384
mkdir -p ~/.openclaw/scripts
cp scripts/ollama-context.sh ~/.openclaw/scripts/
sed "s#/Users/outcast#$HOME#g" launchagents/ai.outcast.ollama-context.plist \
  > ~/Library/LaunchAgents/ai.outcast.ollama-context.plist
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/ai.outcast.ollama-context.plist

# 2. Default model
openclaw config set agents.defaults.model anthropic/claude-opus-4-8

# 3. Restart services
open -a Ollama
launchctl kickstart -k gui/$(id -u)/ai.openclaw.gateway
```

---

## 🧠 Model reference

| Model | Role | Notes |
|-------|------|-------|
| `anthropic/claude-opus-4-8` | **Default** | Full, fast, reliable replies. Uses your Claude subscription. |
| `ollama/qwen3:8b` (alias `qwen`) | Local fallback | Free & private, but slower/weaker; **needs** the 16k context fix. |

Switch models on demand from chat using your configured alias (e.g. ask it to use `qwen`).

---

## 🔍 Troubleshooting

| Symptom | Check / Fix |
|---------|-------------|
| **No replies at all** | `curl -s localhost:11434/api/ps` — if `context_length` is `4096`, the env didn't apply. Restart Ollama so it inherits `OLLAMA_CONTEXT_LENGTH`. |
| **Replies cut off (Qwen)** | Expected on modest hardware. Use Claude for anything non-trivial. |
| **Watch live logs** | `tail -f ~/Library/Logs/openclaw/gateway.log` |
| **Find overflow events** | `grep "context overflow" /tmp/openclaw/openclaw-*.log` |
| **Confirm active model** | `grep "agent model:" ~/Library/Logs/openclaw/gateway.log \| tail -1` |

---

## 📁 Repo layout

```
persona_ai/
├── install.sh                                  # one-command setup/repair
├── scripts/
│   └── ollama-context.sh                       # sets OLLAMA_CONTEXT_LENGTH at login
├── launchagents/
│   └── ai.outcast.ollama-context.plist         # runs the script on every login
├── .gitignore                                  # blocks secrets/state/logs
└── README.md
```

---

<div align="center">
<sub>Personal OpenClaw configuration. Scripts provided as-is; review before running.</sub>
</div>
