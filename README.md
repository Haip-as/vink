# Vink

> A charming, Apple-native Dynamic Island, floating glass HUD, and 1-click workflow runner for your AI coding agents on macOS.

*Vink* (Norwegian for *"wave"* or *"hint"*) lives quietly in your MacBook notch, menu bar, and external monitor — keeping watch over all your parallel coding agents, nudging you warmly when one needs your input or finishes, and letting you kick off reusable or scheduled agent workflows in a single click.

100% local, zero telemetry, zero subscriptions, pure Swift & SwiftUI.

---

## Features

- **MacBook Notch Dynamic Island** — Measures your physical MacBook notch and wraps seamlessly around it with an animated little Buddy peeking out on the left wing and live status/timers on the right. Hover or click to expand, pin it open, or let it auto-peek on alerts.
- **Draggable Adaptive Glass HUD** — Built for multi-monitor setups. Drag a translucent macOS frosted-glass overview card freely across any display (including external monitors), click the header to collapse/expand, and see every active agent's real macOS app icon, tool progress, and message preview at a glance.
- **Animated Vink Buddy** — Expressive 30fps SwiftUI vector companion that sleeps when idle, glances around while thinking, hops eagerly when an agent needs your input, and smiles with rosy cheeks when a task finishes.
- **Zero-Config Multi-Agent Support** — Auto-detects and connects installed agents in one click:
  - **Antigravity & Antigravity IDE** (`~/.gemini/config/hooks.json`)
  - **Claude Code** (`~/.claude/settings.json`)
  - **Codex** (passive zero-config watcher on `~/.codex/sessions/`)
  - **Cursor** (`~/.cursor/hooks.json`)
  - **OpenCode** (`~/.config/opencode/plugins/vink.js`)
  - **Any custom CLI or script** via `~/.vink/bin/vink-hook --report`
- **Message, Question & Plan Previews** — Reads the latest reply from local session transcripts and extracts question options or plan summaries so you know *what* happened before switching windows.
- **1-Click Workflows & Schedules** — Save reusable prompts (like PR reviews, bug triage, or morning standup briefs), choose your project folder and agent (`agy`, `claude`, or `codex`), run either as a silent **Background Report** (with built-in Markdown result viewer) or an **Interactive Terminal** session, and optionally schedule them daily, on weekdays, or every *N* hours.
- **macOS Native Touches** — Real app icons from `/Applications`, click-to-focus the exact host app, multi-dot menu bar status strip, Launch at Login, and optional *Keep Mac awake while agents run* (`IOPMAssertion`).

---

## Quick Start

### Requirements
- macOS 14 (Sonoma) or newer
- Swift 5.9+ / Xcode Command Line Tools

### Build & Install Locally

```bash
git clone https://github.com/Haip-as/vink.git
cd vink
./scripts/build-and-install.sh
open ~/Applications/Vink.app
```

This builds and installs:
- `~/Applications/Vink.app`
- `~/.vink/bin/vink-hook` (ultra-fast native Swift hook reporter, < 5ms execution time)

Open **Vink** from the menu bar → **Settings** → **Connect All** to link your detected coding agents with one click.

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
