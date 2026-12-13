#!/system/bin/sh
ui_print ""
ui_print "● BATTERY HEALTH CHECKER // v4.7.1"
ui_print "  VIBE-NOTHING-UI • BY JOE"
ui_print "· · · · · · · · · · · · · · · · ·"

DATA_DIR="/data/adb/oplus_batt_pro"
mkdir -p "$DATA_DIR/bin"
rm -f "$DATA_DIR/session_state.env" "$DATA_DIR/live_stats.json"

set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/action.sh" 0 0 0755
set_perm "$MODPATH/uninstall.sh" 0 0 0755
set_perm_recursive "$MODPATH/bin" 0 0 0755 0755

cp -f "$MODPATH/bin/"*.sh "$DATA_DIR/bin/" 2>/dev/null
chmod 0755 "$DATA_DIR/bin/"*.sh 2>/dev/null

ui_print "▸ Installing KernelSU WebUI bridge fix..."
chmod 0755 "$DATA_DIR/bin/"*.sh 2>/dev/null
ui_print "▸ Copying system UI sounds..."
sh "$MODPATH/bin/sys_sound.sh" "$MODPATH/webroot" >/dev/null 2>&1
ui_print "▸ Starting 1s Wh integrator daemon..."
sh "$DATA_DIR/bin/start_daemon.sh" >/dev/null 2>&1
ui_print "▸ Priming OPlus BMS telemetry cache..."
sh "$DATA_DIR/bin/get_stats.sh" >/dev/null 2>&1
ui_print "● Ready! Tap Action or open WebUI."
ui_print ""
