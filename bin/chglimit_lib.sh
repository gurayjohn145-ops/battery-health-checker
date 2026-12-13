# chglimit_lib.sh (v4.7) - charging limit that actually holds, sourced by pwr_daemon.sh and chglimit.sh
# Needs: SYS_ROOT DATA_DIR (BAT OPLUS are derived here). The daemon sets CAP STATUS USB_ON NOW_TS and CHG_LIMIT_ON / CHG_LIMIT
# (from config.env) before every chglimit_tick.
#
#  HOLD    plugged in and CAP >= limit  -> stop charging through the first control node this phone accepts (verified: the
#          battery status must really leave "Charging"), and resume when CAP <= limit - 2 (so it floats instead of flapping).
#  UNSTICK plugged in, CAP < limit, status "Not charging" for ~20 s (the ROM's own limit / smart-charging stopped it early,
#          e.g. stuck at 80 % with a 90 % limit) -> every known "charging enabled" node is written back to enabled.
#          Never forced while the battery is hotter than CHG_UNSTICK_MAX_C (default 45 C).
#  SAFE    charging is always handed back when the feature is switched off, the daemon stops, the module is removed, or the
#          battery falls below the resume level. Nothing is written while the feature is off and nothing is held.
BAT="${BAT:-$SYS_ROOT/class/power_supply/battery}"; OPLUS="${OPLUS:-$SYS_ROOT/class/oplus_chg/battery}"
CL_STATE="$DATA_DIR/chglimit.state"; CL_JSON="$DATA_DIR/chglimit.json"; CL_DIAG="$DATA_DIR/chglimit.txt"
CL_HELD=0; CL_NODE=""; CL_FAIL_TS=0; CL_FIX_N=0; CL_FIX_TS=0; CL_FIXES=0; CL_SIG=""; CL_REASSERT_TS=0
[ -r "$CL_STATE" ] && . "$CL_STATE" 2>/dev/null
case "$CL_HELD" in 0|1) ;; *) CL_HELD=0 ;; esac

cl_rd() { _clv=""; for _clp in "$@"; do [ -r "$_clp" ] && { read -r _clv < "$_clp" 2>/dev/null; [ -n "$_clv" ] && { echo "$_clv"; return 0; }; }; done; return 1; }

# path|value that STOPS charging|value that ENABLES charging   (paths contain no spaces)
cl_nodes() {
  cat <<EOT
$OPLUS/mmi_charging_enable|0|1
$BAT/mmi_charging_enable|0|1
$BAT/battery_charging_enabled|0|1
$BAT/charging_enabled|0|1
$SYS_ROOT/class/oplus_chg/battery/charging_enable|0|1
$BAT/input_suspend|1|0
$SYS_ROOT/class/qcom-battery/input_suspend|1|0
$SYS_ROOT/class/qcom-battery/charging_enabled|0|1
$SYS_ROOT/class/power_supply/usb/input_suspend|1|0
$SYS_ROOT/class/power_supply/main/input_suspend|1|0
EOT
}

cl_write() {   # 0 = written (and, where the node can be read, read back as written)
  [ -w "$1" ] || return 1
  echo "$2" > "$1" 2>/dev/null || return 1
  _clb=""; read -r _clb < "$1" 2>/dev/null
  [ -z "$_clb" ] || [ "$_clb" = "$2" ]
}

cl_save() { printf 'CL_HELD=%s\nCL_NODE="%s"\n' "$CL_HELD" "$CL_NODE" > "$CL_STATE.tmp" 2>/dev/null && mv -f "$CL_STATE.tmp" "$CL_STATE" 2>/dev/null; }

cl_json() {   # state for the WebUI, written only when something changed
  _clnode="${CL_NODE%%|*}"; _clnode="${_clnode##*/}"
  _cls="${CHG_LIMIT_ON:-0} ${CHG_LIMIT:-80} $CL_HELD $CL_NODE $CL_FIXES ${CL_FAIL_TS:-0}"
  [ "$_cls" = "$CL_SIG" ] && return 0; CL_SIG="$_cls"
  _clnf=0; [ "$CL_FAIL_TS" -gt 0 ] 2>/dev/null && [ -z "$CL_NODE" ] && _clnf=1
  _cljs=$(printf '{"ts":%d,"on":%d,"limit":%d,"held":%d,"node":"%s","fixes":%d,"nonode":%d}' "${NOW_TS:-0}" "${CHG_LIMIT_ON:-0}" "${CHG_LIMIT:-80}" "$CL_HELD" "$_clnode" "$CL_FIXES" "$_clnf")
  echo "$_cljs" > "$CL_JSON" 2>/dev/null
  [ -d "${WEB_DIR:-/data/adb/modules/coloros_wm_dpi/webroot}" ] && echo "$_cljs" > "${WEB_DIR:-/data/adb/modules/coloros_wm_dpi/webroot}/chglimit.json" 2>/dev/null
}

cl_diag() {   # which control nodes this phone has - kept so a missing/odd node can be added later
  { echo "# charging control nodes ($(date '+%F %T'))"
    for _l in $(cl_nodes); do _p="${_l%%|*}"; [ -e "$_p" ] && echo "$_p = $(cl_rd "$_p") $( [ -w "$_p" ] && echo writable || echo read-only )"; done
    for _p in "$BAT/charge_control_end_threshold" "$BAT/charge_control_start_threshold" "$BAT/status" "$BAT/capacity" "$BAT/temp"; do [ -e "$_p" ] && echo "$_p = $(cl_rd "$_p")"; done
    echo "# oplus_chg battery dir"; ls "$OPLUS" 2>/dev/null | tr '\n' ' '; echo
  } > "$CL_DIAG" 2>/dev/null
}

cl_enable_all() {   # write every known node back to "charging enabled"
  for _l in $(cl_nodes); do _r="${_l##*|}"; _p="${_l%%|*}"; [ -w "$_p" ] && echo "$_r" > "$_p" 2>/dev/null; done
  [ -w "$BAT/charge_control_end_threshold" ] && echo 100 > "$BAT/charge_control_end_threshold" 2>/dev/null
  return 0
}

cl_release() {   # hand charging back to the phone
  if [ "$CL_HELD" = "1" ] || [ -n "$CL_NODE" ]; then cl_enable_all; fi
  CL_HELD=0; cl_save; cl_json
}

cl_stop() {      # stop charging; 0 = verified
  if [ -n "$CL_NODE" ]; then
    _p="${CL_NODE%%|*}"; _rest="${CL_NODE#*|}"; _s="${_rest%%|*}"
    cl_write "$_p" "$_s" && return 0
    CL_NODE=""
  fi
  [ $((NOW_TS - CL_FAIL_TS)) -ge 600 ] || return 1
  for _l in $(cl_nodes); do
    _p="${_l%%|*}"; _rest="${_l#*|}"; _s="${_rest%%|*}"; _r="${_rest#*|}"
    [ -e "$_p" ] || continue
    cl_write "$_p" "$_s" || continue
    sleep 3
    _st=$(cl_rd "$BAT/status" "$OPLUS/status")
    if [ "$_st" != "Charging" ]; then CL_NODE="$_l"; CL_FAIL_TS=0; return 0; fi
    cl_write "$_p" "$_r"          # no effect on charging: put it back and try the next one
  done
  CL_FAIL_TS=$NOW_TS; return 1
}

chglimit_tick() {
  _on="${CHG_LIMIT_ON:-0}"; _lim="${CHG_LIMIT:-80}"
  case "$_lim" in ''|*[!0-9]*) _lim=80 ;; esac
  if [ "$_lim" -lt 60 ] || [ "$_lim" -gt 100 ]; then _lim=80; fi
  [ "$_on" = "1" ] || _lim=0
  CHG_LIMIT_ON="$_on"; CHG_LIMIT="${CHG_LIMIT:-80}"
  if [ "$_lim" -eq 0 ]; then
    if [ "$CL_HELD" = "1" ] || [ -n "$CL_NODE" ]; then cl_release; fi
    cl_json; return 0
  fi
  [ "$CAP" -ge 1 ] 2>/dev/null || return 0
  _plug=0; [ "$USB_ON" = "1" ] && _plug=1
  case "$STATUS" in Charging|"Not charging"|Full) _plug=1 ;; esac

  # kernels with a real end-threshold node do the whole job themselves
  if [ -w "$BAT/charge_control_end_threshold" ]; then
    [ "$(cl_rd "$BAT/charge_control_end_threshold")" = "$_lim" ] || echo "$_lim" > "$BAT/charge_control_end_threshold" 2>/dev/null
    CL_NODE="$BAT/charge_control_end_threshold|$_lim|100"; cl_json; return 0
  fi

  _res=$((_lim - 2))
  if [ "$CL_HELD" = "1" ]; then
    if [ "$CAP" -le "$_res" ] || [ "$_lim" -ge 100 ]; then
      cl_enable_all; CL_HELD=0; cl_save; cl_json
    else
      # something switched charging back on while we hold: stop it again (at most every 20 s)
      if [ "$STATUS" = "Charging" ] && [ $((NOW_TS - CL_REASSERT_TS)) -ge 20 ]; then CL_REASSERT_TS=$NOW_TS; cl_stop >/dev/null 2>&1; fi
      cl_json; return 0
    fi
  fi
  if [ "$_lim" -lt 100 ] && [ "$_plug" = "1" ] && [ "$CAP" -ge "$_lim" ]; then
    if cl_stop; then CL_HELD=1; cl_save; fi
    cl_json; return 0
  fi

  # UNSTICK: the ROM stopped charging below the limit
  _tt=$(cl_rd "$BAT/temp" "$OPLUS/battery_temp"); case "$_tt" in ''|*[!0-9-]*) _tt=0 ;; esac
  # heat guard for the UNSTICK step only (default 45 C, CHG_UNSTICK_MAX_C in config.env, hard ceiling 50 C)
  _mx="${CHG_UNSTICK_MAX_C:-45}"; case "$_mx" in ''|*[!0-9]*) _mx=45 ;; esac
  [ "$_mx" -lt 35 ] && _mx=35; [ "$_mx" -gt 50 ] && _mx=50; _mx=$((_mx * 10))
  if [ "$_plug" = "1" ] && [ "$STATUS" = "Not charging" ] && [ "$CAP" -lt "$_lim" ] && [ "$_tt" -lt "$_mx" ]; then
    CL_FIX_N=$((CL_FIX_N + 1))
    if [ "$CL_FIX_N" -ge 8 ] && [ $((NOW_TS - CL_FIX_TS)) -ge 60 ]; then
      cl_enable_all; CL_FIX_TS=$NOW_TS; CL_FIX_N=0; CL_FIXES=$((CL_FIXES + 1))
    fi
  else
    CL_FIX_N=0
  fi
  cl_json
}
