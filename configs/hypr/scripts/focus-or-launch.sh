#!/usr/bin/env bash
set -euo pipefail

# App launcher binds: focus the app's window if one is open, start it if not.
# With several windows of the app, the first press goes to the most recently
# used one and each press after that cycles to the next.
#
# Usage: focus-or-launch.sh CLASS_REGEX COMMAND...
#   CLASS_REGEX is matched against the window class (hyprctl clients).
#   Windows parked by show-desktop.sh are skipped.

class="${1:?class regex}"
shift
(( $# )) || { echo "usage: focus-or-launch.sh CLASS_REGEX COMMAND..." >&2; exit 1; }

# Matching windows, most recently focused first.
addrs=$(hyprctl clients -j | jq -r --arg c "$class" '
  [.[] | select((.class | test("^(" + $c + ")$")) and .workspace.name != "special:desktop_hidden")]
  | sort_by(.focusHistoryID) | .[].address')

if [[ -z "$addrs" ]]; then
  exec setsid -f sh -c "$*" >/dev/null 2>&1
fi

mapfile -t list <<<"$addrs"
target="${list[0]}"

# Already on one of them: step to the next, oldest wraps back to the newest.
active=$(hyprctl activewindow -j | jq -r '.address // empty')
if [[ "$active" == "$target" ]] && (( ${#list[@]} > 1 )); then
  target="${list[-1]}"
fi

hyprctl dispatch "hl.dsp.focus({ window = \"address:$target\" })" >/dev/null
