#!/system/bin/sh
MODDIR=${0%/*}
DATA_DIR="/data/adb/oplus_batt_pro"

until [ "$(getprop sys.boot_completed)" = "1" ]; do sleep 3; done
sleep 10

# Fresh copy of the scripts: removes the ones that no longer exist in this version
mkdir -p "$DATA_DIR/bin" 2>/dev/null
rm -f "$DATA_DIR/bin/"*.sh "$DATA_DIR/bin/"*.new 2>/dev/null
cp -f "$MODDIR/bin/"*.sh "$DATA_DIR/bin/" 2>/dev/null
chmod 0755 "$DATA_DIR/bin/"*.sh 2>/dev/null
rm -rf "$DATA_DIR/"*.tmp "$DATA_DIR/".*.lock "$DATA_DIR/apps.lock" "$DATA_DIR/daemon.pid" 2>/dev/null   # leftovers of a hard power-off

# One-time repair of the v5.0 / v5.1 logs, then the logger
sh "$DATA_DIR/bin/migrate_v520.sh" >/dev/null 2>&1
for _jf in drain.json apps.json live_stats.json; do
  [ -s "$DATA_DIR/$_jf" ] && cp -f "$DATA_DIR/$_jf" "$MODDIR/webroot/$_jf" 2>/dev/null
done
sh "$DATA_DIR/bin/start_daemon.sh" >/dev/null 2>&1
[ -s "$MODDIR/webroot/snd/tick.ogg" ] || sh "$MODDIR/bin/sys_sound.sh" "$MODDIR/webroot" >/dev/null 2>&1
