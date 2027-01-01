#!/system/bin/sh
# lib_common.sh - shared helpers for BATTERY HEALTH CHECKER
# Hardened PATH, busybox awk wrapper, fork-free sysfs readers, dual-cell (2S)
# detection and atomic file writes. Must stay valid for mksh AND busybox ash.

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
  awk() { echo "AWK_MISSING" >&2; return 127; }
fi

DATA_DIR="${DATA_DIR:-/data/adb/oplus_batt_pro}"
WEB_DIR="${WEB_DIR:-/data/adb/modules/coloros_wm_dpi/webroot}"
SYS_ROOT="${SYS_ROOT:-/sys}"
OPLUS="$SYS_ROOT/class/oplus_chg/battery"
BAT="$SYS_ROOT/class/power_supply/battery"
BMS="$SYS_ROOT/class/power_supply/bms"
QBAT="$SYS_ROOT/class/qcom-battery"

mkdir -p "$DATA_DIR" 2>/dev/null

_CR=$(printf '\r')

# Wall clock -> NOW_TS without starting a process when the shell offers it
# (mksh: EPOCHREALTIME, busybox ash: EPOCHSECONDS).
ts() {
  if [ -n "$EPOCHREALTIME" ]; then NOW_TS=${EPOCHREALTIME%%[.,]*}
  elif [ -n "$EPOCHSECONDS" ]; then NOW_TS=$EPOCHSECONDS
  else NOW_TS=$(date +%s); fi
}

# Local UTC offset in seconds -> TZO (hour buckets must follow LOCAL hours, also in +05:30 zones)
tz_into() {
  _z=$(date +%z 2>/dev/null); TZO=0
  case "$_z" in
    [+-][0-9][0-9][0-9][0-9])
      _zs=${_z%????}; _z=${_z#?}; _zh=${_z%??}; _zm=${_z#??}; _zh=${_zh#0}; _zm=${_zm#0}
      TZO=$((_zh * 3600 + _zm * 60)); [ "$_zs" = "-" ] && TZO=$((0 - TZO)) ;;
  esac
}

# First line of a node -> $_v, no process started. Fails when unreadable or empty.
_rd() {
  _v=""
  [ -r "$1" ] || return 1
  { read -r _v < "$1"; } 2>/dev/null
  _v=${_v%"$_CR"}
  [ -n "$_v" ]
}

# read_*_into <value var> <winning path var> <candidate paths...>
read_pos_into() {
  _vname="$1"; _pname="$2"; shift 2
  eval "$_vname=0; $_pname=''"
  for _p in "$@"; do
    _rd "$_p" || continue
    case "$_v" in *[!0-9.]*) ;; *[1-9]*) eval "$_vname=\$_v; $_pname=\$_p"; return 0 ;; esac
  done
  return 1
}

read_nonneg_into() {
  _vname="$1"; _pname="$2"; shift 2
  eval "$_vname=-1; $_pname=''"
  for _p in "$@"; do
    _rd "$_p" || continue
    case "$_v" in *[!0-9.]*) ;; *[0-9]*) eval "$_vname=\$_v; $_pname=\$_p"; return 0 ;; esac
  done
  return 1
}

read_signed_into() {
  _vname="$1"; _pname="$2"; shift 2
  eval "$_vname=0; $_pname=''"
  for _p in "$@"; do
    _rd "$_p" || continue
    case "$_v" in
      '-'|'.'|'-.'|*[!0-9.-]*|*.*.*|?*-*) ;;
      *) eval "$_vname=\$_v; $_pname=\$_p"; return 0 ;;
    esac
  done
  return 1
}

read_str_into() {
  _vname="$1"; _pname="$2"; shift 2
  eval "$_vname=Unknown; $_pname=''"
  for _p in "$@"; do
    _rd "$_p" && { eval "$_vname=\$_v; $_pname=\$_p"; return 0; }
  done
  return 1
}

# int_into <var> <text> : plain non-negative integer (sign and decimals dropped, no octal surprises)
int_into() {
  _i=${2#-}; _i=${_i%%.*}
  case "$_i" in ''|*[!0-9]*) _i=0 ;; esac
  while :; do case "$_i" in 0?*) _i=${_i#0} ;; *) break ;; esac; done
  [ ${#_i} -gt 9 ] && _i=0
  eval "$1=\$_i"
}

# norm_ma_into <var> <raw> <path> : |mA| as an integer, 0 when missing or implausible.
#  - *_ua / uA nodes are microamps, and so is any reading above 20000
#  - a node that has ever shown such a reading is remembered (CUR_UA_PATH), otherwise its
#    small idle readings (e.g. 12000 uA = 12 mA) would be taken for 12 A
#  - above 20 A after conversion = sensor noise
CUR_UA_PATH=""
norm_ma_into() {
  int_into _ma "$2"
  _ua=0
  case "$3" in *_ua|*uA*) _ua=1 ;; esac
  if [ "$_ma" -gt 20000 ]; then _ua=1; CUR_UA_PATH="$3"; fi
  [ -n "$3" ] && [ "$3" = "$CUR_UA_PATH" ] && _ua=1
  [ "$_ua" = "1" ] && _ma=$(((_ma + 500) / 1000))
  [ "$_ma" -gt 20000 ] && _ma=0
  eval "$1=\$_ma"
}

# Lightweight cooperative lock (mkdir is atomic); a lock older than $2 seconds is stale.
acquire_lock() {
  _lk="$DATA_DIR/.$1.lock"; _stale=${2:-30}; ts
  if mkdir "$_lk" 2>/dev/null; then echo "$NOW_TS" > "$_lk/ts" 2>/dev/null; return 0; fi
  _rd "$_lk/ts"; int_into _lkt "$_v"; _la=$((NOW_TS - _lkt))
  if [ "$_la" -gt "$_stale" ] || [ "$_la" -lt -5 ]; then
    rm -rf "$_lk" 2>/dev/null
    if mkdir "$_lk" 2>/dev/null; then echo "$NOW_TS" > "$_lk/ts" 2>/dev/null; return 0; fi
  fi
  return 1
}
release_lock() { rm -rf "$DATA_DIR/.$1.lock" 2>/dev/null; }

# OEM State of Health across OPlus / Realme / QCOM / MTK nodes ("97", "97%", "soh: 97" ...)
read_soh_into() {
  _vname="$1"; _pname="$2"
  eval "$_vname=0; $_pname=''"
  for _p in \
    "$OPLUS/battery_soh" "$OPLUS/batt_soh" "$OPLUS/soh" "$OPLUS/health_soh" "$OPLUS/state_of_health" \
    "$BAT/battery_soh" "$BAT/health_soh" "$BAT/soh" "$BAT/state_of_health" "$BAT/batt_health" \
    "$BMS/soh" "$BMS/battery_soh" "$BMS/batt_soh" "$QBAT/soh" "$QBAT/battery_soh"; do
    _rd "$_p" || continue
    _s=${_v#"${_v%%[0-9]*}"}          # drop everything before the first digit
    _s=${_s%%[!0-9.]*}                # keep the number
    int_into _sn "$_s"
    if [ "$_sn" -ge 1 ] && [ "$_sn" -le 115 ]; then eval "$_vname=\$_s; $_pname=\$_p"; return 0; fi
  done
  return 1
}

# -> HW_DUAL = 1 when the kernel exposes a second cell
detect_hw_dual() {
  HW_DUAL=0
  for _dp in "$OPLUS/sub_batt_volt" "$OPLUS/vbat_sub" "$OPLUS/batt_vol_2" "$OPLUS/sub_current_now"; do
    [ -r "$_dp" ] && { HW_DUAL=1; return 0; }
  done
  for _dp in "$OPLUS/dual_cell" "$OPLUS/parallel_chg"; do
    _rd "$_dp" && [ "$_v" = "1" ] && { HW_DUAL=1; return 0; }
  done
  return 0
}

# -> FCC_MAH : learned full capacity of the pack in mAh, 0 when unknown
fcc_into() {
  read_pos_into _f _fp "$OPLUS/battery_fcc" "$OPLUS/batt_fcc" "$BAT/charge_full" "$BMS/charge_full"; int_into _f "$_f"
  read_pos_into _g _gp "$OPLUS/design_capacity" "$BAT/charge_full_design" "$BMS/charge_full_design"; int_into _g "$_g"
  case "$_fp" in */power_supply/*) _f=$((_f / 1000)) ;; *) [ "$_f" -gt 25000 ] && _f=$((_f / 1000)) ;; esac
  case "$_gp" in */power_supply/*) _g=$((_g / 1000)) ;; *) [ "$_g" -gt 25000 ] && _g=$((_g / 1000)) ;; esac
  [ "$_g" -ge 3800 ] && [ $((_f * 100)) -le $((_g * 62)) ] && _f=$((_f * 2))     # one cell of two is reported
  FCC_MAH=$_f
  if [ "$_f" -lt 1000 ] || [ "$_f" -gt 20000 ]; then FCC_MAH=0; fi
}

read_config() { :; }                                      # replaced by the real one next line
for _d in "$SELF_DIR" "$SCRIPT_DIR" "$DATA_DIR/bin"; do
  [ -n "$_d" ] && [ -r "$_d/read_config.sh" ] && { . "$_d/read_config.sh"; break; }
done

load_config() {
  DUAL_MODE="auto"
  TEMP_OFFSET="0"
  DESIGN_MAH="0"
  VIBRATE="1"
  SOUND="1"
  DRAINLOG="1"
  APPSTATS="1"
  HEALTH_MODE="auto"
  AUTO_WEBUI="1"
  ANIM="1"
  REPORT_STYLE="classic"
  UI="original"          # WebUI interface: original | glass
  GLASS=""               # six numbers for the glass sliders, empty = defaults
  read_config "$DATA_DIR/config.env"
  case "$DUAL_MODE" in auto|on|off) ;; *) DUAL_MODE="auto" ;; esac
  case "$HEALTH_MODE" in auto|bms|real) ;; *) HEALTH_MODE="auto" ;; esac
  case "$TEMP_OFFSET" in ''|'-'|'.'|*[!0-9.-]*) TEMP_OFFSET="0" ;; esac
  case "$DESIGN_MAH" in ''|*[!0-9]*) DESIGN_MAH="0" ;; esac
  case "$VIBRATE" in 0) ;; *) VIBRATE="1" ;; esac
  case "$SOUND" in 0) ;; *) SOUND="1" ;; esac
  case "$DRAINLOG" in 0) ;; *) DRAINLOG="1" ;; esac
  case "$APPSTATS" in 0) ;; *) APPSTATS="1" ;; esac
  case "$AUTO_WEBUI" in 0) ;; *) AUTO_WEBUI="1" ;; esac
  case "$ANIM" in 0) ;; *) ANIM="1" ;; esac
  case "$UI" in glass) ;; *) UI="original" ;; esac
  case "$GLASS" in *[!0-9,]*) GLASS="" ;; esac
}

atomic_write() {
  _dest="$1"
  _tmp="${_dest}.$$.tmp"
  cat > "$_tmp" 2>/dev/null && mv -f "$_tmp" "$_dest" 2>/dev/null
  _rc=$?
  [ "$_rc" -ne 0 ] && rm -f "$_tmp" 2>/dev/null
  return "$_rc"
}

is_daemon_alive() {
  [ -f "$DATA_DIR/daemon.pid" ] || return 1
  _rd "$DATA_DIR/daemon.pid" || return 1
  _dpid=$_v
  kill -0 "$_dpid" 2>/dev/null || return 1
  grep -q "pwr_daemon" "/proc/$_dpid/cmdline" 2>/dev/null
}

LIB_OK=1
