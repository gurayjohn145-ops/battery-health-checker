#!/system/bin/sh
# drain_stats.sh - builds drain.json (24 h dot chart, session averages, recent discharge sessions) for the WebUI.
# Called by pwr_daemon.sh once a minute, right after it logs a sample. Cheap: one awk pass over <= 1500 lines.
for _d in /data/adb/ksu/bin /data/adb/ap/bin /data/adb/magisk /system/bin /system/xbin /vendor/bin; do
  case ":$PATH:" in *":$_d:"*) ;; *) [ -d "$_d" ] && PATH="$PATH:$_d" ;; esac
done
export PATH
_BB=""
for _b in /data/adb/ksu/bin/busybox /data/adb/ap/bin/busybox /data/adb/magisk/busybox /system/bin/busybox /system/xbin/busybox; do
  [ -x "$_b" ] && { _BB="$_b"; break; }
done
if [ -n "$_BB" ]; then
  awk() { "$_BB" awk "$@"; }
elif ! command -v awk >/dev/null 2>&1; then
  exit 0
fi

DATA_DIR="${DATA_DIR:-/data/adb/oplus_batt_pro}"
WEB_DIR="${WEB_DIR:-/data/adb/modules/coloros_wm_dpi/webroot}"
LOG="$DATA_DIR/drain.log"; DSTATE="$DATA_DIR/drain_state.env"; DHIST="$DATA_DIR/drain_hist.jsonl"
[ -r "$LOG" ] || exit 0

DS_ACTIVE=0; DS_START_TS=0; DS_START_CAP=0; DS_LAST_TS=0; DS_LAST_CAP=0
DS_ON_S=0; DS_OFF_S=0; DS_ON_P=0; DS_OFF_P=0; DS_MA_SUM=0; DS_T_SUM=0; DS_N=0
[ -r "$DSTATE" ] && . "$DSTATE" 2>/dev/null
NOW=$(date +%s)

HOURS=$(tail -n 1500 "$LOG" | awk -v now="$NOW" '
  { ts=$1; cap=$2; scr=$5; chg=$6
    if (ts < now - 86400 || ts > now + 60) next
    h = int((ts - (now - 86400)) / 3600); if (h > 23) h = 23; if (h < 0) next
    if (chg == 1) c[h] = 1
    if (pts > 0 && pchg == 0 && chg == 0 && ts - pts <= 21600) {
      drop = pcap - cap; if (drop < 0) drop = 0
      d[h] += drop; if (pscr == 1) onp[h] += drop; else offp[h] += drop
    }
    pts = ts; pcap = cap; pscr = scr; pchg = chg
  }
  END { for (i = 0; i < 24; i++) printf "%s{\"d\":%d,\"on\":%d,\"c\":%d}", (i ? "," : ""), d[i] + 0, (onp[i] > offp[i]) ? 1 : 0, c[i] + 0 }')

SESS=""
if [ -r "$DHIST" ]; then
  SESS=$(tail -n 8 "$DHIST" | awk '{a[NR]=$0} END{for(i=NR;i>=1;i--) printf "%s%s", a[i], (i>1?",":"")}')
fi

HEAD=$(awk -v act="$DS_ACTIVE" -v st="$DS_START_TS" -v sc="$DS_START_CAP" -v lt="$DS_LAST_TS" -v lc="$DS_LAST_CAP" \
  -v ons="$DS_ON_S" -v offs="$DS_OFF_S" -v onp="$DS_ON_P" -v offp="$DS_OFF_P" -v mas="$DS_MA_SUM" -v ts_="$DS_T_SUM" -v n="$DS_N" 'BEGIN {
  el = lt - st; rate = (act == 1 && el >= 360) ? (sc - lc) / (el / 3600.0) : -1
  onr = (ons >= 300) ? onp / (ons / 3600.0) : -1
  offr = (offs >= 300) ? offp / (offs / 3600.0) : -1
  ma = (n > 0) ? mas / n : 0; tp = (n > 0) ? ts_ / n / 10.0 : 0
  printf "\"active\":%d,\"since\":%d,\"from\":%d,\"cap\":%d,\"rate\":%.2f,\"on_rate\":%.2f,\"off_rate\":%.2f,\"ma\":%d,\"temp\":%.1f", act, st, sc, lc, rate, onr, offr, ma, tp }')

OUT="{\"ts\":$NOW,$HEAD,\"hours\":[$HOURS],\"sessions\":[$SESS]}"
printf '%s\n' "$OUT" > "$DATA_DIR/drain.json.tmp" 2>/dev/null && mv -f "$DATA_DIR/drain.json.tmp" "$DATA_DIR/drain.json" 2>/dev/null
if [ -d "$WEB_DIR" ]; then
  printf '%s\n' "$OUT" > "$WEB_DIR/drain.json.tmp" 2>/dev/null && mv -f "$WEB_DIR/drain.json.tmp" "$WEB_DIR/drain.json" 2>/dev/null
fi
exit 0
