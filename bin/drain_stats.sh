#!/system/bin/sh
# drain_stats.sh (v5.2.0) - prints the DRAIN tab data as one JSON line.
#   sh drain_stats.sh        print only (the WebUI calls this while the tab is open)
#   sh drain_stats.sh save   also store it for the first paint of the next WebUI start
# It only formats totals that the logger has already added up, so a call costs a few ms.
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
LIB_OK=0; . "$SELF_DIR/lib_common.sh"
[ "$LIB_OK" = "1" ] || { echo "DRAIN_ERROR: lib_common.sh is damaged" >&2; exit 1; }
load_config

CS_ID=0; CS_UNPLUG=0; CS_STATE=""; DS_ACTIVE=0; DS_ON_S=0; DS_OFF_S=0; DS_ON_P=0; DS_OFF_P=0; DS_MAS=0; DS_MAT=0; DS_TS=0; DS_TN=0
HR_H=0; HR_ON=0; HR_OFF=0; HR_CAP=0; HR_CHG=0; HR_DROP=0; HR_MAS=0; HR_MAT=0; HR_TS=0; HR_TN=0; LP_TS=0; LP_SCR=0; LP_CAP=0; LP_PL=0
[ -r "$DATA_DIR/drain_state.env" ] && . "$DATA_DIR/drain_state.env" 2>/dev/null
CSESS="$DATA_DIR/charge_sessions.jsonl"; HOURS="$DATA_DIR/hours.log"
[ -f "$CSESS" ] || : > "$CSESS"
[ -f "$HOURS" ] || : > "$HOURS"

read_nonneg_into CAP _x "$BAT/capacity" "$OPLUS/capacity" "$OPLUS/soc" "$OPLUS/ui_soc"; int_into CAP "$CAP"
[ -z "$_x" ] && CAP=$LP_CAP
set -- "$1" $(date '+%s %H %M %S')
NOW=$2

# the logger saves its totals once a minute: add the seconds since then
EXT=$((NOW - LP_TS)); if [ "$EXT" -lt 0 ] || [ "$EXT" -gt 90 ] || [ "$DRAINLOG" = "0" ]; then EXT=0; fi

OUT=$(awk -v now="$NOW" -v hh="$3" -v mm="$4" -v ss="$5" -v ext="$EXT" -v scr="$LP_SCR" -v cap="$CAP" -v pl="$LP_PL" -v lp="$LP_TS" -v log_="$DRAINLOG" \
  -v cid="$CS_ID" -v act="$DS_ACTIVE" -v don="$DS_ON_S" -v dof="$DS_OFF_S" -v dmas="$DS_MAS" -v dmat="$DS_MAT" -v dts="$DS_TS" -v dtn="$DS_TN" \
  -v hrh="$HR_H" -v hrv="$HR_ON $HR_OFF $HR_CAP $HR_CHG $HR_DROP $HR_MAS $HR_MAT $HR_TS $HR_TN" -v hf="$HOURS" '
  function jnum(s, k,   p, r) {
    p = index(s, "\"" k "\":"); if (!p) return 0
    r = substr(s, p + length(k) + 3); sub(/[,}].*/, "", r); gsub(/"/, "", r); return r + 0
  }
  function jstr(s, k,   p, r) { p = index(s, "\"" k "\":\""); if (!p) return ""; r = substr(s, p + length(k) + 4); sub(/".*/, "", r); return r }
  function hour(h, a,   x) {                      # one hour of totals -> today slot / day slot
    x = int((h - mid) / 3600 + 1000) - 1000
    if (x >= 0 && x < 24) { has[x] = 1; on[x] += a[2]; of[x] += a[3]; if (a[4] + 0 > 0) p[x] = a[4] + 0; if (a[5] + 0) c[x] = 1; d[x] += a[6]; mas[x] += a[7]; mat[x] += a[8] }
    x = int((h - mid) / 86400 + 1000) - 1000; if (h < mid) x = -int((mid - h + 86399) / 86400)
    if (x > 0 || x < -6) return
    dh[x] = 1; don_[x] += a[2]; dof_[x] += a[3]; dd[x] += a[6]; dmas_[x] += a[7]; dmat_[x] += a[8]; dts_[x] += a[9]; dtn_[x] += a[10]
  }
  BEGIN { mid = now - (hh * 3600 + mm * 60 + ss) }
  FILENAME == hf { if ($1 + 0 < 1500000000 || $1 + 0 == hrh + 0 || $1 > now) next; for (i = 1; i <= 10; i++) A[i] = $i + 0; hour($1 + 0, A); next }
  /^\{.*\}$/ {
    st = jnum($0, "start"); if (st < 1500000000 || st > now + 60) next
    n++; id[n] = jnum($0, "id"); S[n] = st; L[n] = $0
  }
  END {
    if (hrh + 0 > 0) {
      split("0 " hrv, A, " ")
      if (now < hrh + 3600) { if (scr + 0) A[2] += ext; else A[3] += ext }
      hour(hrh + 0, A)
    }
    lcT = 0; lcC = 0; out = ""; cur = 0
    for (k = 1; k <= n; k++) {
      s = L[k]; u = jnum(s, "unplug"); uc = jnum(s, "unplug_cap"); sc = jnum(s, "start_cap"); st = jstr(s, "status"); e = jnum(s, "end"); ec = jnum(s, "end_cap")
      o = jnum(s, "on_s"); f = jnum(s, "off_s"); ma = jnum(s, "ma"); t10 = jnum(s, "t10"); src = jstr(s, "src"); nx = (k < n) ? S[k+1] : 0
      if (u && !jnum(s, "ns")) { lcT = u; lcC = uc } else if (u && !lcT) { lcT = u; lcC = uc }
      if (st == "charging" && k == n) { cur = id[k]; lcT = now; lcC = cap; e = now; ec = cap; sec = now - S[k]; o = f = 0; ma = -1; t10 = -999; src = "live" }
      else if (st == "discharging" && k == n) {
        cur = id[k]; e = 0; ec = cap; sec = now - u; src = "live"; ma = -1; t10 = -999; o = f = 0
        if (id[k] == cid && act + 0) {
          o = don + (scr + 0 ? ext : 0); f = dof + (scr + 0 ? 0 : ext)
          if (dmat + 0 > 0) ma = dmas / dmat
          if (dtn + 0 > 0) t10 = dts / dtn
        }
      } else {
        if (!u) continue
        if (!e) e = nx ? nx : u
        if (e <= u) continue                                   # no time passed: a leftover of two loggers on one file
        sec = e - u; st = "completed"
      }
      if (sec < 0) sec = 0
      if (n - k >= 60 || (e && e < mid - 6 * 86400)) continue
      gap = (st == "charging" || src == "none") ? 0 : sec - o - f; if (gap < 0) gap = 0
      out = out sprintf("%s{\"id\":%d,\"start\":%d,\"start_cap\":%d,\"ns\":%d,\"unplug\":%d,\"unplug_cap\":%d,\"end\":%d,\"end_cap\":%d,\"st\":\"%s\",\"sec\":%d,\"on\":%d,\"off\":%d,\"used\":%d,\"ma\":%d,\"t\":%.1f,\"gap\":%d,\"src\":\"%s\"}", \
        (out == "" ? "" : ","), id[k], S[k], sc, jnum(s, "ns"), u, uc, e, ec, st, sec, o, f, (u && uc > ec) ? uc - ec : 0, ma, (t10 > -300) ? t10 / 10 : -99, gap, src)
    }
    b = ""
    for (x = 0; x < 24; x++) {                    # an hour belongs to the latest session that fills a good part of it
      h = mid + x * 3600; he = h + 3600; if (he > now) he = now; best = 0; own = 0
      for (k = 1; k <= n; k++) {
        lo = (S[k] > h) ? S[k] : h; hi = (k < n && S[k+1] < he) ? S[k+1] : he; ov = hi - lo
        if (ov > 0 && (ov >= best || ov >= (he - h) * 0.4)) { best = ov; own = id[k] }
      }
      if (on[x] + of[x] > 3600) { q = 3600 / (on[x] + of[x]); on[x] *= q; of[x] *= q }
      b = b sprintf("%s{\"h\":%d,\"has\":%d,\"p\":%d,\"c\":%d,\"on\":%d,\"off\":%d,\"d\":%d,\"ma\":%d,\"sid\":%d}", (x ? "," : ""), h, has[x] + 0, (x in p) ? p[x] : -1, c[x] + 0, on[x] + 0, of[x] + 0, d[x] + 0, mat[x] ? mas[x] / mat[x] : -1, own)
    }
    w = ""
    for (x = -6; x <= 0; x++) {
      w = w sprintf("%s{\"d\":%d,\"has\":%d,\"on\":%d,\"off\":%d,\"u\":%d,\"ma\":%d,\"t\":%.1f}", (x > -6 ? "," : ""), mid + x * 86400, dh[x] + 0, don_[x] + 0, dof_[x] + 0, dd[x] + 0, dmat_[x] ? dmas_[x] / dmat_[x] : -1, dtn_[x] ? dts_[x] / dtn_[x] / 10 : -99)
      wo += don_[x]; wf += dof_[x]; wd += dd[x]; wm += dmas_[x]; wt += dmat_[x]; wq += dts_[x]; wn += dtn_[x]
    }
    printf "{\"v\":2,\"ts\":%d,\"log\":%d,\"last\":%d,\"cap\":%d,\"pl\":%d,\"cur\":%d,\"lc\":[%d,%d],", now, log_ + 0, lp, cap, pl, cur, lcT, lcC
    printf "\"day\":{\"on\":%d,\"off\":%d,\"u\":%d,\"ma\":%d,\"t\":%.1f},", don_[0], dof_[0], dd[0], dmat_[0] ? dmas_[0] / dmat_[0] : -1, dtn_[0] ? dts_[0] / dtn_[0] / 10 : -99
    printf "\"wk\":{\"on\":%d,\"off\":%d,\"u\":%d,\"ma\":%d,\"t\":%.1f},", wo, wf, wd, wt ? wm / wt : -1, wn ? wq / wn / 10 : -99
    printf "\"cs\":[%s],\"bars\":[%s],\"dbars\":[%s]}\n", out, b, w
  }' "$HOURS" "$CSESS")

case "$OUT" in "{"*"]}") ;; *) echo "DRAIN_ERROR: no output" >&2; exit 1 ;; esac
if [ "$1" = "save" ]; then
  echo "$OUT" > "$DATA_DIR/drain.json.$$.tmp" && mv -f "$DATA_DIR/drain.json.$$.tmp" "$DATA_DIR/drain.json"
  [ -d "$WEB_DIR" ] && cp -f "$DATA_DIR/drain.json" "$WEB_DIR/drain.json.$$.tmp" 2>/dev/null && mv -f "$WEB_DIR/drain.json.$$.tmp" "$WEB_DIR/drain.json"
fi
echo "$OUT"
