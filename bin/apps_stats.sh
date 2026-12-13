#!/system/bin/sh
# apps_stats.sh - per-app battery use and screen time for the DRAIN tab. Started by pwr_daemon.sh every 15 min.
#  * battery: Android's own per-UID estimate (dumpsys batterystats, "Estimated power use"), snapshotted every run;
#    the difference between two snapshots (only while unplugged) is added to an hourly log, which gives the
#    24 H / DAY / WEEK / MONTH views. CHARGE = Android's own "since last charge" totals, available at once.
#  * screen time: the system's own daily / weekly / monthly usage statistics (dumpsys usagestats).
# v4.6: three sources, first one that works wins (apps.json "src"):
#   bs  = dumpsys batterystats text   chk = dumpsys batterystats --checkin (pwi lines)
#   est = fallback for ROMs that print no per-app power at all: every >=1 % of real battery drop is split over the apps by
#         the foreground time they gained since the last split (screen-on drop), the rest goes to "idle" (screen-off drop)
# Output: apps.json (DATA_DIR + webroot). If the ROM prints something unexpected, appdbg.txt keeps a sample.
for _d in /data/adb/ksu/bin /data/adb/ap/bin /data/adb/magisk /system/bin /system/xbin /vendor/bin; do
  case ":$PATH:" in *":$_d:"*) ;; *) [ -d "$_d" ] && PATH="$PATH:$_d" ;; esac
done
export PATH
_BB=""
for _b in /data/adb/ksu/bin/busybox /data/adb/ap/bin/busybox /data/adb/magisk/busybox /system/bin/busybox /system/xbin/busybox; do
  [ -x "$_b" ] && { _BB="$_b"; break; }
done
if [ -n "$_BB" ]; then awk() { "$_BB" awk "$@"; }; elif ! command -v awk >/dev/null 2>&1; then exit 0; fi

# hard limits for every system dump: time-boxed (40 s) and size-capped (25 MB), so a slow system_server can never pile work up
_DSYS=$(command -v dumpsys)
if command -v timeout >/dev/null 2>&1 && timeout -k 1 5 true >/dev/null 2>&1; then _TO="timeout -k 3 40"; else _TO=""; fi
dumpsys() { [ -n "$_DSYS" ] || return 1; $_TO "$_DSYS" "$@" 2>/dev/null | head -c 25000000; }

PLUGGED="${1:-0}"
DATA_DIR="${DATA_DIR:-/data/adb/oplus_batt_pro}"
WEB_DIR="${WEB_DIR:-/data/adb/modules/coloros_wm_dpi/webroot}"
T="$DATA_DIR/apps_tmp"; mkdir -p "$T" 2>/dev/null
NOW=$(date +%s)
LOCK="$DATA_DIR/apps.lock"
if [ -f "$LOCK" ]; then
  _lt=$(cat "$LOCK" 2>/dev/null); case "$_lt" in ''|*[!0-9]*) _lt=0 ;; esac
  [ $((NOW - _lt)) -lt 300 ] && exit 0
fi
echo "$NOW" > "$LOCK"
trap 'rm -rf "$T" "$LOCK"' EXIT

PREV="$DATA_DIR/apps_prev.tsv"; HLOG="$DATA_DIR/apps_h.log"; MAP="$DATA_DIR/apps_map.tsv"; USE="$DATA_DIR/apps_usage.tsv"

# ---- 1. battery snapshot ------------------------------------------------------------------------------------
dumpsys batterystats > "$T/bs.txt" 2>/dev/null
awk '
  /Estimated power use \(mAh\)/ { if (!done) { inb = 1; match($0, /^ */); hind = RLENGTH; next } }
  inb {
    if ($0 ~ /^[ \t]*$/) next
    match($0, /^ */); if (RLENGTH <= hind) { inb = 0; done = 1; next }
    if ($0 ~ /^[ \t]*Uid /) {
      line = $0; sub(/^[ \t]*Uid /, "", line)
      key = line; sub(/[ \t]*[:(].*/, "", key)
      rest = line; sub(/^[^:]*:[ \t]*/, "", rest)
      val = rest; sub(/[^0-9.].*/, "", val)
      if (match(rest, /Including smearing:[ \t]*[0-9.]+/)) { t = substr(rest, RSTART, RLENGTH); sub(/Including smearing:[ \t]*/, "", t); val = t }
      if (key != "" && val != "") printf "%s\t%.3f\n", key, val
    }
  }' "$T/bs.txt" > "$T/cur.tsv"

SRC=bs
if [ ! -s "$T/cur.tsv" ]; then   # fallback 1: checkin format, lines like  9,<uid>,l,pwi,uid,<mAh>,...
  dumpsys batterystats --checkin > "$T/chk.txt" 2>/dev/null
  awk -F, '$4 == "pwi" && $5 == "uid" && $6 + 0 > 0 { printf "%s\t%.3f\n", $2, $6 }' "$T/chk.txt" > "$T/cur.tsv"
  [ -s "$T/cur.tsv" ] && SRC=chk
fi
OKB=1
if [ ! -s "$T/cur.tsv" ]; then
  OKB=0; SRC=est; HLOG="$DATA_DIR/apps_e.log"
  { echo "# batterystats sample $(date)"; grep -n -i -m 6 "estimated power\|Uid u0a\|Uid 1000" "$T/bs.txt"; head -n 12 "$T/bs.txt"; echo "# checkin pwi sample"; grep -m 5 "pwi" "$T/chk.txt"; } > "$DATA_DIR/appdbg.txt" 2>/dev/null
else
  rm -f "$DATA_DIR/appdbg.txt"
  # delta against the previous snapshot, only while unplugged (use while charging is not "drain")
  if [ "$PLUGGED" != "1" ] && [ -s "$PREV" ]; then
    HOUR=$((NOW - NOW % 3600))
    awk -F'\t' -v hr="$HOUR" 'NR==FNR { p[$1] = $2; next }
      { d = ($2 >= p[$1]) ? $2 - p[$1] : $2; if (!($1 in p)) d = $2; if (d >= 0.3) printf "%d %s %.2f\n", hr, $1, d }' "$PREV" "$T/cur.tsv" > "$T/new.log"
    cat "$HLOG" "$T/new.log" 2>/dev/null | awk -v c=$((NOW - 3024000)) '$1 >= c { k = $1 " " $2; s[k] += $3 } END { for (k in s) printf "%s %.2f\n", k, s[k] }' > "$T/h.log" && mv -f "$T/h.log" "$HLOG"
  fi
  cp -f "$T/cur.tsv" "$PREV"
fi

# ---- 2. uid -> package map (hourly) -------------------------------------------------------------------------
_mt=0; [ -r "$DATA_DIR/apps_map.ts" ] && read -r _mt < "$DATA_DIR/apps_map.ts" 2>/dev/null
case "$_mt" in ''|*[!0-9]*) _mt=0 ;; esac
if [ ! -s "$MAP" ] || [ $((NOW - _mt)) -ge 3600 ]; then
  { cmd package list packages -U 2>/dev/null || pm list packages -U 2>/dev/null; } | sed -n 's/^package:\([^ ]*\) uid:\([0-9][0-9]*\).*/\2 \1/p' > "$T/all.txt"
  { cmd package list packages -s 2>/dev/null || pm list packages -s 2>/dev/null; } | sed -n 's/^package:\([^ ]*\).*/\1/p' > "$T/sys.txt"
  if [ -s "$T/all.txt" ]; then
    awk 'NR==FNR { s[$1] = 1; next } { print $1, $2, (($2 in s) ? 1 : 0) }' "$T/sys.txt" "$T/all.txt" > "$T/map.tsv" && mv -f "$T/map.tsv" "$MAP"
    echo "$NOW" > "$DATA_DIR/apps_map.ts"
  fi
fi

# ---- 3. screen time from the system usage statistics ------------------------------------------------------
dumpsys usagestats > "$T/us.txt" 2>/dev/null
awk '
  function dur(s,   n, a, i, ch, num, sec) {
    gsub(/"/, "", s); sub(/^\+/, "", s)
    if (s ~ /^[0-9]+$/) return s / 1000
    if (s ~ /:/) { n = split(s, a, ":"); if (n == 3) return a[1]*3600 + a[2]*60 + a[3]; if (n == 2) return a[1]*60 + a[2] }
    sec = 0; num = ""
    for (i = 1; i <= length(s); i++) {
      ch = substr(s, i, 1)
      if (ch ~ /[0-9.]/) num = num ch
      else {
        if (ch == "m" && substr(s, i + 1, 1) == "s") { sec += num / 1000; i++ }
        else if (ch == "d") sec += num * 86400
        else if (ch == "h") sec += num * 3600
        else if (ch == "m") sec += num * 60
        else if (ch == "s") sec += num
        num = ""
      }
    }
    return sec
  }
  function flush(   k) { if (sec_ != "" && nb > 0) { for (k in fin) if (index(k, sec_ SUBSEP) == 1) delete fin[k]; for (k in blk) fin[sec_ SUBSEP k] = blk[k] } delete blk; nb = 0 }
  /In-memory (daily|weekly|monthly|yearly) stats/ { flush(); if ($0 ~ /daily/) sec_ = "day"; else if ($0 ~ /weekly/) sec_ = "week"; else if ($0 ~ /monthly/) sec_ = "month"; else sec_ = ""; next }
  /timeRange=|^[ \t]*user=[0-9]+/ { flush(); next }
  sec_ != "" && /package=[^ ]+ .*totalTime(Used|InForeground)=/ {
    p = $0; sub(/.*package=/, "", p); sub(/[ \t].*/, "", p)
    t = $0; sub(/.*totalTime(Used|InForeground)=/, "", t); sub(/[ \t].*/, "", t)
    s = dur(t); if (s > 0) { blk[p] += s; nb++ }
  }
  END { flush(); for (k in fin) { split(k, a, SUBSEP); printf "%s %s %d\n", a[1], a[2], fin[k] } }' "$T/us.txt" > "$T/use.tsv"
if [ -s "$T/use.tsv" ]; then mv -f "$T/use.tsv" "$USE"
else { echo "# usagestats sample $(date)"; grep -n -m 6 "In-memory\|totalTime" "$T/us.txt"; } >> "$DATA_DIR/appdbg.txt" 2>/dev/null; fi

# ---- 3b. fallback split (only when the ROM printed no per-app power) -----------------------------------------
# Real battery drop (drain.log, whole %) is shared out by foreground time. Nothing is booked while charging, and the
# baseline only moves after a >= 1 % drop, so slow drain is never lost to rounding.
if [ "$OKB" = 0 ]; then
  EPREV="$DATA_DIR/apps_uprev.tsv"; ETS="$DATA_DIR/apps_ets"
  awk '$1 == "day" { print $2 "\t" $3 }' "$USE" > "$T/ucur.tsv" 2>/dev/null
  _ets=0; [ -r "$ETS" ] && read -r _ets < "$ETS" 2>/dev/null
  case "$_ets" in ''|*[!0-9]*) _ets=0 ;; esac
  if [ ! -s "$T/ucur.tsv" ]; then
    OKB=0
  elif [ "$PLUGGED" = "1" ] || [ ! -s "$EPREV" ] || [ "$_ets" -le 0 ]; then
    cp -f "$T/ucur.tsv" "$EPREV"; echo "$NOW" > "$ETS"; OKB=2
  else
    OKB=2
    _dr=$(tail -n 600 "$DATA_DIR/drain.log" 2>/dev/null | awk -v s="$_ets" '{ ts = $1; cap = $2; scr = $5; chg = $6
      if (pts > 0 && ts > s && pchg == 0 && chg == 0 && ts - pts <= 21600) { d = pcap - cap; if (d < 0) d = 0; if (pscr == 1) on += d; else off += d }
      pts = ts; pcap = cap; pscr = scr; pchg = chg } END { printf "%d %d", on, off }')
    _onp=${_dr% *}; _offp=${_dr#* }
    case "$_onp$_offp" in ''|*[!0-9]*) _onp=0; _offp=0 ;; esac
    if [ $((_onp + _offp)) -ge 1 ]; then
      HR=$((NOW - NOW % 3600))
      awk -F'\t' -v hr="$HR" -v on="$_onp" -v off="$_offp" 'NR == FNR { p[$1] = $2; next }
        { d = (($1 in p) && $2 >= p[$1]) ? $2 - p[$1] : $2; if (d >= 1) { dd[$1] = d; S += d } }
        END { if (S > 0 && on > 0) { for (k in dd) printf "%d %s %.3f\n", hr, k, on * dd[k] / S; if (off > 0) printf "%d idle %.3f\n", hr, off }
              else if (on + off > 0) printf "%d idle %.3f\n", hr, on + off }' "$EPREV" "$T/ucur.tsv" > "$T/new.log"
      cat "$HLOG" "$T/new.log" 2>/dev/null | awk -v c=$((NOW - 3024000)) '$1 >= c { k = $1 " " $2; s[k] += $3 } END { for (k in s) printf "%s %.3f\n", k, s[k] }' > "$T/h.log" && mv -f "$T/h.log" "$HLOG"
      cp -f "$T/ucur.tsv" "$EPREV"; echo "$NOW" > "$ETS"
    fi
  fi
fi

# ---- 4. aggregate -> apps.json ------------------------------------------------------------------------------
SEC_MID=$(date +%H" "%M" "%S | awk '{ printf "%d", $1*3600 + $2*60 + $3 }')
CHGH=0; [ -r "$DATA_DIR/drain_state.env" ] && CHGH=$(sed -n 's/^DS_START_TS=//p' "$DATA_DIR/drain_state.env" 2>/dev/null | head -n 1)
case "$CHGH" in ''|*[!0-9]*) CHGH=0 ;; esac
CHGH=$((CHGH - CHGH % 3600))
FIRST=0; [ -s "$HLOG" ] && FIRST=$(awk 'NR==1 || $1 < m { m = $1 } END { print m + 0 }' "$HLOG")

# rows: range key mah   (chg = Android's own snapshot, the others from the hourly log)
{
  if [ "$SRC" = "est" ]; then
    [ -s "$HLOG" ] && awk -v c="$CHGH" '$1 >= c { s[$2] += $3 } END { for (k in s) print "chg", k, s[k] }' "$HLOG"
  else
    [ -s "$PREV" ] && awk -F'\t' '{ print "chg", $1, $2 }' "$PREV"
  fi
  [ -s "$HLOG" ] && awk -v now="$NOW" -v mid="$SEC_MID" '
    { h = $1; k = $2; m = $3
      if (h >= now - 90000) print "H" h, k, m
      if (h >= now - 86400)   a24[k] += m
      if (h > now - mid - 3600) ad[k] += m
      if (h >= now - 604800)  aw[k] += m
      aM[k] += m }
    END { for (k in a24) print "h24", k, a24[k]; for (k in ad) print "day", k, ad[k]; for (k in aw) print "week", k, aw[k]; for (k in aM) print "month", k, aM[k] }' "$HLOG"
} | sort -k1,1 -k3,3nr > "$T/rows.txt"

touch "$MAP" "$USE" 2>/dev/null
JSON=$({
  awk '{ print "M", $1, $2, $3 }' "$MAP"
  sort -k1,1 -k3,3nr "$USE" | awk '{ print "U", $1, $2, $3 }'
  awk '{ print "R", $1, $2, $3 }' "$T/rows.txt"
} | awk -v now="$NOW" -v first="$FIRST" -v okb="$OKB" -v src="$SRC" '
  function uidof(k,   a) {
    if (k ~ /^[0-9]+$/) return k + 0
    if (match(k, /^u[0-9]+a[0-9]+$/)) { split(substr(k, 2), a, "a"); return a[1] * 100000 + 10000 + a[2] }
    return -1
  }
  $1 == "M" { if (!($2 in pk)) { pk[$2] = $3; sy[$2] = $4 } psys[$3] = $4; next }
  $1 == "U" { if ($4 >= 30 && ucnt[$2] < 15) { urows[$2] = urows[$2] sprintf("%s{\"p\":\"%s\",\"t\":%d,\"s\":%d}", (ucnt[$2] ? "," : ""), $3, $4, psys[$3] + 0); ucnt[$2]++ } next }
  $1 == "R" { r = $2; k = $3; m = $4 + 0; tot[r] += m; if (r ~ /^H/) hrs[r] = 1
    if (n[r] < ((r ~ /^H/) ? 4 : 15)) { u = uidof(k); p = (u in pk) ? pk[u] : ""; sflag = (u in sy) ? sy[u] + 0 : 0; if (u >= 0 && u < 10000) sflag = 1
      if (u < 0 && (k in psys)) { p = k; sflag = psys[k] + 0 }
      rows[r] = rows[r] sprintf("%s{\"k\":\"%s\",\"u\":%d,\"p\":\"%s\",\"s\":%d,\"m\":%.2f}", (n[r] ? "," : ""), k, u, p, sflag, m); n[r]++ } }
  END {
    printf "{\"ts\":%d,\"ok\":%d,\"src\":\"%s\",\"first\":%d,\"r\":{", now, (okb ? 1 : 0), src, first
    split("chg h24 day week month", R, " ")
    for (i = 1; i <= 5; i++) { r = R[i]; printf "%s\"%s\":{\"tot\":%.2f,\"rows\":[%s]}", (i > 1 ? "," : ""), r, tot[r] + 0, rows[r] }
    printf "},\"hr\":{"; hc = 0
    for (r in hrs) printf "%s\"%s\":{\"tot\":%.2f,\"rows\":[%s]}", (hc++ ? "," : ""), substr(r, 2), tot[r] + 0, rows[r]
    printf "},\"use\":{"
    split("day week month", U, " ")
    for (i = 1; i <= 3; i++) printf "%s\"%s\":[%s]", (i > 1 ? "," : ""), U[i], urows[U[i]]
    printf "}}\n" }')

printf '%s\n' "$JSON" > "$DATA_DIR/apps.json.tmp" 2>/dev/null && mv -f "$DATA_DIR/apps.json.tmp" "$DATA_DIR/apps.json" 2>/dev/null
if [ -d "$WEB_DIR" ]; then
  printf '%s\n' "$JSON" > "$WEB_DIR/apps.json.tmp" 2>/dev/null && mv -f "$WEB_DIR/apps.json.tmp" "$WEB_DIR/apps.json" 2>/dev/null
fi
exit 0
