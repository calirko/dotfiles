#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

(
  flock -n 9 || exit 0

  if eww active-windows | tr ' ' '\n' | grep -qx "menu_overlay"; then
    eww close menu_overlay
    "$SCRIPT_DIR/scrim.sh" close menu
    eww update menu-open=false
  else
    # Not over wofi (or while it's starting): two overlays opening their
    # scrims at once can wedge the eww daemon.
    if pgrep -x wofi >/dev/null || pgrep -f 'hypr/scripts/wofi\.sh' >/dev/null; then
      exit 0
    fi
    # Everything in parallel: the open is what the user is waiting on.
    eww update cal-month="$(date +%-m)" cal-year="$(date +%Y)" menu-open=true &
    "$SCRIPT_DIR/scrim.sh" open menu &
    local_screen=$("$SCRIPT_DIR/get-screen.sh")
    # timeout: a hung open would keep holding the lock, and then neither
    # SUPER+X nor Escape could close the menu.
    timeout 3 eww open menu_overlay --screen "$local_screen" &
    wait
  fi
) 9>/tmp/eww-menu.lock
