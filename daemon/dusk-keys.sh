#!/bin/sh
# Yellow button x3 = skip bedtime tonight (toggle). Reads the TV's remote input device directly,
# so it works on any input, not just inside an app.
D=$(cd "$(dirname "$0")" && pwd)
mkdir -p /tmp/dusk
exec 9>/tmp/dusk/keys.lock; flock -n 9 || exit 0
echo $$ > /tmp/dusk/keys.pid
DEV=/dev/input/event1   # "LGE RCU" virtual remote device
exec 3<"$DEV" || exit 1
cnt=0; last=-1000
while :; do
  l=$(dd bs=16 count=1 <&3 2>/dev/null 9>&- | od -An -v -tx1 9>&-)
  [ -n "$l" ] || { sleep 2; exec 3<"$DEV" || exit 1; continue; }
  set -- $l
  [ "$9" = 01 ] && [ "${10}" = 00 ] || continue     # EV_KEY
  [ "${13}" = 01 ] || continue                       # key down only
  [ "${12}${11}" = 0190 ] || continue                # 0x190 = KEY_YELLOW
  now=$(awk '{printf "%d", $1*100}' /proc/uptime)
  if [ $((now - last)) -gt 120 ]; then cnt=1; else cnt=$((cnt + 1)); fi
  last=$now
  if [ "$cnt" -ge 3 ]; then cnt=0; sh "$D/dusk-ctl.sh" skipbed toggle >/dev/null 2>&1 & fi
done
