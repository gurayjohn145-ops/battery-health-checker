#!/system/bin/sh
# get_stats.sh        print the live health / power snapshot as JSON
# get_stats.sh save   also store it (daemon): fallback for a WebUI without a root bridge
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
LIB_OK=0; . "$SELF_DIR/lib_common.sh"
[ "$LIB_OK" = "1" ] || { echo "OPLUS_BMS_ERROR: lib_common.sh is damaged" >&2; exit 1; }

load_config

read_nonneg_into CAP CAP_PATH "$BAT/capacity" "$OPLUS/capacity" "$OPLUS/soc" "$OPLUS/ui_soc"
[ "$CAP" = "-1" ] && CAP="0"

read_str_into STATUS STATUS_PATH "$BAT/status" "$OPLUS/status"
read_pos_into USB_ON USB_PATH "$SYS_ROOT/class/oplus_chg/usb/online" "$SYS_ROOT/class/power_supply/usb/online" "$SYS_ROOT/class/power_supply/ac/online"
if [ "$STATUS" = "Unknown" ] && [ "$USB_ON" = "1" ]; then
  STATUS="Charging"
fi

read_pos_into VOLT_RAW VOLT_PATH "$OPLUS/voltage_now" "$OPLUS/vbat_uv" "$BAT/voltage_now" "$BMS/voltage_now"
read_pos_into VMAX_RAW VMAX_PATH "$OPLUS/voltage_max_design" "$BAT/voltage_max_design" "$BMS/voltage_max_design" "$BAT/voltage_max"

read_signed_into CURR_RAW CURR_PATH "$OPLUS/current_now" "$OPLUS/ibat_ua" "$BAT/current_now" "$BMS/current_now"

# the logger remembers which node reports microamps (small idle readings are ambiguous)
[ -r "$DATA_DIR/drain_state.env" ] && CUR_UA_PATH=$(sed -n "s/^CUR_UA_PATH='\(.*\)'$/\1/p" "$DATA_DIR/drain_state.env" 2>/dev/null)
norm_ma_into CURR_MA "$CURR_RAW" "$CURR_PATH"
CURR_UNIT="mA"
if [ -n "$CURR_PATH" ] && [ "$CURR_PATH" = "$CUR_UA_PATH" ]; then CURR_UNIT="uA"; fi
case "$CURR_PATH" in *_ua|*uA*) CURR_UNIT="uA" ;; esac

TEMP_SRC="battery"
read_signed_into TEMP_RAW TEMP_PATH "$BAT/temp"
if [ -z "$TEMP_PATH" ]; then
  TEMP_SRC="oplus"
  read_signed_into TEMP_RAW TEMP_PATH "$OPLUS/temp" "$OPLUS/batt_temp" "$BMS/temp"
  [ -z "$TEMP_PATH" ] && TEMP_SRC="none"
fi

read_pos_into FCC_RAW FCC_PATH "$OPLUS/battery_fcc" "$OPLUS/batt_fcc" "$BAT/charge_full" "$BMS/charge_full"
read_pos_into DES_RAW DES_PATH "$OPLUS/design_capacity" "$BAT/charge_full_design" "$BMS/charge_full_design"
read_pos_into RM_RAW RM_PATH "$OPLUS/battery_rm" "$OPLUS/batt_rm" "$BAT/charge_counter" "$BMS/charge_counter"
read_pos_into ENERGY_DES_RAW EDES_PATH "$BAT/energy_full_design" "$BMS/energy_full_design"
read_pos_into QMAX_RAW QMAX_PATH "$OPLUS/batt_qmax" "$OPLUS/battery_qmax"

read_nonneg_into CYCLES CYC_PATH "$OPLUS/battery_cc" "$OPLUS/batt_cc" "$BAT/cycle_count" "$BMS/cycle_count"
[ "$CYCLES" = "-1" ] && CYCLES="0"

read_soh_into OEM_SOH SOH_PATH

read_nonneg_into AUTH AUTH_PATH "$OPLUS/authenticate" "$BMS/authenticate" "$BAT/authentic"
[ "$AUTH" = "-1" ] && AUTH="0"

detect_hw_dual
read_pos_into VOOC_ING VOOC_PATH "$OPLUS/voocchg_ing"
read_str_into CHG_RAW CHG_PATH "$SYS_ROOT/class/oplus_chg/usb/chg_type" "$SYS_ROOT/class/power_supply/usb/real_type" "$SYS_ROOT/class/power_supply/usb/type"

if command -v dumpsys >/dev/null 2>&1; then
  if [ -z "$CAP_PATH" ] || [ "$VOLT_RAW" = "0" ] || [ "$STATUS" = "Unknown" ] || [ "$TEMP_SRC" = "none" ]; then
    DUMPSYS_OUT=$(dumpsys battery 2>/dev/null)
    if [ -n "$DUMPSYS_OUT" ]; then
      [ -z "$CAP_PATH" ] && CAP=$(echo "$DUMPSYS_OUT" | awk '/level:/{print $2; exit}')
      [ "$VOLT_RAW" = "0" ] && { VOLT_RAW=$(echo "$DUMPSYS_OUT" | awk '/voltage:/{print $2; exit}'); VOLT_PATH="dumpsys:voltage"; }
      [ "$TEMP_SRC" = "none" ] && { TEMP_RAW=$(echo "$DUMPSYS_OUT" | awk '/temperature:/{print $2; exit}'); TEMP_SRC="dumpsys"; }
      [ "$RM_RAW" = "0" ] && { RM_RAW=$(echo "$DUMPSYS_OUT" | awk '/Charge counter:/{print $3; exit}'); RM_PATH="dumpsys:charge_counter"; }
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
    *SVOOC*|*svooc*) CHG_TECH="SUPERVOOC" ;;
    *VOOC*|*vooc*|*WARP*) CHG_TECH="VOOC" ;;
    *PD*|*PPS*) CHG_TECH="USB-PD" ;;
    *DCP*|*HVDCP*|*QC*) CHG_TECH="FAST-AC" ;;
    *SDP*|*USB*) CHG_TECH="USB" ;;
    *) CHG_TECH="CHARGING" ;;
  esac
fi

DAEMON_ALIVE=0
is_daemon_alive && DAEMON_ALIVE=1

SESS_WH="0"; SESS_MAH="0"; START_CAP="$CAP"; SESS_SEC="0"
LAST_EST_WH="0"; LAST_EST_MAH="0"; LAST_SCENE_HEALTH="0"
IS_CHARGING_NOW="0"; SESS_PEAK_W="0"; SESS_PEAK_T="0"
EDGE_C0="0"; EDGE_W0="0"; EDGE_C1="0"; EDGE_W1="0"; EDGE_M0="0"; EDGE_M1="0"
IR_MOHM="0"
[ -r "$DATA_DIR/session_state.env" ] && . "$DATA_DIR/session_state.env" 2>/dev/null

# Tier 1 (span >= 10%) and Tier 2 (span >= 2%) from history.jsonl
HIST_STATS="0 0 0 0 0 0 0 0"
if [ -r "$DATA_DIR/history.jsonl" ]; then
  HIST_STATS=$(awk '
    function getv(line, key,   pat, s, rest) {
      pat = "\"" key "\":"
      s = index(line, pat)
      if (!s) return ""
      rest = substr(line, s + length(pat))
      sub(/[,}].*/, "", rest)
      return rest
    }
    /^\{.*\}$/ {
      sp = getv($0, "span") + 0
      hh = getv($0, "health") + 0
      ew = getv($0, "est_wh") + 0
      wh = getv($0, "wh") + 0
      tot_wh += wh
      # Tier 1: solid sessions >= 10% span
      if (sp >= 10 && hh >= 45 && hh <= 115 && ew > 1.0) {
        w = (sp >= 20) ? sp * 1.35 : sp
        sw1 += w; sh1 += hh * w; se1 += ew * w; tsp1 += sp; n1++; v1[n1] = hh
      }
      # Tier 2: short sessions 2..9% span (fallback while learning)
      if (sp >= 2 && hh >= 45 && hh <= 115 && ew > 1.0) {
        sw2 += sp; sh2 += hh * sp; se2 += ew * sp; tsp2 += sp; n2++
      }
    }
    END {
      if (n1 > 0 && sw1 > 0) {
        for (i = 1; i <= n1; i++) for (j = i + 1; j <= n1; j++) if (v1[j] < v1[i]) { t = v1[i]; v1[i] = v1[j]; v1[j] = t }
        med = (n1 % 2 == 1) ? v1[(n1 + 1) / 2] : (v1[n1 / 2] + v1[n1 / 2 + 1]) / 2.0
        wavg = sh1 / sw1
        best_h = (n1 >= 3) ? (wavg * 0.7 + med * 0.3) : wavg
        best_ew = se1 / sw1
        h2 = (n2 > 0 && sw2 > 0) ? sh2 / sw2 : 0
        e2 = (n2 > 0 && sw2 > 0) ? se2 / sw2 : 0
        printf "%.2f %.2f %d %d %.2f %.2f %.2f %d", best_h, best_ew, n1, tsp1, tot_wh, h2, e2, tsp2
      } else if (n2 > 0 && sw2 > 0) {
        printf "0 0 0 0 %.2f %.2f %.2f %d", tot_wh, sh2 / sw2, se2 / sw2, tsp2
      } else {
        printf "0 0 0 0 %.2f 0 0 0", tot_wh
      }
    }' "$DATA_DIR/history.jsonl")
fi

SAVE="$1"
set -- $HIST_STATS
H_MEAS=${1:-0}; H_EST_WH=${2:-0}; H_NVAL=${3:-0}; H_SPAN=${4:-0}; H_TOT_WH=${5:-0}; H_SMEAS=${6:-0}; H_SEST_WH=${7:-0}; H_SSPAN=${8:-0}
set -- $(date "+%H:%M:%S %s" 2>/dev/null)
NOW_TIME=${1:-LIVE}; NOW_EPOCH=${2:-0}

BODY=$(awk \
  -v cap="$CAP" \
  -v status="$STATUS" \
  -v v_raw="$VOLT_RAW" -v v_path="$VOLT_PATH" \
  -v vmax_raw="$VMAX_RAW" \
  -v c_raw="$CURR_RAW" -v c_path="$CURR_PATH" -v c_unit="$CURR_UNIT" -v c_ma="$CURR_MA" \
  -v t_raw="$TEMP_RAW" -v t_src="$TEMP_SRC" -v t_path="$TEMP_PATH" \
  -v fcc_raw="$FCC_RAW" -v fcc_path="$FCC_PATH" \
  -v des_raw="$DES_RAW" -v des_path="$DES_PATH" \
  -v rm_raw="$RM_RAW" -v rm_path="$RM_PATH" \
  -v edes_raw="$ENERGY_DES_RAW" \
  -v qmax_raw="$QMAX_RAW" -v qmax_path="$QMAX_PATH" \
  -v cyc="$CYCLES" \
  -v oem_soh="$OEM_SOH" -v soh_path="$SOH_PATH" \
  -v auth="$AUTH" \
  -v hw_dual="$HW_DUAL" \
  -v chg_tech="$CHG_TECH" \
  -v daemon_ok="$DAEMON_ALIVE" \
  -v sess_wh="$SESS_WH" -v sess_mah="$SESS_MAH" \
  -v sess_start_cap="$START_CAP" -v sess_sec="$SESS_SEC" \
  -v sess_peak_w="$SESS_PEAK_W" -v sess_peak_t="$SESS_PEAK_T" \
  -v e_c0="$EDGE_C0" -v e_c1="$EDGE_C1" -v e_w0="$EDGE_W0" -v e_w1="$EDGE_W1" \
  -v h_meas="$H_MEAS" -v h_ew="$H_EST_WH" -v h_nval="$H_NVAL" -v h_span="$H_SPAN" -v h_tot_wh="$H_TOT_WH" \
  -v h_smeas="$H_SMEAS" -v h_sew="$H_SEST_WH" -v h_sspan="$H_SSPAN" \
  -v ir_mohm="$IR_MOHM" \
  -v chg_now="$IS_CHARGING_NOW" \
  -v now_time="$NOW_TIME" -v now_epoch="$NOW_EPOCH" \
  -v dual_mode="$DUAL_MODE" -v health_mode="$HEALTH_MODE" \
  -v t_off="$TEMP_OFFSET" -v cfg_des="$DESIGN_MAH" \
  -v vib="$VIBRATE" -v snd="$SOUND" -v dlog="$DRAINLOG" -v astats="$APPSTATS" -v ui="$UI" -v glass="$GLASS" '
BEGIN {
  v_unit = "V"
  if (v_raw + 0 > 100000) { v = v_raw / 1000000.0; v_unit = "uV" }
  else if (v_raw + 0 > 100) { v = v_raw / 1000.0; v_unit = "mV" }
  else { v = v_raw + 0 }
  pack_reported = (v > 6.0) ? 1 : 0

  vmax = 0
  if (vmax_raw + 0 > 100000) vmax = vmax_raw / 1000000.0
  else if (vmax_raw + 0 > 100) vmax = vmax_raw / 1000.0
  if (vmax > 6.0) vmax = vmax / 2.0
  if (vmax > 4.46) v_nom = 3.89
  else if (vmax > 4.41) v_nom = 3.87
  else if (vmax > 4.34) v_nom = 3.85
  else if (vmax > 4.0) v_nom = 3.82
  else v_nom = 3.87

  is_ps_fcc = (index(fcc_path, "/power_supply/") > 0)
  is_ps_des = (index(des_path, "/power_supply/") > 0)
  is_ps_rm  = (index(rm_path, "/power_supply/") > 0 || index(rm_path, "dumpsys:") > 0)

  fcc = (is_ps_fcc || fcc_raw + 0 > 25000) ? fcc_raw / 1000.0 : fcc_raw + 0
  des = (is_ps_des || des_raw + 0 > 25000) ? des_raw / 1000.0 : des_raw + 0
  rm  = (is_ps_rm  || rm_raw  + 0 > 25000) ? rm_raw  / 1000.0 : rm_raw  + 0
  qmax = (qmax_raw + 0 > 25000) ? qmax_raw / 1000.0 : qmax_raw + 0

  if (cfg_des + 0 > 0) { des = cfg_des + 0; des_src = "config" }
  else if (des > 0)    { des_src = "sysfs" }
  else                 { des = 4500.0; des_src = "default" }

  fcc_half = (des >= 3800 && fcc >= des * 0.34 && fcc <= des * 0.62) ? 1 : 0
  if (dual_mode == "on") { is_dual = 1; dual_reason = "forced-on" }
  else if (dual_mode == "off") { is_dual = 0; dual_reason = "forced-off" }
  else if (pack_reported) { is_dual = 1; dual_reason = "pack-volt" }
  else if (hw_dual == "1") { is_dual = 1; dual_reason = "hw-node" }
  else if (fcc_half) { is_dual = 1; dual_reason = "fcc-ratio" }
  else { is_dual = 0; dual_reason = "single-cell" }

  v_cell = (pack_reported && is_dual) ? v / 2.0 : v
  v_pack = is_dual ? (v_cell * 2.0) : v_cell

  if (is_dual && fcc_half) fcc = fcc * 2.0
  if (is_dual && qmax > 0 && des >= 3800 && qmax >= des * 0.34 && qmax <= des * 0.62) qmax = qmax * 2.0

  # Remaining capacity: prefer the direct sensor, but never double-convert.
  # Keep track of the origin and expose the coulomb-counted expectation for comparison.
  rem_src = (rm > 0) ? "sensor" : "unavailable"
  if (is_dual && rm > 0 && cap > 5 && fcc > 0) {
    rm_full = rm / (cap / 100.0)
    if (rm_full >= fcc * 0.34 && rm_full <= fcc * 0.62) { rm = rm * 2.0; rem_src = "sensor-dualcell" }
  }
  rm_calc = (fcc > 0 && cap >= 0) ? (fcc * cap) / 100.0 : 0
  if (rm <= 0 && rm_calc > 0) { rm = rm_calc; rem_src = "calculated" }
  else if (rm > 0 && rm_calc > 0) {
    # Sensor vs coulomb expectation: if they disagree badly, prefer the calculated
    # value and label it, rather than displaying an unexplained inconsistent number.
    rd = rm - rm_calc; if (rd < 0) rd = -rd
    rtol = rm_calc * 0.08 + 40
    if (rd > rtol) { rm = rm_calc; rem_src = "calculated-sensor-mismatch" }
  }

  a_abs = (c_ma + 0) / 1000.0
  if (a_abs < 0.005) a_abs = 0

  if (status == "Charging") a_signed = a_abs
  else if (status == "Discharging") a_signed = -a_abs
  else if (a_abs > 0.01) a_signed = (c_raw + 0 < 0) ? -a_abs : a_abs
  else a_signed = 0

  pwr = v_cell * a_abs
  if (status == "Discharging" || a_signed < 0) pwr = -pwr
  pack_pwr = pwr * (is_dual ? 2.0 : 1.0)

  t_val = t_raw + 0; t_abs = (t_val < 0) ? -t_val : t_val
  if (t_abs > 1000) temp = t_val / 1000.0
  else if (t_src == "battery" || t_src == "dumpsys" || t_abs >= 100) temp = t_val / 10.0
  else temp = t_val
  temp = temp + (t_off + 0)

  if (edes_raw + 0 > 1000000 && cfg_des + 0 == 0) design_wh = edes_raw / 1000000.0
  else design_wh = (des / 1000.0) * v_nom

  # Capacity-based SOH: Measured FCC / Original Design Capacity * 100.
  # This is the standard, scientifically grounded SOH measure. Never fabricate 100%
  # when the reading is implausible - flag it invalid instead.
  bms_health = (fcc > 0 && des > 0) ? (fcc / des) * 100.0 : 0
  bms_valid = (bms_health >= 30.0 && bms_health <= 115.0) ? 1 : 0
  if (!bms_valid) bms_health = 0

  # OEM SOH: chip node -> qmax/design -> honest FCC estimate (never blank!)
  if (oem_soh + 0 >= 1 && oem_soh + 0 <= 115) {
    oem_out = int(oem_soh + 0.5); has_oem_soh = 1; oem_src = "chip"
  } else if (qmax > 0 && des > 0 && (qmax / des) * 100.0 >= 50 && (qmax / des) * 100.0 <= 115) {
    oem_out = int((qmax / des) * 100.0 + 0.5); has_oem_soh = 1; oem_src = "qmax"
  } else if (bms_health > 0) {
    oem_out = int(bms_health + 0.5); has_oem_soh = 0; oem_src = "fcc"
  } else {
    oem_out = 0; has_oem_soh = 0; oem_src = "none"
  }

  s_wh = sess_wh + 0; s_mah = sess_mah + 0; s_start = sess_start_cap + 0; s_sec = sess_sec + 0
  sess_delta = cap - s_start; if (sess_delta < 0) sess_delta = 0

  e_dc = (e_c1 + 0) - (e_c0 + 0); e_dw = (e_w1 + 0) - (e_w0 + 0)
  live_h = 0; live_ew = 0; live_solid = 0; live_short = 0
  if (e_dc >= 2 && e_dw > 0.15) {
    cand_ew = e_dw / (e_dc / 100.0)
    cand_h = (cand_ew / design_wh) * 100.0
    if (cand_h >= 45 && cand_h <= 115) {
      live_h = cand_h; live_ew = cand_ew
      if (e_dc >= 10) live_solid = 1
      else live_short = 1
    }
  }

  tot_n = h_nval + 0; tot_span = h_span + 0
  if (h_meas + 0 > 0 && live_solid) {
    scene_health = (h_meas * tot_span + live_h * e_dc) / (tot_span + e_dc)
    est_full_wh = (h_ew * tot_span + live_ew * e_dc) / (tot_span + e_dc)
    tot_n += 1; tot_span += e_dc; has_scene_data = 1
  } else if (h_meas + 0 > 0) {
    scene_health = h_meas + 0; est_full_wh = h_ew + 0; has_scene_data = 1
  } else if (live_solid) {
    scene_health = live_h; est_full_wh = live_ew; tot_n = 1; tot_span = e_dc; has_scene_data = 1
  } else if (h_smeas + 0 > 0) {
    scene_health = h_smeas + 0; est_full_wh = h_sew + 0; tot_span = h_sspan + 0; has_scene_data = 1
  } else if (live_short) {
    scene_health = live_h; est_full_wh = live_ew; tot_span = e_dc; has_scene_data = 1
  } else {
    # Honest BMS baseline so REAL WH & capacity tank are always populated cleanly
    scene_health = bms_health
    est_full_wh = (bms_health / 100.0) * design_wh
    has_scene_data = 0
  }

  est_full_mah = (design_wh > 0) ? (est_full_wh / design_wh) * des : fcc

  if (has_scene_data == 0) conf = "BMS EST"
  else if (tot_span >= 150 || tot_n >= 4) conf = "HIGH"
  else if (tot_span >= 50 || tot_n >= 2) conf = "MED"
  else if (tot_span >= 10) conf = "LOW"
  else conf = "SHORT"

  # Headline SOH. Never average FCC capacity SOH with Real-Wh energy estimates:
  # they are different physical measurements. AUTO picks ONE trustworthy source.
  #   BMS   = capacity SOH (FCC / design) - standard, hardware reported
  #   REAL  = energy throughput estimate (independent cross-check)
  #   AUTO  = capacity SOH when valid, else energy estimate, else unavailable
  if (health_mode == "bms") {
    headline_health = bms_valid ? bms_health : 0
    headline_src = bms_valid ? "BMS" : "UNAVAILABLE"
    headline_basis = "capacity FCC / design"
  } else if (health_mode == "real") {
    headline_health = has_scene_data ? scene_health : 0
    headline_src = has_scene_data ? "REAL" : "UNAVAILABLE"
    headline_basis = "energy Wh throughput"
  } else {
    if (bms_valid) {
      headline_health = bms_health; headline_src = "BMS"; headline_basis = "capacity FCC / design"
    } else if (has_scene_data) {
      headline_health = scene_health; headline_src = "REAL"; headline_basis = "energy Wh throughput"
    } else {
      headline_health = 0; headline_src = "UNAVAILABLE"; headline_basis = "no reliable measurement"
    }
  }
  crosscheck_pct = (bms_valid && has_scene_data) ? (scene_health - bms_health) : 0

  drift_pct = (has_scene_data && tot_span >= 10 && bms_health > 0) ? (scene_health - bms_health) : 0
  if (drift_pct < 0) drift_pct = -drift_pct

  wear_mah = (des > 0 && fcc > 0 && des > fcc) ? (des - fcc) : 0
  wear_wh = (design_wh > 0 && est_full_wh > 0 && design_wh > est_full_wh) ? (design_wh - est_full_wh) : 0

  eta_sec = 0
  eta_target = 100
  if (status == "Charging" && pack_pwr > 0.8 && cap + 0 < eta_target) {
    rem_pct = eta_target - (cap + 0)
    taper = (cap + 0 >= 80) ? 1.55 : ((eta_target > 85) ? 1.18 : 1.0)
    need_wh = (est_full_wh > 0 ? est_full_wh : design_wh) * (rem_pct / 100.0)
    eta_sec = int((need_wh / pack_pwr) * 3600.0 * taper + 0.5)
    if (eta_sec > 36000) eta_sec = 36000
  }

  if (temp >= 45.0) therm = "OVERHEAT"
  else if (temp >= 40.0) therm = "HOT"
  else if (temp >= 36.0) therm = "WARM"
  else if (temp < 10.0 && temp > -20.0) therm = "COLD"
  else therm = "OPTIMAL"

  printf "  \"capacity\": %d,\n", cap
  printf "  \"status\": \"%s\",\n", status
  printf "  \"voltage_v\": %.3f,\n", v_cell
  printf "  \"pack_voltage_v\": %.2f,\n", v_pack
  printf "  \"v_nom\": %.2f,\n", v_nom
  printf "  \"current_a\": %.3f,\n", a_signed
  printf "  \"power_w\": %.2f,\n", pwr
  printf "  \"pack_power_w\": %.2f,\n", pack_pwr
  printf "  \"temp_c\": %.1f,\n", temp
  printf "  \"therm_state\": \"%s\",\n", therm
  printf "  \"fcc_mah\": %.0f,\n", fcc
  printf "  \"design_mah\": %.0f,\n", des
  printf "  \"rem_mah\": %.0f,\n", rm
  printf "  \"rem_calc_mah\": %.0f,\n", rm_calc + 0
  printf "  \"rem_src\": \"%s\",\n", rem_src
  printf "  \"wear_mah\": %.0f,\n", wear_mah
  printf "  \"cycles\": %d,\n", cyc
  printf "  \"oem_soh\": %d,\n", oem_out
  printf "  \"has_oem_soh\": %d,\n", has_oem_soh
  printf "  \"oem_soh_src\": \"%s\",\n", oem_src
  printf "  \"bms_health\": %.2f,\n", bms_health
  printf "  \"design_wh\": %.2f,\n", design_wh
  printf "  \"est_full_wh\": %.2f,\n", est_full_wh
  printf "  \"est_full_mah\": %.0f,\n", est_full_mah
  printf "  \"wear_wh\": %.2f,\n", wear_wh
  printf "  \"scene_health\": %.2f,\n", scene_health
  printf "  \"headline_health\": %.2f,\n", headline_health
  printf "  \"headline_src\": \"%s\",\n", headline_src
  printf "  \"headline_basis\": \"%s\",\n", headline_basis
  printf "  \"bms_valid\": %d,\n", bms_valid + 0
  printf "  \"crosscheck_pct\": %.1f,\n", crosscheck_pct + 0
  printf "  \"health_mode\": \"%s\",\n", health_mode
  printf "  \"real_sessions\": %d,\n", tot_n
  printf "  \"real_span\": %d,\n", tot_span
  printf "  \"real_conf\": \"%s\",\n", conf
  printf "  \"drift_pct\": %.1f,\n", drift_pct
  printf "  \"total_logged_wh\": %.2f,\n", h_tot_wh + 0
  printf "  \"live_edge_span\": %d,\n", e_dc
  printf "  \"live_edge_health\": %.2f,\n", live_h
  printf "  \"session_wh\": %.3f,\n", s_wh
  printf "  \"session_mah\": %.0f,\n", s_mah
  printf "  \"session_start_cap\": %d,\n", s_start
  printf "  \"session_delta_cap\": %d,\n", sess_delta
  printf "  \"session_sec\": %d,\n", s_sec
  printf "  \"session_peak_w\": %.1f,\n", sess_peak_w + 0
  printf "  \"session_peak_t\": %.1f,\n", sess_peak_t + 0
  printf "  \"eta_sec\": %d,\n", eta_sec
  printf "  \"eta_target\": %d,\n", eta_target
  printf "  \"ir_mohm\": %.0f,\n", ir_mohm + 0
  printf "  \"is_charging_session\": %d,\n", chg_now + 0
  printf "  \"has_scene_data\": %d,\n", has_scene_data
  printf "  \"is_dual_cell\": %d,\n", is_dual
  printf "  \"dual_mode\": \"%s\",\n", dual_mode
  printf "  \"dual_reason\": \"%s\",\n", dual_reason
  printf "  \"temp_src\": \"%s\",\n", t_src
  printf "  \"temp_offset\": %.1f,\n", t_off + 0
  printf "  \"design_src\": \"%s\",\n", des_src
  printf "  \"design_cfg\": %d,\n", cfg_des + 0
  printf "  \"vibrate\": %d,\n", (vib == "0") ? 0 : 1
  printf "  \"sound\": %d,\n", (snd == "0") ? 0 : 1
  printf "  \"ui\": \"%s\",\n  \"glass\": \"%s\",\n", ui, glass
  printf "  \"drainlog\": %d,\n", (dlog == "0") ? 0 : 1
  printf "  \"appstats\": %d,\n", (astats == "0") ? 0 : 1
  printf "  \"auth\": %d,\n", auth
  printf "  \"daemon_alive\": %d,\n", daemon_ok
  printf "  \"chg_tech\": \"%s\",\n", chg_tech
  printf "  \"synced_at\": \"%s\",\n", now_time
  printf "  \"ts\": %d,\n", now_epoch
  printf "  \"diag\": {\"v_path\":\"%s\",\"v_unit\":\"%s\",\"v_raw\":\"%s\",\"c_path\":\"%s\",\"c_unit\":\"%s\",\"c_raw\":\"%s\",\"t_path\":\"%s\",\"t_raw\":\"%s\",\"fcc_path\":\"%s\",\"fcc_raw\":\"%s\",\"des_path\":\"%s\",\"des_raw\":\"%s\",\"rm_path\":\"%s\",\"rm_raw\":\"%s\",\"soh_path\":\"%s\",\"qmax_path\":\"%s\",\"qmax_raw\":\"%s\",\"hw_dual\":%d}\n", v_path, v_unit, v_raw, c_path, c_unit, c_raw, t_path, t_raw, fcc_path, fcc_raw, des_path, des_raw, rm_path, rm_raw, soh_path, qmax_path, qmax_raw, hw_dual + 0
}')

if [ -z "$BODY" ]; then
  echo "OPLUS_BMS_ERROR: awk failed or produced no output" >&2
  exit 1
fi

HIST=""
[ -r "$DATA_DIR/history.jsonl" ] && HIST=$(awk '/^\{.*\}$/ { a[++n] = $0 } END { for (i = n; i >= 1; i--) printf "%s%s", a[i], (i > 1 ? "," : "") }' "$DATA_DIR/history.jsonl" 2>/dev/null)
OUT="{
$BODY,
  \"history\": [$HIST]
}"
echo "$OUT"
if [ "$SAVE" = "save" ]; then
  echo "$OUT" > "$DATA_DIR/live_stats.json.$$.tmp" && mv -f "$DATA_DIR/live_stats.json.$$.tmp" "$DATA_DIR/live_stats.json"
  [ -d "$WEB_DIR" ] && cp -f "$DATA_DIR/live_stats.json" "$WEB_DIR/live_stats.json.$$.tmp" 2>/dev/null && mv -f "$WEB_DIR/live_stats.json.$$.tmp" "$WEB_DIR/live_stats.json" 2>/dev/null
fi
exit 0
