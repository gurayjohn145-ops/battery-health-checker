# read_config.sh - reads KEY=value lines from config.env. Nothing in that file is ever executed: only known keys
# and plain values are taken, so a damaged or edited file can neither run a command nor stop a script.
read_config() {
  [ -r "$1" ] || return 0
  while IFS='=' read -r _k _v || [ -n "$_k" ]; do
    _k=${_k##* }; _v=${_v%%[#\; ]*}
    case "$_v" in \"*) _v=${_v#\"}; _v=${_v%%\"*} ;; \'*) _v=${_v#\'}; _v=${_v%%\'*} ;; esac
    case "$_v" in *[A-Za-z0-9.,_-][!A-Za-z0-9.,_-]) _v=${_v%?} ;; esac          # a Windows line end
    case "$_v" in ''|*[!A-Za-z0-9.,_-]*) continue ;; esac
    case "$_k" in
      DUAL_MODE|TEMP_OFFSET|DESIGN_MAH|VIBRATE|SOUND|DRAINLOG|APPSTATS|HEALTH_MODE|AUTO_WEBUI|ANIM|REPORT_STYLE|HAP_LEAD_MS|UI|GLASS)
        eval "$_k=\$_v" ;;                                                       # the key is one of the names above
    esac
  done < "$1"
  return 0
}
