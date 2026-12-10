#!/bin/sh
# Dusk control script. The on-screen app calls this as root through Homebrew Channel.
#   status | set k=v.. | preview <warmth> <seconds> [bedmix] | restore | zip <ZIP> | skipbed [on|off|toggle] | start | stop
D=$(cd "$(dirname "$0")" && pwd)
. "$D/dusk-lib.sh"
VER=$(grep -o '"version": *"[^"]*"' "$D/../appinfo.json" 2>/dev/null | head -n1 | sed 's/.*: *"//; s/"//')
MODES="vivid normal eco cinema sports game filmMaker expert1 expert2 photo hdrVivid hdrStandard hdrCinemaBright hdrCinema hdrGame hdrFilmMaker dolbyHdrVivid dolbyHdrStandard dolbyHdrCinemaBright dolbyHdrCinema dolbyHdrGame"

wake(){ touch "$RUN/reload"; p=$(cat "$RUN/daemon.pid" 2>/dev/null); [ -n "$p" ] && kill -USR1 "$p" 2>/dev/null; }
cfg_set(){ # key value
  grep -v "^$1=" "$CFG" 2>/dev/null > "$CFG.t"; echo "$1='$2'" >> "$CFG.t"; mv "$CFG.t" "$CFG"
}
toast(){ luna-send -n 1 luna://com.webos.notification/createToast "{\"sourceId\":\"io.github.bniels48.dusk\",\"message\":\"$1\"}" >/dev/null 2>&1; }

case "$1" in
status)
  load_cfg; calc_sched 1
  [ -f "$RUN/status" ] && . "$RUN/status"
  printf '{"v":"%s","config":{' "$VER"
  n=0
  if [ -f "$CFG" ]; then while IFS= read -r line; do
    k=${line%%=*}; v=${line#*=}; v=${v#\'}; v=${v%\'}
    [ -n "$k" ] || continue
    [ $n -gt 0 ] && printf ','; printf '"%s":"%s"' "$k" "$v"; n=$((n+1))
  done < "$CFG"; fi
  printf '},"status":{"warmth":%s,"phase":"%s","bedmix":%s,"sunset":"%s","sunrise":"%s","skip":%s,"preview":%s,"active":%s,"live":"%s","tz":"%s","daemon":%s,"error":""},' \
    "${warmth:-0}" "${phase:-day}" "${bedmix:-0}" "$S_sunset" "$S_sunrise" "${skip:-0}" "${preview:-0}" "${active:-0}" "$live" "$(date +%Z)" \
    "$( [ -f "$RUN/daemon.pid" ] && kill -0 "$(cat "$RUN/daemon.pid")" 2>/dev/null && echo true || echo false )"
  printf '"modes":['; n=0; for m in $MODES; do [ $n -gt 0 ] && printf ','; printf '"%s"' "$m"; n=$((n+1)); done; printf '],"curve":['
  i=0; while [ $i -lt 96 ]; do eval "c=\$S_c$i"; [ $i -gt 0 ] && printf ','; printf '%s' "${c:-0}"; i=$((i+1)); done
  printf ']}\n' ;;
set)
  shift
  for kv in "$@"; do
    k=${kv%%=*}; v=${kv#*=}; k=$(echo "$k" | tr '.' '_')
    case "$k" in ''|*[!A-Za-z0-9_]*) echo "bad key"; exit 1;; esac
    case "$v" in *[!A-Za-z0-9:._-]*) echo "bad value"; exit 1;; esac
    cfg_set "$k" "$v"
  done
  wake; echo ok ;;
preview)
  echo "${2:-50} $(( $(date +%s) + ${3:-15} )) ${4:-0}" > "$RUN/preview"; wake; echo ok ;;
restore)
  cfg_set enabled 0; rm -f "$RUN/preview"; restore_all; wake; echo ok ;;
zip)
  z=$2; case "$z" in [0-9][0-9][0-9][0-9][0-9]) ;; *) echo "bad zip"; exit 1;; esac
  r=$(grep -m1 "^$z " "$D/zips.txt")
  [ -n "$r" ] || { echo "notfound"; exit 1; }
  set -- $r; cfg_set zip "$1"; cfg_set lat "$2"; cfg_set lon "$3"; cfg_set sched sun; wake; echo "ok $2 $3" ;;
skipbed)
  load_cfg
  case "$2" in on) skip=1;; off) skip=0;; *) if [ "$skip" = 1 ]; then skip=0; else skip=1; fi;; esac
  save_state; wake
  if [ "$bedon" != 1 ]; then toast "Dusk: bedtime is turned off"
  elif [ "$skip" = 1 ]; then toast "Dusk: staying at night warmth tonight"
  else toast "Dusk: bedtime is back on"; fi
  echo "skip=$skip" ;;
start) sh "$D/dusk-init.sh" ;;
setup)
  chmod 755 "$D"/*.sh 2>/dev/null
  mkdir -p /var/lib/dusk /var/lib/webosbrew/init.d
  ln -sf "$D/dusk-init.sh" /var/lib/webosbrew/init.d/70-dusk
  sh "$D/dusk-init.sh" >/dev/null 2>&1 &
  echo ok ;;
stop)
  for p in /proc/[0-9]*; do
    n=${p#/proc/}; [ "$n" = "$$" ] && continue
    c=$(tr '\0' ' ' < "$p/cmdline" 2>/dev/null) || continue
    case "$c" in *dusk-daemon.sh*|*dusk-keys.sh*|"luna-send -i"*getSystemSettings*) kill "$n" 2>/dev/null;; esac
  done 2>/dev/null; rm -f "$RUN/daemon.pid" "$RUN/keys.pid"; echo ok ;;
*) echo "usage: status | set k=v | preview W SECS | restore | zip ZIP | skipbed [on|off|toggle] | start | stop" ;;
esac
