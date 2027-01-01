#!/system/bin/sh
# Starts the logger if it is not running. Safe to call at any time.
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
. "$SCRIPT_DIR/lib_common.sh"
is_daemon_alive && exit 0

# Keep the persistent copy in step. New file + rename: a shell that is still reading the
# old script must never see its file change underneath it.
if [ "$SCRIPT_DIR" != "$DATA_DIR/bin" ]; then
  mkdir -p "$DATA_DIR/bin" 2>/dev/null
  for _f in "$SCRIPT_DIR"/*.sh; do
    _b=${_f##*/}
    cmp -s "$_f" "$DATA_DIR/bin/$_b" 2>/dev/null && continue
    cp -f "$_f" "$DATA_DIR/bin/$_b.new" 2>/dev/null && chmod 0755 "$DATA_DIR/bin/$_b.new" && mv -f "$DATA_DIR/bin/$_b.new" "$DATA_DIR/bin/$_b"
  done
fi
D="$DATA_DIR/bin/pwr_daemon.sh"; [ -f "$D" ] || D="$SCRIPT_DIR/pwr_daemon.sh"

if command -v setsid >/dev/null 2>&1; then setsid sh "$D" </dev/null >/dev/null 2>&1 &
elif command -v nohup >/dev/null 2>&1; then nohup sh "$D" </dev/null >/dev/null 2>&1 &
else (trap '' HUP; sh "$D" </dev/null >/dev/null 2>&1) & fi
exit 0
