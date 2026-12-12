#!/system/bin/sh
DATA_DIR="/data/adb/oplus_batt_pro"
if [ -f "$DATA_DIR/daemon.pid" ]; then
  PID=$(cat "$DATA_DIR/daemon.pid" 2>/dev/null | tr -d '\r\n ')
  [ -n "$PID" ] && kill "$PID" 2>/dev/null
fi
rm -rf "$DATA_DIR"
