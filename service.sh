#!/system/bin/sh
MODDIR=${0%/*}
DATA_DIR="/data/adb/oplus_batt_pro"
mkdir -p "$DATA_DIR/bin" 2>/dev/null

# --- freeze / early-reboot guard ---------------------------------------------------------------------------------
# boot_guard is written at every boot and removed by the daemon after 10 minutes of stable running. If it is still there
# at the next boot (the phone froze or was restarted early) the strike counter goes up; from 2 strikes on the module starts
# in SAFE MODE: only the light battery daemon + charging limit run, the heavy per-app collector stays off.
# To leave safe mode:  rm /data/adb/oplus_batt_pro/safe_mode
_n=0
if [ -f "$DATA_DIR/boot_guard" ]; then
  read -r _n < "$DATA_DIR/boot_guard" 2>/dev/null
  case "$_n" in ''|*[!0-9]*) _n=0 ;; esac
  _n=$((_n + 1))
  [ "$_n" -ge 2 ] && touch "$DATA_DIR/safe_mode"
fi
echo "$_n" > "$DATA_DIR/boot_guard" 2>/dev/null

until [ "$(getprop sys.boot_completed)" = "1" ]; do
  sleep 2
done
sleep 15          # let the system settle before this module does anything

cp -f "$MODDIR/bin/"*.sh "$DATA_DIR/bin/" 2>/dev/null
chmod 0755 "$DATA_DIR/bin/"*.sh 2>/dev/null

# an early v4.5.4 build pushed the media volume up during a run; if one was cut short, put the saved level back
if [ -s "$DATA_DIR/vol_saved" ]; then
  read -r _v < "$DATA_DIR/vol_saved" 2>/dev/null
  case "$_v" in ''|*[!0-9]*) ;; *) cmd media_session volume --stream 3 --set "$_v" >/dev/null 2>&1 ;; esac
  rm -f "$DATA_DIR/vol_saved"
fi
rm -f "$DATA_DIR/bin/volume.sh"
[ -s "$MODDIR/webroot/snd/tick.ogg" ] || ( sh "$MODDIR/bin/sys_sound.sh" "$MODDIR/webroot" >/dev/null 2>&1 & )
sh "$DATA_DIR/bin/start_daemon.sh" >/dev/null 2>&1
( sh "$DATA_DIR/bin/get_stats.sh" >/dev/null 2>&1 || log -t OPlusBMS "Initial telemetry read failed; WebUI will show diagnostics" ) &
