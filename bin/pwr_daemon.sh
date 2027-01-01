#!/system/bin/sh
# pwr_daemon.sh (v5.2.0) - the one background logger.
#
#   charging      every 3 s   Wh / mAh integration for REAL WH
#   screen on     every 5 s   screen time, average current, sessions
#   screen off    every 10 s  (plain sleep: it never wakes a suspended phone)
#
# Nothing heavy runs in here. Every figure of the DRAIN tab is ADDED UP while it happens
# (session totals, hour totals), so it can no longer disappear with a raw sample log.
# Files in DATA_DIR:
#   drain_state.env         live totals of the open session and the open hour
#   charge_sessions.jsonl   one line per charge -> discharge cycle, totals frozen when it ends
#   hours.log               one line per hour (32 days): h on off cap chg drop mAs mAt tSum tN
#   drain.log               raw samples (about 2 days): ts cap current temp screen plugged
trap '' HUP
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
LIB_OK=0; . "$SELF_DIR/lib_common.sh"
[ "$LIB_OK" = "1" ] || exit 1

SESS_FILE="$DATA_DIR/session_state.env"
HIST_FILE="$DATA_DIR/history.jsonl"
DRAIN_FILE="$DATA_DIR/drain.log"
STATE_FILE="$DATA_DIR/drain_state.env"
HOURS_FILE="$DATA_DIR/hours.log"
CSESS_FILE="$DATA_DIR/charge_sessions.jsonl"
HIST_MAX=60
CS_MAX=200
PROC="${PROC_ROOT:-/proc}"

# ---- one collector only ------------------------------------------------------------------
DAEMON_LOCK="$DATA_DIR/.daemon.lock"
if ! mkdir "$DAEMON_LOCK" 2>/dev/null; then
  _rd "$DAEMON_LOCK/pid"; _op=$_v
  if [ -n "$_op" ] && [ "$_op" != "$$" ] && kill -0 "$_op" 2>/dev/null \
     && grep -q pwr_daemon "/proc/$_op/cmdline" 2>/dev/null; then exit 0; fi
  if [ -z "$_op" ]; then      # another start is between mkdir and writing its pid
    sleep 2; _rd "$DAEMON_LOCK/pid" && kill -0 "$_v" 2>/dev/null && exit 0
  fi
  rm -rf "$DAEMON_LOCK" 2>/dev/null
  mkdir "$DAEMON_LOCK" 2>/dev/null || exit 0
fi
echo $$ > "$DAEMON_LOCK/pid"
echo $$ > "$DATA_DIR/daemon.pid"

# Started from the WebUI we would live in the manager app's process group and die with it.
if [ "$SYS_ROOT" = "/sys" ]; then
  echo -900 > "/proc/$$/oom_score_adj" 2>/dev/null
  for _cg in /sys/fs/cgroup /dev/cg2_bpf /acct; do
    [ -w "$_cg/cgroup.procs" ] && echo $$ > "$_cg/cgroup.procs" 2>/dev/null
  done
fi

[ -f "$SELF_DIR/migrate_v520.sh" ] && sh "$SELF_DIR/migrate_v520.sh" >/dev/null 2>&1

# ---- REAL WH charge integration state ------------------------------------------------------
WAS_CHARGING=0; UNPLUG_TS=0
SESS_WH=0; SESS_MAH=0; START_CAP=0; SESS_SEC=0; SESS_PEAK_W=0; SESS_PEAK_T=0
PREV_TS=0; PREV_PWR=0; PREV_A=0
SESS_EST_WH=0; SESS_HEALTH=0; SESS_SPAN=0
EDGE_N=0; EDGE_C0=0; EDGE_W0=0; EDGE_M0=0; EDGE_C1=0; EDGE_W1=0; EDGE_M1=0; LAST_SEEN_CAP=0
LAST_EST_WH=0; LAST_EST_MAH=0; LAST_SCENE_HEALTH=0
IS_CHARGING_NOW=0
IR_MOHM=0
[ -r "$SESS_FILE" ] && . "$SESS_FILE" 2>/dev/null
ts
if [ "$IS_CHARGING_NOW" = "1" ] && [ "${PREV_TS:-0}" -gt 0 ] && [ $((NOW_TS - PREV_TS)) -ge 0 ] && [ $((NOW_TS - PREV_TS)) -lt 180 ]; then
  WAS_CHARGING=1
fi
int_into IR_MOHM "$IR_MOHM"; IR10=$((IR_MOHM * 10)); IR_SAVED=$IR_MOHM; IR_PV=0; IR_PA=0

# ---- drain state -----------------------------------------------------------------------------
state_reset() {
  CS_ID=0; CS_START=0; CS_START_CAP=0; CS_UNPLUG=0; CS_UNPLUG_CAP=0; CS_STATE=""; CS_PEAK_CAP=0; CS_NS=0
  DS_ACTIVE=0; DS_START_TS=0; DS_START_CAP=0; DS_ON_S=0; DS_OFF_S=0; DS_ON_P=0; DS_OFF_P=0
  DS_MAS=0; DS_MAT=0; DS_TS=0; DS_TN=0
  HR_H=0; HR_ON=0; HR_OFF=0; HR_CAP=0; HR_CHG=0; HR_DROP=0; HR_MAS=0; HR_MAT=0; HR_TS=0; HR_TN=0
  LP_TS=0; LP_UP=0; LP_SCR=0; LP_CAP=0; LP_PL=0
}
state_reset
[ -r "$STATE_FILE" ] && . "$STATE_FILE" 2>/dev/null
SM_TS=0; SM_CAP=-1; SM_PL=-1; SM_SCR=-1; SM_N=0; PU_TS=0; PU_CAP=0; FIRST=1
tz_into
fcc_into

state_save() {
  echo "CS_ID=$CS_ID
CS_START=$CS_START
CS_START_CAP=$CS_START_CAP
CS_UNPLUG=$CS_UNPLUG
CS_UNPLUG_CAP=$CS_UNPLUG_CAP
CS_STATE=$CS_STATE
CS_PEAK_CAP=$CS_PEAK_CAP
CS_NS=$CS_NS
DS_ACTIVE=$DS_ACTIVE
DS_START_TS=$DS_START_TS
DS_START_CAP=$DS_START_CAP
DS_ON_S=$DS_ON_S
DS_OFF_S=$DS_OFF_S
DS_ON_P=$DS_ON_P
DS_OFF_P=$DS_OFF_P
DS_MAS=$DS_MAS
DS_MAT=$DS_MAT
DS_TS=$DS_TS
DS_TN=$DS_TN
HR_H=$HR_H
HR_ON=$HR_ON
HR_OFF=$HR_OFF
HR_CAP=$HR_CAP
HR_CHG=$HR_CHG
HR_DROP=$HR_DROP
HR_MAS=$HR_MAS
HR_MAT=$HR_MAT
HR_TS=$HR_TS
HR_TN=$HR_TN
LP_TS=$LP_TS
LP_UP=$LP_UP
LP_SCR=$LP_SCR
LP_CAP=$LP_CAP
LP_PL=$LP_PL
CUR_UA_PATH='$CUR_UA_PATH'" > "$STATE_FILE.$$.tmp" && mv -f "$STATE_FILE.$$.tmp" "$STATE_FILE"
}

# ---- screen: the backlight node is found once, then it is one plain read per loop --------------
SCR_NODE=""
for _p in "$SYS_ROOT"/class/backlight/*/brightness "$SYS_ROOT"/class/leds/lcd-backlight/brightness; do
  [ -r "$_p" ] && { SCR_NODE="$_p"; break; }
done
screen_now() {      # -> SCR
  if [ -n "$SCR_NODE" ]; then
    _rd "$SCR_NODE"; case "$_v" in ''|0|*[!0-9]*) SCR=0 ;; *) SCR=1 ;; esac
  elif dumpsys power 2>/dev/null | grep -q 'mWakefulness=Awake'; then SCR=1
  else SCR=0; fi
}

# ---- hour totals ---------------------------------------------------------------------------------
hour_flush() {
  [ "$HR_H" -gt 0 ] || return 0
  [ -f "$HOURS_FILE" ] || : > "$HOURS_FILE"
  { awk -v h="$HR_H" -v keep=$((HR_H - 2764800)) '$1 + 0 != h + 0 && $1 + 0 >= keep' "$HOURS_FILE"
    echo "$HR_H $HR_ON $HR_OFF $HR_CAP $HR_CHG $HR_DROP $HR_MAS $HR_MAT $HR_TS $HR_TN"
  } > "$HOURS_FILE.$$.tmp" && mv -f "$HOURS_FILE.$$.tmp" "$HOURS_FILE"
}
hour_open() {       # $1 = hour start
  hour_flush
  HR_H=$1; HR_ON=0; HR_OFF=0; HR_CHG=0; HR_DROP=0; HR_MAS=0; HR_MAT=0; HR_TS=0; HR_TN=0; HR_CAP=$LP_CAP
  tz_into      # once an hour: follows a time-zone change
}
hour_credit() {     # $1 = from  $2 = to  $3 = screen : split an interval over the hours it touches
  _t=$1
  while [ "$_t" -lt "$2" ]; do
    _h=$((_t - (_t + TZO) % 3600)); [ "$_h" -ne "$HR_H" ] && hour_open "$_h"
    _e=$((_h + 3600)); [ "$_e" -gt "$2" ] && _e=$2
    if [ "$3" = "1" ]; then HR_ON=$((HR_ON + _e - _t)); else HR_OFF=$((HR_OFF + _e - _t)); fi
    _t=$_e
  done
  _h=$(($2 - ($2 + TZO) % 3600)); [ "$_h" -ne "$HR_H" ] && hour_open "$_h"
}

# ---- sessions ---------------------------------------------------------------------------------------
cs_put() {          # $1 = JSON line of session $CS_ID : replace it, or append it
  [ -f "$CSESS_FILE" ] || : > "$CSESS_FILE"
  { awk -v p="{\"id\":$CS_ID," 'index($0, p) != 1 && /^\{.*\}$/' "$CSESS_FILE" | tail -n $((CS_MAX - 1)); echo "$1"
  } > "$CSESS_FILE.$$.tmp" && mv -f "$CSESS_FILE.$$.tmp" "$CSESS_FILE"
}
cs_open_line() {    # still charging, or discharging with its live totals in drain_state.env
  cs_put "{\"id\":$CS_ID,\"start\":$CS_START,\"start_cap\":$CS_START_CAP,\"unplug\":$CS_UNPLUG,\"unplug_cap\":$CS_UNPLUG_CAP,\"status\":\"$CS_STATE\",\"ns\":$CS_NS}"
}
ds_close() {        # $1 = end ts  $2 = end level : freeze the finished discharge into its session line
  [ "$DS_ACTIVE" = "1" ] || return 0
  DS_ACTIVE=0
  _avg=-1; [ "$DS_MAT" -gt 0 ] && _avg=$((DS_MAS / DS_MAT))
  _tmp10=-999; [ "$DS_TN" -gt 0 ] && _tmp10=$((DS_TS / DS_TN))
  cs_put "{\"id\":$CS_ID,\"start\":$CS_START,\"start_cap\":$CS_START_CAP,\"unplug\":$CS_UNPLUG,\"unplug_cap\":$CS_UNPLUG_CAP,\"status\":\"completed\",\"ns\":$CS_NS,\"end\":$1,\"end_cap\":$2,\"on_s\":$DS_ON_S,\"off_s\":$DS_OFF_S,\"on_p\":$DS_ON_P,\"off_p\":$DS_OFF_P,\"ma\":$_avg,\"mat\":$DS_MAT,\"t10\":$_tmp10,\"src\":\"live\"}"
}
ds_open() {         # $1 = ts  $2 = level
  fcc_into
  DS_ACTIVE=1; DS_START_TS=$1; DS_START_CAP=$2
  DS_ON_S=0; DS_OFF_S=0; DS_ON_P=0; DS_OFF_P=0; DS_MAS=0; DS_MAT=0; DS_TS=0; DS_TN=0
}

session_tick() {    # plug / unplug state machine -> SAVE=1 when something changed
  if [ "$PL" = "1" ]; then
    PU_TS=0
    if [ "$CS_STATE" != "charging" ]; then
      if [ "$CS_STATE" = "discharging" ] && [ "$CS_NS" = "0" ] && [ $((NOW_TS - CS_UNPLUG)) -le 60 ] && [ "$CAP" -ge $((CS_UNPLUG_CAP - 1)) ]; then
        DS_ACTIVE=0       # cable re-seated within a minute: still the same charge
      else
        ds_close "$NOW_TS" "$CAP"
        [ "$CS_ID" -ge "$NOW_TS" ] && CS_ID=$((CS_ID + 1)) || CS_ID=$NOW_TS
        CS_START=$NOW_TS; CS_START_CAP=$CAP; CS_NS=0
      fi
      CS_STATE="charging"; CS_UNPLUG=0; CS_UNPLUG_CAP=0; CS_PEAK_CAP=$CAP
      cs_open_line; SAVE=1; EVENT=1
    fi
  elif [ "$CS_STATE" = "charging" ]; then
    # SuperVOOC handshakes drop the "Charging" status for a second or two: only an unplug that
    # lasts 6 s counts, and it is dated at its first moment.
    if [ "$PU_TS" -eq 0 ]; then PU_TS=$NOW_TS; PU_CAP=$CAP
    elif [ $((NOW_TS - PU_TS)) -ge 6 ]; then
      CS_UNPLUG=$PU_TS; CS_UNPLUG_CAP=$PU_CAP; CS_STATE="discharging"
      ds_open "$PU_TS" "$PU_CAP"
      if [ "$SCR" = "1" ]; then DS_ON_S=$((NOW_TS - PU_TS)); else DS_OFF_S=$((NOW_TS - PU_TS)); fi
      PU_TS=0; cs_open_line; SAVE=1; EVENT=1
    fi
  elif [ "$CS_STATE" != "discharging" ] || [ "$DS_ACTIVE" != "1" ]; then
    # first start while already unplugged: show data now, not only after the next charge (ns = no charge start known)
    CS_ID=$NOW_TS; CS_START=$NOW_TS; CS_START_CAP=$CAP; CS_UNPLUG=$NOW_TS; CS_UNPLUG_CAP=$CAP; CS_NS=1
    CS_STATE="discharging"; ds_open "$NOW_TS" "$CAP"; cs_open_line; SAVE=1; EVENT=1
  fi
}

# Credit the time since the previous loop to the open hour and the open session.
time_tick() {
  _rd "$PROC/uptime"; UP=${_v%%.*}; int_into UP "$UP"
  if [ "$LP_TS" -le 0 ]; then LP_TS=$NOW_TS; LP_UP=$UP; LP_CAP=$CAP; LP_SCR=$SCR; fi
  if [ "$FIRST" = "1" ]; then
    # Logger (re)started. After a reboot or a long stop the time in between is unknown: leave it out.
    FIRST=0
    if [ "$UP" -lt "$LP_UP" ] || [ $((NOW_TS - LP_TS)) -gt 90 ] || [ "$NOW_TS" -lt "$LP_TS" ]; then LP_TS=$NOW_TS; fi
    DT=$((NOW_TS - LP_TS))
  else
    DT=$((UP - LP_UP))                       # uptime: immune to clock corrections
    [ "$UP" -eq 0 ] && DT=$((NOW_TS - LP_TS))
    [ "$DT" -lt 0 ] && DT=0
  fi
  _s=$LP_SCR; [ "$DT" -gt 40 ] && _s=0       # the loop runs every 3-10 s; a longer gap = phone was suspended
  hour_credit $((NOW_TS - DT)) "$NOW_TS" "$_s"
  _dp=0
  if [ "$PL" = "0" ] && [ "$LP_PL" = "0" ] && [ "$LP_CAP" -gt "$CAP" ] && [ "$LP_CAP" -gt 0 ]; then _dp=$((LP_CAP - CAP)); fi
  HR_DROP=$((HR_DROP + _dp)); HR_CAP=$CAP; [ "$PL" = "1" ] && HR_CHG=1
  if [ "$DS_ACTIVE" = "1" ] && [ "$LP_PL" = "0" ]; then
    if [ "$_s" = "1" ]; then DS_ON_S=$((DS_ON_S + DT)); DS_ON_P=$((DS_ON_P + _dp))
    else DS_OFF_S=$((DS_OFF_S + DT)); DS_OFF_P=$((DS_OFF_P + _dp)); fi
  fi
  # Average current, charging excluded. Awake: real readings weighted by time. Asleep there are no
  # readings, so that stretch counts with the charge it really used (its % drop x full capacity).
  if [ "$PL" = "0" ] && [ "$LP_PL" = "0" ] && [ "$DT" -gt 0 ]; then
    _q=-1
    if [ "$DT" -gt 40 ]; then [ "$FCC_MAH" -gt 0 ] && _q=$((_dp * FCC_MAH * 36))
    elif [ "$MA" -gt 0 ] && [ "$MA" -le 12000 ]; then _q=$((MA * DT)); fi
    if [ "$_q" -ge 0 ]; then
      HR_MAS=$((HR_MAS + _q)); HR_MAT=$((HR_MAT + DT))
      if [ "$DS_ACTIVE" = "1" ]; then
        DS_MAS=$((DS_MAS + _q)); DS_MAT=$((DS_MAT + DT))
        [ "$DS_MAS" -gt 1500000000 ] && { DS_MAS=$((DS_MAS / 2)); DS_MAT=$((DS_MAT / 2)); }   # 32-bit shells
      fi
    fi
  fi
  LP_TS=$NOW_TS; LP_UP=$UP; LP_CAP=$CAP; LP_SCR=$SCR; LP_PL=$PL
}

sample_tick() {     # one raw sample a minute, plus one at every % / plug / screen change
  _iv=60; [ "$DS_ACTIVE" = "1" ] && [ $((NOW_TS - DS_START_TS)) -lt 180 ] && _iv=15      # first figures soon after unplugging
  if [ $((NOW_TS - SM_TS)) -lt "$_iv" ] && [ $((NOW_TS - SM_TS)) -ge 0 ] && [ "$CAP" = "$SM_CAP" ] && [ "$PL" = "$SM_PL" ] && [ "$SCR" = "$SM_SCR" ] && [ "$SAVE" = "0" ]; then return 0; fi
  SM_TS=$NOW_TS; SM_CAP=$CAP; SM_PL=$PL; SM_SCR=$SCR
  read_signed_into _tp _tpath "$BAT/temp"; _k=1
  [ -z "$_tpath" ] && { read_signed_into _tp _tpath "$OPLUS/temp" "$OPLUS/batt_temp" "$BMS/temp"; _k=10; }
  int_into _ta "$_tp"                                  # -> tenths of a degree
  if [ "$_ta" -gt 1000 ]; then _ta=$((_ta / 100)); elif [ "$_k" = "10" ] && [ "$_ta" -lt 100 ]; then _ta=$((_ta * 10)); fi
  case "$_tp" in -*) _ta=$((0 - _ta)) ;; esac
  if [ "$_ta" -gt -300 ] && [ "$_ta" -lt 900 ] && [ -n "$_tpath" ]; then
    HR_TS=$((HR_TS + _ta)); HR_TN=$((HR_TN + 1))
    [ "$DS_ACTIVE" = "1" ] && { DS_TS=$((DS_TS + _ta)); DS_TN=$((DS_TN + 1)); }
  fi
  echo "$NOW_TS $CAP $MA $_ta $SCR $PL" >> "$DRAIN_FILE"
  state_save
  SM_N=$((SM_N + 1))
  if [ "$SM_N" -ge 240 ]; then
    SM_N=0; tail -n 3600 "$DRAIN_FILE" > "$DRAIN_FILE.$$.tmp" && mv -f "$DRAIN_FILE.$$.tmp" "$DRAIN_FILE"
  fi
}

drain_reset() {     # CLEAR button on the DRAIN tab
  rm -f "$DATA_DIR/drain.reset" "$DRAIN_FILE" "$STATE_FILE" "$HOURS_FILE" "$CSESS_FILE" "$DATA_DIR/drain.json" "$WEB_DIR/drain.json" 2>/dev/null
  _keep=$CUR_UA_PATH; state_reset; CUR_UA_PATH=$_keep
  SM_TS=0; PU_TS=0
}

# ---- per-app collector: heavy (dumpsys), so rare, niced, and only when the phone has room ----------
APPS_LAST=0
apps_tick() {
  [ "$DRAINLOG" = "0" ] || [ "$APPSTATS" = "0" ] && return 0
  _need=1800; [ "$SCR" = "0" ] && _need=3600
  [ ! -s "$DATA_DIR/apps_h.log" ] && [ ! -s "$DATA_DIR/apps_e.log" ] && _need=300
  [ $((NOW_TS - APPS_LAST)) -ge "$_need" ] || [ "$NOW_TS" -lt "$APPS_LAST" ] || return 0
  [ "${UP:-0}" -ge 60 ] || return 0
  _rd "$PROC/loadavg"; int_into _l1 "${_v%% *}"; [ "$_l1" -le 12 ] || return 0
  APPS_LAST=$NOW_TS
  [ -f "$SELF_DIR/apps_stats.sh" ] || return 0
  if command -v nice >/dev/null 2>&1; then ( nice -n 19 sh "$SELF_DIR/apps_stats.sh" "$PL" >/dev/null 2>&1 & )
  else ( sh "$SELF_DIR/apps_stats.sh" "$PL" >/dev/null 2>&1 & ); fi
}

# ---- REAL WH integration -----------------------------------------------------------------------------
save_session_state() {
  echo "SESS_WH=$SESS_WH
SESS_MAH=$SESS_MAH
START_CAP=$START_CAP
SESS_SEC=$SESS_SEC
SESS_PEAK_W=$SESS_PEAK_W
SESS_PEAK_T=$SESS_PEAK_T
PREV_TS=$PREV_TS
PREV_PWR=$PREV_PWR
PREV_A=$PREV_A
LAST_EST_WH=$LAST_EST_WH
LAST_EST_MAH=$LAST_EST_MAH
LAST_SCENE_HEALTH=$LAST_SCENE_HEALTH
IS_CHARGING_NOW=$1
EDGE_N=$EDGE_N
EDGE_C0=$EDGE_C0
EDGE_W0=$EDGE_W0
EDGE_M0=$EDGE_M0
EDGE_C1=$EDGE_C1
EDGE_W1=$EDGE_W1
EDGE_M1=$EDGE_M1
LAST_SEEN_CAP=$LAST_SEEN_CAP
IR_MOHM=$IR_MOHM" > "$SESS_FILE.$$.tmp" && mv -f "$SESS_FILE.$$.tmp" "$SESS_FILE"
}

charge_static() {   # values that cannot change during a charge: read once per charge
  read_pos_into DES_RAW DES_PATH "$OPLUS/design_capacity" "$BAT/charge_full_design" "$BMS/charge_full_design"
  # Direct pack-level design energy is preferred by get_stats.sh too - keep both in sync.
  read_pos_into EDES_RAW _x "$BAT/energy_full_design" "$BMS/energy_full_design"
  read_pos_into VMAX_RAW _x "$OPLUS/voltage_max_design" "$BAT/voltage_max_design" "$BMS/voltage_max_design" "$BAT/voltage_max"
  read_pos_into FCC_RAW FCC_PATH "$OPLUS/battery_fcc" "$OPLUS/batt_fcc" "$BAT/charge_full" "$BMS/charge_full"
  detect_hw_dual
  STATIC_OK=1
}
STATIC_OK=0; CH_N=0

charge_tick() {
  UNPLUG_TS=0
  if [ "$WAS_CHARGING" = "0" ]; then
    WAS_CHARGING=1; STATIC_OK=0; CH_N=0
    SESS_WH=0; SESS_MAH=0; START_CAP=$CAP; SESS_SEC=0; SESS_PEAK_W=0; SESS_PEAK_T=0
    PREV_TS=$NOW_TS; PREV_PWR=0; PREV_A=0; SESS_EST_WH=0; SESS_HEALTH=0; SESS_SPAN=0
    EDGE_N=0; EDGE_C0=0; EDGE_W0=0; EDGE_M0=0; EDGE_C1=0; EDGE_W1=0; EDGE_M1=0; LAST_SEEN_CAP=$CAP
  fi
  [ "$STATIC_OK" = "1" ] || charge_static
  TEMP_SRC="battery"
  read_signed_into TEMP_RAW _tpath "$BAT/temp"
  [ -z "$_tpath" ] && { read_signed_into TEMP_RAW _tpath "$OPLUS/temp" "$OPLUS/batt_temp" "$BMS/temp"; TEMP_SRC="oplus"; }
  _d=$((NOW_TS - PREV_TS)); [ "$_d" -lt 0 ] && _d=0; [ "$_d" -gt 300 ] && _d=3
  _ed=0; [ "$CAP" -gt "$LAST_SEEN_CAP" ] && _ed=1

  # one awk does the whole step: energy, peaks, edge-to-edge estimate
  set -- $(awk -v v_raw="$VOLT_RAW" -v ma="$MA" -v t_raw="$TEMP_RAW" -v t_src="$TEMP_SRC" -v t_off="$TEMP_OFFSET" \
    -v s_wh="$SESS_WH" -v s_mah="$SESS_MAH" -v s_sec="$SESS_SEC" -v dt="$_d" -v prev_p="$PREV_PWR" -v prev_a="$PREV_A" \
    -v pk_w="$SESS_PEAK_W" -v pk_t="$SESS_PEAK_T" -v des_raw="$DES_RAW" -v des_path="$DES_PATH" -v cfg_des="$DESIGN_MAH" \
    -v fcc_raw="$FCC_RAW" -v fcc_path="$FCC_PATH" -v edes_raw="$EDES_RAW" -v vmax_raw="$VMAX_RAW" -v hw_dual="$HW_DUAL" -v dmode="$DUAL_MODE" \
    -v cap="$CAP" -v edge="$_ed" -v en="$EDGE_N" -v c0="$EDGE_C0" -v w0="$EDGE_W0" -v m0="$EDGE_M0" -v c1="$EDGE_C1" -v w1="$EDGE_W1" -v m1="$EDGE_M1" '
  BEGIN {
    v = (v_raw > 100000) ? v_raw / 1000000.0 : ((v_raw > 100) ? v_raw / 1000.0 : v_raw + 0)
    pack = (v > 6.0) ? 1 : 0
    vmax = (vmax_raw > 100000) ? vmax_raw / 1000000.0 : ((vmax_raw > 100) ? vmax_raw / 1000.0 : 0)
    if (vmax > 6.0) vmax = vmax / 2.0
    v_nom = (vmax > 4.46) ? 3.89 : ((vmax > 4.41) ? 3.87 : ((vmax > 4.34) ? 3.85 : ((vmax > 4.0) ? 3.82 : 3.87)))
    des = (index(des_path, "/power_supply/") > 0 || des_raw + 0 > 25000) ? des_raw / 1000.0 : des_raw + 0
    fcc = (index(fcc_path, "/power_supply/") > 0 || fcc_raw + 0 > 25000) ? fcc_raw / 1000.0 : fcc_raw + 0
    if (cfg_des + 0 > 0) des = cfg_des + 0
    if (des <= 0) des = 4500.0
    design_wh = (edes_raw + 0 > 1000000 && cfg_des + 0 == 0) ? edes_raw / 1000000.0 : (des / 1000.0) * v_nom
    half = (des >= 3800 && fcc >= des * 0.34 && fcc <= des * 0.62) ? 1 : 0
    dual = (dmode == "on") ? 1 : ((dmode == "off") ? 0 : ((pack || hw_dual == "1" || half) ? 1 : 0))
    vc = (pack && dual) ? v / 2.0 : v
    a = ma / 1000.0
    p = vc * a * (dual ? 2.0 : 1.0)
    if (p > 220.0) { p = prev_p + 0; a = prev_a + 0 }        # handshake spike
    ap = (prev_p > 0 && p > 0) ? (prev_p + p) / 2.0 : p      # trapezoid
    aa = (prev_a > 0 && a > 0) ? (prev_a + a) / 2.0 : a
    wh = s_wh + ap * dt / 3600.0; mah = s_mah + aa * 1000.0 * dt / 3600.0; sec = s_sec + dt
    tv = t_raw + 0; ta = (tv < 0) ? -tv : tv
    tc = (ta > 1000) ? tv / 1000.0 : ((t_src == "battery" || ta >= 100) ? tv / 10.0 : tv)
    tc += t_off + 0
    if (p > pk_w + 0) pk_w = p
    if (tc > pk_t + 0) pk_t = tc
    # edge to edge: from one % step to a later % step, so the +-1 % rounding at both ends is gone
    if (edge + 0) { if (en + 0 == 0) { c0 = cap; w0 = wh; m0 = mah } c1 = cap; w1 = wh; m1 = mah; en++ }
    dc = c1 - c0; ew = 0; eh = 0
    if (dc >= 2 && w1 > w0) { ew = (w1 - w0) / (dc / 100.0); eh = ew / design_wh * 100.0 } else dc = 0
    ok = (dc >= 10 && eh >= 45 && eh <= 115) ? 1 : 0
    printf "%.5f %.2f %d %.3f %.3f %.1f %.1f %d %d %.5f %.2f %d %.5f %.2f %.2f %.2f %d %d %.0f", \
      wh, mah, sec, p, a, pk_w, pk_t, en, c0, w0, m0, c1, w1, m1, ew, eh, dc, ok, (design_wh > 0) ? ew / design_wh * des : 0
  }')
  if [ $# -eq 19 ]; then
    SESS_WH=$1; SESS_MAH=$2; SESS_SEC=$3; PREV_PWR=$4; PREV_A=$5; SESS_PEAK_W=$6; SESS_PEAK_T=$7
    EDGE_N=$8; EDGE_C0=$9; shift 9
    EDGE_W0=$1; EDGE_M0=$2; EDGE_C1=$3; EDGE_W1=$4; EDGE_M1=$5; SESS_EST_WH=$6; SESS_HEALTH=$7; SESS_SPAN=$8
    if [ "$9" = "1" ]; then LAST_EST_WH=$SESS_EST_WH; LAST_SCENE_HEALTH=$SESS_HEALTH; shift 9; LAST_EST_MAH=$1; fi
  fi
  PREV_TS=$NOW_TS
  [ "$_ed" = "1" ] && LAST_SEEN_CAP=$CAP
  CH_N=$((CH_N + 1))
  if [ "$_ed" = "1" ] || [ $((CH_N % 3)) -eq 1 ]; then save_session_state 1; fi
}

charge_end_tick() { # 6 s debounce, same reason as in session_tick
  if [ "$UNPLUG_TS" -eq 0 ]; then UNPLUG_TS=$NOW_TS; return 0; fi
  [ $((NOW_TS - UNPLUG_TS)) -ge 6 ] || return 0
  WAS_CHARGING=0; UNPLUG_TS=0
  _dc=$((CAP - START_CAP)); _log=0
  if [ "$_dc" -ge 1 ]; then _log=1
  elif [ "$SESS_SEC" -ge 60 ]; then case "$SESS_WH" in 0|0.00*|0.01*|0.02*|0.03*|0.04*) ;; *) _log=1 ;; esac; fi
  if [ "$_log" = "1" ]; then
    [ "$_dc" -lt 0 ] && _dc=0
    awk -v d="$(date '+%b %d %H:%M')" -v a="$START_CAP" -v b="$CAP" -v dc="$_dc" -v wh="$SESS_WH" -v ew="$SESS_EST_WH" -v h="$SESS_HEALTH" \
        -v s="$SESS_SEC" -v sp="$SESS_SPAN" -v pw="$SESS_PEAK_W" -v pt="$SESS_PEAK_T" 'BEGIN {
      printf "{\"date\":\"%s\",\"range\":\"%d%%->%d%%\",\"delta\":%d,\"wh\":%.2f,\"est_wh\":%.2f,\"health\":%.2f,\"sec\":%d,\"span\":%d,\"peak_w\":%.1f,\"peak_t\":%.1f}\n", d, a, b, dc, wh, ew, h, s, sp, pw, pt }' >> "$HIST_FILE"
    tail -n "$HIST_MAX" "$HIST_FILE" > "$HIST_FILE.$$.tmp" && mv -f "$HIST_FILE.$$.tmp" "$HIST_FILE"
  fi
  save_session_state 0
  EVENT=1
}

ir_tick() {         # internal resistance from real load steps: dV / dI (integer milli-units)
  int_into _mv "$VOLT_RAW"; [ "$_mv" -gt 100000 ] && _mv=$((_mv / 1000)); [ "$_mv" -gt 6000 ] && _mv=$((_mv / 2))
  if [ "$IR_PV" -gt 2500 ] && [ "$_mv" -gt 2500 ]; then
    _dv=$((_mv - IR_PV)); [ "$_dv" -lt 0 ] && _dv=$((0 - _dv))
    _di=$((MA - IR_PA)); [ "$_di" -lt 0 ] && _di=$((0 - _di))
    if [ "$_di" -ge 800 ] && [ "$_dv" -gt 8 ] && [ "$_dv" -lt 600 ]; then
      _r=$((_dv * 10000 / _di))
      if [ "$_r" -ge 150 ] && [ "$_r" -le 4500 ]; then
        if [ "$IR10" -gt 0 ]; then IR10=$(((IR10 * 82 + _r * 18) / 100)); else IR10=$_r; fi
        IR_MOHM=$(((IR10 + 5) / 10))
      fi
    fi
  fi
  IR_PV=$_mv; IR_PA=$MA
}

mine() { _rd "$DAEMON_LOCK/pid" && [ "$_v" = "$$" ]; }
on_exit() { if mine; then state_save; rm -f "$DATA_DIR/daemon.pid"; rm -rf "$DAEMON_LOCK"; fi; exit 0; }
# The data folder can be cleared, or the module installed again, while this logger runs. Two loggers would then
# write the same files and mix their sessions, so whoever no longer owns the lock leaves at once.
not_mine() {
  if [ -n "$_v" ] && grep -q pwr_daemon "/proc/$_v/cmdline" 2>/dev/null; then exit 0; fi
  _mod="${WEB_DIR%/webroot}"
  [ -f "$_mod/bin/start_daemon.sh" ] && sh "$_mod/bin/start_daemon.sh" >/dev/null 2>&1      # nobody owns it: a clean new start
  exit 0
}
trap on_exit TERM INT

SNAP_TS=0
while true; do
  mine || not_mine
  load_config
  ts
  SAVE=0; EVENT=0
  [ -f "$DATA_DIR/drain.reset" ] && drain_reset

  read_str_into STATUS _x "$BAT/status" "$OPLUS/status"
  if [ "$STATUS" = "Unknown" ]; then
    read_pos_into USB_ON _x "$SYS_ROOT/class/oplus_chg/usb/online" "$SYS_ROOT/class/power_supply/usb/online" "$SYS_ROOT/class/power_supply/ac/online"
    [ "$USB_ON" = "1" ] && STATUS="Charging"
  fi
  case "$STATUS" in Discharging|Unknown) PL=0 ;; *) PL=1 ;; esac
  read_nonneg_into CAP _x "$BAT/capacity" "$OPLUS/capacity" "$OPLUS/soc" "$OPLUS/ui_soc"
  [ -z "$_x" ] && CAP=$(dumpsys battery 2>/dev/null | awk '/level:/{print $2; exit}')
  int_into CAP "$CAP"
  read_pos_into VOLT_RAW _x "$OPLUS/voltage_now" "$OPLUS/vbat_uv" "$BAT/voltage_now" "$BMS/voltage_now"
  read_signed_into CURR_RAW CURR_PATH "$OPLUS/current_now" "$OPLUS/ibat_ua" "$BAT/current_now" "$BMS/current_now"
  norm_ma_into MA "$CURR_RAW" "$CURR_PATH"
  screen_now

  # 1700000000: before the clock is set after a cold boot nothing can be dated
  if [ "$DRAINLOG" != "0" ] && [ "$CAP" -ge 1 ] && [ "$CAP" -le 100 ] && [ "$NOW_TS" -gt 1700000000 ]; then
    time_tick
    session_tick
    sample_tick
  else
    FIRST=1        # logging paused: the time until it resumes is unknown, not "screen off"
  fi

  if [ "$STATUS" = "Charging" ]; then charge_tick
  elif [ "$WAS_CHARGING" = "1" ]; then charge_end_tick; fi
  ir_tick
  if [ "$IR_MOHM" != "$IR_SAVED" ] && [ "$SM_TS" = "$NOW_TS" ] && [ "$STATUS" != "Charging" ]; then IR_SAVED=$IR_MOHM; save_session_state "$WAS_CHARGING"; fi

  # Cached JSON for the first paint of the WebUI (it asks for fresh numbers itself while it is open)
  if [ "$EVENT" = "1" ] || { [ "$SCR" = "1" ] && [ $((NOW_TS - SNAP_TS)) -ge 600 ]; } || [ "$NOW_TS" -lt "$SNAP_TS" ]; then
    SNAP_TS=$NOW_TS
    sh "$SELF_DIR/get_stats.sh" save >/dev/null 2>&1
    sh "$SELF_DIR/drain_stats.sh" save >/dev/null 2>&1
  fi
  apps_tick

  if [ "$STATUS" = "Charging" ] || [ "$PU_TS" -gt 0 ] || [ "$UNPLUG_TS" -gt 0 ]; then sleep 3
  elif [ "$SCR" = "1" ]; then sleep 5
  else sleep 10; fi
done
