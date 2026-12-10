#!/bin/sh
# init.d entry (symlinked as /var/lib/webosbrew/init.d/70-dusk). Undo: rm that link and reboot.
D=$(dirname "$(readlink -f "$0")")
setsid sh "$D/dusk-daemon.sh" </dev/null >/dev/null 2>&1 &
setsid sh "$D/dusk-keys.sh" </dev/null >/dev/null 2>&1 &
exit 0
