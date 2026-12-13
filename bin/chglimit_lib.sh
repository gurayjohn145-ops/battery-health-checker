# chglimit_lib.sh (v4.7.5) - charging limit that actually holds, sourced by pwr_daemon.sh and chglimit.sh
# Needs: SYS_ROOT DATA_DIR (BAT OPLUS are derived here). The daemon sets CAP STATUS USB_ON NOW_TS and CHG_LIMIT_ON / CHG_LIMIT
# (from config.env) before every chglimit_tick.
#
#  HOLD    plugged in and CAP >= limit  -> stop charging through the first control node this phone accepts, and resume when
#          CAP <= limit - 2 (so it floats instead of flapping).
#          v4.7.2: the check that charging really stopped now waits up to CL_VERIFY_S (20 s) - SuperVOOC / dual-cell chargers
#          take 5-15 s to leave fast charge, the old 3 s check undid every write and then locked the feature out for 10 min.
#          A node that took the write but could not be proven is still HELD (reported as UNVERIFIED) instead of being given up.
#  v4.7.4  a write counts as accepted when the kernel took it (echo succeeded). Some OPlus drivers read back a different value
#          right after a stop write (the charger arbiter re-publishes its own state); the old read-back test called that
#          "refused" and ended in NO CONTROL NODE ACCEPTED even though the node was fine. The proof of a real stop is still
#          the charge current / status (cl_watch). A charge_control_end_threshold node that is read-only or ignored no longer
#          blocks the other nodes. The WebUI now says WHY nothing was accepted (no writable file / every write refused).
#  UNSTICK plugged in, CAP < limit, status "Not charging" for ~20 s (the ROM's own limit / smart-charging stopped it early)
#          -> every known "charging enabled" node is written back to enabled. Never while hotter than CHG_UNSTICK_MAX_C (45 C).
#  SAFE    charging is always handed back when the feature is switched off, the daemon stops, the module is removed, or the
#          battery falls below the resume level. Nothing is written while the feature is off and nothing is held.
IFS=" 	
"          # space, tab, newline: never inherit a stripped-down IFS from the caller
BAT="${BAT:-$SYS_ROOT/class/power_supply/battery}"; OPLUS="${OPLUS:-$SYS_ROOT/class/oplus_chg/battery}"
CL_STATE="$DATA_DIR/chglimit.state"; CL_JSON="$DATA_DIR/chglimit.json"; CL_DIAG="$DATA_DIR/chglimit.txt"; CL_LOG="$DATA_DIR/chglimit.log"; CL_CAND="$DATA_DIR/chglimit.cand"
CL_HELD=0; CL_NODE=""; CL_UNV=0; CL_PEND=0; CL_PEND_B4=0; CL_TRY=0; CL_SOFT=""; CL_FAIL_TS=0; CL_FIX_N=0; CL_FIX_TS=0; CL_FIXES=0; CL_SIG=""; CL_REASSERT_TS=0; CL_WHY=""; CL_ERR=""; CL_RB=""; CL_THR_BAD=0; CL_THR_TS=0; CL_N=""
CL_VERIFY_S="${CL_VERIFY_S:-20}"; CL_RETRY_S="${CL_RETRY_S:-300}"
[ -r "$CL_STATE" ] && . "$CL_STATE" 2>/dev/null
case "$CL_HELD" in 0|1) ;; *) CL_HELD=0 ;; esac
case "$CL_UNV" in 0|1) ;; *) CL_UNV=0 ;; esac
# v4.7.5: a node is now "path stop-value enable-value" separated by SPACES (paths contain none). The old "path|0|1" form was
# cut apart with ${x%%|*}; on some shells (seen on Android 17) that does not split at the pipe, so every node looked missing
# and the limit ended in "no writable control file" although mmi_charging_enable was right there and writable.

cl_rd() { _clv=""; for _clp in "$@"; do [ -r "$_clp" ] && { read -r _clv < "$_clp" 2>/dev/null; [ -n "$_clv" ] && { echo "$_clv"; return 0; }; }; done; return 1; }

# Known control nodes, one per line:  path  value-that-STOPS-charging  value-that-ENABLES-charging
cl_base() {
  echo "$OPLUS/mmi_charging_enable 0 1"
  echo "$BAT/mmi_charging_enable 0 1"
  echo "$OPLUS/charging_enable 0 1"
  echo "$OPLUS/chg_enable 0 1"
  echo "$OPLUS/charge_enable 0 1"
  echo "$BAT/battery_charging_enabled 0 1"
  echo "$BAT/charging_enabled 0 1"
  echo "$BAT/input_suspend 1 0"
  echo "$SYS_ROOT/class/qcom-battery/input_suspend 1 0"
  echo "$SYS_ROOT/class/qcom-battery/charging_enabled 0 1"
  echo "$SYS_ROOT/class/power_supply/usb/input_suspend 1 0"
  echo "$SYS_ROOT/class/power_supply/main/input_suspend 1 0"
}

# Extra writable nodes whose NAME says "charging on/off" (same directories only). Mapped by name: *suspend* / *disable* stop
# with 1, *enable* stops with 0. Fast-charge / wireless / OTG / reverse switches are never touched. Every candidate is
# verified (and put back if it does nothing), so a wrong guess cannot leave charging off.
cl_discover() {
  [ "${CHG_DISCOVER:-1}" = "0" ] && return 0
  _clbase=$(cl_base)
  for _clp in "$SYS_ROOT"/class/oplus_chg/*/* "$SYS_ROOT"/class/power_supply/*/* "$SYS_ROOT"/class/qcom-battery/*; do
    [ -f "$_clp" ] && [ -w "$_clp" ] || continue
    _cln="${_clp##*/}"
    case "$_cln" in *fast*|*vooc*|*wls*|*wireless*|*otg*|*reverse*|*boost*|*ship*|*pd_*|*pps*|*dc_*) continue ;; esac
    case "$_clbase" in *"$_clp "*) continue ;; esac
    _clv=$(cl_rd "$_clp"); case "$_clv" in 0|1) ;; *) continue ;; esac     # only plain on/off switches (skips lists like "0,0,0,0")
    case "$_cln" in
      input_suspend|*chg*suspend*|*charg*suspend*|*chg*disable*|*charg*disable*) echo "$_clp 1 0" ;;
      *chg*enable*|*charg*enable*|*chg_en|*charge_en|en_power_path) echo "$_clp 0 1" ;;
    esac
  done
}
cl_build() { { cl_base; cl_discover; } > "$CL_CAND" 2>/dev/null; }   # the candidate list of one attempt cycle

cl_write() {   # 0 = the kernel accepted the write. CL_ERR holds the shell's error text, CL_RB what the node reads back afterwards
  CL_ERR=""; CL_RB=""
  [ -w "$1" ] || { CL_ERR="not writable"; return 1; }
  CL_ERR=$( { echo "$2" > "$1"; } 2>&1 ) || { CL_ERR=$(echo "$CL_ERR" | tr '\n' ' ' | cut -c1-90); return 1; }
  CL_ERR=""; read -r CL_RB < "$1" 2>/dev/null
  return 0
}

cl_log() {     # one line into the attempt log (kept to the last 60 lines)
  echo "$(date '+%H:%M:%S') $*" >> "$CL_LOG" 2>/dev/null
  _cln=$(wc -l < "$CL_LOG" 2>/dev/null); [ "${_cln:-0}" -gt 80 ] && { tail -n 60 "$CL_LOG" > "$CL_LOG.tmp" 2>/dev/null && mv -f "$CL_LOG.tmp" "$CL_LOG" 2>/dev/null; }
  return 0
}

cl_cur() {     # |battery current| in mA, 0 when unreadable
  _clc=$(cl_rd "$OPLUS/current_now" "$BAT/current_now")
  case "$_clc" in ''|*[!0-9-]*) echo 0; return 0 ;; esac
  _clc="${_clc#-}"
  if [ "$_clc" -gt 50000 ]; then echo $((_clc / 1000)); else echo "$_clc"; fi
}

cl_save() { printf 'CL_HELD=%s\nCL_NODE="%s"\nCL_UNV=%s\n' "$CL_HELD" "$CL_NODE" "$CL_UNV" > "$CL_STATE.tmp" 2>/dev/null && mv -f "$CL_STATE.tmp" "$CL_STATE" 2>/dev/null; }

cl_json() {    # state for the WebUI, written only when something changed
  set -- $CL_NODE; _clnode="${1##*/}"
  _cls="${CHG_LIMIT_ON:-0} ${CHG_LIMIT:-80} $CL_HELD $CL_NODE $CL_FIXES ${CL_FAIL_TS:-0} $CL_UNV $CL_WHY"
  [ "$_cls" = "$CL_SIG" ] && return 0; CL_SIG="$_cls"
  _clnf=0; [ "$CL_FAIL_TS" -gt 0 ] 2>/dev/null && [ -z "$CL_NODE" ] && _clnf=1
  _cljs=$(printf '{"ts":%d,"on":%d,"limit":%d,"held":%d,"node":"%s","fixes":%d,"nonode":%d,"unv":%d,"why":"%s"}' "${NOW_TS:-0}" "${CHG_LIMIT_ON:-0}" "${CHG_LIMIT:-80}" "$CL_HELD" "$_clnode" "$CL_FIXES" "$_clnf" "$CL_UNV" "$CL_WHY")
  echo "$_cljs" > "$CL_JSON" 2>/dev/null
  [ -d "${WEB_DIR:-/data/adb/modules/coloros_wm_dpi/webroot}" ] && echo "$_cljs" > "${WEB_DIR:-/data/adb/modules/coloros_wm_dpi/webroot}/chglimit.json" 2>/dev/null
}

cl_diag() {    # which control nodes this phone has + what was tried - send this file if the limit does not hold
  {
    echo "# charging-limit diagnostics v4.7.5  $(date '+%F %T')"
    echo "# why=${CL_WHY:-none-yet} selinux=$(getenforce 2>/dev/null) ctx=$(cat /proc/self/attr/current 2>/dev/null) uid=$(id -u 2>/dev/null)"
    echo "# kernel=$(uname -r 2>/dev/null) build=$(getprop ro.build.display.id 2>/dev/null) model=$(getprop ro.product.model 2>/dev/null) android=$(getprop ro.build.version.release 2>/dev/null)"
    _st1="a|0|1"; _st2="/x/y z"; set -- $_st2
    echo "# shell: sh=$(ls -l /system/bin/sh 2>/dev/null | cut -c40-120) ksh=${KSH_VERSION:-none} pipe-split=[${_st1%%|*}] (a = ok) word-split=$#"
    echo "# oplus_chg dirs: $(ls "$SYS_ROOT/class/oplus_chg" 2>/dev/null | tr '\n' ' ')"
    echo "# power_supply dirs: $(ls "$SYS_ROOT/class/power_supply" 2>/dev/null | tr '\n' ' ')"
    echo "# status=$(cl_rd "$BAT/status" "$OPLUS/status") capacity=$(cl_rd "$BAT/capacity") current_mA=$(cl_cur) temp=$(cl_rd "$BAT/temp") usb_online=${USB_ON:-?}"
    echo "# limit on=${CHG_LIMIT_ON:-?} value=${CHG_LIMIT:-?} held=$CL_HELD unverified=$CL_UNV node=${CL_NODE:-none}"
    echo "# control nodes this phone exposes (path = value, writable?, [stop enable])"
    cl_build
    while read -r _dp _ds _de; do
      [ -n "$_dp" ] && [ -e "$_dp" ] && echo "$_dp = $(cl_rd "$_dp") $( [ -w "$_dp" ] && echo writable || echo read-only ) [$_ds $_de]"
    done < "$CL_CAND"
    for _p in "$BAT/charge_control_end_threshold" "$BAT/charge_control_start_threshold" "$BAT/charge_control_limit" "$BAT/charge_control_limit_max"; do
      [ -e "$_p" ] && echo "$_p = $(cl_rd "$_p") $( [ -w "$_p" ] && echo writable || echo read-only )"
    done
    echo "# every charge-related file in the battery directories"
    for _p in "$SYS_ROOT"/class/oplus_chg/*/* "$SYS_ROOT"/class/power_supply/battery/* "$SYS_ROOT"/class/power_supply/usb/* "$SYS_ROOT"/class/qcom-battery/*; do
      [ -f "$_p" ] || continue
      case "${_p##*/}" in
        *charg*|*chg*|*suspend*|*limit*|*stop*|*cutoff*|*en_power*|*protect*)
          echo "$_p = $(cl_rd "$_p") $( [ -w "$_p" ] && echo W || echo r )" ;;
      esac
    done
    echo "# attempt log"
    [ -r "$CL_LOG" ] && tail -n 40 "$CL_LOG"
  } 2>/dev/null | head -n 220 > "$CL_DIAG.tmp" 2>/dev/null && mv -f "$CL_DIAG.tmp" "$CL_DIAG" 2>/dev/null
  return 0
}

cl_enable_all() {   # write the known nodes (and the node in use) back to "charging enabled"
  if [ -n "$CL_NODE" ]; then set -- $CL_NODE; [ -w "$1" ] && echo "$3" > "$1" 2>/dev/null; fi
  cl_base | while read -r _ep _es _er; do
    [ -n "$_ep" ] && [ -w "$_ep" ] && echo "$_er" > "$_ep" 2>/dev/null
  done
  [ -w "$BAT/charge_control_end_threshold" ] && echo 100 > "$BAT/charge_control_end_threshold" 2>/dev/null
  return 0
}

cl_release() {   # hand charging back to the phone
  if [ "$CL_HELD" = "1" ] || [ -n "$CL_NODE" ]; then cl_enable_all; fi
  CL_HELD=0; CL_UNV=0; CL_PEND=0; cl_save; cl_json
}

cl_nth() {       # the Nth (0-based) writable control node of the candidate list -> CL_N ("path stop enable"); 1 when there is none
  _nn="$1"; _ni=0; CL_N=""
  [ -s "$CL_CAND" ] || cl_build
  while read -r _np _ns _nr; do
    [ -n "$_np" ] && [ -w "$_np" ] || continue
    if [ "$_ni" -eq "$_nn" ]; then CL_N="$_np $_ns $_nr"; return 0; fi
    _ni=$((_ni + 1))
  done < "$CL_CAND"
  return 1
}

cl_direct() {    # last resort, no list involved: the standard OPlus switch by its literal path
  for _dp in "$OPLUS/mmi_charging_enable" "$BAT/mmi_charging_enable"; do
    [ -w "$_dp" ] || continue
    if cl_write "$_dp" 0; then
      CL_NODE="$_dp 0 1"; CL_PEND="$NOW_TS"; CL_PEND_B4=$(cl_cur)
      cl_log "direct write 0 to $_dp (candidate list was empty) - charging must stop within ${CL_VERIFY_S}s"
      return 0
    fi
  done
  return 1
}

cl_try_next() {  # write the next untried node RIGHT AWAY (charging is cut within the same second); cl_watch proves it later
  while :; do
    cl_nth "$CL_TRY" || return 1
    CL_TRY=$((CL_TRY + 1))
    set -- $CL_N; _tp="$1"; _ts="$2"
    if cl_write "$_tp" "$_ts"; then
      CL_NODE="$CL_N"; CL_PEND="$NOW_TS"; CL_PEND_B4=$(cl_cur)
      cl_log "wrote $_ts to $_tp - charging must stop within ${CL_VERIFY_S}s"
      [ -n "$CL_RB" ] && [ "$CL_RB" != "$_ts" ] && cl_log "  note: it reads back '$CL_RB' (accepted anyway, the charge current decides)"
      return 0
    fi
    cl_log "refused $_tp <- $_ts : ${CL_ERR:-write failed}"
  done
}

cl_stop() {      # 0 = a stop write is in place. Never blocks: the proof is collected by cl_watch over the next ticks
  if [ -n "$CL_NODE" ]; then      # a node that already worked: just assert it again (instant)
    set -- $CL_NODE; _p="$1"; _s="$2"
    cl_write "$_p" "$_s" && return 0
    cl_log "node stopped accepting writes: $_p"; CL_NODE=""; CL_UNV=0
  fi
  [ $((NOW_TS - CL_FAIL_TS)) -ge "$CL_RETRY_S" ] || return 1
  CL_TRY=0; CL_SOFT=""; CL_UNV=0; cl_build
  if cl_try_next; then return 0; fi
  if cl_direct; then return 0; fi
  if cl_nth 0 >/dev/null 2>&1; then CL_WHY="refused"; else CL_WHY="none"; fi
  cl_log "no control node accepted a write ($CL_WHY)"
  CL_FAIL_TS=$NOW_TS; cl_diag; return 1
}

cl_watch() {     # proof for a node written by cl_try_next: status left "Charging", or the charge current collapsed
  [ "${CL_PEND:-0}" -gt 0 ] || return 0
  _st=$(cl_rd "$BAT/status" "$OPLUS/status"); _nw=$(cl_cur)
  set -- $CL_NODE; _p="$1"; _s="$2"; _r="$3"
  if { [ -n "$_st" ] && [ "$_st" != "Charging" ]; } || { [ "${CL_PEND_B4:-0}" -gt 300 ] && [ $((_nw * 10)) -le $((CL_PEND_B4 * 3)) ]; }; then
    cl_log "VERIFIED $_p"; CL_PEND=0; CL_UNV=0; CL_FAIL_TS=0; cl_save; return 0
  fi
  [ $((NOW_TS - CL_PEND)) -ge "$CL_VERIFY_S" ] || return 0
  cl_log "took the write but charging did not stop: $_p (status=$_st current=${_nw}mA)"
  cl_write "$_p" "$_r"                          # put it back and try the next node
  [ -z "$CL_SOFT" ] && CL_SOFT="$CL_NODE"
  CL_NODE=""; CL_PEND=0
  if cl_try_next; then cl_save; return 0; fi
  if [ -n "$CL_SOFT" ]; then                  # nothing could be proven: keep holding the first node that took a write
    set -- $CL_SOFT; _p="$1"; _s="$2"
    cl_write "$_p" "$_s"
    CL_NODE="$CL_SOFT"; CL_UNV=1; CL_FAIL_TS=0; cl_log "holding UNVERIFIED via $_p"
  fi
  cl_save
}

chglimit_tick() {
  _on="${CHG_LIMIT_ON:-0}"; _lim="${CHG_LIMIT:-80}"
  case "$_lim" in ''|*[!0-9]*) _lim=80 ;; esac
  if [ "$_lim" -lt 60 ] || [ "$_lim" -gt 100 ]; then _lim=80; fi
  [ "$_on" = "1" ] || _lim=0
  CHG_LIMIT_ON="$_on"; CHG_LIMIT="${CHG_LIMIT:-80}"
  if [ "$_lim" -eq 0 ]; then
    if [ "$CL_HELD" = "1" ] || [ -n "$CL_NODE" ]; then cl_release; fi
    CL_FAIL_TS=0; CL_UNV=0                  # switching it off and on again is a fresh start
    cl_json; return 0
  fi
  [ "$CAP" -ge 1 ] 2>/dev/null || return 0
  _plug=0; [ "$USB_ON" = "1" ] && _plug=1
  case "$STATUS" in Charging|"Not charging"|Full) _plug=1 ;; esac

  # kernels with a real end-threshold node do the whole job themselves - but only while it is proven to work: it must take
  # the value (reads back) and charging must really stop. A read-only / ignored node falls through to the other nodes.
  if [ -w "$BAT/charge_control_end_threshold" ] && [ "$CL_THR_BAD" != "1" ]; then
    [ "$(cl_rd "$BAT/charge_control_end_threshold")" = "$_lim" ] || echo "$_lim" > "$BAT/charge_control_end_threshold" 2>/dev/null
    if [ "$(cl_rd "$BAT/charge_control_end_threshold")" != "$_lim" ]; then
      CL_THR_BAD=1; cl_log "charge_control_end_threshold does not take $_lim - using the other nodes"
    elif [ "$STATUS" = "Charging" ] && [ "$CAP" -ge $((_lim + 2)) ]; then
      [ "$CL_THR_TS" -gt 0 ] || CL_THR_TS=$NOW_TS
      if [ $((NOW_TS - CL_THR_TS)) -ge 30 ]; then CL_THR_BAD=1; cl_log "charge_control_end_threshold ignored (still charging at $CAP %) - using the other nodes"; fi
    else
      CL_THR_TS=0
    fi
    if [ "$CL_THR_BAD" != "1" ]; then CL_NODE="$BAT/charge_control_end_threshold $_lim 100"; cl_json; return 0; fi
    CL_NODE=""
  fi

  _res=$((_lim - 2))
  if [ "$CL_HELD" = "1" ]; then
    if [ "$CAP" -le "$_res" ] || [ "$_lim" -ge 100 ]; then
      cl_enable_all; CL_HELD=0; CL_UNV=0; CL_PEND=0; cl_save; cl_json
    else
      cl_watch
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

# state saved by an older build used the "path|stop|enable" form: drop it (and hand charging back) instead of mis-reading it
case "$CL_NODE" in *"|"*) cl_enable_all; CL_NODE=""; CL_HELD=0; CL_UNV=0 ;; esac
