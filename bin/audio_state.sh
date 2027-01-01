#!/system/bin/sh
# audio_state.sh - report the ACTIVE audio output and current STREAM_MUSIC volume.
# Output: "<bt> <volume_fraction> <index> <max_index>"
#   bt = 1 when Bluetooth (A2DP / SCO / headset) is the active output, else 0.
# Used by the WebUI so the Run Process can play at full level on the phone speaker
# but follow system media volume on Bluetooth, without ever changing system volume.
for _d in /data/adb/ksu/bin /data/adb/ap/bin /data/adb/magisk /system/bin /system/xbin /vendor/bin; do
  case ":$PATH:" in *":$_d:"*) ;; *) [ -d "$_d" ] && PATH="$PATH:$_d" ;; esac
done
export PATH
_BB=""
for _b in /data/adb/ksu/bin/busybox /data/adb/ap/bin/busybox /data/adb/magisk/busybox /system/bin/busybox /system/xbin/busybox; do
  [ -x "$_b" ] && { _BB="$_b"; break; }
done
if [ -n "$_BB" ]; then awk() { "$_BB" awk "$@"; }; elif ! command -v awk >/dev/null 2>&1; then echo "0 0.500 0 0"; exit 0; fi

dumpsys audio 2>/dev/null | awk '
  function frac(s,   a, n) {
    gsub(/[^0-9.\/]/, "", s)
    n = split(s, a, "/")
    if (n >= 2 && a[2] + 0 > 0) return a[1] / a[2]
    if (a[1] + 0 > 1) return -1            # not a fraction, need a max index
    return a[1] + 0
  }
  /Active audio devices:/ { act = 1; next }
  act && /^[^ \t]/ { act = 0 }
  act && tolower($0) ~ /bluetooth|a2dp|sco|headset/ { bt = 1 }
  /STREAM_MUSIC/ { sm = 1 }
  sm && tolower($0) ~ /volume:/ {
    line = $0; sub(/^[^:]*:[[:space:]]*/, "", line)
    v = frac(line)
    if (v >= 0) { f = v; sm = 0 }
    else { ci = line + 0 }
    next
  }
  # Some ROMs print only "ALL VOLUMES (volume index 5/15)" before STREAM_MUSIC.
  /ALL VOLUMES/ && f == "" {
    line = $0; sub(/^.*volume index[[:space:]]*/, "", line); sub(/[^0-9\/].*/, "", line)
    f = frac(line)
  }
  END {
    if (f == "") f = 0.5
    if (f > 1) f = 1; if (f < 0) f = 0
    printf "%d %.3f %d %d\n", bt + 0, f, ci + 0, 0
  }'
