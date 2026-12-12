# Battery Health Checker (KernelSU module)

A root module for **OPlus / ColorOS / realme / OnePlus** phones that reads the battery management system, estimates
real battery health from measured charge sessions, and shows it in a dot-matrix "Nothing-style" WebUI.

> Developed and tested on a **realme GT Neo 3 (150 W, dual-cell)** running a **ColorOS 17 / Android 17 port** (OPPO Find X8 base).
> Other OPlus devices may work, but have not been tested. Health and per-app figures are **estimates**.

## Screenshots

<table align="center">
  <tr>
    <td align="center" width="33%"><img src="docs/screens/dashboard-dark.jpg" alt="Dashboard (dark)"><br><sub><b>Dashboard</b> · dark</sub></td>
    <td align="center" width="33%"><img src="docs/screens/dashboard-light.jpg" alt="Dashboard (light)"><br><sub><b>Dashboard</b> · light</sub></td>
    <td align="center" width="33%"><img src="docs/screens/wh-logs.jpg" alt="Charge session logs"><br><sub><b>WH LOGS</b> · charge sessions</sub></td>
  </tr>
  <tr>
    <td align="center" width="33%"><img src="docs/screens/drain-log.jpg" alt="Drain log"><br><sub><b>DRAIN</b> · 24 h drain log</sub></td>
    <td align="center" width="33%"><img src="docs/screens/apps-usage.jpg" alt="Apps by screen time"><br><sub><b>DRAIN</b> · apps by time</sub></td>
    <td></td>
  </tr>
</table>

## Features

- **Battery health** from measured energy per charge session (edge-to-edge Wh method), with dual-cell support.
- **Live telemetry**: power, current, voltage, temperature, cycle count, design capacity.
- **Charge session log** (last 60 sessions): range, Wh, duration, health estimate.
- **Drain log** (DRAIN tab): 24 h dot chart, average drain, screen-on vs screen-off drain, average current and temperature,
  recent discharge sessions.
- **Apps tab**: which apps (system apps included) use the most battery and the most screen time, for
  CHARGE / 24 H / DAY / WEEK / MONTH.
- **Run process** (Action button): full-screen scan with dot-matrix animation, haptics and sound. Sound follows the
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

## How it works

- `bin/pwr_daemon.sh` runs from boot. It integrates charging energy every 2 s while charging and every 5 s when idle, and
  samples the drain log once a minute.
- `bin/apps_stats.sh` runs every 15 minutes in the background: it reads Android's own per-app power estimate
  (`dumpsys batterystats`) and usage statistics (`dumpsys usagestats`).
- `bin/get_stats.sh` builds the JSON the WebUI reads.
- All data stays on the device in `/data/adb/oplus_batt_pro`. The module makes **no network requests**.

## Troubleshooting

- **No per-app data**: some ROMs print `dumpsys` differently. A sample is saved to
  `/data/adb/oplus_batt_pro/appdbg.txt`; attach it to an issue.
- **Phone feels warm**: set `DRAINLOG=0` and reboot to stop all background logging.
- **Uninstall** removes `/data/adb/oplus_batt_pro` (history and logs).

## Credits and license

Author: Joe. Released under the [MIT License](LICENSE).
"Nothing" is a trademark of Nothing Technology Limited. This project only imitates the dot-matrix look and is not
affiliated with or endorsed by Nothing.
