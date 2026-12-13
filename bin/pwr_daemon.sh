#!/system/bin/sh
# --- environment hardening (KernelSU / KSU-Next / APatch / Magisk WebUI exec has a minimal PATH) ---
for _d in /data/adb/ksu/bin /data/adb/ap/bin /data/adb/magisk /system/bin /system/xbin /vendor/bin; do
  case ":$PATH:" in *":$_d:"*) ;; *) [ -d "$_d" ] && PATH="$PATH:$_d" ;; esac
done
export PATH
# Android toolbox/toybox may not ship a usable awk; prefer a root-manager busybox when present.
_BB=""
for _b in /data/adb/ksu/bin/busybox /data/adb/ap/bin/busybox /data/adb/magisk/busybox /system/bin/busybox /system/xbin/busybox; do
  [ -x "$_b" ] && { _BB="$_b"; break; }
done
if [ -n "$_BB" ]; then
  awk() { "$_BB" awk "$@"; }
elif ! command -v awk >/dev/null 2>&1; then
  awk() { echo "AWK_MISSING" >&2; return 127; }
fi
trap '' HUP
DATA_DIR="${DATA_DIR:-/data/adb/oplus_batt_pro}"
SESS_FILE="$DATA_DIR/session_state.env"
HIST_FILE="$DATA_DIR/history.jsonl"
mkdir -p "$DATA_DIR" 2>/dev/null
echo $$ > "$DATA_DIR/daemon.pid"

SYS_ROOT="${SYS_ROOT:-/sys}"
OPLUS="$SYS_ROOT/class/oplus_chg/battery"
BAT="$SYS_ROOT/class/power_supply/battery"
BMS="$SYS_ROOT/class/power_supply/bms"

read_pos_num() {
  for p in "$@"; do
    if [ -r "$p" ]; then
      val=$(cat "$p" 2>/dev/null | tr -d '\r\n ')
      case "$val" in
        ''|*[!0-9.]*) ;;
        *[1-9]*) echo "$val"; return 0 ;;   # contains a non-zero digit => value > 0 (no awk needed)
      esac
    fi
  done
  echo "0"
}

read_signed_num() {
  for p in "$@"; do
    if [ -r "$p" ]; then
      val=$(cat "$p" 2>/dev/null | tr -d '\r\n ')
      case "$val" in
        ''|'-'|'.'|*[!0-9.-]*) ;;
        *)
          echo "$val"
          return 0
          ;;
      esac
    fi
  done
  echo "0"
}

read_str() {
  for p in "$@"; do
    if [ -r "$p" ]; then
      val=$(cat "$p" 2>/dev/null | tr -d '\r\n')
      if [ -n "$val" ]; then
        echo "$val"
        return 0
      fi
    fi
  done
  echo "Unknown"
}

SELF_DIR=$(cd "$(dirname "$0")" && pwd)
SNAP_TICK=0
WAS_CHARGING=0
SESS_WH="0"
SESS_MAH="0"
START_CAP="0"
START_RM="0"
SESS_SEC="0"
PREV_TS="0"
PREV_PWR="0"
LAST_EST_WH="0"
LAST_EST_MAH="0"
LAST_SCENE_HEALTH="0"
SESS_EST_WH="0"
SESS_HEALTH="0"
SESS_SPAN="0"
EDGE_N=0; EDGE_C0=0; EDGE_W0=0; EDGE_C1=0; EDGE_W1=0; LAST_SEEN_CAP=0
HIST_MAX=60

# ---------------- DRAIN LOG (v4.5.4) ----------------------------------------------------------------------------
# One sample per 60 s of wall time (nothing runs while the phone is suspended: sleep is on the monotonic clock):
#   drain.log   ts cap current temp screen plugged     (last ~48 h)
#   drain_state.env / drain_hist.jsonl  the running discharge session and the closed ones (last 30)
# drain_stats.sh turns those into drain.json for the WebUI. DRAINLOG=0 in config.env switches all of it off.
DRAIN_FILE="$DATA_DIR/drain.log"; DSTATE="$DATA_DIR/drain_state.env"; DHIST="$DATA_DIR/drain_hist.jsonl"
DR_LAST=0; DR_CNT=0; SCR_MODE=""
# charging limit (v4.7): functions only, nothing runs while CHG_LIMIT_ON is 0
CL_OK=0
if [ -f "$SELF_DIR/chglimit_lib.sh" ]; then
  . "$SELF_DIR/chglimit_lib.sh" 2>/dev/null && CL_OK=1
  [ "$CL_OK" = "1" ] && { cl_diag; trap 'cl_release; exit 0' TERM INT; }
fi
HOURS_FILE="$DATA_DIR/hours.log"; HR_PTS=0; HR_PSCR=0; HR_PCAP=0; HR_PPL=0
DS_ACTIVE=0; DS_START_TS=0; DS_START_CAP=0; DS_LAST_TS=0; DS_LAST_CAP=0; DS_LAST_SCR=0
DS_ON_S=0; DS_OFF_S=0; DS_ON_P=0; DS_OFF_P=0; DS_MA_SUM=0; DS_T_SUM=0; DS_N=0
[ -r "$DSTATE" ] && . "$DSTATE" 2>/dev/null

screen_on() {   # 1 = screen lit. Backlight node first (a single read); dumpsys only when the ROM has no readable node.
  if [ -z "$SCR_MODE" ]; then
    SCR_MODE="none"
    for _p in /sys/class/backlight/*/brightness /sys/class/leds/lcd-backlight/brightness; do
      [ -r "$_p" ] && { SCR_MODE="$_p"; break; }
    done
  fi
  if [ "$SCR_MODE" = "none" ]; then
    if dumpsys power 2>/dev/null | grep -q 'mWakefulness=Awake'; then echo 1; else echo 0; fi
  else
    _b=""; read -r _b < "$SCR_MODE" 2>/dev/null
    case "$_b" in ''|0|*[!0-9]*) echo 0 ;; *) echo 1 ;; esac
  fi
}

# hours.log  (v4.6): one line per clock hour, kept 32 days:  hour_start  screen_on_s  screen_off_s  last_cap  charged(0/1)  drop_pct
# Feeds the BATTERY MONITOR card and the SCREEN ON / OFF duration tiles. The interval between two ticks is split over the
# hours it covers and belongs to the screen state it started in (same rule as the discharge sessions).
hours_tick() {   # $1 = screen (0/1)  $2 = plugged (0/1)
  if [ "$HR_PTS" -gt 0 ] && [ $((NOW_TS - HR_PTS)) -le 21600 ] && [ "$NOW_TS" -gt "$HR_PTS" ]; then
    [ -f "$HOURS_FILE" ] || : > "$HOURS_FILE"
    awk -v a="$HR_PTS" -v b="$NOW_TS" -v scr="$HR_PSCR" -v cap="$CAP" -v pcap="$HR_PCAP" -v pl="$2" -v ppl="$HR_PPL" -v keep=$((NOW_TS - 2764800)) '
      { seen[$1] = 1; on[$1] = $2; off[$1] = $3; c[$1] = $4; ch[$1] = $5; dr[$1] = $6 }
      END {
        t = a
        while (t < b) { h = t - t % 3600; e = h + 3600; if (e > b) e = b; d = e - t; seen[h] = 1; if (scr == 1) on[h] += d; else off[h] += d; if (c[h] + 0 == 0) c[h] = pcap; t = e }
        hb = b - b % 3600; seen[hb] = 1; c[hb] = cap; if (pl == 1) ch[hb] = 1
        if (pl == 0 && ppl == 0 && pcap > cap) dr[hb] += pcap - cap
        for (h in seen) if (h >= keep) printf "%d %d %d %d %d %d\n", h, on[h] + 0, off[h] + 0, c[h] + 0, ch[h] + 0, dr[h] + 0 }' "$HOURS_FILE" 2>/dev/null | sort -n > "$HOURS_FILE.tmp" && mv -f "$HOURS_FILE.tmp" "$HOURS_FILE"
  fi
  HR_PTS=$NOW_TS; HR_PSCR=$1; HR_PCAP=$CAP; HR_PPL=$2
}

drain_save() {
  cat <<EOF > "$DSTATE.tmp"
DS_ACTIVE=$DS_ACTIVE
DS_START_TS=$DS_START_TS
DS_START_CAP=$DS_START_CAP
DS_LAST_TS=$DS_LAST_TS
DS_LAST_CAP=$DS_LAST_CAP
DS_LAST_SCR=$DS_LAST_SCR
DS_ON_S=$DS_ON_S
DS_OFF_S=$DS_OFF_S
DS_ON_P=$DS_ON_P
DS_OFF_P=$DS_OFF_P
DS_MA_SUM=$DS_MA_SUM
DS_T_SUM=$DS_T_SUM
DS_N=$DS_N
EOF
  mv "$DSTATE.tmp" "$DSTATE" 2>/dev/null
}

drain_close() {   # log the finished discharge session (>= 10 min and >= 1 % used)
  _el=$((DS_LAST_TS - DS_START_TS)); _used=$((DS_START_CAP - DS_LAST_CAP))
  if [ "$_el" -ge 600 ] && [ "$_used" -ge 1 ]; then
    _avg=0; [ "$DS_N" -gt 0 ] && _avg=$((DS_MA_SUM / DS_N))
    printf '{"start":%d,"end":%d,"from":%d,"to":%d,"sec":%d,"on_s":%d,"off_s":%d,"on_p":%d,"off_p":%d,"ma":%d}\n' \
      "$DS_START_TS" "$DS_LAST_TS" "$DS_START_CAP" "$DS_LAST_CAP" "$_el" "$DS_ON_S" "$DS_OFF_S" "$DS_ON_P" "$DS_OFF_P" "$_avg" >> "$DHIST"
    tail -n 30 "$DHIST" > "$DHIST.tmp" && mv "$DHIST.tmp" "$DHIST"
  fi
  DS_ACTIVE=0
}

drain_start() {
  DS_ACTIVE=1; DS_START_TS=$NOW_TS; DS_START_CAP=$CAP; DS_LAST_TS=$NOW_TS; DS_LAST_CAP=$CAP; DS_LAST_SCR=$1
  DS_ON_S=0; DS_OFF_S=0; DS_ON_P=0; DS_OFF_P=0; DS_MA_SUM=0; DS_T_SUM=0; DS_N=0
}

drain_tick() {
  if [ -f "$DATA_DIR/drain.reset" ]; then      # CLEAR DRAIN LOG in the WebUI
    rm -f "$DATA_DIR/drain.reset" "$DRAIN_FILE" "$DSTATE" "$DHIST" "$HOURS_FILE" "$DATA_DIR/drain.json" \
          "${WEB_DIR:-/data/adb/modules/coloros_wm_dpi/webroot}/drain.json" 2>/dev/null
    DS_ACTIVE=0; DR_LAST=0
  fi
  [ "$DRAINLOG" = "0" ] && return 0
  [ "$CAP" -ge 1 ] 2>/dev/null || return 0
  [ $((NOW_TS - DR_LAST)) -ge 60 ] || return 0
  DR_LAST=$NOW_TS
  case "$STATUS" in Discharging) _pl=0 ;; Unknown) _pl=0 ;; *) _pl=1 ;; esac
  _scr=$(screen_on)
  _ma=$(read_signed_num "$OPLUS/current_now" "$OPLUS/ibat_ua" "$BAT/current_now" "$BMS/current_now")
  _tp=$(read_signed_num "$BAT/temp" "$OPLUS/battery_temp" "$BMS/temp")
  _a=${_ma#-}; _a=${_a%%.*}; [ "${_a:-0}" -gt 50000 ] 2>/dev/null && _a=$((_a / 1000))
  _t=${_tp#-}; _t=${_t%%.*}; [ "${_t:-0}" -lt 100 ] 2>/dev/null && _t=$((_t * 10))
  echo "$NOW_TS $CAP ${_ma:-0} ${_tp:-0} $_scr $_pl" >> "$DRAIN_FILE"
  hours_tick "$_scr" "$_pl"
  DR_CNT=$((DR_CNT + 1))
  if [ $((DR_CNT % 60)) -eq 0 ]; then tail -n 2900 "$DRAIN_FILE" > "$DRAIN_FILE.tmp" && mv "$DRAIN_FILE.tmp" "$DRAIN_FILE"; fi

  if [ "$_pl" = "1" ]; then
    [ "$DS_ACTIVE" = "1" ] && drain_close
  else
    if [ "$DS_ACTIVE" = "1" ] && [ $((NOW_TS - DS_LAST_TS)) -gt 21600 ]; then drain_close; fi   # >6 h gap = power-off
    if [ "$DS_ACTIVE" != "1" ]; then
      drain_start "$_scr"
    else
      _dt=$((NOW_TS - DS_LAST_TS)); _drop=$((DS_LAST_CAP - CAP)); [ "$_drop" -lt 0 ] && _drop=0
      # the interval belongs to the screen state it STARTED in (a long suspend ends with the screen waking up)
      if [ "$DS_LAST_SCR" = "1" ]; then DS_ON_S=$((DS_ON_S + _dt)); DS_ON_P=$((DS_ON_P + _drop))
      else DS_OFF_S=$((DS_OFF_S + _dt)); DS_OFF_P=$((DS_OFF_P + _drop)); fi
      DS_LAST_TS=$NOW_TS; DS_LAST_CAP=$CAP; DS_LAST_SCR=$_scr
    fi
    DS_MA_SUM=$((DS_MA_SUM + ${_a:-0})); DS_T_SUM=$((DS_T_SUM + ${_t:-0})); DS_N=$((DS_N + 1))
  fi
  drain_save
  [ -f "$SELF_DIR/drain_stats.sh" ] && sh "$SELF_DIR/drain_stats.sh" >/dev/null 2>&1
}

# Per-app battery use + screen time (apps_stats.sh) every 15 min, in the background so the loop never stalls.
APPS_LAST=0
apps_tick() {
  # The per-app collector (dumpsys batterystats / usagestats) is the one heavy job of this module. It only runs when the
  # phone is quiet: >= 20 min after boot, screen off, low load, enough free RAM, at most once an hour, never in safe mode.
  # (After 6 h without a run the screen-off condition is dropped so the list never goes stale.)
  [ "$DRAINLOG" = "0" ] && return 0
  [ "$APPSTATS" = "0" ] && return 0
  [ -f "$DATA_DIR/safe_mode" ] && return 0
  _gap=$((NOW_TS - APPS_LAST))
  [ "$_gap" -ge 3600 ] || return 0
  _up=0; read -r _up _x < /proc/uptime 2>/dev/null; _up=${_up%%.*}
  [ "${_up:-0}" -ge 1200 ] 2>/dev/null || return 0
  if [ "$_gap" -lt 21600 ]; then
    [ "$(screen_on)" = "0" ] || return 0
  fi
  _l1=0; read -r _l1 _x < /proc/loadavg 2>/dev/null; _l1=${_l1%%.*}
  [ "${_l1:-0}" -le 2 ] 2>/dev/null || return 0
  _ma=$(awk '/^MemAvailable:/{ print int($2 / 1024); exit }' /proc/meminfo 2>/dev/null)
  [ "${_ma:-0}" -ge 600 ] 2>/dev/null || return 0
  APPS_LAST=$NOW_TS
  case "$STATUS" in Discharging|Unknown) _ap=0 ;; *) _ap=1 ;; esac
  if [ -f "$SELF_DIR/apps_stats.sh" ]; then
    if command -v nice >/dev/null 2>&1; then ( nice -n 19 sh "$SELF_DIR/apps_stats.sh" "$_ap" >/dev/null 2>&1 & )
    else ( sh "$SELF_DIR/apps_stats.sh" "$_ap" >/dev/null 2>&1 & ); fi
  fi
}

if [ -r "$SESS_FILE" ]; then
  . "$SESS_FILE" 2>/dev/null
fi

while true; do
  DUAL_MODE="auto"; DRAINLOG=1; CHG_LIMIT_ON=0; CHG_LIMIT=80; APPSTATS=1
  [ -r "$DATA_DIR/config.env" ] && . "$DATA_DIR/config.env" 2>/dev/null
  case "$DUAL_MODE" in auto|on|off) ;; *) DUAL_MODE="auto" ;; esac
  STATUS=$(read_str "$BAT/status" "$OPLUS/status")
  USB_ON=$(read_pos_num "$SYS_ROOT/class/oplus_chg/usb/online" "$SYS_ROOT/class/power_supply/usb/online" "$SYS_ROOT/class/power_supply/ac/online")
  if [ "$STATUS" = "Unknown" ] && [ "$USB_ON" = "1" ]; then
    STATUS="Charging"
  fi

  # NEAR: charging limit on, not holding yet, battery within 2 % of the limit -> poll twice a second and skip the heavy jobs,
  # so charging is cut within about a second of reaching the limit. (Backs off for CL_RETRY_S when no node accepts a write.)
  NEAR=0
  if [ "$CL_OK" = "1" ] && [ "$CHG_LIMIT_ON" = "1" ] && [ "$CL_HELD" != "1" ] && [ "$STATUS" != "Discharging" ] \
     && [ $(( ${NOW_TS:-0} - ${CL_FAIL_TS:-0} )) -ge "${CL_RETRY_S:-300}" ]; then
    case "$CHG_LIMIT" in ''|*[!0-9]*) ;; *) [ "${CAP:-0}" -ge $((CHG_LIMIT - 2)) ] 2>/dev/null && NEAR=1 ;; esac
  fi

  # Refresh the JSON snapshot (also copied into webroot) every ~3s: every 3rd 1s tick while
  # charging, every 3s tick while idle.
  SNAP_TICK=$((SNAP_TICK + 1))
  # lighter cadence than before (was 1 s / 3 s): every 2nd 2 s tick while charging, every 4th 5 s tick while idle
  if [ "$STATUS" = "Charging" ]; then SNAP_N=2; else SNAP_N=4; fi
  if [ "$NEAR" != "1" ] && [ -f "$SELF_DIR/get_stats.sh" ] && [ $((SNAP_TICK % SNAP_N)) -eq 1 ]; then
    sh "$SELF_DIR/get_stats.sh" >/dev/null 2>&1
  fi

  CAP=$(read_pos_num "$BAT/capacity" "$OPLUS/capacity" "$OPLUS/soc" "$OPLUS/ui_soc")
  if [ "$CAP" = "0" ] && command -v dumpsys >/dev/null 2>&1; then
    CAP=$(dumpsys battery 2>/dev/null | awk '/level:/{print $2; exit}')
    [ -z "$CAP" ] && CAP="0"
  fi
  NOW_TS=$(date +%s)
  if [ -f "$DATA_DIR/boot_guard" ]; then          # stable for 10 min: the boot guard (see service.sh) is cleared
    _gu=0; read -r _gu _x < /proc/uptime 2>/dev/null; _gu=${_gu%%.*}
    [ "${_gu:-0}" -ge 600 ] 2>/dev/null && rm -f "$DATA_DIR/boot_guard"
  fi
  if [ "$CL_OK" = "1" ]; then
    _h0="$CL_HELD"
    chglimit_tick
    # the moment the hold starts/ends, refresh the snapshot so the WebUI shows "Not charging" at once
    [ "$_h0" != "$CL_HELD" ] && [ -f "$SELF_DIR/get_stats.sh" ] && ( sh "$SELF_DIR/get_stats.sh" >/dev/null 2>&1 & )
  fi
  if [ "$NEAR" != "1" ]; then drain_tick; apps_tick; fi

  if [ "$STATUS" = "Charging" ]; then
    VOLT_RAW=$(read_pos_num "$OPLUS/voltage_now" "$OPLUS/vbat_uv" "$BAT/voltage_now" "$BMS/voltage_now")
    CURR_RAW=$(read_signed_num "$OPLUS/current_now" "$OPLUS/ibat_ua" "$BAT/current_now" "$BMS/current_now")
    RM_RAW=$(read_pos_num "$OPLUS/battery_rm" "$OPLUS/batt_rm" "$BAT/charge_counter" "$BMS/charge_counter")
    DES_RAW=$(read_pos_num "$OPLUS/design_capacity" "$BAT/charge_full_design" "$BMS/charge_full_design")
    case "$DESIGN_MAH" in ''|*[!0-9]*|0) ;; *) DES_RAW="$DESIGN_MAH" ;; esac

    if [ "$WAS_CHARGING" = "0" ]; then
      WAS_CHARGING=1
      SESS_WH="0"
      SESS_MAH="0"
      START_CAP="$CAP"
      START_RM=$(awk -v r="$RM_RAW" 'BEGIN{printf "%.2f", (r>50000)?r/1000.0:r}')
      SESS_SEC="0"
      PREV_TS="$NOW_TS"
      PREV_PWR="0"
      SESS_EST_WH="0"
      SESS_HEALTH="0"
      SESS_SPAN="0"
      EDGE_N=0; EDGE_C0=0; EDGE_W0=0; EDGE_C1=0; EDGE_W1=0; LAST_SEEN_CAP="$CAP"
    fi

    DT=$((NOW_TS - PREV_TS))
    [ "$DT" -le 0 ] && DT=1
    [ "$DT" -gt 15 ] && DT=1

    CALC=$(awk -v v_raw="$VOLT_RAW" -v c_raw="$CURR_RAW" -v rm_raw="$RM_RAW" \
               -v s_wh="$SESS_WH" -v start_rm="$START_RM" -v s_sec="$SESS_SEC" \
               -v dt="$DT" -v prev_p="$PREV_PWR" -v cap="$CAP" \
               -v start_cap="$START_CAP" -v des_raw="$DES_RAW" -v dmode="$DUAL_MODE" '
    BEGIN {
      v = (v_raw > 100000) ? v_raw / 1000000.0 : ((v_raw > 100) ? v_raw / 1000.0 : v_raw + 0);
      pack_reported = (v > 6.0) ? 1 : 0;
      c_abs = (c_raw < 0) ? -c_raw : c_raw;
      a = (c_abs > 50000) ? c_abs / 1000000.0 : ((c_abs > 50) ? c_abs / 1000.0 : c_abs + 0);
      rm = (rm_raw > 50000) ? rm_raw / 1000.0 : rm_raw + 0;
      des = (des_raw > 50000) ? des_raw / 1000.0 : des_raw + 0;
      if (des <= 0) des = 4500.0;
      design_wh = (des == 4500) ? 17.41 : (des / 1000.0) * 3.87;

      # dual-cell: the sensors show ONE cell, the pack takes 2x (same rule as get_stats.sh).
      # Without this every logged Wh was half the real energy and the health fell below the valid range.
      v_half = pack_reported ? v / 2.0 : v;
      auto_dual = (pack_reported || (des >= 4300 && des <= 5200 && v_half < 5.0)) ? 1 : 0;
      is_dual = (dmode == "on") ? 1 : ((dmode == "off") ? 0 : auto_dual);
      v_cell = (pack_reported && is_dual) ? v / 2.0 : v;

      inst_p = v_cell * a * (is_dual ? 2.0 : 1.0);
      avg_p = (prev_p > 0) ? ((prev_p + inst_p) / 2.0) : inst_p;
      d_wh = (avg_p * dt) / 3600.0;
      new_wh = s_wh + d_wh;
      new_mah = (!is_dual && rm > start_rm) ? (rm - start_rm) : ((new_wh / 3.87) * 1000.0);
      new_sec = s_sec + dt;

      printf "%.5f %.2f %d %.3f %.2f", new_wh, new_mah, new_sec, inst_p, design_wh;
    }')

    SESS_WH=$(echo "$CALC" | awk '{print $1}')
    SESS_MAH=$(echo "$CALC" | awk '{print $2}')
    SESS_SEC=$(echo "$CALC" | awk '{print $3}')
    PREV_PWR=$(echo "$CALC" | awk '{print $4}')
    DESIGN_WH_NOW=$(echo "$CALC" | awk '{print $5}')
    PREV_TS="$NOW_TS"

    # Edge-to-edge measurement: the % only ever changes on an exact tick, so energy is counted from the
    # FIRST tick to the LAST tick. This removes the +-1% rounding at both ends and the slow trickle after
    # the last tick, so even a short session (2% or more) gives a usable capacity estimate.
    if [ "$CAP" -gt "$LAST_SEEN_CAP" ] 2>/dev/null; then
      if [ "$EDGE_N" -eq 0 ]; then EDGE_C0="$CAP"; EDGE_W0="$SESS_WH"; fi
      EDGE_C1="$CAP"; EDGE_W1="$SESS_WH"; EDGE_N=$((EDGE_N + 1)); LAST_SEEN_CAP="$CAP"
    fi
    EDGE=$(awk -v c0="$EDGE_C0" -v c1="$EDGE_C1" -v w0="$EDGE_W0" -v w1="$EDGE_W1" -v dw="$DESIGN_WH_NOW" '
      BEGIN { dc = c1 - c0; if (dc >= 2 && w1 > w0) { e = (w1 - w0) / (dc / 100.0); printf "%.2f %.2f %d", e, (e / dw) * 100.0, dc } else print "0 0 0" }')
    NEW_EST_WH=$(echo "$EDGE" | awk '{print $1}')
    NEW_H_PCT=$(echo "$EDGE" | awk '{print $2}')
    SESS_SPAN=$(echo "$EDGE" | awk '{print $3}')
    SESS_EST_WH="$NEW_EST_WH"
    SESS_HEALTH="$NEW_H_PCT"
    # the headline measured value (Wh tank) still needs a solid 10%+ measurement inside the plausible range
    VALID=$(awk -v x="$NEW_H_PCT" -v s="$SESS_SPAN" 'BEGIN{print (s >= 10 && x >= 55 && x <= 108)?1:0}')
    if [ "$VALID" = "1" ]; then
      LAST_EST_WH="$NEW_EST_WH"
      LAST_EST_MAH=$(awk -v w="$NEW_EST_WH" 'BEGIN{printf "%.0f", (w / 3.87) * 1000.0}')
      LAST_SCENE_HEALTH="$NEW_H_PCT"
    fi

    cat <<EOF > "$SESS_FILE.tmp"
SESS_WH=$SESS_WH
SESS_MAH=$SESS_MAH
START_CAP=$START_CAP
SESS_SEC=$SESS_SEC
LAST_EST_WH=$LAST_EST_WH
LAST_EST_MAH=$LAST_EST_MAH
LAST_SCENE_HEALTH=$LAST_SCENE_HEALTH
IS_CHARGING_NOW=1
EDGE_N=$EDGE_N
EDGE_C0=$EDGE_C0
EDGE_W0=$EDGE_W0
EDGE_C1=$EDGE_C1
EDGE_W1=$EDGE_W1
LAST_SEEN_CAP=$LAST_SEEN_CAP
EOF
    mv "$SESS_FILE.tmp" "$SESS_FILE" 2>/dev/null
    if [ "$NEAR" = "1" ]; then sleep 0.5; else sleep 2; fi
  else
    if [ "$WAS_CHARGING" = "1" ]; then
      WAS_CHARGING=0
      D_CAP=$((CAP - START_CAP))
      # Log EVERY charge session: any gain >=1%, or any plug-in lasting >=60s with energy delivered
      # (covers top-ups at 99-100%). Health is filled whenever the session had at least 2 clean % ticks.
      LOG_IT=0
      [ "$D_CAP" -ge 1 ] && LOG_IT=1
      if [ "$LOG_IT" = "0" ] && [ "$SESS_SEC" -ge 60 ]; then
        LOG_IT=$(awk -v w="$SESS_WH" 'BEGIN{print (w > 0.01)?1:0}')
      fi
      if [ "$LOG_IT" = "1" ]; then
        [ "$D_CAP" -lt 0 ] && D_CAP=0
        TS=$(date "+%b %d %H:%M")
        WH_FMT=$(awk -v w="$SESS_WH" 'BEGIN{printf "%.2f", w}')
        printf '{"date":"%s","range":"%s%%->%s%%","delta":%d,"wh":%s,"est_wh":%s,"health":%s,"sec":%d,"span":%d}\n' \
          "$TS" "$START_CAP" "$CAP" "$D_CAP" "$WH_FMT" "$SESS_EST_WH" "$SESS_HEALTH" "$SESS_SEC" "${SESS_SPAN:-0}" >> "$HIST_FILE"
        tail -n "$HIST_MAX" "$HIST_FILE" > "$HIST_FILE.tmp" && mv "$HIST_FILE.tmp" "$HIST_FILE"
      fi
      cat <<EOF > "$SESS_FILE.tmp"
SESS_WH=$SESS_WH
SESS_MAH=$SESS_MAH
START_CAP=$START_CAP
SESS_SEC=$SESS_SEC
LAST_EST_WH=$LAST_EST_WH
LAST_EST_MAH=$LAST_EST_MAH
LAST_SCENE_HEALTH=$LAST_SCENE_HEALTH
IS_CHARGING_NOW=0
EDGE_N=$EDGE_N
EDGE_C0=$EDGE_C0
EDGE_W0=$EDGE_W0
EDGE_C1=$EDGE_C1
EDGE_W1=$EDGE_W1
LAST_SEEN_CAP=$LAST_SEEN_CAP
EOF
      mv "$SESS_FILE.tmp" "$SESS_FILE" 2>/dev/null
    fi
    if [ "$NEAR" = "1" ]; then sleep 0.5; else sleep 5; fi
  fi
done
