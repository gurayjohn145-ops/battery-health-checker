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
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
DATA_DIR="${DATA_DIR:-/data/adb/oplus_batt_pro}"
mkdir -p "$DATA_DIR/bin" 2>/dev/null

# Always refresh cached scripts from the currently mounted module.
# Older builds left stale scripts in DATA_DIR, which could mask this version.
if [ -f "$SCRIPT_DIR/get_stats.sh" ]; then
  mkdir -p "$DATA_DIR/bin" 2>/dev/null
  cp -f "$SCRIPT_DIR/"*.sh "$DATA_DIR/bin/" 2>/dev/null
  chmod 0755 "$DATA_DIR/bin/"*.sh 2>/dev/null
fi

DAEMON_SCRIPT="$DATA_DIR/bin/pwr_daemon.sh"
[ ! -f "$DAEMON_SCRIPT" ] && DAEMON_SCRIPT="$SCRIPT_DIR/pwr_daemon.sh"

if [ -f "$DATA_DIR/daemon.pid" ]; then
  OLD_PID=$(cat "$DATA_DIR/daemon.pid" 2>/dev/null | tr -d '\r\n ')
  if [ -n "$OLD_PID" ] && kill -0 "$OLD_PID" 2>/dev/null; then
    if grep -q "pwr_daemon" "/proc/$OLD_PID/cmdline" 2>/dev/null; then
      exit 0
    fi
  fi
fi

if command -v setsid >/dev/null 2>&1; then
  setsid sh "$DAEMON_SCRIPT" </dev/null >/dev/null 2>&1 &
elif command -v nohup >/dev/null 2>&1; then
  nohup sh "$DAEMON_SCRIPT" </dev/null >/dev/null 2>&1 &
else
  (trap '' HUP; sh "$DAEMON_SCRIPT" </dev/null >/dev/null 2>&1) &
fi
exit 0
