#!/system/bin/sh
# migrate_v520.sh - one-time repair of the v5.0 / v5.1 logs.
# v5.1.0 emptied samples.jsonl about once an hour, so every session showed "--". The same samples
# were also kept in drain.log, so the last ~2 days are rebuilt here from the real data; older
# sessions come from drain_hist.jsonl, and as a last resort from the hour totals.
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
LIB_OK=0; . "$SELF_DIR/lib_common.sh"
[ "$LIB_OK" = "1" ] || exit 1
MARK="$DATA_DIR/v520_migrated"
[ -f "$MARK" ] && exit 0
acquire_lock migrate 60 || exit 0
[ -f "$MARK" ] && { release_lock migrate; exit 0; }
ts; tz_into; fcc_into

T="$DATA_DIR/mig_tmp"; rm -rf "$T"; mkdir -p "$T" "$DATA_DIR/backup_v510"
for f in charge_sessions.jsonl drain_hist.jsonl hours.log drain_state.env cs_state.env; do
  [ -s "$DATA_DIR/$f" ] && cp -f "$DATA_DIR/$f" "$DATA_DIR/backup_v510/$f" 2>/dev/null
done
for f in charge_sessions.jsonl drain_hist.jsonl hours.log drain.log; do
  if [ -r "$DATA_DIR/$f" ]; then cp -f "$DATA_DIR/$f" "$T/$f"; else : > "$T/$f"; fi
done

awk -v now="$NOW_TS" -v tzo="$TZO" -v fcc="$FCC_MAH" -v T="$T" '
  function jnum(s, k,   p, r) {
    p = index(s, "\"" k "\":"); if (!p) return 0
    r = substr(s, p + length(k) + 3); sub(/[,}].*/, "", r); gsub(/"/, "", r); return r + 0
  }
  function hour(t) { return t - (t + tzo) % 3600 }
  function add(st, sc, u, uc, ns_) { n++; S[n] = st; SC[n] = sc; U[n] = u; UC[n] = uc; NS[n] = ns_; H[n] = 0; return n }
  function swap(a, i, j,   x) { x = a[i]; a[i] = a[j]; a[j] = x }
  FILENAME ~ /charge_sessions/ {
    st = jnum($0, "start"); u = jnum($0, "unplug")
    if (st < 1500000000 || st > now + 60 || jnum($0, "legacy")) next      # legacy lines are copies of drain_hist
    add(st, jnum($0, "start_cap"), u, jnum($0, "unplug_cap"), 0); next
  }
  FILENAME ~ /drain_hist/ {
    st = jnum($0, "start"); if (st < 1500000000 || st > now) next
    nh++; HS[nh] = st; HE[nh] = jnum($0, "end"); HF[nh] = jnum($0, "from"); HT[nh] = jnum($0, "to")
    HON[nh] = jnum($0, "on_s"); HOF[nh] = jnum($0, "off_s"); HOP[nh] = jnum($0, "on_p"); HFP[nh] = jnum($0, "off_p"); HMA[nh] = jnum($0, "ma"); next
  }
  FILENAME ~ /hours/ { if ($1 + 0 > 1500000000 && $1 <= now) { h = $1 + 0; hk[h] = 1; hon[h] = $2 + 0; hof[h] = $3 + 0; hcp[h] = $4 + 0; hch[h] = $5 + 0; hdr[h] = $6 + 0 } next }
  FILENAME ~ /drain\.log/ {
    if (NF < 6 || $1 !~ /^[0-9]+$/ || $1 < 1500000000 || $1 > now + 5) next
    if (np && $1 + 0 <= t[np]) next
    np++; t[np] = $1 + 0; c[np] = $2 + 0; a = $3 + 0; if (a < 0) a = -a; m[np] = a; if (a > 25000) ua = 1
    ti[np] = $4 + 0; s[np] = $5 + 0; g[np] = $6 + 0
  }
  END {
    for (i = 1; i <= np; i++) { if (ua) m[i] = m[i] / 1000; if (m[i] > 12000) m[i] = 0 }
    # SuperVOOC handshakes: an "unplug" shorter than a minute was not one
    for (i = 2; i <= np; i++) if (!g[i] && g[i-1]) {
      for (j = i; j <= np && !g[j]; j++) ;
      if (j <= np && t[j] - t[i] <= 60) for (k = i; k < j; k++) g[k] = 1
    }
    # charges that are visible in the log but not in the session file
    n0 = n
    for (i = 1; i <= np; i++) if (g[i] && (i == 1 || !g[i-1])) {
      for (j = i; j <= np && g[j]; j++) ;
      uu = (j <= np) ? t[j] : 0; dup = 0
      for (k = 1; k <= n0; k++) if ((t[i] >= S[k] - 180 && t[i] <= S[k] + 180) || (t[i] >= S[k] && t[i] <= (U[k] ? U[k] : now))) dup = 1
      if (!dup) add(t[i], c[i], uu, uu ? c[j] : 0, i == 1 ? 1 : 0)
    }
    # finished discharges that only the old history file knows
    n0 = n
    for (h = 1; h <= nh; h++) {
      hit = 0
      for (k = 1; k <= n0; k++) if (U[k] && HS[h] >= U[k] - 180 && HS[h] <= U[k] + 180) { H[k] = h; hit = 1 }
      if (hit) continue
      for (k = 1; k <= n0; k++) if (U[k] && HS[h] > U[k] && HS[h] < U[k] + 60) hit = 1
      if (!hit) { k = add(HS[h], HF[h], HS[h], HF[h], 1); H[k] = h }
    }
    if (np && !g[1]) { hit = 0; for (k = 1; k <= n; k++) if (S[k] <= t[1] + 180) hit = 1; if (!hit) add(t[1], c[1], t[1], c[1], 1) }
    for (i = 2; i <= n; i++) for (j = i; j > 1 && S[j-1] > S[j]; j--) { swap(S, j, j-1); swap(SC, j, j-1); swap(U, j, j-1); swap(UC, j, j-1); swap(NS, j, j-1); swap(H, j, j-1) }

    out = T "/new_sessions"; printf "" > out
    for (k = 1; k <= n; k++) {
      nx = (k < n) ? S[k+1] : 0
      if (!U[k]) {                                    # never saw its unplug: look it up
        for (i = 1; i <= np; i++) if (t[i] > S[k] && !g[i] && (!nx || t[i] < nx)) { U[k] = t[i]; UC[k] = c[i]; break }
        if (!U[k] && nx) continue
      }
      id = S[k]; if (id <= lastid) id = lastid + 1; lastid = id
      head = sprintf("{\"id\":%d,\"start\":%d,\"start_cap\":%d,\"unplug\":%d,\"unplug_cap\":%d", id, S[k], SC[k], U[k], UC[k])
      if (!U[k]) { print head ",\"status\":\"charging\",\"ns\":" NS[k] "}" > out; st_id = id; st_k = k; st_s = "charging"; continue }
      e = nx ? nx : now
      on = off = onp = ofp = mas = mat = tsu = tn = 0; ec = UC[k]; src = ""; first = 0
      for (i = 1; i <= np; i++) {
        if (t[i] < U[k]) continue
        if (t[i] > e) break
        if (!first) first = t[i]
        if (i > 1 && t[i-1] >= U[k] - 120) {
          b = (t[i-1] > U[k]) ? t[i-1] : U[k]; dt = t[i] - b
          if (dt > 0 && dt <= 21600) {
            if (s[i-1] && dt > 180) { on += 60; off += dt - 60 }      # screen went off, then the phone slept
            else if (s[i-1]) on += dt; else off += dt
            dp = c[i-1] - c[i]; if (dp > 0 && !g[i-1]) { if (s[i-1]) onp += dp; else ofp += dp }
            if (dt <= 120 && !g[i-1] && !g[i] && m[i-1] > 0 && m[i] > 0) { mas += (m[i-1] + m[i]) / 2 * dt; mat += dt }
            else if (dt > 120 && !g[i-1] && !g[i] && fcc + 0 > 0) { mas += (dp > 0 ? dp : 0) * fcc * 36; mat += dt }      # asleep: the charge it really used
          }
        }
        if (!g[i] && ti[i]) { tsu += ti[i]; tn++ }
        ec = c[i]
      }
      if (first && first <= U[k] + 180) src = "log"
      else if (H[k]) {
        h = H[k]; on = HON[h]; off = HOF[h]; onp = HOP[h]; ofp = HFP[h]; ec = HT[h]; tn = 0; mas = HMA[h] * 60; mat = HMA[h] > 0 ? 60 : 0; src = "hist"
        if (HE[h] > U[k] && (!nx || HE[h] < nx)) e = HE[h]
      } else {
        on = off = onp = ofp = mas = mat = tn = 0
        for (h in hk) { x = h + 0; lo = (x > U[k]) ? x : U[k]; hi = (x + 3600 < e) ? x + 3600 : e
          if (hi > lo) { f = (hi - lo) / 3600; on += hon[h] * f; off += hof[h] * f } }
        if (on + off > 0) src = "hour"; else src = "none"
        if (nx) ec = SC[k+1]
      }
      if (nx) printf "%s,\"status\":\"completed\",\"ns\":%d,\"end\":%d,\"end_cap\":%d,\"on_s\":%d,\"off_s\":%d,\"on_p\":%d,\"off_p\":%d,\"ma\":%d,\"mat\":%d,\"t10\":%d,\"src\":\"%s\"}\n", \
          head, NS[k], e, ec, on, off, onp, ofp, mat ? mas / mat : -1, mat, tn ? tsu / tn : -999, src > out
      else {
        printf "%s,\"status\":\"discharging\",\"ns\":%d}\n", head, NS[k] > out
        st_id = id; st_k = k; st_s = "discharging"
        DS = sprintf("DS_ACTIVE=1\nDS_START_TS=%d\nDS_START_CAP=%d\nDS_ON_S=%d\nDS_OFF_S=%d\nDS_ON_P=%d\nDS_OFF_P=%d\nDS_MAS=%d\nDS_MAT=%d\nDS_TS=%d\nDS_TN=%d\n", U[k], UC[k], on, off, onp, ofp, mas, mat, tsu, tn)
      }
    }
    close(out)

    # hour totals: keep what was counted, add average current / temperature from the log
    for (i = 2; i <= np; i++) {
      h = hour(t[i-1]); dt = t[i] - t[i-1]; hh[h] = 1; hh[hour(t[i])] = 1; lc[hour(t[i])] = c[i]; if (g[i]) lg[hour(t[i])] = 1
      if (!g[i]) { ht[hour(t[i])] += ti[i]; htn[hour(t[i])]++ }
      if (dt <= 120 && !g[i-1] && !g[i] && m[i-1] > 0 && m[i] > 0) { hm[h] += (m[i-1] + m[i]) / 2 * dt; hmt[h] += dt }
      else if (dt > 120 && dt <= 21600 && !g[i-1] && !g[i] && fcc + 0 > 0) { hm[h] += (c[i-1] > c[i] ? c[i-1] - c[i] : 0) * fcc * 36; hmt[h] += dt }
      if (dt <= 120) { if (s[i-1]) lon[h] += dt; else lof[h] += dt; if (!g[i] && c[i-1] > c[i]) ldr[h] += c[i-1] - c[i] }
    }
    for (h in hh) if (!(h in hk)) { hk[h] = 1; hon[h] = lon[h] + 0; hof[h] = lof[h] + 0; hcp[h] = lc[h] + 0; hch[h] = lg[h] + 0; hdr[h] = ldr[h] + 0 }
    out = T "/new_hours"; printf "" > out; cur = hour(now); hr = "HR_H=0\n"
    for (h in hk) {
      if (h + 0 == cur) hr = sprintf("HR_H=%d\nHR_ON=%d\nHR_OFF=%d\nHR_CAP=%d\nHR_CHG=%d\nHR_DROP=%d\nHR_MAS=%d\nHR_MAT=%d\nHR_TS=%d\nHR_TN=%d\n", h, hon[h], hof[h], hcp[h], hch[h], hdr[h], hm[h], hmt[h], ht[h], htn[h])
      else printf "%d %d %d %d %d %d %d %d %d %d\n", h, hon[h], hof[h], hcp[h], hch[h], hdr[h], hm[h], hmt[h], ht[h], htn[h] > out
    }
    close(out)
    out = T "/new_state"
    if (st_id) {
      printf "CS_ID=%d\nCS_START=%d\nCS_START_CAP=%d\nCS_UNPLUG=%d\nCS_UNPLUG_CAP=%d\nCS_STATE=%s\nCS_PEAK_CAP=%d\nCS_NS=%d\n%s", \
        st_id, S[st_k], SC[st_k], U[st_k], UC[st_k], st_s, (UC[st_k] > SC[st_k]) ? UC[st_k] : SC[st_k], NS[st_k], DS > out
    }
    printf "%sLP_TS=%d\nLP_UP=0\nLP_SCR=%d\nLP_CAP=%d\nLP_PL=%d\n", hr, np ? t[np] : 0, np ? s[np] : 0, np ? c[np] : 0, np ? g[np] : 0 > out
    close(out)
    print "OK" > (T "/ok")
  }' "$T/charge_sessions.jsonl" "$T/drain_hist.jsonl" "$T/hours.log" "$T/drain.log" 2> "$DATA_DIR/migrate.err"

if [ -s "$T/ok" ]; then
  tail -n 200 "$T/new_sessions" > "$T/s" && mv -f "$T/s" "$DATA_DIR/charge_sessions.jsonl"
  sort -n "$T/new_hours" > "$T/h" && mv -f "$T/h" "$DATA_DIR/hours.log"
  mv -f "$T/new_state" "$DATA_DIR/drain_state.env"
  rm -f "$DATA_DIR/migrate.err" "$DATA_DIR/samples.jsonl" "$DATA_DIR/cs_state.env" "$DATA_DIR/drain_hist.jsonl" "$DATA_DIR/last_charge.env" \
        "$DATA_DIR/v510_migrated" "$DATA_DIR/unit_cache.env" "$DATA_DIR"/chglimit.* "$DATA_DIR/drain.json"
else
  rm -f "$DATA_DIR/drain_state.env"      # start clean; the originals stay in backup_v510
fi
echo "$NOW_TS" > "$MARK"                 # never a second run: the new files must not be rebuilt from old rules
rm -rf "$T"
release_lock migrate
exit 0
