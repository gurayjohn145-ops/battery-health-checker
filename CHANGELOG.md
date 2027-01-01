## v6.0.0

### Two complete designs
- **SETTINGS → Interface** now switches between **NOTHING** (the dot-matrix design, unchanged) and **GLASS**. Each has its own font, icons, animations and touch effects. Nothing is shared between them, and the choice survives a reboot.

### Glass, rebuilt
- **Green meadow** as the standard background: sky glow, soft leaves, a melting band of yellow flowers and deep grass in front. Buttons, cards, charts and accents use matching leaf green and buttercup yellow. Stones, Dusk and Night can still be chosen with the picture button.
- **Clear thick glass** with bent edges, bright rims, a small glint and colour fringes. Every plate, button, label and the menu are one material.
- **Glass you can touch**: a finger makes a dimple with a ring and fine ripples, dragging leaves a wake, and waves cross and settle. Buttons and cards sink where you press, follow the finger and swing back. The sidebar swells, and choices slide like a drop.
- **Charging animation** after the phone's own charging screen: rising light with glitter, a growing ring with a turning highlight, split colours at its edges, ripples that bend the picture, and a running percentage with decimals. It opens when you plug in while the page is open (can be switched off) and with **Play**.
- **Run Process** follows the design: dot-matrix scan in Nothing, the charging ring in Glass.
- Font Inter in Glass, dot-matrix font in Nothing. Only the fonts of the active design are loaded.
- New icon set for Glass.

### Performance
- One drawing surface for all glass. At rest nothing is drawn. The charging ring needs one drawing call per frame.
- If frames are late while something moves, the glass is drawn with fewer pixels and returns to full sharpness when it stops.
- Backgrounds are prepared away from the page's main work, and the effects are compiled without blocking the start.
- **Frame check** (Glass effects) now also tests touch waves and shows the real frame times of your phone.

### Bugs fixed
- The Action button could play the dot-matrix scan inside Glass when the glass was still starting.
- The status label repeated itself ("Charging • charging").
- Sideways drags inside cards were taken by the page scroll.
- The first health number in Glass used the dot-matrix intro.
- `skip_mount` added: the module has no system files, so KernelSU has nothing to mount.

## v5.3.0

### New: a second interface, Liquid Glass
- **SETTINGS → Interface** switches between **Original** (unchanged, still the default) and **Glass** at any time, without a reboot. The choice is stored in `config.env`, so it survives a reboot, a module update and a cleared WebView.
- A glass sidebar that starts as a falling drop, swells under your finger, names each icon, opens a quick look on hold and pours open into a full menu with search, live values and the latest sessions. Swipe right to open it, swipe left to close it.
- Every section and button of the Original is in Glass too. The moon button switches the view between dusk and night.
- **Glass effects** (drop icon): blur intensity, blur opacity, liquid glass opacity, glass transparency, glass reflection and effect intensity, with a live preview, numbers, reset to default and saving.
- The glass darkens by itself where the picture behind it is bright, so text stays readable with every slider position.
- **Frame check** in the same section plays the menu and scrolling for 4 seconds and shows the real frame times of your phone.

### How it stays light
- No live background blur. The picture is blurred once and kept; the content plate is drawn once and kept. At rest nothing is drawn at all.
- The Original loads none of the glass files.
- If moving frames are late for a while, the moving glass is drawn with fewer pixels until it stops.
- No WebGL, a lost GPU, a missing file or two failed starts never leave you with a broken page: it falls back to plain glass or to the Original.

### Bugs fixed
- `config.env` was executed as root shell code. A damaged line could stop the logger, and a changed one could run a command. It is now read as plain values, and only known settings are accepted.
- Clearing the data folder or installing the module again without a reboot could leave two loggers writing the same files, which mixed sessions (for example "100→0%"). The older logger now leaves by itself, and such leftovers are not shown.
- A full storage could empty `config.env` while a setting was being saved.
- The FPS badge of the charge animation was capped and partly assumed. It now shows the measured value.
- Errors inside an animation were hidden. They are now reported in the WebUI console.

## v5.2.0

### Fixed: sessions showed "--" for screen on, screen off and average current
- v5.1.0 trimmed `samples.jsonl` with a wrong offset: it cut the first digit off every timestamp, so every sample looked too old and the **whole file was emptied about once an hour**. Sessions kept their start and unplug time but had no samples left, and the page then showed "CHARGING SESSION ACTIVE" for sessions that had ended long ago.
- Session and hour totals are now added up while they happen and frozen when the session ends. No statistic depends on a raw sample file any more.
- The first start repairs the old logs once: the last ~2 days are rebuilt from `drain.log`, older sessions from the v5.0 history and the hour totals. The originals are kept in `/data/adb/oplus_batt_pro/backup_v510`.

### Other bugs fixed
- Screen time could be counted twice in TODAY and LAST 7 DAYS; LAST 7 DAYS showed only today's totals; the 7-day level chart was always flat.
- Average temperature drifted towards 0 °C after a few sessions (its counter was never reset).
- Average current ignored the hours the phone sleeps. Sleep now counts with the battery % it really used.
- A finished session showed the live battery level as its own.
- An hour in which a charge began late was given to the wrong session.
- Per-app use was added again in full after every partial charge, which inflated 24H / DAY / WEEK / MONTH.
- SuperVOOC handshakes and re-seating the cable no longer split a session.
- Time while the phone is off or restarting is reported as "not logged" instead of screen off.
- Hour bars were empty in time zones with a half-hour offset.
- Charge history was ignored by REAL WH on awk builds that reject the old pattern.
- Small microamp readings while idle could be read as amps.
- RESET LOGS and CLEAR deleted everything with one tap; both now ask for a second tap.

### Lighter and smoother
- Background logger: about 47 started processes per 5 s loop before, about 1 every 10 s now; while charging 56 per second before, under 1 now. Hour totals are written once an hour instead of every minute.
- Per-app snapshot every 30 min (60 min with the screen off) instead of every 15 min.
- The WebUI no longer waits for Google Fonts; the same fonts are bundled.
- Every root command runs once. Before, a slow one could run up to three times, and the last try froze the page.
- One refresh timer that only reads what is on screen; the drawing loop stops when nothing moves; charts and lists are redrawn only when they change, and never while you scroll.
- The logger leaves the root manager's process group, so closing the manager does not stop it.

### Removed
- Charging limit engine (switched off since v5.0.0, but it still ran in every loop).
- DRAIN LOG chart: it repeated the Battery Monitor. Its %/h figure is now the headline there.
- OPEN / CLOSE switch of the Battery Monitor, `samples.jsonl`, and the 10-second audio check.

### Changed
- RECENT SESSIONS lists every charge session; tap one to open it, also from earlier days.
- Reboot after flashing: the previous version keeps logging until then.

---

## v5.1.0 (Battery Monitor redesign & charging-session engine)

### Major changes
1. **Complete dot-chart replacement.** Every circular-dot monitoring chart (Battery Monitor + Drain Log) is now solid vertical rounded bars with stock ColorOS-style proportions: ~8.3 px bars on a ~12.2 px pitch (24 hourly columns), rounded tops, flat baselines, gridlines at 0/50/100% and right-side percentage labels, responsive SVG scaling, and short CSS geometry/colour transitions on update. The Nothing **Doto** dot-matrix typography, dark surface, dot texture, cards, red accent and all other WebUI elements are preserved.
2. **Nothing-only palette.** Nothing Red `#D71921` for screen-on and selected bars, `#FFFFFF` for screen-off / battery level, `#5A5A5A` for dim labels, `#2A2A2A` for inactive bars/gridlines, `#000000` background, `#0D0D0D` surfaces. Charging bars use a distinct white body with a Nothing Red cap and red session marker — no ColorOS green/blue/grey colours introduced.
3. **Two stock-style charts.**
   - *Battery Level / Charging*: real hourly battery percentage bars, charging periods marked, every bar tappable, selected hour + percentage tooltip.
   - *Screen Activity*: stacked screen-on (red) / screen-off (white) bars from actual measured durations, 0–60 min (auto-scaled) axis, updates as telemetry arrives.
4. **Charging-session-based Battery Monitor (main feature).** Session windows are derived from real charger plug/unplug edges, not from "today". Selecting any bar resolves the charging session responsible for that period and displays that session's **SCREEN ON**, **SCREEN OFF**, **AVG CURRENT** plus charging start, start %, unplug time, unplug %, current %, elapsed time since unplug, sample count and data-quality status. Different sessions are never mixed; unavailable history shows an honest message instead of invented numbers. `DEFAULT VIEW` button (or tapping the same bar) restores the live TODAY / LAST 7 DAYS overview.
5. **Interactive real-time AVG CURRENT.** The tile recomputes the mean of actual discharge current samples for the selected session (excluding charging samples, invalid/zero readings and out-of-range values), updates on every telemetry refresh, and can be tapped to recompute immediately.
6. **Persistence, reboot recovery & safe upgrade.** Append-only `samples.jsonl` and `charge_sessions.jsonl` under `/data/adb/oplus_batt_pro`, atomic writes, cooperative locks, and `migrate_v510.sh` which converts existing `drain.log` / `drain_hist.jsonl` / `last_charge.env` into the new format **without deleting any user logs**. Migrated records are labelled `LEGACY` / `start_approx` where the original charge start was not logged. Reboot during charging or discharging restores the exact active session without duplicating it.

### Bugs fixed (audit findings)
- **Sticky current-unit cache**: `CURR_UNIT_CACHE=ua` persisted across different sysfs paths, dividing mA readings by 1000. Replaced with shared path-aware `norm_ma()` in `lib_common.sh`, used by daemon, `get_stats.sh`, IR tracking and migration. Handles negative µA/mA, decimals, missing/invalid sensors and implausible values.
- **Screen-state cache never persisted**: `screen_on()` ran inside `$(...)` so its `SCR_MODE` cache was lost in a subshell, re-running glob/dumpsys every sample. Now initialised once in the parent shell (`init_screen_mode`), enabling cheap per-loop backlight edge detection for exact screen-on/off transitions without extra polling or processes.
- **Missing/zero current readings diluted averages**: `DS_MA_SUM` counted invalid samples as 0; now only valid positive current samples contribute (with separate `DS_TN` for temperature).
- **Unplug commit could be lost**: the first non-charging sample only armed a 15 s debounce and no further sample occurred, leaving `unplug=0`. Definitive `Discharging` now commits immediately using the exact first non-charging timestamp; handshake dips still debounce 15 s.
- **Boundary sample excluded from session stats**: the sample at the exact unplug timestamp was skipped by session statistics, dropping its current reading. Fixed.
- **Duplicate daemon collectors**: added O(1) `.daemon.lock` with PID + heartbeat refresh in `pwr_daemon.sh`, plus pid + lock checks in `start_daemon.sh` and copy-on-change caching.
- **Concurrent `drain_stats.sh` writers / partial JSON**: added cooperative lock, strict final JSON validation and atomic writes to both `DATA_DIR` and `WEB_DIR`.
- **Invalid JSON on fresh installs / missing `hours.log`**: guarded empty CORE and ensured `hours.log` exists before awk.
- **Malformed sysfs numeric strings**: tightened `read_signed_into` validation.
- **Monotonic telemetry timestamps**: append-only logs clamp against RTC jumps at boot and keep chronological ordering.
- **WebUI selection consistency**: range switches, app-range switches and toggles now clear session state together; bar hit areas cover the full column width within plot bounds.

### Compatibility
KernelSU / KSU-Next / APatch module ID `coloros_wm_dpi` preserved; no new background services; Android 16 / ColorOS & realmeUI sysfs paths unchanged; all v5.0.0 SOH, Real-Wh, charge animation, sound/haptic, settings and per-app features retained.

---

## v5.0.0 (research-backed audit)

### Research basis (primary sources consulted)
- Linux kernel power_supply class: https://docs.kernel.org/power/power_supply_class.html
  - Units are **µV, µA, µAh, µWh, seconds, tenths of °C**; `CHARGE_FULL_DESIGN` = nameplate design charge; `CHARGE_FULL` = learned full charge at current conditions; `CHARGE_COUNTER` = raw coulomb count; `CAPACITY` = percent; `HEALTH` is a qualitative enum, not a % SOH. "Don't mix" charge (µAh) and energy (µWh).
- Android health HAL: https://source.android.com/docs/core/perf/health and AOSP `BatteryHealthData.aidl`
  - `batteryStateOfHealth` = "Measured battery state of health (remaining estimated full charge capacity relative to the rated capacity in %)" — confirms `FCC / design × 100`.
- TI SLUA684 "Accuracy and Verification Methodologies for Advanced Fuel Gauges": https://www.ti.com/lit/an/slua684/slua684.pdf
  - `SOC = RM / FCC`; usable capacity varies with load, temperature and impedance; RM can **rise** while discharging as the pack warms; gauges track impedance; verification by full-to-empty coulomb integration (`RM_error = FCC_true - Q_integrated - RM_report`).
- Analog Devices "A Closer Look at SoC and SoH Estimation": https://www.analog.com/media/en/technical-documentation/tech-articles/a-closer-look-at-state-of-charge-and-state-health-estimation-tech.pdf
  - `SOH = 100% × C_max / C_rated`; coulomb counting accumulates losses; voltage needs current-proportional and temperature compensation; SOH is re-learned at genuine full/empty transitions.
- Apple battery health: https://support.apple.com/en-gb/101575
  - "Maximum battery capacity measures the device battery capacity in relation to when it was new"; impedance rises with age, low SoC and cold; recalibration exists.
- TI fuel gauge overview: https://www.ti.com/power-management/battery-management/fuel-gauges/overview.html
  - Impedance Track uses DOD, Qmax, resistance vs DOD, load and temperature; ChemID + learning cycle required.

### Applied recommendations
1. Capacity SOH from **learned FCC / design capacity × 100** (Android AIDL + AD formula). Removed arbitrary blending with Real-Wh and the fabricated `bms_health = 100` clamp. Invalid ranges are flagged, not invented.
2. Kept charge (mAh) and energy (Wh) strictly separate. Added direct `energy_full_design` (µWh) as the preferred design-energy reference — and **fixed the daemon to use the same reference as get_stats.sh** (it previously always used a derived cell-level value, causing inconsistent Real-Wh health between history and the dashboard).
3. Remaining Capacity: kept the gauge's sensor value and exposed the coulomb expectation (`rem_src`, `rem_calc_mah`). Per TI, RM legitimately differs from a naive `FCC × SOC` because of load/temperature/voltage cutoff and gauge smoothing — so it is **not** blindly replaced; a large mismatch is labelled explicitly.
4. Dual-cell 2S: pack voltage ≈ 2 × cell voltage, series current is pack-level, charge Ah is unchanged, energy doubles. Verified with the screenshot test case.
5. Charge limit forced OFF even if an old config.env still has `CHG_LIMIT_ON=1` (stale-setting bug).
6. Run Process: one shared beat timeline; first animation frame, vibration and sound all fired from the same event; no intentional software delay (removed 150 ms sound timer and 30 ms audio offset).
7. Vibration: Android vibrator service with `-f` + amplitude 255 (AOSP MAX_AMPLITUDE) — independent of media volume and volume buttons; cache upgraded to max-amplitude method.
8. Sound output logic: new `audio_state.sh` detects active output + STREAM_MUSIC volume in the background (10 s, never on the Run tap). Phone speaker → in-app gain compensates system volume (fixed 100% playback); Bluetooth → neutral gain so system volume/buttons apply. Android system volume is never changed.

### Before/after using your screenshot values
Input: FCC 4294 mAh, design 4500 mAh, SOC 66%, RM 2726 mAh, pack 7.89 V / -0.55 A, cell 3.945 V.

| Metric | v4.8.9 | v5.0.0 |
|---|---|---|
| Overall health | blended value (e.g. 95.42% only if BMS dominated; 97.26% in the earlier screenshot) | **95.42%** = 4294/4500 × 100, source `BMS`, basis `capacity FCC / design` |
| Remaining | 2726 mAh, unexplained | 2726 mAh (`rem_src: sensor`), with `rem_calc_mah: 2834` shown for comparison |
| Pack power | -4.34 W | -4.34 W (verified, unchanged) |
| Cell power | 2.17 W | 2.17 W (verified, unchanged) |
| OEM SOH | 100% | 100% with `oem_soh_src` label (chip/qmax/fcc) |
| REAL WH confidence | LOW • 43% (43% cumulative span) | unchanged; label accurate per threshold rules |

### Bugs fixed
- Fabricated 100% SOH on implausible FCC; arbitrary weighted blend of incompatible measurements.
- Daemon/get_stats design-energy mismatch affecting Real-Wh health.
- Remaining-capacity inconsistency with no source transparency.
- Stale `CHG_LIMIT_ON=1` in config.env surviving the charge-limit removal.
- Run Process sound lagging 150–180 ms behind animation/vibration.
- Fixed sound level ignoring speaker vs Bluetooth output.
- Earlier (v4.8.8/4.8.9) fixes retained: per-app names, hourly-log seeding, plug-cycle baseline, instant WebUI refresh, Settings tab.

### Verification performed
- `sh -n` on all shells, `node --check` on WebUI JS, `unzip -t` on the package.
- Simulated sysfs run of `get_stats.sh` reproduced all screenshot values exactly.
- Simulated `dumpsys audio` verified `audio_state.sh` returns speaker `0 0.467` and Bluetooth `1 0.267`.
- Daemon ran under simulated charging input and produced session energy without errors.

### Requires physical-device testing
Vibration feel, actual AudioContext latency, speaker/Bluetooth auto-switch timing, and real frame rate under KernelSU WebView.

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
