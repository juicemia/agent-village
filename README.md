# agent-village

A tiny dashboard that shows every Claude Code and Codex CLI session running on your machine — and optionally on other machines on the same WiFi — as pixel-art people in a scene. Hover a person to see what that session is working on. A leaderboard ranks users by concurrent agents and longest-running session.

## Run (single machine)

```sh
node server.js
```

Then open http://localhost:7777 (set `PORT=...` to override).

The server binds to `127.0.0.1` only — it is not reachable from other devices on your network. The dashboard exposes your running session prompts (`lastPrompt`) and a `POST /focus/:pid` endpoint that activates terminal windows.

macOS only — uses `lsof`, `ps`, and `osascript`. No dependencies (Node standard library + browser CDNs).

## Multi-host mode

You can run one machine as a **hub** and have other laptops on the LAN publish their sessions to it. The hub's browser then shows everyone's agents in the same village.

### Pick a shared token

```sh
openssl rand -hex 32
```

All hub and publisher machines must use the same value in `VILLAGE_TOKEN`. Don't commit it; put it in your shell profile or a launchd plist.

### Hub (the machine showing the dashboard)

```sh
VILLAGE_MODE=hub VILLAGE_TOKEN=<token> node server.js
```

The hub binds to `0.0.0.0` so other machines can reach it. **This intentionally exposes your local `lastPrompt` to anyone on the LAN with the token** — only run this on a network you control.

### Publisher (each laptop joining the village)

```sh
VILLAGE_MODE=publish VILLAGE_HUB=http://hub.local:7777 VILLAGE_TOKEN=<token> node server.js
```

The publisher reads its own Claude/Codex sessions every 2s and POSTs them to the hub. It heartbeats even when there are no sessions; if it stops publishing for 10s, its agents disappear from the dashboard.

The publisher also serves a local-only sprite editor at http://localhost:7777/appearance. It binds to `127.0.0.1`, so the editor is only available on the publisher machine.

### Customize your sprite

Open the editor on each publisher machine:

```sh
open http://localhost:7777/appearance
```

Saving a look writes `~/.agent-village/appearance.json` and applies it to every agent published by that machine. The editor supports colors, hair style, glasses, shirt options, and pants/shorts. The next heartbeat updates the hub automatically. If there is no saved look, the app uses the normal generated sprites.

The editor saves these appearance fields:

- `skin`, `hair`, `shirt`, `pant`, `shoe`, `accent` — hex colors.
- `hairStyle` — one of `short`, `long`, `spike`, or `cap`.
- `shirtStyle` — one of `tee`, `hoodie`, `jacket`, or `overalls`.
- `bottomStyle` — `pants` or `shorts`.
- `hasGlasses` — `true` or `false`.

Example saved profile:

```json
{
  "skin": "#f5d0a9",
  "hair": "#123456",
  "shirt": "#6ba368",
  "pant": "#334455",
  "shoe": "#1a1410",
  "accent": "#f5e6c8",
  "hairStyle": "cap",
  "shirtStyle": "hoodie",
  "bottomStyle": "shorts",
  "hasGlasses": true
}
```

Invalid or missing fields are ignored and fall back to generated defaults, so older saved profiles continue to work.

To store the file somewhere else:

```sh
VILLAGE_APPEARANCE_FILE=/path/to/appearance.json \
VILLAGE_MODE=publish VILLAGE_HUB=http://hub.local:7777 VILLAGE_TOKEN=<token> node server.js
```

Use **Reset to generated** in the editor to delete the saved look and return to normal generated sprites.

### Privacy: redact prompts

If you don't want your prompts visible to other viewers, set `VILLAGE_REDACT_PROMPTS=1` on the **publisher** (or on the hub for the hub's own sessions). Prompts are stripped before they ever cross the wire. The agent and its host/user are still visible — just no `lastPrompt`.

```sh
VILLAGE_MODE=publish VILLAGE_HUB=http://hub.local:7777 VILLAGE_TOKEN=<token> \
VILLAGE_REDACT_PROMPTS=1 node server.js
```

### Notes

- **Focus terminal is local-only** by design. The button in the side panel is disabled for agents on other machines — cross-machine `osascript` is not implemented.
- **Identity**: the leaderboard ranks by OS username (`os.userInfo().username`). Hostnames are shown alongside.
- **Don't run a publisher and the hub on the same machine** — both will surface the same local sessions. The hub already discovers its own.

## Run at login (launchd)

Keep your publisher (or hub) running in the background, surviving terminal-window closes and reboots, by installing it as a per-user macOS LaunchAgent. No `sudo` required. The four shell scripts in `scripts/` cover the full lifecycle.

### Prerequisites

- macOS (LaunchAgents are the macOS-native way to run something at login).
- `node` somewhere on your system — Homebrew, the official installer, or nvm all work. The wrapper resolves it at run time.
- The repo cloned to a **persistent path** (e.g. `~/src/agent-village`). The installer bakes that absolute path into the plist; if you later `mv` the repo, the agent will fail to start until you re-run the installer.

### What's in `scripts/`

| Script | When you run it | What it does |
| --- | --- | --- |
| `install-launchd.sh` | Once, at setup | Prompts for mode/hub/token/redact, writes `~/.agent-village/env` (`chmod 600`), drops the plist into `~/Library/LaunchAgents/`, and loads it. |
| `update.sh` | Whenever you want the latest code | `git pull --ff-only` + `launchctl kickstart`. Warns if the plist template itself changed. |
| `uninstall-launchd.sh` | If you want it off the machine | `launchctl bootout` + removes the plist. Leaves `~/.agent-village/env` alone (with a hint). |
| `launch-village.sh` | Never, directly | Wrapper that launchd `exec`'s. Sources the env file, resolves `node`, runs `server.js`. |

There's also `com.agent-village.plist.template` — the LaunchAgent definition with placeholders that the installer fills in.

### Install

From the cloned repo:

```sh
./scripts/install-launchd.sh
```

The installer asks four questions:

1. **Mode** — `publish` (default) or `hub`.
2. **Hub URL** (publish only) — e.g. `http://hub.local:7777` or an `https://` ngrok URL.
3. **Shared token** — typed secretly. For `hub`, the installer offers to generate one with `openssl rand -hex 32`.
4. **Hide your prompt text from other villagers?** (`VILLAGE_REDACT_PROMPTS`) — defaults to no.

Re-run with `--force` to overwrite an existing `~/.agent-village/env`.

After the prompts the agent is loaded immediately. You should see a publisher heartbeat in the logs within ~2s.

### What gets installed where

| Path | Contents |
| --- | --- |
| `~/.agent-village/env` | Your secrets and config. `chmod 600`. Edit this to change settings. |
| `~/Library/LaunchAgents/com.agent-village.plist` | LaunchAgent definition. No secrets — only the absolute path to `launch-village.sh` and the log paths. |
| `~/Library/Logs/agent-village.out.log` | Publisher's stdout (heartbeat lines, hub-reachable status). |
| `~/Library/Logs/agent-village.err.log` | Publisher's stderr. Should normally be empty. |

### Day to day

```sh
# Status (state, pid, last exit, etc.)
launchctl print gui/$(id -u)/com.agent-village

# Tail logs
tail -f ~/Library/Logs/agent-village.out.log ~/Library/Logs/agent-village.err.log

# Force a restart
launchctl kickstart -k gui/$(id -u)/com.agent-village
```

The agent restarts itself on crash but **not** on a clean exit, so a manual `launchctl kickstart -k` (or `pkill node`) is a safe way to reload during development.

### Change settings

Edit `~/.agent-village/env` (e.g. switch hubs, toggle `VILLAGE_REDACT_PROMPTS`, override `PORT`), then:

```sh
launchctl kickstart -k gui/$(id -u)/com.agent-village
```

### Update the code

```sh
./scripts/update.sh
```

`git pull --ff-only` then kickstart. If the plist template changed upstream, the script tells you to re-run `install-launchd.sh` to apply the new plist (your env file is preserved).

### Uninstall

```sh
./scripts/uninstall-launchd.sh
```

Unloads the agent and removes the plist. `~/.agent-village/env` is preserved in case you still want it for foreground runs — `rm ~/.agent-village/env` if you want the token gone too.

### Caveats

- **Moving the repo breaks the agent.** The plist hard-codes the absolute path to `launch-village.sh`. If you relocate the clone, re-run `install-launchd.sh` from the new location.
- **nvm.** If `node` is from nvm, the wrapper sources `~/.nvm/nvm.sh` to find it. After `nvm install` bumps your default version, the next kickstart picks up the new node. If autodetection ever fails (e.g. `nvm.sh` is in a non-default path), set `VILLAGE_NODE_BIN=/abs/path/to/node` in `~/.agent-village/env`.
- **Don't run the daemon and a foreground `node server.js` together** on the same machine — both will publish the same local sessions. The hub dedupes by `globalId`, so it's not catastrophic, just wasteful.

## How it works

- **Claude sessions** are read from `~/.claude/sessions/<PID>.json` (live metadata Claude Code itself writes) and `~/.claude/projects/<slug>/<sessionId>.jsonl` (conversation log).
- **Codex sessions** are linked by matching the running `codex` process's working directory (via `lsof`) to the most recent `~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl` file with the same cwd.
- Each session is stamped with `hostname`, `username`, `globalId = ${hostname}:${sessionId}`, and `startedAt` (from `ps -o lstart`).
- The hub polls every 2s, merges its own sessions with publisher heartbeats (deduped by `globalId`), and broadcasts a `{ sessions, leaderboard, hub }` payload over Server-Sent Events on `/events`.
- Sprites are generated in the browser from the session id unless a publisher includes a saved appearance profile.
