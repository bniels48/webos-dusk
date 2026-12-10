# Shared helpers for Dusk (sourced by the daemon and the ctl script). BusyBox ash.
LIB=/var/lib/dusk
RUN=/tmp/dusk
CFG=$LIB/config
STATE=$LIB/state
LOG=$LIB/dusk.log
mkdir -p "$LIB/orig" "$RUN" 2>/dev/null

SK="whiteBalanceMethod whiteBalanceColorTemperature colorTemperature whiteBalanceRedGain whiteBalanceGreenGain whiteBalanceBlueGain whiteBalanceRedOffset whiteBalanceGreenOffset whiteBalanceBlueOffset backlight"
KJ='"whiteBalanceMethod","whiteBalanceColorTemperature","colorTemperature","whiteBalanceRedGain","whiteBalanceGreenGain","whiteBalanceBlueGain","whiteBalanceRedOffset","whiteBalanceGreenOffset","whiteBalanceBlueOffset","backlight"'
SETTINGS=luna://com.webos.settingsservice

log(){ echo "$(date '+%m-%d %H:%M:%S') $*" >> "$LOG"; [ -f "$LOG" ] && [ "$(wc -c < "$LOG")" -gt 60000 ] && tail -n 200 "$LOG" > "$LOG.t" && mv "$LOG.t" "$LOG"; }

# defaults, then the saved config on top
load_cfg(){
  enabled=0; sched=fixed; start=19:00; end=07:00; bedon=1; bed=22:30
  day=0; night=50; bedl=100; ramp=45; hdr=0; fm=1; fmgame=0; dim=1; dimlvl=50; nlvl=0
  zip=; lat=0; lon=0
  [ -f "$CFG" ] && . "$CFG"
  skip=0; [ -f "$STATE" ] && . "$STATE"
}
save_state(){ echo "skip=$skip" > "$STATE"; }

hm2min(){ echo "$1" | awk -F: '{printf "%d", $1*60 + $2}'; }
jv(){ grep -o "\"$1\":\"\\?[^\",}]*" | head -n1 | sed 's/^[^:]*:"\{0,1\}//'; }

# current picture row as "input mode"
live_row(){
  j=$(luna-send -n 1 $SETTINGS/getSystemSettings '{"category":"picture","keys":["pictureMode"]}' 2>/dev/null)
  i=$(echo "$j" | jv input); m=$(echo "$j" | jv pictureMode)
  [ -n "$i" ] && [ -n "$m" ] && echo "$i $m"
}

dimj(){ echo "{\"input\":\"$1\",\"pictureMode\":\"$2\",\"_3dStatus\":\"2d\"}"; }

# print "o_key=value" lines for one row, straight from the TV
get_row(){
  j=$(luna-send -n 1 $SETTINGS/getSystemSettings "{\"category\":\"picture\",\"dimension\":$(dimj "$1" "$2"),\"keys\":[$KJ]}" 2>/dev/null)
  for k in $SK; do echo "o_$k=$(echo "$j" | jv "$k")"; done
}

# save the untouched values of a row the first time we change it. 0 = ok
cap_orig(){
  f=$LIB/orig/$1.$2
  [ -f "$f" ] && return 0
  get_row "$1" "$2" > "$f.t"
  if grep -q '^o_backlight=[0-9]' "$f.t" && grep -q '^o_whiteBalanceMethod=[0-9a-z]' "$f.t"; then mv "$f.t" "$f"; return 0; fi
  rm -f "$f.t"; log "could not read $1/$2"; return 1
}

set_row(){ # input mode json-fragment
  luna-send -n 1 $SETTINGS/setSystemSettings "{\"category\":\"picture\",\"dimension\":$(dimj "$1" "$2"),\"settings\":{$3}}" >/dev/null 2>&1
}

restore_row(){ # input mode
  track_bl "$1" "$2" 0
  f=$LIB/orig/$1.$2
  [ -f "$f" ] || return 0
  ( . "$f"
    set_row "$1" "$2" "\"whiteBalanceMethod\":\"$o_whiteBalanceMethod\",\"whiteBalanceColorTemperature\":\"$o_whiteBalanceColorTemperature\",\"colorTemperature\":$o_colorTemperature,\"whiteBalanceRedGain\":$o_whiteBalanceRedGain,\"whiteBalanceGreenGain\":$o_whiteBalanceGreenGain,\"whiteBalanceBlueGain\":$o_whiteBalanceBlueGain,\"whiteBalanceRedOffset\":$o_whiteBalanceRedOffset,\"whiteBalanceGreenOffset\":$o_whiteBalanceGreenOffset,\"whiteBalanceBlueOffset\":$o_whiteBalanceBlueOffset,\"backlight\":$o_backlight" )
  rm -f "$f" "$RUN/ap.$1.$2"
}

restore_all(){
  for f in "$LIB"/orig/*.*; do
    [ -f "$f" ] || continue
    b=${f##*/}; case "$b" in *.t) continue;; esac
    restore_row "${b%%.*}" "${b#*.}"
  done
  log "restored all rows"
}

# the user may have changed the backlight themselves since we last wrote it: take their value as the new original
track_bl(){ # input mode dimact
  [ -f "$LIB/orig/$1.$2" ] || return 0
  ab=$(cat "$RUN/abl.$1.$2" 2>/dev/null); [ -n "$ab" ] || return 0
  lb=$(luna-send -n 1 $SETTINGS/getSystemSettings "{\"category\":\"picture\",\"dimension\":$(dimj "$1" "$2"),\"keys\":[\"backlight\"]}" 2>/dev/null | jv backlight)
  if [ -n "$lb" ] && [ "$lb" != "$ab" ]; then
    sed -i "s/^o_backlight=.*/o_backlight=$lb/" "$LIB/orig/$1.$2"
    [ "$3" = 1 ] && touch "$RUN/ubl.$1.$2"
    echo "$lb" > "$RUN/abl.$1.$2"; rm -f "$RUN/ap.$1.$2"
    log "backlight set to $lb by user on $1/$2"
  fi
  [ "$3" = 0 ] && rm -f "$RUN/ubl.$1.$2"
  return 0
}

# apply a warmth level to one row.  $1 input $2 mode $3 warmth(0-100) $4 bedmix(0-1)
apply_row(){
  inp=$1; md=$2; w=$3; bm=$4
  eval "ov=\${m_$md:-auto}"
  case "$ov" in off) restore_row "$inp" "$md"; return;; auto) mult=100;; *) mult=$ov;; esac
  case "$md" in hdr*|dolby*) [ "$hdr" = 1 ] || { restore_row "$inp" "$md"; return; };; esac
  we=$(awk -v w="$w" -v m="$mult" 'BEGIN{printf "%d", w*m/100 + 0.5}')
  dimact=$(awk -v b="$bm" -v w="$w" -v dim="$dim" -v n="$nlvl" 'BEGIN{print ((dim == 1 && b > 0) || (n > 0 && w > 0)) ? 1 : 0}')
  track_bl "$inp" "$md" "$dimact"
  # daytime colors: copy Filmmaker's, except game modes keep their own unless fmgame=1
  ref=
  if [ "$fm" = 1 ]; then
    ref=filmMaker; case "$md" in hdr*) ref=hdrFilmMaker;; esac
    case "$md" in filmMaker|hdrFilmMaker|dolby*) ref=;; game|hdrGame) [ "$fmgame" = 1 ] || ref=;; esac
  fi
  if [ -z "$ref" ] && [ "$we" -eq 0 ] && [ "$dimact" = 0 ]; then restore_row "$inp" "$md"; return; fi
  cap_orig "$inp" "$md" || return
  . "$LIB/orig/$inp.$md"
  b_m=$o_whiteBalanceMethod; b_p=$o_whiteBalanceColorTemperature; b_ct=$o_colorTemperature
  b_rg=$o_whiteBalanceRedGain; b_gg=$o_whiteBalanceGreenGain; b_bg=$o_whiteBalanceBlueGain
  b_ro=$o_whiteBalanceRedOffset; b_go=$o_whiteBalanceGreenOffset; b_bo=$o_whiteBalanceBlueOffset
  bmx=$bm; [ -f "$RUN/ubl.$inp.$md" ] && bmx=0
  ol=$o_backlight
  if [ -n "$ref" ]; then
    if true; then
      fc=$RUN/fm.$inp.$ref
      if [ ! -s "$fc" ]; then
        if [ -f "$LIB/orig/$inp.$ref" ]; then cp "$LIB/orig/$inp.$ref" "$fc"; else get_row "$inp" "$ref" > "$fc"; fi
      fi
      if grep -q '^o_whiteBalanceColorTemperature=[a-z]' "$fc"; then
        . "$fc"
        b_m=$o_whiteBalanceMethod; b_p=$o_whiteBalanceColorTemperature; b_ct=$o_colorTemperature
        b_rg=$o_whiteBalanceRedGain; b_gg=$o_whiteBalanceGreenGain; b_bg=$o_whiteBalanceBlueGain
        b_ro=$o_whiteBalanceRedOffset; b_go=$o_whiteBalanceGreenOffset; b_bo=$o_whiteBalanceBlueOffset
      fi
    fi
  fi
  json=$(awk -v w="$we" -v bm="$bmx" -v dimon="$dim" -v dimlvl="$dimlvl" -v ndim="$nlvl" -v night="$night" -v bl="$ol" -v m="$b_m" -v p="$b_p" -v ct="$b_ct" \
    -v rg="$b_rg" -v gg="$b_gg" -v bg="$b_bg" -v ro="$b_ro" -v go="$b_go" -v bo="$b_bo" -f "$D/compute.awk")
  [ "$(cat "$RUN/ap.$inp.$md" 2>/dev/null)" = "$json" ] && return
  set_row "$inp" "$md" "$json"
  echo "$json" > "$RUN/ap.$inp.$md"
  echo "$json" | jv backlight > "$RUN/abl.$inp.$md"
}

# the schedule: sets S_warmth S_phase S_bedmix S_sunset S_sunrise (and S_c0..S_c95 when $1 = 1)
calc_sched(){
  tzs=$(date +%z); tzm=$(echo "$tzs" | awk '{s=(substr($0,1,1)=="-")?-1:1; printf "%d", s*(substr($0,2,2)*60+substr($0,4,2))}')
  doy=$(date +%j | sed 's/^0*//')
  nm=$(date +%H:%M:%S | awk -F: '{printf "%.3f", $1*60+$2+$3/60}')
  bm=-1; [ "$bedon" = 1 ] && bm=$(hm2min "$bed")
  eval "$(awk -v sched="$sched" -v lat="$lat" -v lon="$lon" -v doy="$doy" -v tz="$tzm" -v now="$nm" \
    -v start="$(hm2min "$start")" -v end="$(hm2min "$end")" -v bed="$bm" -v skipbed="$skip" \
    -v day="$day" -v night="$night" -v bedl="$bedl" -v ramp="$ramp" -v curve="${1:-0}" -f "$D/sched.awk" | awk '{print "S_" $1 "=\"" $2 "\""}')"
}
