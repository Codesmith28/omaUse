# Changelog

## Unreleased

### Fixed

- The tracker's checksums are part of the plugin's own commit instead of the release, and a tracker already on disk is checked before it runs.
- Nothing is recorded while the lock state is unknown. A failed or unrecognized lock check used to count as unlocked.

## 0.2.0 - 2026-12-25

### Added

- Redesigned popup: totals and averages for the selected day and week, a bar per day, and the week's daily average as a dashed line.
- Details window with every statistic for a week, and all apps for any day or the whole week.
- Browse earlier weeks. The full history is kept.
- Hourglass icon that runs while the popup or Details is open.
- Installs with `omarchy plugin add`: the plugin downloads the tracker built for its version and verifies its checksum, so nothing is compiled on your machine.

### Fixed

- Time is no longer counted while the screen is locked.
- Web apps are listed by their site name.
- `omause` rejects unknown options, so a mistyped `reset --today` can no longer erase all history.
- Changing time zone takes effect without a restart.

### Changed

- `manifest.json` moved to the root of the repository, as the Omarchy plugin marketplace requires.

## 0.1.0 - 2026-12-17

- First release: active screen time and app usage in the Omarchy bar.
