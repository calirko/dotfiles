#!/usr/bin/env bash
# Sourced by the workspace scripts. Workspaces 1-10 (keys 1-9, 0) are split
# between the active monitors left to right, in order: with two monitors the
# left one owns 1-5 and the right one 6-10; with three it's 1-4, 5-7, 8-10.
#
# slots prints a JSON array of 10 monitor names, the owner of workspace N at
# index N-1. owner_of N prints one name (empty for ids above 10, which aren't
# pinned).

slots() {
  hyprctl monitors -j | jq -c '
    [sort_by(.x, .y) | .[].name] as $m | ($m | length) as $n
    | [range(0; $n) as $k
       | range(0; (10 / $n | floor) + (if $k < (10 % $n) then 1 else 0 end))
       | $m[$k]]'
}

owner_of() {
  slots | jq -r --argjson id "$1" 'if $id >= 1 and $id <= 10 then .[$id - 1] else "" end'
}
