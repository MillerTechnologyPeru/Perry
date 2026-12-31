#!/bin/sh
# Launch Intel Keka with the single local archive passed by the desktop.
set -eu
self=$(readlink -f "$0")
: "${PERRY_ROOT:=$(cd "$(dirname "$self")/../../../.." && pwd)}"
: "${GAME:=$HOME/Applications/Keka.app}"
: "${PERRY_OS_VERSION:=14.5}"
export PERRY_OS_VERSION SDL_APP_ID=com.aone.keka
export LD_LIBRARY_PATH="$PERRY_ROOT/.build/debug${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
unset PERRY_APPKIT_OPEN
case $# in
    0) ;;
    1)
        # AppKit uses colons to separate paths in PERRY_APPKIT_OPEN.
        case $1 in
            *:*) echo "Keka cannot receive a path containing a colon" >&2; exit 2 ;;
        esac
        [ -f "$1" ] || { echo "Expected a local archive: $1" >&2; exit 2; }
        export PERRY_APPKIT_OPEN="$1"
        ;;
    *) echo "Usage: $0 [archive]" >&2; exit 2 ;;
esac
exec "$PERRY_ROOT/.build/debug/perry" "$GAME"
