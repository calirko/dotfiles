# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repo is

Arch Linux + Hyprland dotfiles. The installer symlinks `configs/<name>/` → `~/.config/<name>/`, so edits in the repo take effect immediately on the live system.

## Key commands

```bash
# Install: symlink all configs and install packages from woof.json
bash install.sh

# Install without package installation
bash install.sh --skip-packages

# Remove symlinks (restores originals)
bash uninstall.sh

# Reload eww bar after changes
eww reload

# Restart eww bar from scratch
eww kill && eww daemon && ~/.config/hypr/scripts/bar.sh
```

## Architecture

### Hyprland config (`configs/hypr/hyprland.lua`)
The Hyprland config is written in **Lua** using the `hl` global API (from `hypr-lua` / hyprland's Lua bindings). The `.luarc.json` at the root configures the Lua LSP to recognize `hl` as a global and points stubs to `/usr/share/hypr/stubs`.

The file is host-aware: it branches on `/etc/hostname` to apply machine-specific monitor layouts. Shared config (keybinds, animations, window rules, env vars, autostart) lives after the hostname block.

**Workspaces** aren't pinned to monitors: each monitor keeps its own stack, ordered by id and shown as dots on the bar (bar's monitor only). Nothing ever moves a workspace to another monitor. `SUPER + 1-9/0` goes to the Nth workspace of the focused monitor's stack, opening a new one at the bottom past the end (`SHIFT` takes the window along). `SUPER + Left/Right` switches monitors and `SUPER + Up/Down` cycles the focused monitor's stack (add `SHIFT` to take the window along, `ALT` + arrows moves focus between windows); Down past the last opens a new workspace at the bottom. These binds and the 4-finger gestures run Lua functions in `hyprland.lua` (`ws_cycle`, `ws_goto`) so switches don't wait on a shell; `scripts/workspace-cycle.sh` / `workspace-goto.sh` implement the same logic for the eww bar's dots. Keep the two in sync. Workspace switches slide vertically. On `raccoon`, touchpad gestures mirror these binds: 3 fingers up/down swipes through the stack, 3 fingers left/right switches monitors, and 4 fingers takes the window along.

**Machines:**
- `raccoon`: triple monitor desktop (DP-1 primary, HDMI-A-1 secondary, laptop panel)
- `shark`: single HDMI monitor desktop

### Bar (`configs/eww/`)
The bar is built with **eww** (Elkowar's Wacky Widgets). It's a floating 48px glass rail on the left edge (7px margin), with the quick menu as a glass card beside it.

- `eww.yuck`: main widget definitions and bar window declaration
- `menu.yuck`: popup menu panel (toggled by `SUPER + X`)
- `osd.yuck`: on-screen display for volume/brightness/etc.
- `eww.scss`: all bar styles
- `scripts/`: shell scripts polled or listened to by eww widgets (workspace watcher, audio, network, brightness, weather, etc.)

The bar is spawned by `~/.config/hypr/scripts/bar.sh` on Hyprland start.

### Notification daemon: mako (`configs/mako/`)
### Launcher: wofi (`configs/wofi/`)
### Terminal: kitty (`configs/kitty/`)
### Lock screen: hyprlock + hypridle (`configs/hypr/hyprlock.conf`, `hypridle.conf`)
### Media Discord RPC: `configs/hypr/media-rpc` binary + `configs/hypr/config.json`

### Package management (`woof.json`)
Lists all packages installed via `yay`. The installer reads this with `jq` and runs `yay -S --noconfirm`.

## Theme system

Glass, grayscale. The tokens live at the top of `configs/eww/eww.scss`; wofi (`style.css`), mako (`config`, `#RRGGBBAA`), hyprlock and hyprtoolkit (`hypr/hyprtoolkit.conf`, the screen share picker) use the same values. Each glass layer needs a Hyprland `blur` + `ignore_alpha` layer rule. Note `configs/gtk-3.0/gtk.css` loads above wofi's own stylesheet, so wofi's search field is also styled there.

- **GTK apps:** `gtk-3.0/gtk.css` and `gtk-4.0/gtk.css` share one `@define-color` palette with the same tokens: a translucent window (`rgba(10,10,10,.88)`, denser than the rail because windows sit over other windows) over Hyprland's window blur, no border (`system-apps-glass` window rule sets `border_size = 0`), transparent headerbar/sidebar/view, `$on`/`$ink` accent. libadwaita's system accent is pinned in `:root` (gtk-4.0). GTK3 widget rules are scoped to `.csd`, because that file sits above eww's and wofi's own CSS. Popups are blurred via `decoration.blur.popups`. Since GTK 4.24 + Hyprland 0.57, GTK4 windows get blur only if they ask for it: `backdrop-filter: blur()` in gtk-4.0/gtk.css (ext-background-effect). Write the libadwaita color names as literal values; GTK 4.24 drops a `@define-color` that points at another named color.
- **Glass panels:** bar, quick menu and OSD are translucent black (`rgba(…, 0.74-0.78)`) over Hyprland blur (`blur` + `ignore_alpha` layer rules). The wallpaper decides the tint; the UI itself adds no color.
- **White-alpha foreground:** text, icons and fills are white at fixed alphas (`$fg` .95, `$fg-2` .68, `$fg-3` .46; fills .08/.13/.19). Don't use dark grays for text on glass.
- **"On" = inverted:** active tiles and buttons turn near-white with dark text. They use the dark icon copies in `icons/dark/`.
- **Icons:** Phosphor SVGs baked white (`icons/set-color.sh "#ffffff"`), dimmed with CSS `opacity`. When adding an icon, also put a `#161616` copy in `icons/dark/`. System notifications (bluetooth, network, VPN, battery, keyboard, power mode, monitors) use icon tiles from `configs/mako/icons/` (the eww icon on a muted 9px-rounded square, built by `make-tiles.sh`; `dark/` for critical cards), passed by path to `notify-send -i`.
- **Spacing, not lines:** no dividers between groups.
- **Shapes:** rounded rectangles (7/9/13/15/19px; inner radius ≈ outer radius minus inset, so nested shapes stay concentric). No full circles except the workspace and status dots. Hyprland window rounding is 15px (same as the rail), gaps 4/7.
- **Fonts:** Geist for UI, Geist Mono for numbers (clock, values).
