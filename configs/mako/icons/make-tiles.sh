#!/usr/bin/env bash
# Builds the icon tiles for system notifications (bluetooth, network, vpn,
# battery, keyboard, monitors): a Phosphor icon from eww/icons on a muted rounded
# square, like the bar's icon buttons (fill .13, radius 9).
#
# mako can't paint behind an icon itself, so the tile is baked into the SVG.
# Scripts pass these by path to notify-send -i; app notifications keep their
# own icons untouched.
#
# light/  white icon on a white-alpha tile, for the normal glass card
# dark/   #161616 icon on a dark-alpha tile, for critical (white) cards
#
# Usage: ./make-tiles.sh   (rerun after changing an eww icon)
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$HERE/../../eww/icons"

# tile name : eww icon
ICONS=(
    bluetooth:bluetooth-connected
    bluetooth-off:bluetooth-slash
    wifi:wifi-high
    wifi-off:wifi-slash
    wifi-weak:wifi-low
    ethernet:network
    ethernet-off:network-slash
    vpn:shield-check
    vpn-off:shield-slash
    battery-low:battery-low
    keyboard:keyboard
    power:speedometer
    monitor:monitor
)

SIZE=32     # mako's max-icon-size
GLYPH=18
RADIUS=9    # $r-md, the bar's icon buttons

tile() { # <out> <src> <tile fill> <tile alpha> <glyph fill> <glyph alpha>
    local body off scale
    body=$(sed -e 's/^<svg[^>]*>//' -e 's#</svg>\s*$##' "$2")
    off=$(( (SIZE - GLYPH) / 2 ))
    scale=$(awk "BEGIN { print $GLYPH / 256 }")
    cat > "$1" <<SVG
<svg xmlns="http://www.w3.org/2000/svg" width="$SIZE" height="$SIZE" viewBox="0 0 $SIZE $SIZE"><rect width="$SIZE" height="$SIZE" rx="$RADIUS" fill="$3" fill-opacity="$4"/><g transform="translate($off $off) scale($scale)" fill="$5" fill-opacity="$6">$body</g></svg>
SVG
}

mkdir -p "$HERE/light" "$HERE/dark"
for entry in "${ICONS[@]}"; do
    name=${entry%%:*} src="$SRC/${entry#*:}.svg"
    tile "$HERE/light/$name.svg" "$src" "#ffffff" 0.13 "#ffffff" 0.95
    tile "$HERE/dark/$name.svg"  "$src" "#161616" 0.10 "#161616" 1
    echo "built $name"
done
