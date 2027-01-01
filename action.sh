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
MODDIR=$(cd "$(dirname "$0")" && pwd)
DATA_DIR="/data/adb/oplus_batt_pro"
VER=$(grep -m1 '^version=' "$MODDIR/module.prop" 2>/dev/null | cut -d= -f2 | tr -d '\r\n ')

mkdir -p "$DATA_DIR/bin" 2>/dev/null

# ANIM=0 in /data/adb/oplus_batt_pro/config.env switches the animation off
ANIM=1
VIBRATE=1        # VIBRATE=0 in config.env (or the WebUI Haptics switch) turns the run-process vibration off
REPORT_STYLE="classic"
read_config() { :; }
[ -r "$MODDIR/bin/read_config.sh" ] && . "$MODDIR/bin/read_config.sh"
read_config "$DATA_DIR/config.env"
[ "$ANIM" = "0" ] || ANIM=1
[ "$VIBRATE" = "0" ] || VIBRATE=1
[ -f "$MODDIR/bin/haptic.sh" ] && . "$MODDIR/bin/haptic.sh"
command -v buzz >/dev/null 2>&1 || buzz() { :; }

sh "$MODDIR/bin/start_daemon.sh" >/dev/null 2>&1

# ------------------------------------------------------------------------------------
# Dot-matrix "signal" animation. KernelSU's Action screen clears itself when a line
# starts with ESC[H ESC[J, so every frame is: clear + redraw. No fractional sleeps are
# needed inside a frame, only between frames.
# ------------------------------------------------------------------------------------
CLR=$(printf '\033[H\033[J')
DOTS="· · · · · · · · · · · · · · · · ·"

breathe() {  # $1 = frame -> one of · • ● •
  case $(( $1 % 4 )) in 0) printf '·' ;; 1|3) printf '•' ;; 2) printf '●' ;; esac
}

bar() {      # $1 = percent -> 20 dot progress bar
  _n=$(( $1 * 20 / 100 )); _k=0; _s=""
  while [ "$_k" -lt 20 ]; do
    if [ "$_k" -lt "$_n" ]; then _s="$_s●"; else _s="$_s○"; fi
    _k=$(( _k + 1 ))
  done
  printf '%s' "$_s"
}

# comet sweep (like the Nothing loader): bright head, fading tail, bounces left <-> right
sweep() {    # $1 = frame
  _N=17; _p=$(( $1 % ( 2 * ( _N - 1 ) ) )); _dir=1
  [ "$_p" -ge "$_N" ] && { _p=$(( 2 * ( _N - 1 ) - _p )); _dir=-1; }
  _k=0; _s=""
  while [ "$_k" -lt "$_N" ]; do
    _d=$(( ( _p - _k ) * _dir ))
    if   [ "$_d" -eq 0 ]; then _c="●"
    elif [ "$_d" -eq 1 ]; then _c="•"
    elif [ "$_d" -gt 1 ] && [ "$_d" -lt 6 ]; then _c="·"
    else _c=" "; fi
    if [ -z "$_s" ]; then _s="$_c"; else _s="$_s $_c"; fi
    _k=$(( _k + 1 ))
  done
  printf '%s' "$_s"
}

rr() { R=$(( ( $1 * 7 + $2 * 13 + ( $1 / 3 ) * 5 ) % 10 )); }   # cheap pseudo-random digit -> $R

stage_line() {  # $1=index $2=current stage $3=frame $4=label
  if [ "$1" -lt "$2" ]; then _m="●"
  elif [ "$1" -eq "$2" ]; then _m=$(breathe "$3")
  else _m="○"; fi
  printf '%s %s' "$_m" "$4"
}

# ---- braille dot-matrix glyphs (3x5 font -> 2 braille cells wide, 2 rows tall) ----
# U+2800+mask = E2 A0+(mask/64) 80+(mask%64)
bch() { printf "\342\24$(( $1 / 64 ))\2$(( ( $1 % 64 ) / 8 ))$(( $1 % 8 ))"; }

glyph() {  # $1=name $2=15 bits (3 wide x 5 tall) -> GT_<name> GB_<name>
  _nm=$1; set -- $2
  _top=""; _bot=""
  for _cy in 0 1; do for _cx in 0 1; do
    _m=0
    for _c in 0 1; do for _r in 0 1 2 3; do
      _x=$(( _cx * 2 + _c )); _y=$(( _cy * 4 + _r - 1 ))
      if [ "$_x" -lt 3 ] && [ "$_y" -ge 0 ] && [ "$_y" -lt 5 ]; then
        eval "_b=\${$(( _y * 3 + _x + 1 ))}"
        if [ "$_b" = "1" ]; then
          case "$_c$_r" in 00) _w=1;; 01) _w=2;; 02) _w=4;; 03) _w=64;; 10) _w=8;; 11) _w=16;; 12) _w=32;; 13) _w=128;; esac
          _m=$(( _m + _w ))
        fi
      fi
    done; done
    _ch=$(bch "$_m")
    if [ "$_cy" -eq 0 ]; then _top="$_top$_ch"; else _bot="$_bot$_ch"; fi
  done; done
  eval "GT_$_nm=\"\$_top\"; GB_$_nm=\"\$_bot\""
}

glyph 0 "1 1 1 1 0 1 1 0 1 1 0 1 1 1 1"
glyph 1 "0 1 0 1 1 0 0 1 0 0 1 0 1 1 1"
glyph 2 "1 1 1 0 0 1 1 1 1 1 0 0 1 1 1"
glyph 3 "1 1 1 0 0 1 1 1 1 0 0 1 1 1 1"
glyph 4 "1 0 1 1 0 1 1 1 1 0 0 1 0 0 1"
glyph 5 "1 1 1 1 0 0 1 1 1 0 0 1 1 1 1"
glyph 6 "1 1 1 1 0 0 1 1 1 1 0 1 1 1 1"
glyph 7 "1 1 1 0 0 1 0 1 0 0 1 0 0 1 0"
glyph 8 "1 1 1 1 0 1 1 1 1 1 0 1 1 1 1"
glyph 9 "1 1 1 1 0 1 1 1 1 0 0 1 1 1 1"
glyph P "1 0 1 0 0 1 0 1 0 1 0 0 1 0 1"          # % sign
glyph B "0 1 1 1 1 0 1 1 1 0 1 1 1 1 0"          # lightning bolt
glyph W "1 0 1 1 0 1 1 1 1 1 1 1 1 0 1"          # W (watts)
# one-cell decimal point, plus noise / blank / dim cells for the glitch + reveal
GT_D="⠀"; GB_D="⠂"
GT_bl="⠀⠀"; GB_bl="⠀⠀"; GT_bd="⠀"; GB_bd="⠀"
GT_dm="⠂⠀"; GB_dm="⠀⠂"; GT_dd="⠂"; GB_dd="⠀"
GT_n0="⠂⠠"; GB_n0="⠁⠄"; GT_n1="⡀⠈"; GB_n1="⠐⢀"; GT_n2="⠄⠁"; GB_n2="⠠⠂"
GT_nd="⠁"; GB_nd="⠐"

addc() { eval "HT=\"\$HT\$GT_$1\"; HB=\"\$HB\$GB_$1\""; }


# ---- charge run-process helpers (1 lit dot / glyph = 1 haptic tick) ----
quick_watts() {  # fast sysfs read -> integer pack watts (0 when not charging)
  _st=$(cat /sys/class/power_supply/battery/status 2>/dev/null | tr -d '\r\n ')
  [ -z "$_st" ] && _st=$(cat /sys/class/oplus_chg/battery/status 2>/dev/null | tr -d '\r\n ')
  [ "$_st" = "Charging" ] || { echo 0; return; }
  _v=""; _a=""
  for _p in /sys/class/oplus_chg/battery/voltage_now /sys/class/power_supply/battery/voltage_now; do
    [ -r "$_p" ] && { _v=$(cat "$_p" 2>/dev/null | tr -d '\r\n '); [ -n "$_v" ] && break; }
  done
  for _p in /sys/class/oplus_chg/battery/current_now /sys/class/power_supply/battery/current_now; do
    [ -r "$_p" ] && { _a=$(cat "$_p" 2>/dev/null | tr -d '\r\n '); [ -n "$_a" ] && break; }
  done
  awk -v v="${_v:-0}" -v a="${_a:-0}" 'BEGIN{
    v+=0; a+=0; if (a<0) a=-a;
    V=(v>100000)?v/1000000.0:((v>100)?v/1000.0:v);
    A=(a>50000)?a/1000000.0:((a>50)?a/1000.0:a);
    w=int(V*A+0.5); if (w>999) w=999; print w }'
}

htxt() {  # $1=glyph names, e.g. B150W  $2=how many to show (default all) -> HT/HB
  _s=$1; _L=${#_s}; _n=${2:-$_L}; HT=""; HB=""; _j=0
  while [ "$_j" -lt "$_L" ]; do
    _c=$(printf '%s' "$_s" | cut -c$(( _j + 1 )))
    if [ "$_j" -lt "$_n" ]; then addc "$_c"; else addc bl; fi
    _j=$(( _j + 1 ))
  done
}

hbreak() {  # $1=string $2=k $3=glitch|dissolve : the number breaks apart from the right
  _s=$1; _L=${#_s}; HT=""; HB=""; _j=0
  while [ "$_j" -lt "$_L" ]; do
    _c=$(printf '%s' "$_s" | cut -c$(( _j + 1 )))
    rr "$_f" "$_j"
    if [ "$3" = "glitch" ]; then
      if [ $(( _L - _j )) -le $(( $2 / 2 )) ]; then addc "n$(( R % 3 ))"; else addc "$_c"; fi
    else
      if [ "$R" -lt $(( $2 * 2 )) ]; then addc bl; else addc "n$(( R % 3 ))"; fi
    fi
    _j=$(( _j + 1 ))
  done
}

hdot() {  # $1=cell glyph for the centre cell (6 cells wide, centre = 3)
  HT=""; HB=""; _i=1
  while [ "$_i" -le 6 ]; do
    HT="$HT⠀"
    if [ "$_i" -eq 3 ] && [ -n "$1" ]; then HB="$HB$1"; else HB="$HB⠀"; fi
    _i=$(( _i + 1 ))
  done
}

flowline() {  # $1=frame -> dots that stream to the right (current flowing in)
  _k2=0; _s=""
  while [ "$_k2" -lt 17 ]; do
    if [ $(( ( _k2 + $1 ) % 4 )) -eq 0 ]; then _c="•"; else _c="·"; fi
    if [ -z "$_s" ]; then _s="$_c"; else _s="$_s $_c"; fi
    _k2=$(( _k2 + 1 ))
  done
  printf '%s' "$_s"
}

# builds the 2-row dot-matrix health readout in $HT / $HB
# $1=mode scan|glitch|pulse|reveal|final  $2=k (step inside the mode)  uses $_f $C1..$C6
hero_rows() {
  case "$1" in
    wake)    htxt "$WSTR" "$2"; return ;;
    flow)    htxt "$FSTR"; return ;;
    hgl)     hbreak "$FSTR" "$2" glitch; return ;;
    hdis)    hbreak "$FSTR" "$2" dissolve; return ;;
    dot)     if [ "$2" = "1" ]; then hdot "⠶"; else hdot ""; fi; return ;;
    breathe) case $(( $2 % 8 )) in 0|7) hdot "⠂" ;; 3|4) hdot "⣿" ;; *) hdot "⠶" ;; esac; return ;;
  esac
  HT=""; HB=""; _i=1
  while [ "$_i" -le 6 ]; do
    eval "_cv=\$C$_i"
    case "$1" in
      scan)
        if [ "$_i" -eq 3 ] || [ "$_i" -eq 6 ]; then addc "$_cv"; else rr "$_f" "$_i"; addc "$R"; fi ;;
      glitch)
        rr "$_f" "$_i"
        if [ "$R" -lt "$2" ]; then
          if [ "$_i" -eq 3 ]; then addc nd; else addc "n$(( R % 3 ))"; fi
        else
          if [ "$_i" -eq 3 ] || [ "$_i" -eq 6 ]; then addc "$_cv"; else addc "$R"; fi
        fi ;;
      pulse)
        if [ "$_i" -eq 3 ]; then
          case $(( $2 % 4 )) in 0) HT="$HT⠀"; HB="$HB⠂" ;; 1|3) HT="$HT⠀"; HB="$HB⠶" ;; 2) HT="$HT⠀"; HB="$HB⣿" ;; esac
        elif [ "$_i" -eq 4 ] && [ "$2" -ge 6 ]; then addc dm
        else addc bl; fi ;;
      reveal)
        _d=$(( 2 * _i - 7 )); [ "$_d" -lt 0 ] && _d=$(( 0 - _d ))
        if [ "$_d" -le $(( 2 * $2 - 1 )) ]; then addc "$_cv"
        elif [ "$_i" -eq 3 ]; then addc dd; else addc dm; fi ;;
      *) addc "$_cv" ;;
    esac
    _i=$(( _i + 1 ))
  done
}

# $1=frame $2=percent $3=stage $4=mode $5=k
frame() {
  _f=$1; _pct=$2; _st=$3; _md=$4; _k=${5:-0}
  hero_rows "$_md" "$_k"
  printf '%s%s PWR·DIAG // %s\n' "$CLR" "$(breathe "$_f")" "$VER"
  if [ "${QW:-0}" -gt 0 ] 2>/dev/null; then echo "  NOTHING • CHARGE SCAN   ⚡ ${QW}W"; else echo "  NOTHING • DOT-MATRIX SCAN"; fi
  echo "$DOTS"
  echo "$(stage_line 0 "$_st" "$_f" "⌁ MOUNT   OPlus BMS & Coulomb")"
  echo "$(stage_line 1 "$_st" "$_f" "◎ SCAN    Dual-cell registers")"
  echo "$(stage_line 2 "$_st" "$_f" "⇄ SYNC    Action <-> WebUI cache")"
  echo "$(stage_line 3 "$_st" "$_f" "◉ LOCK    Health signal")"
  echo "$DOTS"
  echo "$(bar "$_pct")  ${_pct}%"
  echo ""
  echo "  $HT"
  echo "  $HB"
  case "$_md" in
    wake)    echo "  $(sweep "${SWF:-0}")" ;;
    flow|breathe) echo "  $(flowline "$_f")" ;;
    *)       echo "" ;;
  esac
  if [ "$_md" = "final" ]; then
    echo ""
    echo "♡ HEALTH  ▶  ${HEALTH_TXT} %"
    echo "◉ ${RATING}"
  fi
}

C1=0; C2=0; C3=D; C4=0; C5=0; C6=P   # placeholders until the real value is known
HEALTH_TXT="--.--"; RATING=""

AUTO_WEBUI=1
read_config "$DATA_DIR/config.env"

# ------------------------------------------------------------------------------------
# v4.5  RUN PROCESS = WEB UI.
# Action no longer prints the long text animation. It drops a run request next to the WebUI
# (webroot/run.flag) and opens the WebUI straight away; the page plays the Nothing dot-matrix
# scan full-screen (wake -> flow -> breathe -> glitch -> reveal) with its own haptics, then
# fades into the dashboard. The old text scan below is only the FALLBACK when the WebUI cannot
# be opened (or AUTO_WEBUI=0 in /data/adb/oplus_batt_pro/config.env).
#
# How the right WebUI screen is found (no guessing of one fixed class name):
#   1. The root manager that is showing this Action screen is the FOREGROUND app, so its
#      package is read from the resumed activity (KernelSU, KernelSU Next, SukiSU, forks ...).
#   2. The real WebUI activity class is read from that app's AndroidManifest.xml.
#   3. It is started as root with the module id (extras `id` + `name`, data kernelsu://webui/<id>).
#   4. Standalone WebUI apps (KsuWebUI, MMRL, WebUI-X) are tried as a fallback.
# Every attempt is logged to /data/adb/oplus_batt_pro/webui_launch.log.
# ------------------------------------------------------------------------------------
WEB_TRIED=0
if [ "$AUTO_WEBUI" != "0" ]; then
  MODID=$(grep -m1 '^id=' "$MODDIR/module.prop" 2>/dev/null | cut -d= -f2 | tr -d '\r\n ')
  [ -z "$MODID" ] && MODID="coloros_wm_dpi"
  MODNAME=$(grep -m1 '^name=' "$MODDIR/module.prop" 2>/dev/null | cut -d= -f2- | tr -d '\r\n')
  [ -z "$MODNAME" ] && MODNAME="PWR-DIAG"
  WLOG="$DATA_DIR/webui_launch.log"
  : > "$WLOG" 2>/dev/null

  # package that currently owns the screen (= the root manager showing this Action page)
  fg_pkg() {
    _c=$(dumpsys activity activities 2>/dev/null | grep -m1 -E 'mResumedActivity|topResumedActivity|ResumedActivity' | grep -o '[A-Za-z0-9_.]*/[A-Za-z0-9_.$]*' | head -1)
    [ -z "$_c" ] && _c=$(dumpsys activity top 2>/dev/null | grep -m1 -E 'ACTIVITY ' | grep -o '[A-Za-z0-9_.]*/[A-Za-z0-9_.$]*' | head -1)
    [ -z "$_c" ] && _c=$(dumpsys window 2>/dev/null | grep -m1 -E 'mCurrentFocus|mFocusedApp' | grep -o '[A-Za-z0-9_.]*/[A-Za-z0-9_.$]*' | head -1)
    echo "${_c%%/*}"
  }

  # APK path of a package
  apk_of() {
    _a=$(pm path "$1" 2>/dev/null | head -1 | sed 's/^package://')
    [ -z "$_a" ] && _a=$(cmd package path "$1" 2>/dev/null | head -1 | sed 's/^package://')
    [ -z "$_a" ] && _a=$(ls /data/app/*/"$1"-*/base.apk /data/app/"$1"-*/base.apk 2>/dev/null | head -1)
    echo "$_a"
  }

  # every "...WebUI...Activity" name written in the package's manifest (UTF-8 or UTF-16 pool)
  manifest_names() {
    _a=$(apk_of "$1"); [ -z "$_a" ] && return
    { unzip -p "$_a" AndroidManifest.xml 2>/dev/null; [ -n "$_BB" ] && "$_BB" unzip -p "$_a" AndroidManifest.xml 2>/dev/null; } \
      | tr -d '\000' | grep -a -o '[A-Za-z0-9_.$]*WebUI[A-Za-z0-9_$]*' | sort -u
  }

  W_LAST=""
  w_try() {  # $1 = component  -> 0 when the activity started
    _o=$(am start --user 0 -n "$1" -d "kernelsu://webui/$MODID" \
          -e id "$MODID" -e name "$MODNAME" -e MOD_ID "$MODID" -e moduleId "$MODID" 2>&1)
    _rc=$?
    case "$_o" in
      *"--user"*|*"SecurityException"*|*"Permission Denial"*)
        _o=$(am start -n "$1" -d "kernelsu://webui/$MODID" \
              -e id "$MODID" -e name "$MODNAME" -e MOD_ID "$MODID" -e moduleId "$MODID" 2>&1)
        _rc=$?
        ;;
    esac
    echo "$1 (rc=$_rc) => $_o" >> "$WLOG" 2>/dev/null
    case "$_o" in
      *"Error type"*|*"Error:"*|*Exception*|*Denial*|*"does not exist"*|*"not found"*)
        W_LAST="$1 => $(echo "$_o" | grep -m1 -E 'Error:|Exception|Denial|Error type|does not exist')"
        return 1 ;;
      *Starting*|*"brought to the front"*|*"Status: ok"*|*"Complete"*) return 0 ;;
    esac
    [ "$_rc" -eq 0 ] && return 0
    W_LAST="$1 => $_o"; return 1
  }

  # try the usual class names + names found in the manifest for one package
  try_pkg() {
    _p="$1"; [ -z "$_p" ] && return 1
    echo "package: $_p" >> "$WLOG" 2>/dev/null
    for _n in ".ui.webui.WebUIActivity" "$_p.ui.webui.WebUIActivity" ".WebUIActivity" ".ui.WebUIActivity" ".ui.activity.webui.WebUIActivity"; do
      w_try "$_p/$_n" && return 0
    done
    for _n in $(manifest_names "$_p"); do
      for _v in "$_n" "${_n#?}"; do      # 2nd form drops a glued length-prefix character, if any
        case "$_v" in .*|*.*) _comp="$_p/$_v" ;; *) _comp="$_p/.$_v" ;; esac
        w_try "$_comp" && return 0
      done
    done
    # activities that the package manager itself lists for the package
    for _n in $(dumpsys package "$_p" 2>/dev/null | grep -o "$_p/[A-Za-z0-9_.\$]*WebUI[A-Za-z0-9_\$]*" | sort -u); do
      w_try "$_n" && return 0
    done
    return 1
  }

  open_webui() {
    FGP=$(fg_pkg); echo "foreground: $FGP" >> "$WLOG" 2>/dev/null
    # 1) the manager that is showing this screen
    if [ -n "$FGP" ] && [ "$FGP" != "android" ] && [ "$FGP" != "com.android.shell" ]; then
      try_pkg "$FGP" && return 0
    fi
    # 2) well-known managers / standalone WebUI apps
    for _p in com.rifsxd.ksunext me.weishu.kernelsu com.sukisu.ultra com.anatdx.yukisu me.bmax.apatch \
              com.kowx712.supermanager io.github.a13e300.ksuwebui com.dergoogler.mmrl com.dergoogler.mmrl.wx; do
      [ "$_p" = "$FGP" ] && continue
      case "$_p" in
        io.github.a13e300.ksuwebui) w_try "$_p/.WebUIActivity" && return 0 ;;
        com.dergoogler.mmrl|com.dergoogler.mmrl.wx) w_try "$_p/.ui.activity.webui.WebUIActivity" && return 0 ;;
        *) try_pkg "$_p" && return 0 ;;
      esac
    done
    return 1
  }


  RUN_FLAG="$MODDIR/webroot/run.flag"
  RUN_FLAG_DATA="$DATA_DIR/run.flag"
  _RTS=$(date +%s)
  mkdir -p "$MODDIR/webroot" "$DATA_DIR" 2>/dev/null
  echo "$_RTS" > "$RUN_FLAG" 2>/dev/null
  echo "$_RTS" > "$RUN_FLAG_DATA" 2>/dev/null
  chmod 0644 "$RUN_FLAG" 2>/dev/null
  echo "● PWR·DIAG // $VER"
  echo "  OPENING WEBUI RUN PROCESS..."
  WEB_TRIED=1
  if open_webui; then exit 0; fi
  rm -f "$RUN_FLAG" "$RUN_FLAG_DATA" 2>/dev/null
  echo "  WebUI could not be opened - text scan instead."
  sleep 1
fi

TMP_JSON="$DATA_DIR/action_stats.json"
rm -f "$TMP_JSON"

if [ "$ANIM" = "1" ]; then
  # real read runs in the background while the scan animation plays
  rm -f "$TMP_JSON.done"
  ( sh "$MODDIR/bin/get_stats.sh" > "$TMP_JSON" 2>/dev/null; echo done > "$TMP_JSON.done" ) &
  F=0; SWF=""
  QW=$(quick_watts); WSTR="B${QW}W"; FSTR="0P"
  # 1) WAKE: bolt + watts spell out one glyph at a time (1 glyph = 1 tick), then a comet
  #    sweeps under them (1 dot = 1 tick)
  WK=1; WN=${#WSTR}
  while [ "$WK" -le "$WN" ]; do
    if [ "$WK" -eq 1 ]; then buzz 30; else buzz 14; fi
    frame "$F" 0 0 wake "$WK"; F=$(( F + 1 )); WK=$(( WK + 1 )); sleep 0.17
  done
  SWF=0
  while [ "$SWF" -le 16 ]; do
    buzz 8; frame "$F" 0 0 wake "$WN"; F=$(( F + 1 )); SWF=$(( SWF + 1 )); sleep 0.06
  done
  SWF=""
  # 2) FLOW: the 20-dot bar fills; every new dot = 1 tick and the readout counts 5% per dot
  FI=1
  while [ "$FI" -le 20 ]; do
    PCT=$(( FI * 5 )); FSTR="${PCT}P"; ST=1; [ "$FI" -gt 10 ] && ST=2
    if [ "$FI" -eq 20 ]; then buzz 45; else buzz 10; fi
    frame "$F" "$PCT" "$ST" flow; F=$(( F + 1 )); FI=$(( FI + 1 )); sleep 0.09
  done
  # 3) BREATHE: one soft tick per breath peak, until the real read has finished (min 3 breaths)
  BR=0
  while :; do
    BK=$(( BR % 8 ))
    [ "$BK" -eq 3 ] && buzz 22
    frame "$F" 100 3 breathe "$BK"; F=$(( F + 1 )); BR=$(( BR + 1 )); sleep 0.11
    [ "$BR" -ge 24 ] && [ -f "$TMP_JSON.done" ] && break
    [ "$BR" -ge 100 ] && break          # safety: never spin for more than ~11s
  done
  JSON=$(cat "$TMP_JSON" 2>/dev/null)
  rm -f "$TMP_JSON" "$TMP_JSON.done"
else
  JSON=$(sh "$MODDIR/bin/get_stats.sh")
  buzz 60
fi

get_j() {
  echo "$JSON" | awk -v k="\"$1\":" '
    index($0, k) {
      sub(/^[^:]*:[[:space:]]*"?/, "")
      sub(/"?,?[[:space:]]*$/, "")
      print
      exit
    }'
}

CAP=$(get_j capacity); [ -z "$CAP" ] && CAP="--"
STATUS=$(get_j status | tr '[:lower:]' '[:upper:]'); [ -z "$STATUS" ] && STATUS="UNKNOWN"
TECH=$(get_j chg_tech); [ -z "$TECH" ] && TECH="BMS"
VOLT=$(get_j voltage_v); [ -z "$VOLT" ] && VOLT="--"
PACK_V=$(get_j pack_voltage_v); [ -z "$PACK_V" ] && PACK_V="--"
CURR=$(get_j current_a); [ -z "$CURR" ] && CURR="--"
PWR=$(get_j power_w); [ -z "$PWR" ] && PWR="0"
TEMP=$(get_j temp_c); [ -z "$TEMP" ] && TEMP="--"
FCC=$(get_j fcc_mah); [ -z "$FCC" ] && FCC="--"
DES=$(get_j design_mah); [ -z "$DES" ] && DES="4500"
RM=$(get_j rem_mah); [ -z "$RM" ] && RM="--"
CYC=$(get_j cycles); [ -z "$CYC" ] && CYC="--"
OEM=$(get_j oem_soh); [ -z "$OEM" ] && OEM="--"
BMS_H=$(get_j bms_health); [ -z "$BMS_H" ] && BMS_H="--"
EST_WH=$(get_j est_full_wh); [ -z "$EST_WH" ] && EST_WH="0"
DES_WH=$(get_j design_wh); [ -z "$DES_WH" ] && DES_WH="17.41"
SCN_H=$(get_j scene_health); [ -z "$SCN_H" ] && SCN_H="--"
SESS_WH=$(get_j session_wh); [ -z "$SESS_WH" ] && SESS_WH="0.000"
SESS_DC=$(get_j session_delta_cap); [ -z "$SESS_DC" ] && SESS_DC="0"
AUTH=$(get_j auth)
IS_DUAL=$(get_j is_dual_cell)

AUTH_TXT="BMS"
[ "$AUTH" = "1" ] && AUTH_TXT="AUTH OK"

TANK_INFO=$(awk -v e="$EST_WH" -v d="$DES_WH" -v p="$PWR" -v dual="$IS_DUAL" '
BEGIN {
  ratio = (d > 0) ? e / d : 0;
  if (ratio < 0) ratio = 0;
  if (ratio > 1) ratio = 1;
  lit = int(ratio * 20 + 0.5);
  bar = "";
  for (i = 0; i < 20; i++) {
    bar = bar (i < lit ? "●" : "○");
  }
  pct = int(ratio * 100 + 0.5);
  abs_p = (p < 0) ? -p : p;
  pack_p = abs_p * (dual == 1 ? 2 : 1);
  printf "%s %d %.1f", bar, pct, pack_p;
}')

DOT_BAR=$(echo "$TANK_INFO" | awk '{print $1}')
TANK_PCT=$(echo "$TANK_INFO" | awk '{print $2}')
PACK_W=$(echo "$TANK_INFO" | awk '{print $3}')


# REAL BATTERY HEALTH = bms_health, 2 decimals: the exact figure the WebUI shows (e.g. 77.07)
HEALTH_TXT=$(awk -v h="$BMS_H" 'BEGIN{ h += 0; if (h < 0) h = 0; if (h > 99.99) h = 99.99; printf "%05.2f", h }')
H_INT=${HEALTH_TXT%.*}; H_INT=${H_INT#0}
case "$H_INT" in ''|*[!0-9]*) H_INT=0 ;; esac
if   [ "$H_INT" -ge 90 ]; then RATING="EXCELLENT"
elif [ "$H_INT" -ge 80 ]; then RATING="GOOD"
elif [ "$H_INT" -ge 70 ]; then RATING="FAIR"
elif [ "$H_INT" -ge 60 ]; then RATING="POOR"
else RATING="CRITICAL"; fi
CYC_WARN=""
case "$CYC" in ''|*[!0-9]*) ;; *) [ "$CYC" -ge 1000 ] && CYC_WARN=1 ;; esac
C1=$(printf '%s' "$HEALTH_TXT" | cut -c1); C2=$(printf '%s' "$HEALTH_TXT" | cut -c2)
C3=D
C4=$(printf '%s' "$HEALTH_TXT" | cut -c4); C5=$(printf '%s' "$HEALTH_TXT" | cut -c5)
C6=P

if [ "$ANIM" = "1" ]; then
  # 1) glitch: the 100% breaks apart from the right (1 step = 1 tick), then dissolves
  FSTR="100P"
  GK=1; while [ "$GK" -le 8 ]; do
    buzz 8; frame "$F" 100 3 hgl "$GK"; F=$(( F + 1 )); GK=$(( GK + 1 )); sleep 0.06
  done
  GK=1; while [ "$GK" -le 5 ]; do
    buzz 6; frame "$F" 100 3 hdis "$GK"; F=$(( F + 1 )); GK=$(( GK + 1 )); sleep 0.07
  done
  # 2) a single dot blinks twice, then stays on
  for _b in 1 2; do
    buzz 20; frame "$F" 100 3 dot 1; F=$(( F + 1 )); sleep 0.23
    frame "$F" 100 3 dot 0; F=$(( F + 1 )); sleep 0.2
  done
  buzz 20; frame "$F" 100 3 dot 1; F=$(( F + 1 )); sleep 0.3
  # 3) reveal: the real health value grows out of the centre, bar fills to 100%
  frame "$F" 96 3 reveal 1; buzz 30; F=$((F+1)); sleep 0.12
  frame "$F" 98 3 reveal 2; buzz 30; F=$((F+1)); sleep 0.12
  frame "$F" 100 4 reveal 3; buzz 60; F=$((F+1)); sleep 0.12
  # 4) locked: double-tap confirm
  frame "$F" 100 4 final; buzz 70; F=$((F+1)); sleep 0.15
  buzz 110; sleep 0.40
  frame "$F" 100 4 final; sleep 0.45
fi

report_classic() {
echo ""
echo "╔════════════════════════════════════╗"
echo "║     OP DEVICE POWER DIAGNOSTIC     ║"
echo "╚════════════════════════════════════╝"
echo ""
echo "[ INIT ] Loading power subsystem..."
echo "[ INIT ] Mounting battery interface..."
echo "[ SCAN ] Reading fuel gauge..."
echo "[ SCAN ] Verifying charge cycles..."
echo "[ SCAN ] Analyzing cell degradation..."
echo "[ OK   ] Data acquisition complete"
echo ""
echo "══════════════════════════════════════"
printf " FCC (Current Capacity) : %s mAh\n" "$FCC"
printf " Design Capacity        : %s mAh\n" "$DES"
printf " Charge Cycles          : %s\n" "$CYC"
printf " OEM SOH                : %s %%\n" "$OEM"
echo "══════════════════════════════════════"
printf " REAL BATTERY HEALTH    : %s %%\n" "$HEALTH_TXT"
printf " CONDITION RATING       : %s\n" "$RATING"
if [ -n "$CYC_WARN" ]; then
  echo ""
  echo "[ WARN ] High cycle count detected"
  echo "         Battery aging accelerated"
fi
echo ""
echo "══════════════════════════════════════"
echo " STATUS : DIAGNOSTIC COMPLETE"
echo "══════════════════════════════════════"
echo ""
}

report_nothing() {
echo "● PWR·DIAG // $VER"
echo "  OPLUS BMS • 25x25 GLYPH ENGINE"
echo "  AUTHOR // JOE"
echo "· · · · · · · · · · · · · · · · ·"
echo "● READY   Pure signal locked"
echo "· · · · · · · · · · · · · · · · ·"
echo ""
echo "REAL BATTERY HEALTH"
printf "▶ %s%%   [%s • %s]\n" "$SCN_H" "$STATUS" "$TECH"
printf "CHARGE LEVEL : %s%% (%s CYC)\n" "$CAP" "$CYC"
echo ""
printf "%-10s %-10s %-10s\n" "SCENE WH" "BMS FCC" "OEM SOH"
printf "%-10s %-10s %-10s\n" "${SCN_H}%" "${BMS_H}%" "${OEM}%"
printf "%-10s %-10s %-10s\n" "${EST_WH} Wh" "${FCC} mAh" "$AUTH_TXT"
echo "· · · · · · · · · · · · · · · · ·"
if [ "$IS_DUAL" = "1" ]; then printf "POWER   : %s W (2 x %s W cell)\n" "$PACK_W" "$PWR"; else printf "POWER   : %s W\n" "$PWR"; fi
printf "FLOW    : %s A @ %s V (%s V pack)\n" "$CURR" "$VOLT" "$PACK_V"
printf "THERMAL : %s C\n" "$TEMP"
printf "COULOMB : %s / %s mAh\n" "$RM" "$DES"
echo "· · · · · · · · · · · · · · · · ·"
echo "WATT-HOUR (WH) CAPACITY TANK"
printf "%s %s%%\n" "$DOT_BAR" "$TANK_PCT"
printf "Usable  : %s / %s Wh\n" "$EST_WH" "$DES_WH"
printf "Session : +%s Wh (+%s%%)\n" "$SESS_WH" "$SESS_DC"
echo "· · · · · · · · · · · · · · · · ·"
echo "\"Precision telemetry, stripped"
echo " to pure signal.\""
echo "VIBE-NOTHING-UI • BY JOE"
echo ""
}

# Final report style. Default = OP DEVICE POWER DIAGNOSTIC layout.
# REPORT_STYLE=nothing in /data/adb/oplus_batt_pro/config.env gives the dot-matrix (Nothing) report.
report() {
  if [ "$REPORT_STYLE" = "nothing" ]; then report_nothing; else report_classic; fi
}

# The report screen is no longer shown: the scan animation hands straight over to the WebUI.
# (If the WebUI cannot be opened, the report is printed below as a fallback.)


# ---- fallback tail: the report is printed when the WebUI could not be opened ----
report
if [ "$WEB_TRIED" = "1" ]; then
  echo "WebUI auto-open failed."
  echo "screen owner : ${FGP:-unknown}"
  echo "last attempt : $W_LAST"
  echo "log          : $WLOG"
fi
