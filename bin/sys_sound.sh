#!/system/bin/sh
# sys_sound.sh - copies the phone's OWN default UI sounds into the WebUI (webroot/snd), so the run process plays the
# same tick / confirm sounds as the system instead of synthesised beeps. Runs once at install and again at boot if the
# files are missing; nothing stays resident. Usage: sh sys_sound.sh [webroot dir]
OUT="${1:-${0%/*}/../webroot}/snd"
mkdir -p "$OUT" 2>/dev/null || exit 0
pick() {   # pick <out name> <candidate file names...>  : first match wins, searched in every media root
  _o="$1"; shift
  [ -s "$OUT/$_o" ] && return 0
  for _n in "$@"; do
    for _r in /my_product /my_bigball /my_heytap /my_region /my_stock /my_carrier /product /system_ext /system /vendor; do
      for _s in media/audio/ui media/audio/ui/Effect media/audio/notifications; do
        [ -s "$_r/$_s/$_n" ] && { cp -f "$_r/$_s/$_n" "$OUT/$_o" 2>/dev/null && return 0; }
      done
    done
  done
  return 1
}
pick tick.ogg Effect_Tick.ogg KeypressStandard.ogg Effect_Tick.wav KeypressDelete.ogg
pick done.ogg ChargingStarted.ogg Unlock.ogg Lock.ogg camera_click.ogg
chmod 0644 "$OUT"/* 2>/dev/null
exit 0
