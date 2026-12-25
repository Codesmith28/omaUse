# omaUse

Minimal active screen-time & app-usage tracker for the Omarchy bar.

## Transparency & Footprint

- **Resource consumption:** tracker ~4.5 MB RSS, 0.0% idle CPU, <0.05% active CPU. The looping bar hourglass costs the shell more than the tracking does, about 1% of one core in testing; it stops on a hidden bar, under fullscreen, on the lock screen, and with Hyprland animations off.
- **Polling / wakeup rate:** 0 Hz idle polling via Wayland `ext-idle-notify-v1` and event-driven `ToplevelManager`; flushes to SQLite on active-window switches and every 60s while active (up to `<60s` may be un-flushed on abrupt power-off or logout).
- **What is read & logged:** `YYYY-MM-DD`, active seconds, and sanitized Wayland `appId` (e.g. `firefox`, `ghostty`) in `~/.local/state/omarchy/omause/usage.db`.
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

- **Bar icon:** A looping hourglass (hover for today's total).
- **Click:** Opens the popup: totals and averages for the selected day and week, a bar per day with the week's daily average as a dashed line, and the day's apps. Click a bar to pick a day; the arrows browse weeks.
- **Details:** Opens a window in the middle of the screen with the same chart, every statistic for the week, and all apps for the day or the week. Left/Right picks a day, Page Up/Page Down a week, Esc closes.
- **Uninstall:** `make uninstall` (add `PURGE=1` to also remove `usage.db`).

## License

[MIT](LICENSE)
