#!/usr/bin/env bash
set -euo pipefail

# SUPER + 1-9 / 0: go to the Nth workspace of the focused monitor's own
# stack (ordered by id, same as the bar's dots). Each monitor keeps its own
# workspaces, so a number never pulls a workspace or window to another
# screen. Past the end of the stack it opens a new workspace at the bottom
# of this monitor, like SUPER + Down past the last one.
#
# Usage: workspace-goto.sh N [focus|move]
#   move takes the focused window along (SUPER + SHIFT + N).

n="${1:?position}"
mode="${2:-focus}"

active=$(hyprctl activeworkspace -j)
cur=$(jq '.id' <<<"$active")
mon=$(jq -r '.monitor' <<<"$active")
windows=$(jq '.windows' <<<"$active")
ws=$(hyprctl workspaces -j)

target=$(jq --arg m "$mon" --argjson n "$n" '
  [.[] | select(.monitor == $m and .id > 0) | .id] | sort | .[$n - 1] // empty' <<<"$ws")

if [[ -z "$target" ]]; then
  # Already on an empty workspace: that's the new one.
  if [[ "$mode" != move ]] && (( windows == 0 )); then
    exit 0
  fi
  # Above every id in use, so it lands at the bottom of this monitor's stack.
  target=$(jq '[.[].id] | max + 1 | if . < 1 then 1 else . end' <<<"$ws")
fi

[[ "$target" == "$cur" ]] && exit 0

if [[ "$mode" == move ]]; then
  hyprctl dispatch "hl.dsp.window.move({ workspace = \"$target\" })" >/dev/null
else
  hyprctl dispatch "hl.dsp.focus({ workspace = \"$target\" })" >/dev/null
fi
