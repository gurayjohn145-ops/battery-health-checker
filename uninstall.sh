#!/system/bin/sh
DATA_DIR="/data/adb/oplus_batt_pro"
# hand charging back to the phone before anything is deleted (a held limit must never outlive the module)
for _d in "$DATA_DIR/bin" "${0%/*}/bin"; do [ -f "$_d/chglimit.sh" ] && { sh "$_d/chglimit.sh" restore >/dev/null 2>&1; break; }; done
if [ -f "$DATA_DIR/daemon.pid" ]; then
  PID=$(cat "$DATA_DIR/daemon.pid" 2>/dev/null | tr -d '\r\n ')
  [ -n "$PID" ] && kill "$PID" 2>/dev/null
fi
rm -rf "$DATA_DIR"
