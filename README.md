# omaUse

Minimal active screen-time & app-usage tracker for the Omarchy bar.

## Screenshots

| Popup | Details |
| :---: | :---: |
| <img src="demo/popup.png" alt="Popup with today's and this week's screen time, a bar per day, and the top apps" width="260"> | <img src="preview.png" alt="Details window with the week's chart, statistics, and every app for the selected day" width="560"> |

## Transparency & Footprint

- **Resource consumption:** tracker ~4.5 MB RSS, 0.0% idle CPU, <0.05% active CPU. The bar hourglass moves only while the popup or Details is open, so it costs nothing the rest of the time.
- **Polling / wakeup rate:** 0 Hz idle polling via Wayland `ext-idle-notify-v1` and event-driven `ToplevelManager`; flushes to SQLite on active-window switches and every 60s while active, when the lock state is checked too (up to `<60s` may be un-flushed on abrupt power-off or logout).
- **What is read & logged:** `YYYY-MM-DD`, active seconds, and sanitized Wayland `appId` (e.g. `firefox`, `ghostty`) in `~/.local/state/omarchy/omause/usage.db`.
- **What is monitored:** Idle/active state, lock state, suspend jumps, and focused `appId` — **NO** window titles, **NO** keystrokes, **NO** telemetry. Nothing is recorded while the lock state is unknown. The only network access is the tracker download after an install or update.

## Install

```sh
omarchy plugin add https://github.com/codesmith28/omaUse.git --enable
```

On its first start the plugin downloads the tracker for its version (about 350 KB, x86_64 or aarch64) from this repository's [releases](https://github.com/codesmith28/omaUse/releases). It runs the tracker only if it matches the SHA-256 in [plugin/SHA256SUMS](plugin/SHA256SUMS), which is part of the commit you installed, and checks that again every time it starts. Nothing is compiled on your machine.

**Requirements:** `sqlite`, `jq` and `curl`, all part of Omarchy.

**Update:** `omarchy plugin update codesmith28.omause`, then `omarchy restart shell`.

**Remove:** `omarchy plugin remove codesmith28.omause`. Your history stays in `~/.local/state/omarchy/omause`; delete that folder to erase it.

## Controls

- **Bar icon:** An hourglass that runs while the popup or Details is open (hover for today's total).
- **Click:** Opens the popup: totals and averages for the selected day and week, a bar per day with the week's daily average as a dashed line, and the day's apps. Click a bar to pick a day; the arrows browse weeks.
- **Details:** Opens a window in the middle of the screen with the same chart, every statistic for the week, and all apps for the day or the week. Left/Right picks a day, Page Up/Page Down a week, Esc closes.

## Development

`make dev` builds the tracker from source (requires Rust) and installs the plugin, `make prod` does the same with the released tracker, and `make test` runs the checks.

To release, set the new version in `manifest.json`, `core/Cargo.toml` and `core/Cargo.lock`, add its section to [CHANGELOG.md](CHANGELOG.md), and commit. Then:

1. Push only the tag: `git push origin v1.2.3`. The release workflow checks that the versions agree, runs the tests and publishes the binaries.
2. Pin them: `gh release download v1.2.3 -p SHA256SUMS -D plugin --clobber`, and commit.
3. Push `main`. Not earlier: until the checksums are pinned, the new version refuses to run its tracker. The marketplace workflow then asks the Omarchy plugin marketplace to list or update the plugin, which needs a `MARKETPLACE_TOKEN` repository secret.

## License

[MIT](LICENSE)
