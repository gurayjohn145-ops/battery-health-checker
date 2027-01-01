#!/system/bin/sh
# Haptics for the run-process (Action -> WebUI scan). Runs ONLY while you tap Run (or the WebUI TEST button);
# nothing stays resident. Source it (. haptic.sh) to get buzz(), or run it:  sh haptic.sh test
#
# buzz <ms>   one pulse. The first call probes which vibration interface this ROM accepts and
#             remembers it for the rest of the run; later calls are fired in the background so the
#             animation never stalls. VIBRATE=0 in /data/adb/oplus_batt_pro/config.env disables it.
# Vibration goes through the Android vibrator service (-f force, amplitude 255 = AOSP
# VibrationEffect.MAX_AMPLITUDE), NOT through audio. System media volume and the physical
# volume buttons therefore cannot change its intensity.
for _d in /data/adb/ksu/bin /data/adb/ap/bin /data/adb/magisk /system/bin /system/xbin /vendor/bin; do
  case ":$PATH:" in *":$_d:"*) ;; *) [ -d "$_d" ] && PATH="$PATH:$_d" ;; esac
done
export PATH

if ! command -v read_config >/dev/null 2>&1; then
  read_config() { :; }
  [ -r "${0%/*}/read_config.sh" ] && . "${0%/*}/read_config.sh"
fi

VIB_M=""
# the method that worked is remembered here, so later runs / chargers skip the (slow) probing
VM_FILE="${DATA_DIR:-/data/adb/oplus_batt_pro}/vib_method4"   # v4: maximum amplitude is tried first again (falls back to the ROM default strength)
LAT_FILE="${DATA_DIR:-/data/adb/oplus_batt_pro}/vib_lat"       # measured cost of one pulse call (ms), used to fire pulses slightly early

# $1 = method 1..6 (a trailing "a" = maximum amplitude 255), $2 = milliseconds -> 0 when the interface accepted the pulse
# Method 1a asks for the strongest pulse the motor supports; ROMs that reject the amplitude option fall through to the same
# call without it (the phone's own default strength), so a pulse is never lost.
vib_try() {
  _o=""; _mm="${1%a}"
  case "$_mm$([ "$1" != "$_mm" ] && echo a)" in
    1a) _o=$(cmd vibrator_manager synced -f oneshot -a "$2" 255 2>&1) ;;  # Android 13+, full amplitude
    1) _o=$(cmd vibrator_manager synced -f oneshot "$2" 2>&1) ;;      # Android 13+
    2) _o=$(cmd vibrator_manager vibrate "$2" -f 2>&1) ;;             # Android 12
    3) _o=$(cmd vibrator_manager vibrate -f "$2" 2>&1) ;;
    4) _o=$(cmd vibrator vibrate "$2" -f 2>&1) ;;                     # Android 11 and older
    5) [ -w /sys/class/leds/vibrator/activate ] || return 1           # OnePlus / Qualcomm LED haptics
       echo "$2" > /sys/class/leds/vibrator/duration 2>/dev/null
       echo 1 > /sys/class/leds/vibrator/activate 2>/dev/null
       return $? ;;
    6) [ -w /sys/class/timed_output/vibrator/enable ] || return 1     # legacy timed_output
       echo "$2" > /sys/class/timed_output/vibrator/enable 2>/dev/null
       return $? ;;
    *) return 1 ;;
  esac
  _rc=$?
  [ "$_rc" -ne 0 ] && return 1
  case "$_o" in
    *nknown*|*rror*|*xception*|*"not found"*|*"Can't find"*|*sage:*|*"No service"*) return 1 ;;
  esac
  return 0
}

buzz() {
  [ "$VIBRATE" = "0" ] && return 0
  [ "$1" -ge 0 ] 2>/dev/null || set -- 8
  [ "$1" -lt 12 ] && set -- 12             # a linear motor needs ~12 ms to be felt at all; no stretching, no forced amplitude
  if [ -z "$VIB_M" ] && [ -r "$VM_FILE" ]; then
    read -r VIB_M < "$VM_FILE" 2>/dev/null
    case "$VIB_M" in 1a|1|2|3|4|5|6) ;; *) VIB_M="" ;; esac
  fi
  # An older cache may hold method 1 (default strength). Always try the maximum
  # amplitude variant once first; if this ROM accepts it, upgrade the cached method.
  if [ "$VIB_M" = "1" ]; then
    # the probe IS the pulse: return immediately so the beat is not duplicated
    if vib_try 1a "$1"; then VIB_M=1a; echo 1a > "$VM_FILE" 2>/dev/null; return 0; fi
  fi
  if [ -z "$VIB_M" ]; then
    for _m in 1a 1 2 3 4 5 6; do
      now_ms; _t1=$NOW
      if vib_try "$_m" "$1"; then
        now_ms; echo $(( NOW - _t1 )) > "$LAT_FILE" 2>/dev/null
        VIB_M=$_m; echo "$_m" > "$VM_FILE" 2>/dev/null; return 0
      fi
    done
    VIB_M=0
    return 1
  fi
  [ "$VIB_M" = "0" ] && return 0
  # at most 3 pulses in flight: if the system is slow, extra pulses are dropped instead of piling up processes
  for _s in 1 2 3; do
    eval "_p=\$BZ_$_s"
    if [ -z "$_p" ] || ! kill -0 "$_p" 2>/dev/null; then
      ( vib_try "$VIB_M" "$1" ) >/dev/null 2>&1 &
      eval "BZ_$_s=\$!"
      return 0
    fi
  done
  return 0
}

# sleep for $1 milliseconds (fractional sleep works on toybox and busybox)
sleep_ms() { sleep "$(( $1 / 1000 )).$(printf '%03d' "$(( $1 % 1000 ))")"; }

# uptime in ms (10 ms resolution) -> $NOW, without forking
now_ms() { read -r _u _x < /proc/uptime 2>/dev/null; _u="${_u%.*}${_u#*.}"; NOW=$(( ${_u:-0} * 10 )); }

# WebUI run-process: play "at_ms:pulse_ms at_ms:pulse_ms ..." timed against the uptime clock, so the
# pulses stay glued to the on-screen scan (no cumulative drift from sleep/fork overhead).
play_plan() {
  # fire each pulse a little early: the pulse call itself takes time (HAP_LEAD_MS in config.env overrides the measured value)
  _lead=""; [ -r "$LAT_FILE" ] && read -r _lead < "$LAT_FILE" 2>/dev/null
  case "$_lead" in ''|*[!0-9]*) _lead=0 ;; esac
  _lead=$(( _lead * 6 / 10 )); [ "$_lead" -gt 120 ] && _lead=120
  read_config "${DATA_DIR:-/data/adb/oplus_batt_pro}/config.env"
  case "$HAP_LEAD_MS" in ''|*[!0-9]*) ;; *) _lead=$HAP_LEAD_MS ;; esac
  # one plan at a time: a newer plan replaces a running older one; plans are capped at 80 pulses
  _lk="${DATA_DIR:-/data/adb/oplus_batt_pro}/haptic.pid"
  if [ -r "$_lk" ]; then
    read -r _op < "$_lk" 2>/dev/null
    case "$_op" in ''|*[!0-9]*) ;; *) [ "$_op" != "$$" ] && grep -q haptic "/proc/$_op/cmdline" 2>/dev/null && kill "$_op" 2>/dev/null ;; esac
  fi
  echo $$ > "$_lk" 2>/dev/null
  trap 'rm -f "$_lk" 2>/dev/null; exit 0' TERM INT EXIT
  now_ms; _t0=$NOW; _cnt=0
  for _e in $1; do
    _cnt=$((_cnt + 1)); [ "$_cnt" -gt 80 ] && break
    _at=${_e%%:*}; _du=${_e##*:}
    now_ms; _w=$(( _at - _lead - ( NOW - _t0 ) ))
    [ "$_w" -gt 12 ] && sleep_ms "$_w"
    buzz "$_du"
  done
}

# Run directly (WebUI "TEST HAPTICS"): play the same shape as a full run, then report.
case "$0" in
  *haptic.sh)
    # WebUI charge animation: "probe" = one tiny pulse, re-detects the interface and prints OK method=N / NO_VIBRATOR
    if [ "$1" = "probe" ]; then
      VIBRATE=1; VIB_M=""; rm -f "$VM_FILE" "$LAT_FILE" 2>/dev/null
      buzz 14
      if [ -z "$VIB_M" ] || [ "$VIB_M" = "0" ]; then echo "NO_VIBRATOR"; else echo "OK method=$VIB_M"; fi
      exit 0
    fi
    # "tick" = timed plan for the charge animation; the animation's own VIBRATE button is the switch, so the
    # run-process mute (VIBRATE=0 in config.env) is deliberately ignored here
    if [ "$1" = "tick" ]; then
      VIBRATE=1
      play_plan "$2"
      exit 0
    fi
    if [ "$1" = "run" ]; then
      VIBRATE=1
      read_config /data/adb/oplus_batt_pro/config.env
      play_plan "$2"
      exit 0
    fi
    VIBRATE=1
    read_config /data/adb/oplus_batt_pro/config.env
    VIBRATE=1
    # same shape as the Action run-process: wake glyphs, comet dots, 20-dot flow, breath, reveal
    buzz 30; for _i in 1 2 3 4; do sleep 0.17; buzz 14; done
    for _i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17; do sleep 0.06; buzz 8; done
    for _i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19; do sleep 0.09; buzz 10; done
    sleep 0.09; buzz 45
    sleep 0.4; buzz 22; sleep 0.4; buzz 22
    sleep 0.3; buzz 30; sleep 0.12; buzz 30; sleep 0.12; buzz 60
    sleep 0.15; buzz 70; sleep 0.15; buzz 110
    sleep 0.3
    if [ "$VIB_M" = "0" ]; then echo "NO_VIBRATOR"; else echo "OK method=$VIB_M"; fi
    ;;
esac
