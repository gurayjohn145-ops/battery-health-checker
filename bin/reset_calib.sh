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
rm -f "$DATA_DIR/session_state.env" "$DATA_DIR/history.jsonl" "$DATA_DIR/live_stats.json"
for p in /sys/class/power_supply/battery/uevent /sys/class/power_supply/bms/uevent /sys/class/oplus_chg/battery/uevent; do
  [ -w "$p" ] && echo change > "$p" 2>/dev/null
done
[ -f "$DATA_DIR/bin/get_stats.sh" ] && sh "$DATA_DIR/bin/get_stats.sh" >/dev/null 2>&1
echo "OK"
exit 0
