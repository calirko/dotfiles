#!/usr/bin/env bash

EVENTS="$(dirname "$0")/hypr-events.sh"

# The SUPER + S scratch plane (see hyprland.lua). Special workspaces have
# negative ids, so they're reported separately from the numbered list.
SPECIAL="special:magic"

# Workspaces aren't pinned to monitors, so the bar only shows the stack on
# its own monitor (get-screen.sh name), and "active" is that monitor's
# active workspace even while another monitor has focus.
#
# This runs on every workspace event, so in the middle of the slide
# animation. Keep it cheap: the bar's monitor is only looked up again when
# monitors come or go, and one jq call builds the whole payload (was 7
# processes, ~55 ms per event; now 3).
BAR_MON=""
refresh_bar_monitor() {
    BAR_MON=$("$(dirname "$0")/get-screen.sh" name 2>/dev/null)
}

get_workspace_data() {
    jq -nc --arg m "$BAR_MON" --arg n "$SPECIAL" \
        --argjson ws "$(hyprctl workspaces -j)" --argjson mons "$(hyprctl monitors -j)" '
        (if $m == "" then $mons[0].name else $m end) as $mon
        | {
            workspaces: ([$ws[] | select(.id > 0 and .monitor == $mon) | {id: .id, windows: .windows}] | sort_by(.id)),
            active: ([$mons[] | select(.name == $mon) | .activeWorkspace.id][0] // 1),
            special: {
              windows: ([$ws[] | select(.name == $n) | .windows] | add // 0),
              shown: any($mons[]; .specialWorkspace.name == $n)
            }
          }'
}

refresh_bar_monitor
get_workspace_data

"$EVENTS" | while IFS= read -r event; do
    case "$event" in
        "monitoradded>>"*|"monitorremoved>>"*)
            refresh_bar_monitor
            get_workspace_data
            ;;
        "workspace>>"*|"focusedmon>>"*|"createworkspace>>"*|"destroyworkspace>>"*|"moveworkspace>>"*|"openwindow>>"*|"closewindow>>"*|"movewindow>>"*|"activespecial>>"*)
            get_workspace_data
            ;;
    esac
done
