#!/system/bin/sh
# RESET LOGS: forgets the REAL WH measurements (charge logs). Drain history has its own CLEAR.
SELF_DIR=$(cd "$(dirname "$0")" && pwd)
. "$SELF_DIR/lib_common.sh"
rm -f "$DATA_DIR/session_state.env" "$DATA_DIR/history.jsonl" "$DATA_DIR/live_stats.json" "$WEB_DIR/live_stats.json"
echo "OK"
