#!/bin/sh
# Dusk daemon: keeps the picture warm on a schedule. Started at boot from /var/lib/webosbrew/init.d/70-dusk.
D=$(cd "$(dirname "$0")" && pwd)
. "$D/dusk-lib.sh"
exec 9>"$RUN/daemon.lock"; flock -n 9 || exit 0
echo $$ > "$RUN/daemon.pid"
prevphase=; lastkey=; sub=
trap 'kill $SP 2>/dev/null' USR1
trap 'kill $sub 2>/dev/null; rm -f "$RUN/daemon.pid"; exit 0' TERM INT
log "daemon started ($$)"
sleep 20   # let settingsservice finish booting

# wake up the moment the picture mode / input changes
( while :; do
    luna-send -i -f $SETTINGS/getSystemSettings '{"category":"picture","keys":["pictureMode"],"subscribe":true}' 2>/dev/null | while read -r line; do
      case "$line" in *'"pictureMode"'*) kill -USR1 $$ 2>/dev/null;; esac
    done
    sleep 5
  done ) 9>&- &
sub=$!

while :; do
  load_cfg
  if [ -f "$RUN/reload" ]; then rm -f "$RUN/reload" "$RUN"/fm.* "$RUN"/ap.*; lastkey=; fi
  preview=0; pw=0
  if [ -f "$RUN/preview" ]; then
    read pw until pbm < "$RUN/preview"
    if [ "$(date +%s)" -lt "${until:-0}" ]; then preview=1; else rm -f "$RUN/preview"; lastkey=; fi
  fi
  calc_sched 0
  w=${S_warmth%.*}; w=${w:-0}; bm=${S_bedmix:-0}; ph=$S_phase
  if [ "$ph" = day ] && [ -n "$prevphase" ] && [ "$prevphase" != day ] && [ "$skip" = 1 ]; then skip=0; save_state; log "new day: bedtime skip cleared"; fi
  prevphase=$ph
  if [ "$preview" = 1 ]; then w=$pw; bm=${pbm:-0}; fi
  active=0; { [ "$enabled" = 1 ] || [ "$preview" = 1 ]; } && active=1
  if [ "$active" = 0 ]; then
    if [ -n "$(ls "$LIB/orig" 2>/dev/null)" ]; then restore_all; fi
    lastkey=
  else
    key="$w:$bm:$fm:$dim:$dimlvl:$nlvl:$night:$hdr:$ramp"
    row=$(live_row)
    set -- $row
    if [ -n "$row" ]; then
      apply_row "$1" "$2" "$w" "$bm"
      if [ "$key" != "$lastkey" ]; then
        for f in "$LIB"/orig/*.*; do
          [ -f "$f" ] || continue
          b=${f##*/}; case "$b" in *.t) continue;; esac
          ri=${b%%.*}; rm_=${b#*.}
          [ "$ri $rm_" = "$row" ] && continue
          apply_row "$ri" "$rm_" "$w" "$bm"
        done
        lastkey=$key
      fi
    fi
  fi
  {
    echo "warmth=$w"; echo "phase=$ph"; echo "bedmix=$bm"; echo "sunset=$S_sunset"; echo "sunrise=$S_sunrise"
    echo "live=\"$row\""; echo "preview=$preview"; echo "skip=$skip"; echo "active=$active"; echo "at=$(date +%s)"
  } > "$RUN/status.t" && mv "$RUN/status.t" "$RUN/status"
  if [ "$preview" = 1 ]; then st=2; else st=20; fi
  sleep $st & SP=$!
  wait $SP 2>/dev/null
  sleep 0.3 2>/dev/null
done
