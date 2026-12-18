# Contributing to Vink

Contributions are very welcome! Vink is designed to stay lightweight, Apple-native, and 100% local-first.

## Local Development

```bash
# Build & install to ~/Applications/Vink.app and ~/.vink/bin/vink-hook
./scripts/build-and-install.sh

# Launch
open -n ~/Applications/Vink.app
```

## Guidelines

- Keep `vink-hook` fast (< 10ms) and fail-open so it never slows down or blocks coding agents.
- Avoid external dependencies unless strictly necessary — Vink builds with zero SwiftPM package dependencies.
- Respect user configs when merging hooks (never overwrite unrelated keys in `~/.gemini/config/hooks.json`, `~/.claude/settings.json`, or `~/.cursor/hooks.json`).
- Keep UI calm, tactile, and adaptive to both Light Mode and Dark Mode.
