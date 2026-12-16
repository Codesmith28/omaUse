# omaUse

Minimal active screen-time & app-usage tracker for the Omarchy bar.

## Transparency & Footprint

- **Resource consumption:** ~4.5 MB RSS, 0.0% idle CPU, <0.05% active CPU.
- **Polling / wakeup rate:** 0 Hz idle polling via Wayland `ext-idle-notify-v1` and event-driven `ToplevelManager`; flushes to SQLite on active-window switches and every 60s while active (up to `<60s` may be un-flushed on abrupt power-off or logout).
- **What is read & logged:** `YYYY-MM-DD`, active seconds, and sanitized Wayland `appId` (e.g. `firefox`, `ghostty`) in `~/.local/state/omarchy/omause/usage.db` (90-day retention).
- **What is monitored:** Idle/active state, lock state, suspend jumps, and focused `appId` — **NO** window titles, **NO** keystrokes, **NO** network telemetry.

## Install

**Prebuilt release (Arch / Omarchy):**
```sh
make prod
```

**Build from source (requires Rust):**
```sh
make dev
```

## Controls

- **Bar icon:** Minimal icon only (hover for today's total).
- **Click:** Opens popup with Today, This Week / This Month, locale-aware smooth weekly curve, Top 5 apps + All Apps view, and Info popover.
- **Uninstall:** `make uninstall` (add `PURGE=1` to also remove `usage.db`).

## License

[MIT](LICENSE)
