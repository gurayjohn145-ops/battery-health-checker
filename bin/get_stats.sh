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
DATA_DIR="${DATA_DIR:-/data/adb/oplus_batt_pro}"
mkdir -p "$DATA_DIR" 2>/dev/null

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

read_nonneg_num() {
  for p in "$@"; do
    if [ -r "$p" ]; then
      val=$(cat "$p" 2>/dev/null | tr -d '\r\n ')
      case "$val" in
        ''|*[!0-9.]*) ;;
        *[0-9]*) echo "$val"; return 0 ;;
      esac
    fi
  done
  echo "-1"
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

# User settings written by the WebUI (config.env): DUAL_MODE=auto|on|off, TEMP_OFFSET=<degC>, DESIGN_MAH=<mAh|0=auto>
DUAL_MODE="auto"; TEMP_OFFSET="0"; DESIGN_MAH="0"; VIBRATE="1"; SOUND="1"; DRAINLOG="1"
[ -r "$DATA_DIR/config.env" ] && . "$DATA_DIR/config.env" 2>/dev/null
case "$DUAL_MODE" in auto|on|off) ;; *) DUAL_MODE="auto" ;; esac
case "$TEMP_OFFSET" in ''|*[!0-9.-]*) TEMP_OFFSET="0" ;; esac
case "$VIBRATE" in 0) ;; *) VIBRATE="1" ;; esac
case "$SOUND" in 0) ;; *) SOUND="1" ;; esac
case "$DRAINLOG" in 0) ;; *) DRAINLOG="1" ;; esac
case "$DESIGN_MAH" in ''|*[!0-9]*) DESIGN_MAH="0" ;; esac

CAP=$(read_pos_num "$BAT/capacity" "$OPLUS/capacity" "$OPLUS/soc" "$OPLUS/ui_soc")
STATUS=$(read_str "$BAT/status" "$OPLUS/status")
USB_ON=$(read_pos_num "$SYS_ROOT/class/oplus_chg/usb/online" "$SYS_ROOT/class/power_supply/usb/online" "$SYS_ROOT/class/power_supply/ac/online")
if [ "$STATUS" = "Unknown" ] && [ "$USB_ON" = "1" ]; then
  STATUS="Charging"
fi
# While the module holds charging off at the charging limit, say so: the phone's own status can lag several seconds
# behind the moment charging was cut (and some ROMs keep printing "Charging" on a held node).
LIMIT_HOLD=0
if [ "$STATUS" = "Charging" ] || [ "$STATUS" = "Not charging" ]; then
  CL_HELD=0; [ -r "$DATA_DIR/chglimit.state" ] && . "$DATA_DIR/chglimit.state" 2>/dev/null
  if [ "$CL_HELD" = "1" ]; then
    LIMIT_HOLD="${CHG_LIMIT:-0}"; case "$LIMIT_HOLD" in ''|*[!0-9]*) LIMIT_HOLD=0 ;; esac
    STATUS="Not charging"
  fi
fi

VOLT_RAW=$(read_pos_num "$OPLUS/voltage_now" "$OPLUS/vbat_uv" "$BAT/voltage_now" "$BMS/voltage_now")
CURR_RAW=$(read_signed_num "$OPLUS/current_now" "$OPLUS/ibat_ua" "$BAT/current_now" "$BMS/current_now")
# Temperature: use the same node Android / Scene report (power_supply/battery/temp, deci-degC).
# The OPlus gauge/board nodes can read several degrees hotter, so they are only a last resort.
TEMP_SRC="battery"
TEMP_RAW=$(read_pos_num "$BAT/temp")
if [ "$TEMP_RAW" = "0" ]; then
  TEMP_SRC="dumpsys"
  if command -v dumpsys >/dev/null 2>&1; then
    TEMP_RAW=$(dumpsys battery 2>/dev/null | awk '/temperature:/{print $2; exit}')
  fi
  case "$TEMP_RAW" in ''|*[!0-9]*) TEMP_RAW="0" ;; esac
fi
if [ "$TEMP_RAW" = "0" ]; then
  TEMP_SRC="oplus"
  TEMP_RAW=$(read_pos_num "$OPLUS/temp" "$OPLUS/batt_temp" "$BMS/temp")
fi

FCC_RAW=$(read_pos_num "$OPLUS/battery_fcc" "$OPLUS/batt_fcc" "$BAT/charge_full" "$BMS/charge_full")
DES_RAW=$(read_pos_num "$OPLUS/design_capacity" "$BAT/charge_full_design" "$BMS/charge_full_design")
RM_RAW=$(read_pos_num "$OPLUS/battery_rm" "$OPLUS/batt_rm" "$BAT/charge_counter" "$BMS/charge_counter")
CYCLES=$(read_nonneg_num "$OPLUS/battery_cc" "$OPLUS/batt_cc" "$BAT/cycle_count" "$BMS/cycle_count")
[ "$CYCLES" = "-1" ] && CYCLES="0"
OEM_SOH=$(read_pos_num "$OPLUS/battery_soh" "$OPLUS/batt_soh" "$BMS/soh" "$BAT/health_soh")
AUTH=$(read_nonneg_num "$OPLUS/authenticate" "$BMS/authenticate" "$BAT/authentic")
[ "$AUTH" = "-1" ] && AUTH="0"

VOOC_ING=$(read_pos_num "$OPLUS/voocchg_ing")
CHG_RAW=$(read_str "$SYS_ROOT/class/oplus_chg/usb/chg_type" "$SYS_ROOT/class/power_supply/usb/real_type" "$SYS_ROOT/class/power_supply/usb/type")

if command -v dumpsys >/dev/null 2>&1; then
  if [ "$CAP" = "0" ] || [ "$VOLT_RAW" = "0" ] || [ "$STATUS" = "Unknown" ]; then
    DUMPSYS_OUT=$(dumpsys battery 2>/dev/null)
    if [ -n "$DUMPSYS_OUT" ]; then
      [ "$CAP" = "0" ] && CAP=$(echo "$DUMPSYS_OUT" | awk '/level:/{print $2; exit}')
      [ "$VOLT_RAW" = "0" ] && VOLT_RAW=$(echo "$DUMPSYS_OUT" | awk '/voltage:/{print $2; exit}')
      [ "$TEMP_RAW" = "0" ] && TEMP_RAW=$(echo "$DUMPSYS_OUT" | awk '/temperature:/{print $2; exit}')
      [ "$RM_RAW" = "0" ] && RM_RAW=$(echo "$DUMPSYS_OUT" | awk '/Charge counter:/{print $3; exit}')
      if [ "$STATUS" = "Unknown" ]; then
        ST_CODE=$(echo "$DUMPSYS_OUT" | awk '/status:/{print $2; exit}')
        case "$ST_CODE" in
          2) STATUS="Charging" ;;
          3) STATUS="Discharging" ;;
          4) STATUS="Not charging" ;;
          5) STATUS="Full" ;;
        esac
      fi
    fi
  fi
fi

[ -z "$CAP" ] && CAP="0"
[ -z "$VOLT_RAW" ] && VOLT_RAW="0"
[ -z "$TEMP_RAW" ] && TEMP_RAW="0"
[ -z "$RM_RAW" ] && RM_RAW="0"

if [ "$STATUS" != "Charging" ]; then
  CHG_TECH="BATTERY"
elif [ "$VOOC_ING" = "1" ]; then
  CHG_TECH="SUPERVOOC"
else
  case "$CHG_RAW" in
    *VOOC*|*vooc*|*SVOOC*) CHG_TECH="SUPERVOOC" ;;
    *PD*|*PPS*) CHG_TECH="USB-PD" ;;
    *DCP*|*HVDCP*) CHG_TECH="FAST-AC" ;;
    *SDP*|*USB*) CHG_TECH="USB" ;;
    *) CHG_TECH="CHARGING" ;;
  esac
fi

DAEMON_ALIVE=0
if [ -f "$DATA_DIR/daemon.pid" ]; then
  DPID=$(cat "$DATA_DIR/daemon.pid" 2>/dev/null | tr -d '\r\n ')
  if [ -n "$DPID" ] && kill -0 "$DPID" 2>/dev/null; then
    DAEMON_ALIVE=1
  fi
fi

SESS_WH="0"
SESS_MAH="0"
START_CAP="$CAP"
SESS_SEC="0"
LAST_EST_WH="0"
LAST_EST_MAH="0"
LAST_SCENE_HEALTH="0"
IS_CHARGING_NOW="0"
EDGE_C0="0"; EDGE_W0="0"; EDGE_C1="0"; EDGE_W1="0"

if [ -r "$DATA_DIR/session_state.env" ]; then
  . "$DATA_DIR/session_state.env" 2>/dev/null
fi

HIST_JSON=""
if [ -r "$DATA_DIR/history.jsonl" ]; then
  while IFS= read -r hline; do
    case "$hline" in
      \{*\})
        if [ -z "$HIST_JSON" ]; then
          HIST_JSON="$hline"
        else
          HIST_JSON="$hline,$HIST_JSON"
        fi
        ;;
    esac
  done < "$DATA_DIR/history.jsonl"
fi

NOW_TIME=$(date "+%H:%M:%S" 2>/dev/null || echo "LIVE")
NOW_EPOCH=$(date +%s 2>/dev/null || echo 0)

JSON_OUT=$(awk \
  -v cap="$CAP" \
  -v status="$STATUS" \
  -v lhold="${LIMIT_HOLD:-0}" \
  -v v_raw="$VOLT_RAW" \
  -v c_raw="$CURR_RAW" \
  -v t_raw="$TEMP_RAW" \
  -v fcc_raw="$FCC_RAW" \
  -v des_raw="$DES_RAW" \
  -v rm_raw="$RM_RAW" \
  -v cyc="$CYCLES" \
  -v oem_soh="$OEM_SOH" \
  -v auth="$AUTH" \
  -v chg_tech="$CHG_TECH" \
  -v daemon_ok="$DAEMON_ALIVE" \
  -v sess_wh="$SESS_WH" \
  -v sess_mah="$SESS_MAH" \
  -v sess_start_cap="$START_CAP" \
  -v e_c0="$EDGE_C0" -v e_c1="$EDGE_C1" -v e_w0="$EDGE_W0" -v e_w1="$EDGE_W1" \
  -v sess_sec="$SESS_SEC" \
  -v last_est_wh="$LAST_EST_WH" \
  -v last_est_mah="$LAST_EST_MAH" \
  -v last_scene_h="$LAST_SCENE_HEALTH" \
  -v chg_now="$IS_CHARGING_NOW" \
  -v hist_json="$HIST_JSON" \
  -v now_time="$NOW_TIME" \
  -v now_epoch="$NOW_EPOCH" \
  -v dual_mode="$DUAL_MODE" \
  -v t_off="$TEMP_OFFSET" \
  -v cfg_des="$DESIGN_MAH" \
  -v vib="$VIBRATE" \
  -v snd="$SOUND" \
  -v dlog="$DRAINLOG" \
  -v t_src="$TEMP_SRC" '
BEGIN {
  v = (v_raw > 100000) ? v_raw / 1000000.0 : ((v_raw > 100) ? v_raw / 1000.0 : v_raw + 0);
  pack_reported = (v > 6.0) ? 1 : 0;

  fcc = (fcc_raw > 50000) ? fcc_raw / 1000.0 : fcc_raw + 0;
  des = (des_raw > 50000) ? des_raw / 1000.0 : des_raw + 0;
  rm  = (rm_raw  > 50000) ? rm_raw  / 1000.0 : rm_raw  + 0;
  if (cfg_des + 0 > 0)      { des = cfg_des + 0; des_src = "config"; }
  else if (des > 0)         { des_src = "sysfs"; }
  else                      { des = 4500.0;      des_src = "default"; }

  # Dual-cell: AUTO detects from pack voltage / capacity, ON / OFF force it.
  v_half = pack_reported ? v / 2.0 : v;
  auto_dual = (pack_reported || (des >= 4300 && des <= 5200 && v_half < 5.0)) ? 1 : 0;
  if (dual_mode == "on") is_dual = 1;
  else if (dual_mode == "off") is_dual = 0;
  else is_dual = auto_dual;
  v_cell = (pack_reported && is_dual) ? v / 2.0 : v;

  c_abs = (c_raw < 0) ? -c_raw : c_raw;
  a_abs = (c_abs > 50000) ? c_abs / 1000000.0 : ((c_abs > 50) ? c_abs / 1000.0 : c_abs + 0);
  a_signed = (status == "Charging") ? a_abs : ((status == "Discharging") ? -a_abs : a_abs);

  pwr = v_cell * a_abs;
  if (status == "Discharging") pwr = -pwr;
  pack_pwr = pwr * (is_dual ? 2.0 : 1.0);

  temp = ((t_raw > 200) ? t_raw / 10.0 : t_raw + 0) + (t_off + 0);

  v_pack = is_dual ? (v_cell * 2.0) : v_cell;

  if (is_dual && des >= 4000 && fcc > 1000 && fcc < 2600) {
    fcc = fcc * 2.0;
  }
  if (is_dual && des >= 4000 && rm > 100 && rm < 2600 && cap > 55) {
    rm = rm * 2.0;
  }
  if (rm <= 0 && fcc > 0 && cap > 0) {
    rm = (fcc * cap) / 100.0;
  }

  design_wh = (des == 4500) ? 17.41 : (des / 1000.0) * 3.87;

  bms_health = (fcc > 0 && des > 0) ? (fcc / des) * 100.0 : 0;
  if (bms_health > 108) bms_health = 100.0;
  if (oem_soh <= 0 || oem_soh > 110) oem_soh = int(bms_health + 0.5);

  s_wh = sess_wh + 0;
  s_mah = sess_mah + 0;
  s_start = sess_start_cap + 0;
  s_sec = sess_sec + 0;
  sess_delta = cap - s_start;
  if (sess_delta < 0) sess_delta = 0;

  est_full_wh = last_est_wh + 0;
  est_full_mah = last_est_mah + 0;
  scene_health = last_scene_h + 0;

  # same edge-to-edge measurement as the logger (first % tick -> last % tick), needs a 10%+ span
  e_dc = (e_c1 + 0) - (e_c0 + 0);
  e_dw = (e_w1 + 0) - (e_w0 + 0);
  if (e_dc >= 10 && e_dw > 0.8) {
    cand_wh = e_dw / (e_dc / 100.0);
    cand_h = (cand_wh / design_wh) * 100.0;
    if (cand_h >= 55 && cand_h <= 108) {
      est_full_wh = cand_wh;
      est_full_mah = (cand_wh / design_wh) * des;
      scene_health = cand_h;
    }
  }

  if (scene_health < 55 || scene_health > 108) {
    est_full_wh = (bms_health / 100.0) * design_wh;
    est_full_mah = fcc;
    scene_health = bms_health;
    has_scene_data = 0;
  } else {
    has_scene_data = 1;
  }

  printf "{\n";
  printf "  \"capacity\": %d,\n", cap;
  printf "  \"status\": \"%s\",\n", status;
  printf "  \"limit_hold\": %d,\n", lhold + 0;
  printf "  \"voltage_v\": %.3f,\n", v_cell;
  printf "  \"pack_voltage_v\": %.2f,\n", v_pack;
  printf "  \"current_a\": %.2f,\n", a_signed;
  printf "  \"power_w\": %.2f,\n", pwr;
  printf "  \"pack_power_w\": %.2f,\n", pack_pwr;
  printf "  \"temp_c\": %.1f,\n", temp;
  printf "  \"fcc_mah\": %.0f,\n", fcc;
  printf "  \"design_mah\": %.0f,\n", des;
  printf "  \"rem_mah\": %.0f,\n", rm;
  printf "  \"cycles\": %d,\n", cyc;
  printf "  \"oem_soh\": %d,\n", oem_soh;
  printf "  \"bms_health\": %.2f,\n", bms_health;
  printf "  \"design_wh\": %.2f,\n", design_wh;
  printf "  \"est_full_wh\": %.2f,\n", est_full_wh;
  printf "  \"est_full_mah\": %.0f,\n", est_full_mah;
  printf "  \"scene_health\": %.2f,\n", scene_health;
  printf "  \"session_wh\": %.3f,\n", s_wh;
  printf "  \"session_mah\": %.0f,\n", s_mah;
  printf "  \"session_start_cap\": %d,\n", s_start;
  printf "  \"session_delta_cap\": %d,\n", sess_delta;
  printf "  \"session_sec\": %d,\n", s_sec;
  printf "  \"is_charging_session\": %d,\n", chg_now + 0;
  printf "  \"has_scene_data\": %d,\n", has_scene_data;
  printf "  \"is_dual_cell\": %d,\n", is_dual;
  printf "  \"dual_mode\": \"%s\",\n", dual_mode;
  printf "  \"temp_src\": \"%s\",\n", t_src;
  printf "  \"temp_offset\": %.1f,\n", t_off + 0;
  printf "  \"design_src\": \"%s\",\n", des_src;
  printf "  \"design_cfg\": %d,\n", cfg_des + 0;
  printf "  \"vibrate\": %d,\n", (vib == "0") ? 0 : 1;
  printf "  \"sound\": %d,\n", (snd == "0") ? 0 : 1;
  printf "  \"drainlog\": %d,\n", (dlog == "0") ? 0 : 1;
  printf "  \"auth\": %d,\n", auth;
  printf "  \"daemon_alive\": %d,\n", daemon_ok;
  printf "  \"chg_tech\": \"%s\",\n", chg_tech;
  printf "  \"synced_at\": \"%s\",\n", now_time;
  printf "  \"ts\": %d,\n", now_epoch;
  printf "  \"history\": [%s]\n", hist_json;
  printf "}\n";
}')

if [ -n "$JSON_OUT" ]; then
  printf "%s\n" "$JSON_OUT" > "$DATA_DIR/live_stats.json.tmp" 2>/dev/null && \
    mv -f "$DATA_DIR/live_stats.json.tmp" "$DATA_DIR/live_stats.json" 2>/dev/null
  # Second transport for the WebUI: a copy inside the module's webroot so the page can
  # fetch() it even when the manager's ksu.exec bridge misbehaves.
  WEB_DIR="${WEB_DIR:-/data/adb/modules/coloros_wm_dpi/webroot}"
  if [ -d "$WEB_DIR" ]; then
    printf "%s\n" "$JSON_OUT" > "$WEB_DIR/live_stats.json.tmp" 2>/dev/null && \
      mv -f "$WEB_DIR/live_stats.json.tmp" "$WEB_DIR/live_stats.json" 2>/dev/null
  fi
  printf "%s\n" "$JSON_OUT"
  exit 0
fi
echo "OPLUS_BMS_ERROR: awk failed or produced no output (is busybox/awk available?)" >&2
exit 1
