#!/system/bin/sh
DATA_DIR="/data/adb/oplus_batt_pro"
if [ -r "$DATA_DIR/daemon.pid" ]; then
  read -r PID < "$DATA_DIR/daemon.pid"
  [ -n "$PID" ] && grep -q pwr_daemon "/proc/$PID/cmdline" 2>/dev/null && kill "$PID" 2>/dev/null && sleep 1
fi
rm -rf "$DATA_DIR"
