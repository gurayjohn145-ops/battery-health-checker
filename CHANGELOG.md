## v4.6.0
- Battery Monitor (DRAIN tab): Today / Last 7 days card with last-charge level, Nothing dot-style hourly chart, tap-to-inspect hour %, and dynamic per-app list.
- Screen On / Screen Off & Apps: Actual durations (3H 00M, 0H 30M) in Doto dot-matrix and dot-bar app rows with % plus time.
- ROM Battery Data Fix: Extra parsing methods for ColorOS dumpsys batterystats, with a labelled screen-time and drain estimate fallback when missing.
- Charge Animation & Haptics: Animation rate badge, smoother 90Hz pacing, and restored max haptic amplitude with a ROM fallback.
- Version & Metadata Cleanup: Aligned version labels across scripts and module metadata.

## v4.5.7
- Added a new and fresh look to the Web UI.
- Added KernelSU Manager OTA update support via `updateJson`.
- Restored the `bin` scripts and module assets for a complete build.
- Updated release packaging and metadata for smoother updates.

Changelog

v4.5.6

- Improved haptic synchronization with the charging animation.
- Restored the original dot-matrix text style.
- Fixed charging animation stuttering for smoother playback compared to the previous build.

v4.5.5

- DRAIN tab: apps ranked by battery use and by screen time (system apps included) for CHARGE / 24H / DAY / WEEK / MONTH.
- Run-process sound follows the system media volume; vibration uses the system's own strength. Nothing is forced to maximum.

v4.5.4

- New DRAIN tab: 24 h dot chart, screen-on / screen-off drain, average current and temperature, recent discharge sessions.
- Lighter background daemon (2 s while charging, 5 s idle) and a gentler WebUI refresh.
- New Nothing-style module banner.

v4.5.3

- Banner and run-process sound.
