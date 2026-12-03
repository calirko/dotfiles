#!/usr/bin/env bash
set -uo pipefail

# Move every workspace 1-10 to the monitor that owns it (workspace-slots.sh).
# Run when the monitor set changes, since the split depends on how many
# monitors are active. Focus returns to the workspace that had it.

source "$(dirname "$0")/workspace-slots.sh"

map=$(slots)
[[ "$map" == "[]" ]] && exit 0
active=$(hyprctl activeworkspace -j | jq '.id')

moved=0
while read -r id mon; do
  owner=$(jq -r --argjson id "$id" '.[$id - 1]' <<<"$map")
  if [[ "$mon" != "$owner" ]]; then
    hyprctl dispatch "hl.dsp.workspace.move({ workspace = \"$id\", monitor = \"$owner\" })" >/dev/null
    moved=1
  fi
done < <(hyprctl workspaces -j | jq -r '.[] | select(.id >= 1 and .id <= 10) | "\(.id) \(.monitor)"')

if (( moved )) && [[ "$active" =~ ^[0-9]+$ ]] && (( active > 0 )); then
  hyprctl dispatch "hl.dsp.focus({ workspace = \"$active\" })" >/dev/null
fi
