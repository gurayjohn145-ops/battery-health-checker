#!/system/bin/sh
# chglimit.sh - command line for the charging limit:  restore | diag
DATA_DIR="${DATA_DIR:-/data/adb/oplus_batt_pro}"; SYS_ROOT="${SYS_ROOT:-/sys}"
SELF="${0%/*}"
. "$SELF/chglimit_lib.sh"
case "$1" in
  restore) cl_enable_all; CL_HELD=0; CL_NODE=""; CL_UNV=0; cl_save; echo "OK charging handed back to the phone" ;;
  diag)    NOW_TS=$(date +%s); cl_diag; cat "$CL_DIAG" ;;
  *)       echo "usage: chglimit.sh restore|diag" ;;
esac
