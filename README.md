# Battery Health Checker (KernelSU module)

A root module for **OPlus / ColorOS / realme / OnePlus** phones that reads the battery management system, estimates
real battery health from measured charge sessions, and shows it in a WebUI with two designs: **Nothing** (dot-matrix)
and **Glass** (Liquid Glass).

> Developed and tested on a **realme GT Neo 3 (150 W, dual-cell)** running a **ColorOS 17 / Android 17 port** (OPPO Find X8 base).
> Other OPlus devices may work, but have not been tested. Health and per-app figures are **estimates**.

## Features

- **Battery health** from measured energy per charge session (edge-to-edge Wh method), with dual-cell support.
- **Live telemetry**: power, current, voltage, temperature, cycle count, design capacity.
- **Charge session log**: range, Wh, duration, health estimate.
- **Battery Monitor** (DRAIN tab): hourly battery level and screen time for today and the last 7 days, average drain,
  screen-on and screen-off time, average current and temperature, and every charge session.
- **Apps tab**: which apps (system apps included) use the most battery and the most screen time, for
  CHARGE / 24 H / DAY / WEEK / MONTH.
- **Two designs**, switched in SETTINGS > Interface without a reboot and remembered afterwards.
- **Glass**: clear glass that reacts to touch, a charging animation, four backgrounds and six sliders with live preview.
- **Run process** (Action button): full-screen scan in the chosen design, with haptics and sound. Sound follows the
  system media volume and vibration uses the system's own strength; nothing is forced to maximum.
- Works with the background daemon, so charging is recorded **even when the root manager is closed**.

## Requirements

- Root with **KernelSU / KernelSU Next / SukiSU / APatch** (a manager that supports module WebUI).
- An OPlus-style battery interface (`/sys/class/oplus_chg/battery` or `/sys/class/power_supply/battery`).

## Install

1. Download the latest zip from **Releases**.
2. Flash it in your root manager (Modules > Install from storage), then reboot.
3. Open the module's **WebUI**, or tap **Action** for the run process.

## Updates (GitHub Releases)

Releases are automatic. Bump `version` and `versionCode` in `module.prop`, add a `## vX.Y.Z` section at the top of
`CHANGELOG.md`, then push to `main`. The *Release module* workflow builds the flashable zip, publishes a GitHub Release
and refreshes `update.json`, so KernelSU / KernelSU Next shows an update for installed copies.
Install from the **Releases** zip (it carries the `updateJson=` line that makes update detection work).

## Settings

Most options are in the WebUI settings. They are stored in `/data/adb/oplus_batt_pro/config.env`:

| Key | Values | Meaning |
|---|---|---|
| `DUAL_MODE` | `auto` / `on` / `off` | Treat the battery as dual-cell |
| `TEMP_OFFSET` | `-15` to `15` | Temperature correction in degrees C |
| `DESIGN_MAH` | `0` or `1000`-`20000` | Design capacity per cell (0 = auto) |
| `VIBRATE` | `1` / `0` | Run-process haptics |
| `SOUND` | `1` / `0` | Run-process sound |
| `DRAINLOG` | `1` / `0` | Drain, per-app and screen-time logging (`0` stops all of it) |
| `UI` | `original` / `glass` | Design of the WebUI |
| `GLASS` | six numbers | The Glass effects sliders |

## How it works

- `bin/pwr_daemon.sh` is the one background logger and runs from boot: every 3 s while charging, every 5 s with the screen
  on, every 10 s with the screen off. It never wakes a sleeping phone.
- `bin/apps_stats.sh` runs every 30 minutes (60 with the screen off): it reads Android's own per-app power estimate
  (`dumpsys batterystats`) and usage statistics (`dumpsys usagestats`).
- `bin/get_stats.sh` builds the JSON the WebUI reads.
- All data stays on the device in `/data/adb/oplus_batt_pro`. The module makes **no network requests**.

## Troubleshooting

- **No per-app data**: some ROMs print `dumpsys` differently. A sample is saved to
  `/data/adb/oplus_batt_pro/appdbg.txt`; attach it to an issue.
- **Glass does not start:** after two failed starts the Nothing design comes back by itself. To force it, run this in a root shell and open the WebUI again:
  `sed -i '/^UI=/d' /data/adb/oplus_batt_pro/config.env; echo UI=original >> /data/adb/oplus_batt_pro/config.env`
- **Phone does not boot:** restart it and, right after the first boot screen, press and release Volume Down more than three times, quickly. That is KernelSU's safe mode: all modules are switched off and you can uninstall this one.
- **Phone feels warm**: set `DRAINLOG=0` and reboot to stop all background logging.
- **Uninstall** removes `/data/adb/oplus_batt_pro` (history and logs).

## Credits and license

The backgrounds are original renders made for this module. Inter, Geist, Doto and Newsreader are used under the SIL Open
Font License (`webroot/fonts/OFL.txt`).

Author: Joe. Released under the [MIT License](LICENSE).
"Nothing" is a trademark of Nothing Technology Limited. This project only imitates the dot-matrix look and is not
affiliated with or endorsed by Nothing.
