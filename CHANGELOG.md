## v4.8.9
- Real-time Battery Monitor, Drain Log, per-app stats & Charge History
- Fixed app names to show real packages (correct batterystats UID/mAh fields, no smearing override)
- Fixed charge-cycle baseline reset
- Fixed hourly log seeding
- 15-minute collection now runs regardless of screen state
- Instant WebUI refresh on open
- Charge limit UI removed; Settings moved to its own tab

## v4.8.9
- Real-time Battery Monitor, Drain Log, per-app stats & Charge History
- Fixed app names to show real packages (correct batterystats UID/mAh fields, no smearing override)
- Fixed charge-cycle baseline reset
- Fixed hourly log seeding
- 15-minute collection now runs regardless of screen state
- Instant WebUI refresh on open
- Charge limit UI removed; Settings moved to its own tab

## v4.7.5

### Fixed
- Charging limit: the module could not find any control file on some shells (seen on Android 17) even though /sys/class/oplus_chg/battery/mmi_charging_enable was present and writable. Nodes were stored as "path|stop|enable" and split with ${x%%|*}, which did not cut at the pipe there. Nodes are now space-separated and read line by line, so the node list is no longer empty.
- Added a last-resort direct write to mmi_charging_enable by its literal path if the candidate list is ever empty.
- Auto-discovered nodes are now limited to plain 0/1 switches (e.g. a node holding "0,0,0,0" is skipped).
- State saved by an older build is dropped and charging is handed back.

### Included from v4.7.4
- A control file the kernel accepted is no longer rejected because it reads back a different value.
- A read-only or ignored charge_control_end_threshold no longer blocks the other nodes.
- The WebUI says why the limit is not working, and the install restarts the old background daemon.

### Diagnostics
- Copy Diagnostics now shows the shell, SELinux mode, kernel and ROM build, plus a pipe-split self-test line.

### Notes
- Tested in a simulated sysfs and not yet confirmed on every device. If the limit still does not hold, tap the red status text in Settings, copy the diagnostics and attach them to an issue.

## v4.7.4

### Fixed
- Charging limit: a control file the kernel accepted a write to is no longer rejected just because it reads back a different value. Some OPlus drivers report their own state right after a write, which made every node look "refused" and ended in NO CONTROL NODE ACCEPTED. Whether charging really stopped is still checked from the charge current / status.
- A read-only or ignored charge_control_end_threshold no longer blocks the other control nodes (falls through after 30 s of charging past the limit).
- Installing an update now restarts the old background daemon, so the new scripts run right away instead of the old code staying in memory.

### Improved
- The WebUI now says why the limit is not working: "no writable charge-control file" or "every write was refused".
- Copy Diagnostics now includes SELinux mode, kernel, ROM build, file permissions and the failure reason.

### Notes
- Tested in a simulated sysfs, not yet on every device. If the limit still does not hold, tap the red status text in Settings, copy the diagnostics and attach them to an issue.

## v4.7.3
- **Charging Limit Fix:** Cuts charging within ~1 second of reaching the set limit and displays `NOT CHARGING` in the WebUI while holding.
- **Freeze & Stability Fixes:** Runs heavy per-app stats collection only when the phone is quiet, prevents haptics from piling up, and adds a boot guard / safe mode.

## v4.7.1
### New: Charging limit
- Set a limit from 60% to 100% in 1% steps under **Settings → Charging limit**.
- At or above the limit while plugged in, charging is stopped through the first charge-control node your device accepts. The module checks that the battery status really leaves "Charging".
- Charging resumes at limit − 2%, so it stays between the two instead of flapping.
- **Early-stop fix:** if the ROM stops charging below your limit (for example stuck at 80% with a 90% limit), charging is switched back on. This is never forced at 42 °C or hotter.
- Charging is always handed back when the feature is turned off, when the daemon stops, on uninstall, and when the battery drops below the resume level.
- The charge-control files your device has are listed in `/data/adb/oplus_batt_pro/chglimit.txt`.
- Not yet tested on real hardware. If the limit doesn't hold, open an issue and attach `chglimit.txt`.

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
