<div align="center">

# Vink

**A charming, Apple-native Dynamic Island, floating glass HUD, and 1-click workflow runner for your AI coding agents on macOS.**

[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?logo=apple)](https://github.com/Haip-as/vink)
[![Swift 5.9](https://img.shields.io/badge/Swift-5.9%2B-F05138?logo=swift&logoColor=white)](https://github.com/Haip-as/vink)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](./LICENSE)

<br />

![Vink MacBook Notch Dynamic Island](docs/screenshots/hero-notch.jpg)

</div>

---

*Vink* (Norwegian for *"wave"* or *"hint"*) lives quietly in your MacBook notch, menu bar, and external monitor — keeping watch over all your parallel coding agents, nudging you warmly when one needs your input or finishes, and letting you kick off reusable or scheduled agent workflows in a single click.

**100% local · Zero telemetry · Zero subscriptions · Pure Swift & SwiftUI.**

---

## Meet Vink Buddy

An expressive 30fps SwiftUI companion peeking out of your MacBook notch, floating HUD, and menu bar — sleeping peacefully when idle, glancing around while your agents think, hopping eagerly when input is needed, and celebrating with rosy cheeks when a task finishes.

![Vink Buddy Moods](docs/screenshots/buddy-moods.jpg)

---

## Draggable Adaptive Glass HUD

Built for multi-monitor desks. Drag a native macOS frosted-glass overview card freely across any display (including external monitors), click the header to collapse/expand into a compact bar, and see every active agent's real macOS app icon, live progress, and message preview at a glance — adapting automatically to **Light Mode** and **Dark Mode**.

![Vink Draggable Adaptive Glass HUD](docs/screenshots/floating-hud.jpg)

---

## 1-Click Workflows, Schedules & Zero-Config Agents

Save reusable prompts (like PR reviews, bug triage, or morning standup briefs), choose your project folder and agent (`agy`, `claude`, or `codex`), run either as a silent **Background Report** (with built-in Markdown result viewer) or an **Interactive Terminal** session, and optionally schedule them daily, on weekdays, or every *N* hours.

![Vink Workflows and Zero-Config Agents](docs/screenshots/workflows.jpg)

---

## Supported Agents

Vink auto-detects installed agents and connects them in one click under **Settings → Connected Agents**:

| Agent | Integration | Live Status | Message / Plan Preview | Click-to-Focus |
| :--- | :--- | :---: | :---: | :---: |
| **Antigravity & Antigravity IDE** | `~/.gemini/config/hooks.json` | ✅ | ✅ | ✅ |
| **Claude Code** | `~/.claude/settings.json` | ✅ | ✅ | ✅ |
| **Codex** | Passive watch on `~/.codex/sessions/` | ✅ | ✅ | ✅ |
| **Cursor** | `~/.cursor/hooks.json` | ✅ | ✅ | ✅ |
| **OpenCode** | `~/.config/opencode/plugins/vink.js` | ✅ | ✅ | ✅ |
| **Custom CLI / Scripts** | `~/.vink/bin/vink-hook --report` | ✅ | ✅ | ✅ |

---

## Key Features

- **MacBook Notch Dynamic Island** — Measures your physical MacBook notch (`safeAreaInsets` & `auxiliaryTopLeft/RightArea`) and wraps seamlessly around it. Hover or click to expand, pin it open, or let it auto-peek on alerts.
- **Multi-Monitor Friendly** — Run the Dynamic Island in your MacBook notch *and* the draggable frosted-glass HUD on your external monitor simultaneously, or pick whichever mode you prefer (`Notch + Draggable HUD`, `Draggable HUD only`, `Notch Island only`, or `Menu bar only`).
- **Inline Allow / Deny Approvals** — Optionally gate shell commands or file edits right inside the Notch or HUD via a fast local Unix socket (`~/.vink/approval.sock`) with **Allow**, **Deny**, and **Always allow** buttons.
- **Exact Window / Tab Focus & `⌥⌘V` Shortcut** — Clicking an agent (or pressing **`⌥⌘V`** globally) jumps straight to the matching IDE window, Terminal/iTerm2 tab, or `tmux` pane.
- **AI Workflow Assistant & 5-Field Cron Scheduler** — Describe a workflow in plain language and let your local agent CLI draft the prompt + 5-field Vercel/Unix cron expression (`0 8-16 * * 1-5`) with live next-run previews.
- **Real macOS App Icons** — Pulls native app icons straight from `/Applications` with a nested status indicator instead of cluttered badge soup.
- **Message, Question & Plan Previews** — Reads the latest reply from local session transcripts and surfaces `ask_question` options and plan summaries right inside the Notch and HUD.
- **Launch at Login, Keep Awake & Auto-Updates** — Native LaunchAgent toggle, optional `IOPMAssertion` to prevent Mac sleep while agents work, and built-in GitHub Releases update checker with 1-click DMG download.

---

## Quick Start

### Requirements
- macOS 14 (Sonoma) or newer (Apple Silicon & Intel Universal)

### Option 1: Download DMG (Easiest)

1. Download **`Vink-macOS.dmg`** from the [latest GitHub Release](https://github.com/Haip-as/vink/releases/latest).
2. Open the DMG and drag **Vink** into **Applications**.
3. If macOS Gatekeeper warns that the app is unsigned/unnotarized, run once:
   ```bash
   xattr -cr /Applications/Vink.app
   ```
4. Launch **Vink** — it automatically installs its fast local hook binary (`~/.vink/bin/vink-hook`) on first launch. Open **Settings → Connected Agents** and click **Connect All**.

### Option 2: Build from Source

```bash
git clone https://github.com/Haip-as/vink.git
cd vink
./scripts/build-and-install.sh
open ~/Applications/Vink.app
```

To package a shareable Universal `.dmg` locally:

```bash
./scripts/package-release.sh
# Outputs dist/Vink-macOS.dmg and dist/Vink-macOS.zip
```

---

## Custom CLI / Agent Integration

Any shell script, CI job, or custom agent can report live status directly to Vink:

```bash
~/.vink/bin/vink-hook --report \
  --agent custom \
  --id "my-task" \
  --status running \
  --title "My Project" \
  --detail "Running integration tests"

~/.vink/bin/vink-hook --report \
  --agent custom \
  --id "my-task" \
  --status needs_action \
  --title "My Project" \
  --detail "Waiting for approval"

~/.vink/bin/vink-hook --report \
  --agent custom \
  --id "my-task" \
  --status done \
  --title "My Project" \
  --preview "All 42 tests passed."
```

---

## Architecture

```text
Sources/
├── VinkCore/      # Shared models, atomic per-session JSON storage, transcript reader, hook config manager
├── VinkHook/      # Ultra-fast native CLI binary invoked by agent lifecycle hooks
└── Vink/          # Native macOS AppKit + SwiftUI app (Notch Island, Draggable HUD, Buddy, Workflows, Scheduler)
```

All state lives locally in `~/.vink/`:
- `~/.vink/sessions/*.json` — Atomic per-session state files (zero contention across concurrent agents, instant Darwin notifications)
- `~/.vink/workflows.json` — Your saved workflows & schedules
- `~/.vink/workflow-runs/*.md` — Saved Markdown reports from background workflow runs

## Privacy

Vink is **100% local-first**. It makes zero network requests, collects zero telemetry, and never sends your prompts, code, or transcripts anywhere.

## License

MIT — see [LICENSE](./LICENSE).
