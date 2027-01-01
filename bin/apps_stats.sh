#!/system/bin/sh
# apps_stats.sh - per-app battery use and screen time for the DRAIN tab.
#  * battery: Android's own per-UID estimate (dumpsys batterystats), snapshotted every run;
#    the growth since the previous snapshot is added to an hourly log, which gives the
#    24 H / DAY / WEEK / MONTH views. CHARGE = Android's own "since last charge" totals.
#  * screen time: the system's own daily / weekly / monthly usage statistics (dumpsys usagestats).
# Sources: bs = batterystats text   chk = --checkin pwi   est = no per-app power printed:
#    real battery drop (drain.log) split over apps by foreground time since the last split.
# Usage:
#    sh apps_stats.sh <0|1>   collect a snapshot (0 = unplugged, 1 = plugged) and rebuild apps.json
#    sh apps_stats.sh build   rebuild apps.json from saved logs only (fast; used when the WebUI opens)
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
LIB_OK=0; . "$SELF_DIR/lib_common.sh"
[ "$LIB_OK" = "1" ] || exit 1
command -v awk >/dev/null 2>&1 || exit 0

# hard limits for every system dump: time-boxed (25 s) and size-capped (15 MB)
_DSYS=$(command -v dumpsys)
if command -v timeout >/dev/null 2>&1 && timeout -k 1 5 true >/dev/null 2>&1; then _TO="timeout -k 3 25"; else _TO=""; fi
dumpsys() { [ -n "$_DSYS" ] || return 1; $_TO "$_DSYS" "$@" 2>/dev/null | head -c 15000000; }

MODE="${1:-0}"
BUILD=0
PLUGGED=0
if [ "$MODE" = "build" ]; then
  BUILD=1
else
  case "$MODE" in 1) PLUGGED=1 ;; *) PLUGGED=0 ;; esac
fi

T="$DATA_DIR/apps_tmp"
[ "$BUILD" = "1" ] && T="$DATA_DIR/apps_tmp_build"
mkdir -p "$T" 2>/dev/null
ts; NOW=$NOW_TS; tz_into
hour_of() { HOUR=$(($1 - ($1 + TZO) % 3600)); }     # local hour, like the logger

LOCK="$DATA_DIR/apps.lock"
if [ "$BUILD" = "0" ]; then
  if [ -f "$LOCK" ]; then
    _lt=$(cat "$LOCK" 2>/dev/null); case "$_lt" in ''|*[!0-9]*) _lt=0 ;; esac
    [ $((NOW - _lt)) -lt 300 ] && exit 0
  fi
  echo "$NOW" > "$LOCK"
  trap 'rm -rf "$T" "$LOCK"' EXIT
else
  # build mode must not delete a concurrent collection's lock
  trap 'rm -rf "$T"' EXIT
fi

PREV="$DATA_DIR/apps_prev.tsv"; HLOG="$DATA_DIR/apps_h.log"; MAP="$DATA_DIR/apps_map.tsv"; USE="$DATA_DIR/apps_usage.tsv"
PSTATE="$DATA_DIR/apps_plug"; SSTATE="$DATA_DIR/apps_src"

# Source/state from the last real collection (build mode reads these; collection rewrites them)
SRC=bs; OKB=1
if [ -r "$SSTATE" ]; then
  read -r SRC < "$SSTATE" 2>/dev/null
  case "$SRC" in bs|chk|est) ;; *) SRC=bs ;; esac
fi
[ "$SRC" = "est" ] && { OKB=0; HLOG="$DATA_DIR/apps_e.log"; }

if [ "$BUILD" = "0" ]; then
  # ---- 1. battery snapshot ----------------------------------------------------------------------------------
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
        # Use the main "Uid <uid>: <mAh>" value. The old code preferred the
        # "Including smearing" sub-value, which is a different metric.
        if (key ~ /^[0-9]+$/ || key ~ /^u[0-9]+a[0-9]+$/) {
          if (val != "" && (val + 0) > 0 && (val + 0) < 100000) printf "%s\t%.3f\n", key, val
        }
      }
    }' "$T/bs.txt" > "$T/cur.tsv"

  SRC=bs
  if [ ! -s "$T/cur.tsv" ]; then   # fallback: checkin pwi lines  9,0,l,pwi,uid,<uid>,<mAh>
    dumpsys batterystats --checkin > "$T/chk.txt" 2>/dev/null
    # AOSP format: 9,<uid>,l,pwi,uid,<mAh>[,systemflag,screen_mah,proportional_mah]
  # The UID is field 2 and the power is field 6. Using $6 as the key produced
  # names like "0.0000150" (a mAh value) - keep this exact.
  awk -F, '$4 == "pwi" && $5 == "uid" && $2 ~ /^[0-9]+$/ && ($6 + 0) > 0 { printf "%s\t%.3f\n", $2, $6 }' "$T/chk.txt" > "$T/cur.tsv"
    # checkin also carries 9,0,i,uid,<uid>,<package> lines: use them as a UID->package map fallback
    awk -F, '$4 == "uid" && $5 ~ /^[0-9]+$/ && $6 ~ /^[A-Za-z0-9_.]+$/ { printf "%s\t%s\n", $5, $6 }' "$T/chk.txt" > "$T/uidmap.txt"
    [ -s "$T/cur.tsv" ] && SRC=chk
  fi
  OKB=1
  if [ ! -s "$T/cur.tsv" ]; then
    OKB=0; SRC=est; HLOG="$DATA_DIR/apps_e.log"
    { echo "# batterystats sample $(date)"; grep -n -i -m 6 "estimated power\|Uid u0a\|Uid 1000" "$T/bs.txt"; head -n 12 "$T/bs.txt"; echo "# checkin pwi sample"; grep -m 5 "pwi" "$T/chk.txt"; } > "$DATA_DIR/appdbg.txt" 2>/dev/null
  else
    rm -f "$DATA_DIR/appdbg.txt"

    # Purge stale rows written by v4.8.8, where the "key" was a mAh value like 0.0000150
    # instead of a UID. Without this, old garbage names persist in 24H/DAY/WEEK/MONTH.
    if [ -s "$HLOG" ]; then
      awk '$2 ~ /^[0-9]+$/ || $2 ~ /^u[0-9]+a[0-9]+$/ || $2 == "idle"' "$HLOG" > "$T/hclean.tmp" && mv -f "$T/hclean.tmp" "$HLOG"
    fi
    if [ -s "$PREV" ]; then
      awk -F'\t' '$1 ~ /^[0-9]+$/ || $1 ~ /^u[0-9]+a[0-9]+$/' "$PREV" > "$T/pclean.tmp" && mv -f "$T/pclean.tmp" "$PREV"
    fi

    # ---- growth since the previous snapshot -----------------------------------------------------------------
    # Android restarts these counters only after a (nearly) full charge. A top-up to 80 % does not, so a plug
    # cycle alone proves nothing: the counters were restarted when their TOTAL went down. (v4.8.8-v5.1.0 added
    # the whole "since last charge" total again after every top-up, which inflated 24H / DAY / WEEK / MONTH.)
    hour_of "$NOW"
    : > "$T/new.log"
    if [ ! -s "$PREV" ]; then
      awk -F'\t' -v hr="$HOUR" '$2 + 0 >= 0.1 { printf "%d %s %.2f\n", hr, $1, $2 }' "$T/cur.tsv" > "$T/new.log"
    else
      awk -F'\t' -v hr="$HOUR" 'NR == FNR { p[$1] = $2 + 0; sp += $2; next } { c[$1] = $2 + 0; sc += $2 }
        END { fresh = (sc < sp * 0.98) ? 1 : 0
          for (k in c) { d = (fresh || !(k in p) || c[k] < p[k]) ? c[k] : c[k] - p[k]; if (d >= 0.1) printf "%d %s %.2f\n", hr, k, d } }' "$PREV" "$T/cur.tsv" > "$T/new.log"
    fi
    # hour detail is only shown for the last day: older hours are merged into one row per app and day
    cat "$HLOG" "$T/new.log" 2>/dev/null | awk -v c=$((NOW - 3024000)) -v old=$((HOUR - 172800)) -v tzo="$TZO" '
      $1 >= c { h = $1; if (h < old) h -= (h + tzo) % 86400; k = h " " $2; s[k] += $3 } END { for (k in s) if (s[k] >= 0.1) printf "%s %.2f\n", k, s[k] }' > "$T/h.log" && mv -f "$T/h.log" "$HLOG"
    cp -f "$T/cur.tsv" "$PREV"
    rm -f "$PSTATE"
  fi
  printf '%s\n' "$SRC" > "$SSTATE"

  # ---- 2. uid -> package map (hourly) -------------------------------------------------------------------------
  _mt=0; [ -r "$DATA_DIR/apps_map.ts" ] && read -r _mt < "$DATA_DIR/apps_map.ts" 2>/dev/null
  case "$_mt" in ''|*[!0-9]*) _mt=0 ;; esac
  if [ ! -s "$MAP" ] || [ $((NOW - _mt)) -ge 3600 ]; then
    { cmd package list packages -U 2>/dev/null; pm list packages -U 2>/dev/null; } | sed -n 's/.*package:\([^ ]*\)[ ]*uid:\([0-9][0-9]*\).*/\2 \1/p' | sort -u > "$T/all.txt"
    { cmd package list packages -s 2>/dev/null; pm list packages -s 2>/dev/null; } | sed -n 's/.*package:\([^ ]*\).*/\1/p' | sort -u > "$T/sys.txt"
    if [ -s "$T/all.txt" ]; then
      awk 'NR==FNR { s[$1] = 1; next } { print $1, $2, (($2 in s) ? 1 : 0) }' "$T/sys.txt" "$T/all.txt" > "$T/map.tsv" && mv -f "$T/map.tsv" "$MAP"
      echo "$NOW" > "$DATA_DIR/apps_map.ts"
    elif [ -s "$T/uidmap.txt" ]; then
      # cmd/pm restricted: checkin's uid section still gives real package names
      awk -F'\t' '{ print $1, $2, 0 }' "$T/uidmap.txt" > "$T/map.tsv" && mv -f "$T/map.tsv" "$MAP"
      echo "$NOW" > "$DATA_DIR/apps_map.ts"
    fi
  fi

  # ---- 3. screen time from the system usage statistics --------------------------------------------------------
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
    /In-memory (daily|weekly|monthly|yearly) stats/ || /^[ \t]*(Daily|Weekly|Monthly) stats/ { flush(); l = tolower($0); if (l ~ /daily/) sec_ = "day"; else if (l ~ /weekly/) sec_ = "week"; else if (l ~ /monthly/) sec_ = "month"; else sec_ = ""; next }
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
        hour_of "$NOW"; HR=$HOUR
        awk -F'\t' -v hr="$HR" -v on="$_onp" -v off="$_offp" 'NR == FNR { p[$1] = $2; next }
          { d = (($1 in p) && $2 >= p[$1]) ? $2 - p[$1] : $2; if (d >= 1) { dd[$1] = d; S += d } }
          END { if (S > 0 && on > 0) { for (k in dd) printf "%d %s %.3f\n", hr, k, on * dd[k] / S; if (off > 0) printf "%d idle %.3f\n", hr, off }
                else if (on + off > 0) printf "%d idle %.3f\n", hr, on + off }' "$EPREV" "$T/ucur.tsv" > "$T/new.log"
        cat "$HLOG" "$T/new.log" 2>/dev/null | awk -v c=$((NOW - 3024000)) '$1 >= c { k = $1 " " $2; s[k] += $3 } END { for (k in s) printf "%s %.3f\n", k, s[k] }' > "$T/h.log" && mv -f "$T/h.log" "$HLOG"
        cp -f "$T/ucur.tsv" "$EPREV"; echo "$NOW" > "$ETS"
      fi
    fi
  fi
fi

# ---- 4. aggregate -> apps.json (always, including build mode) -------------------------------------------------
SEC_MID=$(date +%H" "%M" "%S | awk '{ printf "%d", $1*3600 + $2*60 + $3 }')
CHGH=0; [ -r "$DATA_DIR/drain_state.env" ] && CHGH=$(sed -n 's/^DS_START_TS=//p' "$DATA_DIR/drain_state.env" 2>/dev/null | head -n 1)
case "$CHGH" in ''|*[!0-9]*) CHGH=0 ;; esac
hour_of "$CHGH"; CHGH=$HOUR
FIRST=0; [ -s "$HLOG" ] && FIRST=$(awk 'NR==1 || $1 < m { m = $1 } END { print m + 0 }' "$HLOG")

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

case "$JSON" in
  \{*\})
    printf '%s\n' "$JSON" > "$DATA_DIR/apps.json.$$.tmp" 2>/dev/null && mv -f "$DATA_DIR/apps.json.$$.tmp" "$DATA_DIR/apps.json" 2>/dev/null
    if [ -d "$WEB_DIR" ]; then
      printf '%s\n' "$JSON" > "$WEB_DIR/apps.json.$$.tmp" 2>/dev/null && mv -f "$WEB_DIR/apps.json.$$.tmp" "$WEB_DIR/apps.json" 2>/dev/null
    fi
    ;;
esac
exit 0
