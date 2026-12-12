#!/system/bin/sh
# Haptics for the run-process (Action -> WebUI scan). Runs ONLY while you tap Run (or the WebUI TEST button);
# nothing stays resident. Source it (. haptic.sh) to get buzz(), or run it:  sh haptic.sh test
#
# buzz <ms>   one pulse. The first call probes which vibration interface this ROM accepts and
#             remembers it for the rest of the run; later calls are fired in the background so the
#             animation never stalls. VIBRATE=0 in /data/adb/oplus_batt_pro/config.env disables it.
for _d in /data/adb/ksu/bin /data/adb/ap/bin /data/adb/magisk /system/bin /system/xbin /vendor/bin; do
  case ":$PATH:" in *":$_d:"*) ;; *) [ -d "$_d" ] && PATH="$PATH:$_d" ;; esac
done
export PATH

VIB_M=""
# the method that worked is remembered here, so later runs / chargers skip the (slow) probing
VM_FILE="${DATA_DIR:-/data/adb/oplus_batt_pro}/vib_method3"   # v3: re-probe once after dropping the forced full-amplitude method

# $1 = method 1..6, $2 = milliseconds -> 0 when the interface accepted the pulse
# No amplitude is forced: the phone's own default strength is used, so it stays as strong as the system makes it.
vib_try() {
  _o=""
  case "$1" in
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
    case "$VIB_M" in 1|2|3|4|5|6) ;; *) VIB_M="" ;; esac
  fi
  if [ -z "$VIB_M" ]; then
    for _m in 1 2 3 4 5 6; do
      if vib_try "$_m" "$1"; then VIB_M=$_m; echo "$_m" > "$VM_FILE" 2>/dev/null; return 0; fi
    done
    VIB_M=0
    return 1
  fi
  [ "$VIB_M" = "0" ] && return 0
  ( vib_try "$VIB_M" "$1" ) >/dev/null 2>&1 &
}

# sleep for $1 milliseconds (fractional sleep works on toybox and busybox)
sleep_ms() { sleep "$(( $1 / 1000 )).$(printf '%03d' "$(( $1 % 1000 ))")"; }

# uptime in ms (10 ms resolution) -> $NOW, without forking
now_ms() { read -r _u _x < /proc/uptime 2>/dev/null; _u="${_u%.*}${_u#*.}"; NOW=$(( ${_u:-0} * 10 )); }

# WebUI run-process: play "at_ms:pulse_ms at_ms:pulse_ms ..." timed against the uptime clock, so the
# pulses stay glued to the on-screen scan (no cumulative drift from sleep/fork overhead).
play_plan() {
  now_ms; _t0=$NOW
  for _e in $1; do
    _at=${_e%%:*}; _du=${_e##*:}
    now_ms; _w=$(( _at - ( NOW - _t0 ) ))
    [ "$_w" -gt 12 ] && sleep_ms "$_w"
    buzz "$_du"
  done
}

# Run directly (WebUI "TEST HAPTICS"): play the same shape as a full run, then report.
case "$0" in
  *haptic.sh)
    # WebUI charge animation: "probe" = one tiny pulse, re-detects the interface and prints OK method=N / NO_VIBRATOR
    if [ "$1" = "probe" ]; then
      VIBRATE=1; VIB_M=""; rm -f "$VM_FILE" 2>/dev/null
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
      [ -r /data/adb/oplus_batt_pro/config.env ] && . /data/adb/oplus_batt_pro/config.env 2>/dev/null
      play_plan "$2"
      exit 0
    fi
    VIBRATE=1
    [ -r /data/adb/oplus_batt_pro/config.env ] && . /data/adb/oplus_batt_pro/config.env 2>/dev/null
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
