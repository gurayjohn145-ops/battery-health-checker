#!/system/bin/sh
VER=$(grep -m1 '^version=' "$MODPATH/module.prop" | cut -d= -f2)
ui_print ""
ui_print "● BATTERY HEALTH CHECKER // $VER"
ui_print "  VIBE-NOTHING-UI • BY JOE"
ui_print "· · · · · · · · · · · · · · · · ·"

set_perm_recursive "$MODPATH" 0 0 0755 0644
for _f in service.sh action.sh uninstall.sh; do set_perm "$MODPATH/$_f" 0 0 0755; done
set_perm_recursive "$MODPATH/bin" 0 0 0755 0755

ui_print "▸ Copying system UI sounds..."
sh "$MODPATH/bin/sys_sound.sh" "$MODPATH/webroot" >/dev/null 2>&1

# The installed version keeps logging until the reboot, so nothing is lost in between. After the
# reboot the old logs are repaired once (originals: /data/adb/oplus_batt_pro/backup_v510).
[ -d /data/adb/oplus_batt_pro ] && ui_print "▸ Existing history will be kept and repaired"
ui_print "▸ Two designs: WebUI > SETTINGS > Interface > NOTHING or GLASS"
ui_print "● REBOOT to activate, then tap Action or open the WebUI."
ui_print ""
