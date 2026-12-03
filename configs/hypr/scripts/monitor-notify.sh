#!/usr/bin/env bash
set -uo pipefail
export LC_ALL=C

# Notify when monitors are plugged in or out. Called by monitors-changed.sh
# (already coalesced, so a dock unplug gives one notification, not one per
# monitor) and once at startup with --init to record the current set.
#
# Compares against `hyprctl monitors all`, which still lists disabled
# monitors, so closing the lid (eDP disabled, not removed) stays quiet.

STATE="${XDG_RUNTIME_DIR:-/tmp}/monitors-connected"
ICON="$HOME/.config/mako/icons/light/monitor.svg"
NOTIFY_TIMEOUT=5000

# One line per monitor: "<connector>\t<label>", label like "Samsung LF24T35"
current() {
    hyprctl monitors all -j 2>/dev/null | jq -r '.[] |
        [.name,
         (if (.name | startswith("eDP")) then "Built-in display"
          else ([(.make | split(" ")[0]), .model] | map(select(. != "")) | join(" "))
          end)] | @tsv' | sort
}

now=$(current)
[[ -z "$now" ]] && exit 0

if [[ "${1:-}" == "--init" || ! -f "$STATE" ]]; then
    echo "$now" > "$STATE"
    exit 0
fi

before=$(cat "$STATE")
echo "$now" > "$STATE"

# "<label> (<connector>)" for lines only in the first set, joined by newlines
diff_labels() {
    comm -23 <(sort <<< "$1") <(sort <<< "$2") | awk -F'\t' 'NF { print $2 " (" $1 ")" }'
}

added=$(diff_labels "$now" "$before")
removed=$(diff_labels "$before" "$now")

if [[ -n "$added" ]]; then
    title="Display connected"
    (( $(wc -l <<< "$added") > 1 )) && title="Displays connected"
    notify-send -i "$ICON" -t "$NOTIFY_TIMEOUT" "$title" "$added"
fi

if [[ -n "$removed" ]]; then
    title="Display disconnected"
    (( $(wc -l <<< "$removed") > 1 )) && title="Displays disconnected"
    notify-send -i "$ICON" -t "$NOTIFY_TIMEOUT" "$title" "$removed"
fi
