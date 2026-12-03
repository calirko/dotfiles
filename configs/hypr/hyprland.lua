-- vars

local f = io.open("/etc/hostname", "r")
local hostname = f:read("*a"):gsub("%s+", "")
f:close()

local terminal    = "kitty"
local fileManager = "nautilus"
local menu        = "~/.config/hypr/scripts/wofi.sh --style ~/.config/wofi/style.css --allow-images --show drun"
local browser     = "zen-browser"
local ide         = "zeditor"
local kbLayout    = hostname == "shark" and "br" or "us"

-- functions

-- Per-monitor workspace stacks, run inside Hyprland so a switch fires on the
-- keypress frame. (These used to be scripts/workspace-cycle.sh and
-- workspace-goto.sh, whose bash + hyprctl + jq round-trips added ~30-40 ms
-- before the slide started. The scripts stay for the eww bar's dots.)
-- Special workspaces have a nil id in the Lua API, hence the id guards.
--
-- Workspaces aren't pinned to monitors: each monitor keeps its own stack,
-- ordered by id. A new workspace takes an id above every existing one so it
-- lands at the bottom (Hyprland's `emptym` reuses the lowest free id, which
-- could slot it in the middle).

-- This monitor's numbered workspaces, ascending (special ones are negative).
local function monitor_ws_ids(mon_name)
    local ids = {}
    for _, ws in ipairs(hl.get_workspaces()) do
        local mon = ws.monitor
        if ws.id and ws.id > 0 and mon and mon.name == mon_name then
            ids[#ids + 1] = ws.id
        end
    end
    table.sort(ids)
    return ids
end

local function new_ws_id()
    local max = 0
    for _, ws in ipairs(hl.get_workspaces()) do
        if ws.id and ws.id > max then max = ws.id end
    end
    return max + 1
end

-- mode "move" takes the focused window along, anything else just focuses.
local function ws_go(target, cur, mode)
    if not target or target == cur then return end
    if mode == "move" then
        hl.dispatch(hl.dsp.window.move({ workspace = tostring(target) }))
    else
        hl.dispatch(hl.dsp.focus({ workspace = tostring(target) }))
    end
end

-- Up / Down through the focused monitor's stack. `next` past the last opens a
-- fresh workspace as long as the current one has windows; otherwise both
-- directions wrap around.
local function ws_cycle(dir, mode)
    return function()
        local active = hl.get_active_workspace()
        if not active or not active.id or not active.monitor then return end
        local cur = active.id
        local ids = monitor_ws_ids(active.monitor.name)
        local n = #ids
        if n == 0 then return end

        local i = 1
        for k, id in ipairs(ids) do
            if id == cur then i = k end
        end

        local target
        if dir == "next" then
            if i == n then
                target = active.windows > 0 and new_ws_id() or ids[1]
            else
                target = ids[i + 1]
            end
        else
            target = ids[(i - 2) % n + 1]
        end
        ws_go(target, cur, mode)
    end
end

-- 1-9 / 0: the Nth workspace of the focused monitor's stack, so a number
-- never pulls anything to another screen. Past the end it opens a new one at
-- the bottom of this monitor.
local function ws_goto(pos, mode)
    return function()
        local active = hl.get_active_workspace()
        if not active or not active.id or not active.monitor then return end
        local cur = active.id
        local target = monitor_ws_ids(active.monitor.name)[pos]
        if not target then
            -- Already on an empty workspace: that's the new one.
            if mode ~= "move" and active.windows == 0 then return end
            target = new_ws_id()
        end
        ws_go(target, cur, mode)
    end
end

-- actual code

if hostname == "raccoon" then
    hl.monitor({
        output   = "desc:Samsung Electric Company LF24T35 HX5X803123",
        mode     = "1920x1080@74.97",
        position = "0x0",
        scale    = "1",
    })

    hl.monitor({
        output    = "desc:Samsung Electric Company LF24T35 HX5X802342",
        mode      = "1920x1080@74.97",
        position  = "1920x-180",
        scale     = "1",
        transform = 3,
    })

    hl.monitor({
        output   = "desc:BOE 0x0A2A",
        mode     = "1920x1200@60",
        position = "-1920x0",
        scale    = "1.2",
    })

    -- Lid switch handling, native (no polling daemon).
    --
    -- Plugged in + external monitor : lid close disables eDP-1, lid open re-enables it
    -- Plugged in + no external      : lid close suspends
    -- On battery (any)              : lid close suspends; timeout suspend is handled by hypridle
    --
    -- This runs synchronously as part of config evaluation, right after the
    -- monitor specs above, so a boot-with-lid-closed never lets eDP-1 come up
    -- enabled and grab the default workspace before we get a chance to turn
    -- it off -- that race is what used to strand the session behind a closed
    -- lid with no way to reach the other monitors. Switch bindings below
    -- handle the same logic on live lid events.
    local EDP_NAME  = "eDP-1"
    local EDP_MODE  = "1920x1200@60"
    local EDP_POS   = "-1920x0"
    local EDP_SCALE = "1.2"

    local function read_file(path)
        local fh = io.open(path, "r")
        if not fh then return nil end
        local content = fh:read("*a")
        fh:close()
        return content
    end

    local function lid_closed()
        for _, path in ipairs({
            "/proc/acpi/button/lid/LID0/state",
            "/proc/acpi/button/lid/LID1/state",
            "/proc/acpi/button/lid/LID/state",
        }) do
            local content = read_file(path)
            if content then return content:find("closed") ~= nil end
        end
        return false
    end

    local function on_ac()
        for _, path in ipairs({
            "/sys/class/power_supply/AC/online",
            "/sys/class/power_supply/AC0/online",
            "/sys/class/power_supply/ADP0/online",
            "/sys/class/power_supply/ADP1/online",
        }) do
            local content = read_file(path)
            if content then return content:find("1") ~= nil end
        end
        return false
    end

    -- Physical connector state straight from sysfs, not hl.get_monitors():
    -- this also has to answer correctly while the config is still being
    -- evaluated, and at that point the backend hasn't come up yet, so
    -- Hyprland's own monitor list is empty no matter what is plugged in.
    local function external_monitor_connected()
        local ls = io.popen("ls -1 /sys/class/drm 2>/dev/null")
        if not ls then return false end
        local found = false
        for entry in ls:lines() do
            local connector = entry:match("^card%d+%-(.+)$")
            if connector and not connector:match("^eDP") then
                local status = read_file("/sys/class/drm/" .. entry .. "/status")
                if status and status:find("^connected") then
                    found = true
                    break
                end
            end
        end
        ls:close()
        return found
    end

    local function reopen_bar()
        hl.dispatch(hl.dsp.exec_cmd("/home/calirko/.config/hypr/scripts/monitors-changed.sh"))
    end

    local function handle_lid_close()
        if on_ac() and external_monitor_connected() then
            hl.monitor({ output = EDP_NAME, disabled = true })
            reopen_bar()
        else
            hl.dispatch(hl.dsp.exec_cmd("systemctl suspend"))
        end
    end

    local function handle_lid_open()
        hl.monitor({
            output   = EDP_NAME,
            disabled = false,
            mode     = EDP_MODE,
            position = EDP_POS,
            scale    = EDP_SCALE,
        })
        reopen_bar()
    end

    -- Apply current lid state immediately (handles boot-with-lid-closed).
    -- Startup only ever disables eDP-1, it never suspends: booting with the
    -- lid shut used to land in handle_lid_close's suspend branch (the old
    -- external-monitor check asked Hyprland for its monitor list, which is
    -- still empty during config evaluation, so it always answered "none"),
    -- so the machine went straight back to sleep and the externals stayed
    -- black until the lid was opened and closed again.
    if lid_closed() and external_monitor_connected() then
        hl.monitor({ output = EDP_NAME, disabled = true })
    end

    hl.bind("switch:on:Lid Switch", handle_lid_close, { locked = true })
    hl.bind("switch:off:Lid Switch", handle_lid_open, { locked = true })

    hl.config({
        input = {
            touchpad = {
                natural_scroll = false,
                tap_to_click = true,
            },
        },
    })

    -- Touchpad gestures follow the SUPER + arrow binds: up / down is the
    -- workspace stack, left / right is monitors, and the fourth finger takes
    -- the focused window along (same as SHIFT).
    --
    -- Vertical because the workspaces animation is slidevert: a swipe tracks
    -- the fingers' vertical movement, so it has to be started vertically too.
    hl.gesture({
        fingers = 3,
        direction = "vertical",
        action = "workspace",
    })

    local function on_swipe(fingers, direction, action)
        hl.gesture({
            fingers = fingers,
            direction = direction,
            action = type(action) == "function" and action or function()
                hl.dispatch(action)
            end,
        })
    end

    on_swipe(3, "left", hl.dsp.focus({ monitor = "l" }))
    on_swipe(3, "right", hl.dsp.focus({ monitor = "r" }))

    on_swipe(4, "up", ws_cycle("prev", "move"))
    on_swipe(4, "down", ws_cycle("next", "move"))
    on_swipe(4, "left", hl.dsp.window.move({ monitor = "l" }))
    on_swipe(4, "right", hl.dsp.window.move({ monitor = "r" }))

    hl.bind("XF86KbdBrightnessUp", hl.dsp.exec_cmd("~/.config/hypr/scripts/kbd-backlight-notify.sh up"),
        { repeating = true })
    hl.bind("XF86KbdBrightnessDown", hl.dsp.exec_cmd("~/.config/hypr/scripts/kbd-backlight-notify.sh down"),
        { repeating = true })
    hl.on("hyprland.start", function()
        hl.dispatch(hl.dsp.exec_cmd("nmcli connection up peer_dragon_1"))
    end)
    hl.env("AQ_DRM_DEVICES", "/dev/dri/card1")
elseif hostname == "shark" then
    hl.monitor({
        output   = "desc:LG Electronics LG ULTRAGEAR 0x0004FB69",
        mode     = "1920x1080@143.98",
        position = "0x0",
        scale    = "1",
    })

    hl.config({
        input = {
            numlock_by_default = true,
        },
    })
end


-- Reopen the bar and re-apply the wallpaper whenever a monitor is physically
-- connected or disconnected. Lid-close/open (software disable) is handled by
-- the native switch bindings in the raccoon block above.
hl.on("monitor.added", function()
    hl.dispatch(hl.dsp.exec_cmd("/home/calirko/.config/hypr/scripts/monitors-changed.sh"))
end)

hl.on("monitor.removed", function()
    hl.dispatch(hl.dsp.exec_cmd("/home/calirko/.config/hypr/scripts/monitors-changed.sh"))
end)

hl.on("hyprland.start", function()
    hl.dispatch(hl.dsp.exec_cmd("gsettings set org.gnome.desktop.interface monospace-font-name 'Geist Mono 11'"))
    hl.dispatch(hl.dsp.exec_cmd("gsettings set org.gnome.desktop.interface font-name 'Geist 11'"))
    hl.dispatch(hl.dsp.exec_cmd("gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark'"))
    hl.dispatch(hl.dsp.exec_cmd("gsettings set org.gnome.desktop.interface gtk-theme 'adw-gtk3-dark'"))
    -- Text Editor repaints its window from the source style scheme, over the
    -- glass palette in gtk-4.0/gtk.css
    hl.dispatch(hl.dsp.exec_cmd("gsettings set org.gnome.TextEditor recolor-window false"))
    hl.dispatch(hl.dsp.exec_cmd("gnome-keyring-daemon --start --components=secrets"))
    hl.dispatch(hl.dsp.exec_cmd("systemctl --user start hyprpolkitagent"))
    hl.dispatch(hl.dsp.exec_cmd("systemctl --user start evolution-alarm-notify"))
    hl.dispatch(hl.dsp.exec_cmd("/home/calirko/.config/hypr/scripts/wallpaper-default.sh"))
    hl.dispatch(hl.dsp.exec_cmd("/home/calirko/.config/hypr/scripts/bar.sh"))
    hl.dispatch(hl.dsp.exec_cmd("hypridle"))
    hl.dispatch(hl.dsp.exec_cmd("easyeffects --gapplication-service"))
    hl.dispatch(hl.dsp.exec_cmd("wl-paste --type text --watch cliphist store"))
    hl.dispatch(hl.dsp.exec_cmd("wl-paste --type image --watch cliphist store"))
    hl.dispatch(hl.dsp.exec_cmd("/home/calirko/.config/hypr/scripts/network-notify.sh"))
    hl.dispatch(hl.dsp.exec_cmd("/home/calirko/.config/hypr/scripts/vpn-notify.sh"))
    hl.dispatch(hl.dsp.exec_cmd("/home/calirko/.config/hypr/scripts/bluetooth-notify.sh"))
    hl.dispatch(hl.dsp.exec_cmd("/home/calirko/.config/hypr/scripts/power-tweaks.sh"))
    hl.dispatch(hl.dsp.exec_cmd("/home/calirko/.config/hypr/scripts/battery-notify.sh"))
    hl.dispatch(hl.dsp.exec_cmd("/home/calirko/.config/hypr/scripts/monitor-notify.sh --init"))
    hl.dispatch(hl.dsp.exec_cmd("/home/calirko/.config/hypr/media-rpc"))
end)


hl.env("GNOME_KEYRING_CONTROL", "/run/user/1000/keyring")
hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")
hl.env("GDK_BACKEND", "wayland")
hl.env("ADW_DISABLE_PORTAL", "1")
hl.env("XDG_CURRENT_DESKTOP", "Hyprland")
hl.env("HYPRSHOT_DIR", "/home/calirko/Pictures/Screenshots")
hl.env("GTK_FONT_NAME", "Geist 11")
hl.env("GTK_THEME", "adw-gtk3-dark")
hl.env("ZED_DEVICE_ID", "0xa7ac") -- run Zed on the Intel iGPU (displays are on Intel; NVIDIA would add a PRIME copy per frame)


hl.config({
    general = {
        gaps_in = 4,
        gaps_out = 7, -- matches the eww bar's 7px float margin
        border_size = 0,
        resize_on_border = false,
        allow_tearing = false,
        layout = "dwindle",

    },

    decoration = {
        shadow = {
            enabled = false,
        },
        blur = {
            enabled = true,
            size = 10,
            passes = 3, -- strength comes from passes; 2 with size 10 smears into blocky ghosts
            new_optimizations = true,
            -- GTK menus/popovers are glass too (gtk-4.0/gtk.css)
            popups = true,
            popups_ignorealpha = 0.2,
        },
        inactive_opacity = 0.95,
        dim_inactive = true,
        dim_strength = 0.1,
        rounding = 15, -- same as the eww rail and mako cards ($r-xl)
    },

    dwindle = {
        preserve_split = true,
    },

    master = {
        new_status = "master",
    },

    misc = {
        font_family = "Geist",
        force_default_wallpaper = 0,
        disable_hyprland_logo = true,
        vrr = 2
    },

    input = {
        kb_layout = kbLayout,
        follow_mouse = 1,
        accel_profile = "flat",
        sensitivity = 0,
    },
})


-- Window/layer movement and zoom. Was (0.18,1)(0.18,1): ~40% of the move in
-- the first frame, then a long crawl -- the same jump-then-drag the old
-- workspace curve had. Same ease-out as "slide" now.
hl.curve("snappy", { type = "bezier", points = { { 0.22, 0.61 }, { 0.36, 1 } } })
hl.curve("instant", { type = "bezier", points = { { 0.1, 0.9 }, { 0.1, 1 } } })
-- Workspace slides. The old (0.25,1)(0.25,1) covered ~half the distance in
-- the first two frames at 60Hz and crawled the rest, which read as a stutter
-- followed by drag. Plain ease-out spreads the motion over the whole slide.
hl.curve("slide", { type = "bezier", points = { { 0.22, 0.61 }, { 0.36, 1 } } })
-- Layer exits and fades. "instant" front-loads ~90% of the motion into the
-- first frames, so closing layers (quick menu + blur, wofi, mako, OSD) looked
-- like a cut. "exit" (ease-in) drives slides out; "smooth" (ease-in-out)
-- drives layer fades both ways, which is what the blur scrims ride on.
-- Global on purpose: layer rules can only pick a style, not curve or speed.
-- Window closes use "exit" too, for the same reason.
hl.curve("exit", { type = "bezier", points = { { 0.4, 0 }, { 1, 1 } } })
hl.curve("smooth", { type = "bezier", points = { { 0.4, 0 }, { 0.2, 1 } } })

hl.animation({ leaf = "global", enabled = true, speed = 1, bezier = "default" })
hl.animation({ leaf = "windows", enabled = true, speed = 2.2, bezier = "snappy" })
hl.animation({ leaf = "windowsIn", enabled = true, speed = 2.2, bezier = "snappy", style = "slide" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 1.5, bezier = "exit", style = "slide" })
hl.animation({ leaf = "border", enabled = true, speed = 2, bezier = "instant" })
hl.animation({ leaf = "fadeIn", enabled = true, speed = 2, bezier = "instant" })
hl.animation({ leaf = "fadeOut", enabled = true, speed = 1.5, bezier = "exit" })
hl.animation({ leaf = "fade", enabled = true, speed = 2, bezier = "instant" })
hl.animation({ leaf = "layers", enabled = true, speed = 2, bezier = "snappy" })
hl.animation({ leaf = "layersIn", enabled = true, speed = 2, bezier = "snappy", style = "slide" })
hl.animation({ leaf = "layersOut", enabled = true, speed = 2, bezier = "exit", style = "slide" })
hl.animation({ leaf = "fadeLayersIn", enabled = true, speed = 2, bezier = "smooth" })
hl.animation({ leaf = "fadeLayersOut", enabled = true, speed = 2, bezier = "smooth" })
-- In and out inherit one curve + speed so both workspaces move as a single
-- strip; a faster "out" pulled ahead and opened a gap mid-slide. Vertical to
-- match the bar: workspaces are stacked top to bottom there.
hl.animation({ leaf = "workspaces", enabled = true, speed = 2.5, bezier = "slide", style = "slidevert" })
-- SUPER + S scratch plane. It used to inherit the full-screen slidevert above,
-- with the dim_special fade running on a different curve under it, and the
-- app parked there gets no frame callbacks while hidden, so the first frames
-- of a long slide showed its stale buffer. A short slide + fade hides that,
-- and fadeDim rides the same curve and speed so the dim tracks the window.
hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 2, bezier = "snappy", style = "slidefadevert 15%" })
hl.animation({ leaf = "fadeDim", enabled = true, speed = 2, bezier = "snappy" })
hl.animation({ leaf = "zoomFactor", enabled = true, speed = 3, bezier = "snappy" })

local mainMod = "SUPER"

-- App binds focus the app's window if it's already open (pressing again
-- cycles through its windows) and only start it if not. The terminal is the
-- exception: SUPER + Q always opens a new kitty. SHIFT + E still opens a new
-- file manager window.
local function app(class, cmd)
    return hl.dsp.exec_cmd("~/.config/hypr/scripts/focus-or-launch.sh '" .. class .. "' " .. cmd)
end

hl.bind(mainMod .. " + W", app("zen", browser))
hl.bind(mainMod .. " + Z", app("dev\\.zed\\.Zed", ide))
hl.bind(mainMod .. " + N", app("obsidian", "obsidian"))
hl.bind(mainMod .. " + D", hl.dsp.exec_cmd("~/.config/hypr/scripts/show-desktop.sh"))
-- Screenshots: ALT targets windows instead of the monitor, SHIFT lets you
-- pick with the mouse instead of taking the focused one.
hl.bind("Print", hl.dsp.exec_cmd("hyprshot -m output -m active"))
hl.bind("SHIFT + Print", hl.dsp.exec_cmd("hyprshot -m region"))
hl.bind("ALT + Print", hl.dsp.exec_cmd("hyprshot -m window -m active"))
hl.bind("ALT + SHIFT + Print", hl.dsp.exec_cmd("hyprshot -m window"))
hl.bind(mainMod .. " + Q", hl.dsp.exec_cmd(terminal))
hl.bind(mainMod .. " + SHIFT + Q", hl.dsp.exec_cmd(terminal))
hl.bind(mainMod .. " + L", hl.dsp.exec_cmd("pidof hyprlock >/dev/null || hyprlock"))
hl.bind(mainMod .. " + C", hl.dsp.window.close())
hl.bind(mainMod .. " + M",
    hl.dsp.exec_cmd("command -v hyprshutdown >/dev/null 2>&1 && hyprshutdown || hyprctl dispatch 'hl.dsp.exit()'"))
hl.bind(mainMod .. " + E", app("org\\.gnome\\.Nautilus", fileManager))
hl.bind(mainMod .. " + SHIFT + E", hl.dsp.exec_cmd(fileManager))
hl.bind(mainMod .. " + V", hl.dsp.window.float({ action = "toggle" }))
hl.bind(mainMod .. " + T", function() toggleFloatingMode() end) -- tiling <-> floating for this workspace
hl.bind(mainMod .. " + R", hl.dsp.exec_cmd("pgrep -x wofi > /dev/null || " .. menu))
hl.bind(mainMod .. " + P", hl.dsp.window.pseudo())
hl.bind(mainMod .. " + S", hl.dsp.workspace.toggle_special("magic"))
hl.bind(mainMod .. " + space", hl.dsp.exec_cmd("~/.config/eww/scripts/kb-layout-toggle.sh"))
hl.bind(mainMod .. " + A", hl.dsp.exec_cmd("~/.config/hypr/scripts/clipboard.sh"))
hl.bind(mainMod .. " + SHIFT + W", hl.dsp.exec_cmd("~/.config/hypr/scripts/wallpaper-select.sh"))
hl.bind(mainMod .. " + CTRL + W", hl.dsp.exec_cmd("~/.config/hypr/scripts/wallpaper-toggle-span.sh"))
hl.bind(mainMod .. " + SHIFT + S", hl.dsp.window.move({ workspace = "special:magic" }))
hl.bind(mainMod .. " + SHIFT + P", hl.dsp.exec_cmd("hyprpicker -a"))
hl.bind(mainMod .. " + X", hl.dsp.exec_cmd("~/.config/eww/scripts/toggle-menu.sh"))
hl.bind("escape", hl.dsp.exec_cmd("~/.config/eww/scripts/close-menu.sh"), { non_consuming = true })

-- Arrows: Left / Right switch monitors, Up / Down switch workspaces on the
-- focused monitor. SHIFT takes the focused window along; ALT moves focus
-- between windows instead.
hl.bind(mainMod .. " + left", hl.dsp.focus({ monitor = "l" }))
hl.bind(mainMod .. " + right", hl.dsp.focus({ monitor = "r" }))
hl.bind(mainMod .. " + SHIFT + left", hl.dsp.window.move({ monitor = "l" }))
hl.bind(mainMod .. " + SHIFT + right", hl.dsp.window.move({ monitor = "r" }))

hl.bind(mainMod .. " + ALT + left", hl.dsp.focus({ direction = "left" }))
hl.bind(mainMod .. " + ALT + right", hl.dsp.focus({ direction = "right" }))
hl.bind(mainMod .. " + ALT + up", hl.dsp.focus({ direction = "up" }))
hl.bind(mainMod .. " + ALT + down", hl.dsp.focus({ direction = "down" }))

-- Workspaces aren't pinned to monitors: each monitor keeps its own stack,
-- shown top to bottom as dots on the bar. Up / Down move through the focused
-- monitor's stack; Down past the last opens a new one (ws_cycle, top of file).
hl.bind(mainMod .. " + up", ws_cycle("prev", "focus"))
hl.bind(mainMod .. " + down", ws_cycle("next", "focus"))
hl.bind(mainMod .. " + SHIFT + up", ws_cycle("prev", "move"))
hl.bind(mainMod .. " + SHIFT + down", ws_cycle("next", "move"))

-- Number keys are per monitor: 1-9 / 0 pick the Nth workspace of the focused
-- monitor's stack, so they never move anything to another screen. Past the
-- end they open a new one at the bottom (ws_goto, top of file).
for i = 1, 10 do
    local key = i % 10
    hl.bind(mainMod .. " + " .. key, ws_goto(i, "focus"))
    hl.bind(mainMod .. " + SHIFT + " .. key, ws_goto(i, "move"))
end

hl.bind(mainMod .. " + mouse_down", hl.dsp.focus({ workspace = "m+1" }))
hl.bind(mainMod .. " + mouse_up", hl.dsp.focus({ workspace = "m-1" }))

hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(), { mouse = true })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("~/.config/hypr/scripts/volume-notify.sh up"), { repeating = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("~/.config/hypr/scripts/volume-notify.sh down"), { repeating = true })
hl.bind("XF86AudioMute", hl.dsp.exec_cmd("~/.config/hypr/scripts/volume-notify.sh mute"))
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"))
hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd("~/.config/hypr/scripts/brightness-notify.sh up"), { repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("~/.config/hypr/scripts/brightness-notify.sh down"),
    { repeating = true })

hl.bind("XF86AudioNext", hl.dsp.exec_cmd("playerctl next"), { locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("playerctl previous"), { locked = true })


local sidebarBlur = true -- toggle blur behind the eww quick-menu sidebar (win+/ / bar button)

-- Explicit z-order within the `top` layer. Without this the order depends on
-- which window eww happens to map first, so the scrim could land on top of the
-- panel. Hyprland sorts layers by `order` descending, so a HIGHER number sits
-- further BACK: scrim (3) is behind the bar (2), which is behind the panel (1).
-- Keeping the bar in front of the scrim also leaves it out of the blur pass, so
-- its icons stay crisp instead of being half-blurred where the scrim overlaps.

hl.layer_rule({
    match = { namespace = "^eww-(menu|wofi)-scrim$" },
    animation = "fade",
    blur = sidebarBlur,
    order = 3,
})

-- Glass panels (eww.scss): blur what's behind them. ignore_alpha keeps the
-- blur to the visible card; the transparent window margins stay sharp.
hl.layer_rule({
    match = { namespace = "^eww-menu$" },
    animation = "popin 94%",
    blur = true,
    ignore_alpha = 0.2,
    order = 1,
})

hl.layer_rule({
    match = { namespace = "^eww-osd$" },
    animation = "fade",
    blur = true,
    ignore_alpha = 0.2,
})

-- wofi in front of its blur scrim (hypr/scripts/wofi.sh), same as the panel,
-- and glass like it: blur only the card, not the transparent corners.
hl.layer_rule({
    match = { namespace = "^wofi$" },
    blur = true,
    ignore_alpha = 0.2,
    order = 1,
})

-- mako's cards are glass too (mako/config).
hl.layer_rule({
    match = { namespace = "^notifications$" },
    blur = true,
    ignore_alpha = 0.2,
})

hl.layer_rule({
    match = { namespace = "^eww-bar$" },
    blur = true,
    -- Blur the cached wallpaper only. Windows never sit under the rail (it
    -- lives in the gaps_out margin), so it looks the same, but a workspace
    -- slide no longer forces a full-screen re-blur every frame for the bar.
    xray = true,
    ignore_alpha = 0.2, -- blur the rail only, not the transparent margin
    order = 2,
})

-- Screenshot / color-picker overlays (slurp, hyprpicker): no fade at all, or
-- the eased layer exit above would still be on screen when grim captures.
hl.layer_rule({
    match = { namespace = "^(selection|hyprpicker)$" },
    no_anim = true,
})

-- Ignore client maximize requests. kitty (and others) ask for maximized on
-- map, which Hyprland honours as fullscreen mode 1 -- the new window covers
-- the workspace instead of tiling.
hl.window_rule({
    name = "suppress-maximize",
    match = { class = ".*" },
    suppress_event = "maximize",
})

hl.window_rule({
    name = "discord-float-center",
    match = { class = "discord" },
    float = true,
    center = true,
})

-- TUIs opened from the quick menu (eww/scripts/open-tui.sh): kitty with
-- class tui.<command>, e.g. tui.nmtui / tui.bluetui / tui.btop.
hl.window_rule({
    name = "tui-float-center",
    match = { class = "^tui\\..+$" },
    float = true,
    size = "960 620",
    center = true,
})

-- Waydroid: full UI is class "Waydroid", multi-window apps are
-- "waydroid.<package>". Open as a portrait phone (~9:19.5) instead of tiling
-- into a landscape slot.
hl.window_rule({
    name = "waydroid-phone",
    match = { class = "^[Ww]aydroid.*$" },
    float = true,
    size = "420 900",
    center = true,
})

-- GTK system apps and kitty paint their own glass (gtk.css, kitty.conf:
-- translucent window over the global window blur), with no border.
hl.window_rule({
    name = "system-apps-glass",
    match = { class = "^(org\\.gnome\\.(Nautilus|TextEditor|Calculator|Calendar|Loupe)|gnome-calculator|com\\.github\\.wwmm\\.easyeffects|xdg-desktop-portal-gtk|hyprland-share-picker|gcr-prompter|kitty|tui\\..+)$" },
    border_size = 0,
})

hl.window_rule({
    name = "nautilus-float",
    match = { class = "org.gnome.Nautilus" },
    float = true,
})

hl.window_rule({
    name = "prism-launcher-float",
    match = { class = "org.prismlauncher.PrismLauncher" },
    float = true,
})

hl.window_rule({
    name = "blueman-float",
    match = { class = "blueman-manager" },
    float = true,
})

hl.window_rule({
    name = "xdg-desktop-portal-gtk",
    match = { class = "xdg-desktop-portal-gtk" },
    float = true,
})

hl.window_rule({
    name = "share-picker-float",
    match = { class = "hyprland-share-picker" },
    float = true,
    center = true,
})

hl.window_rule({
    name = "loupe-float",
    match = { class = "org.gnome.Loupe" },
    float = true,
})

-- Every Zen extension popup, not just Bitwarden. Zen maps these windows with
-- the generic title "Zen Browser" and only sets "Extension: (...) - ..."
-- afterwards, so a static window_rule (evaluated at map time) never matches.
-- Float on title change instead.
hl.on("window.title", function(win)
    if win and win.class == "zen" and not win.floating
        and win.title:match("^Extension: %(.*%) %- .* — Zen Browser$") then
        hl.dispatch(hl.dsp.window.float({ action = "enable", window = "address:" .. win.address }))
        local mon = win.monitor
        if mon then
            -- 2/3 of the monitor height, portrait 5:4 (height:width)
            local h = math.floor(mon.height * 2 / 3)
            hl.dispatch(hl.dsp.window.resize({
                x = math.floor(h * 4 / 5), y = h,
                exact = true, window = "address:" .. win.address,
            }))
        end
        hl.dispatch(hl.dsp.window.center({ window = "address:" .. win.address }))
    end
end)

hl.window_rule({
    name = "Calculator",
    match = { class = "gnome-calculator" },
    float = true,
})

hl.window_rule({
    name = "shimeji",
    match = { class = "com-group_finity-mascot-Main" },
    float = true,
    no_blur = true,
    no_focus = true,
    no_shadow = true,
    border_size = 0,
})

hl.window_rule({
    name = "bitwarden",
    match = { class = "Bitwarden" },
    float = true,
})

-- Floating mode, per workspace (the COSMIC "tile windows" toggle).
--
-- SUPER+T flips the active workspace between tiling and floating. Turning it
-- on floats every tiled window exactly where it sits, so nothing jumps; new
-- windows and windows moved in open floating and centered. Turning it off
-- retiles only the windows the mode floated -- things that float by rule
-- (Discord, Nautilus, ...) stay floating.
--
-- State lives in XDG_RUNTIME_DIR so a config reload keeps it; it resets on
-- logout. A window_rule with match.workspace doesn't fire for this (tested on
-- 0.57.0), hence the event hooks.
local floatStateFile = (os.getenv("XDG_RUNTIME_DIR") or "/run/user/1000") .. "/hypr-floating-workspaces"
local floatingWs = {}  -- [workspace id] = true
local autoFloated = {} -- [window address] = true: floated by the mode, retiled when it's switched off

do
    local f = io.open(floatStateFile, "r")
    if f then
        for line in f:lines() do
            local kind, val = line:match("^(%S+) (%S+)$")
            if kind == "ws" and tonumber(val) then
                floatingWs[tonumber(val)] = true
            elseif kind == "win" then
                autoFloated[val] = true
            end
        end
        f:close()
    end
end

local function saveFloatState()
    local f = io.open(floatStateFile, "w")
    if not f then return end
    for id in pairs(floatingWs) do f:write("ws ", id, "\n") end
    for addr in pairs(autoFloated) do f:write("win ", addr, "\n") end
    f:close()
end

local function modeFloat(w, inPlace)
    local sel = "address:" .. w.address
    local x, y, width, height = w.at.x, w.at.y, w.size.x, w.size.y
    hl.dispatch(hl.dsp.window.float({ action = "enable", window = sel }))
    if inPlace then
        hl.dispatch(hl.dsp.window.resize({ x = width, y = height, exact = true, window = sel }))
        hl.dispatch(hl.dsp.window.move({ x = x, y = y, exact = true, window = sel }))
    else
        hl.dispatch(hl.dsp.window.center({ window = sel }))
    end
    autoFloated[w.address] = true
end

local function modeTile(w)
    hl.dispatch(hl.dsp.window.float({ action = "disable", window = "address:" .. w.address }))
    autoFloated[w.address] = nil
end

function toggleFloatingMode()
    local ws = hl.get_active_workspace()
    if not ws or ws.special or not ws.id then return end
    local id = ws.id
    local on = not floatingWs[id]
    floatingWs[id] = on or nil
    for _, w in ipairs(hl.get_workspace_windows(id)) do
        if on and not w.floating and w.fullscreen == 0 then
            modeFloat(w, true)
        elseif not on and w.floating and autoFloated[w.address] then
            modeTile(w)
        end
    end
    saveFloatState()
    hl.exec_cmd("notify-send -a hyprland -u low -h string:x-canonical-private-synchronous:floatmode 'Workspace "
        .. ws.name .. "' '" .. (on and "Floating" or "Tiling") .. "'")
end

hl.on("window.open", function(w)
    if w and w.workspace and floatingWs[w.workspace.id] and not w.floating and w.fullscreen == 0 then
        modeFloat(w, false)
        saveFloatState()
    end
end)

hl.on("window.move_to_workspace", function(w, ws)
    if not w or not ws then return end
    if floatingWs[ws.id] and not w.floating and w.fullscreen == 0 then
        modeFloat(w, false)
        saveFloatState()
    elseif not floatingWs[ws.id] and w.floating and autoFloated[w.address] then
        modeTile(w)
        saveFloatState()
    end
end)

hl.on("window.destroy", function(w)
    if w and autoFloated[w.address] then
        autoFloated[w.address] = nil
        saveFloatState()
    end
end)

-- VR streaming layout (~/Projects/stream-launcher).
--
--   1  VR tools     2  TikTok bot + OBS     3  VRChat, fullscreen
--
-- The go-live launcher opens these, but the rules hold for manual launches
-- too. Case-insensitive classes because some of these apps have changed their
-- app_id between releases.

hl.window_rule({
    name = "vr-tools",
    match = { class = "(?i)(slimevr|wivrn|vrcfacetracking|baballonia)" },
    workspace = "1",
})

hl.window_rule({
    name = "stream-tools",
    match = { class = "^(com\\.calirko\\.TikTokBot|com\\.obsproject\\.Studio|obs)$" },
    workspace = "2",
})

hl.window_rule({
    name = "vrchat",
    match = { class = "^steam_app_438100$" },
    workspace = "3",
    fullscreen = true,
})

-- While the launcher's flag file exists, workspace 1 tiles as master: SlimeVR
-- takes a full-height column (its tracker list is long) and the rest stack
-- beside it. Outside a stream, workspace 1 keeps the normal dwindle layout.
local streamFlag = io.open((os.getenv("XDG_RUNTIME_DIR") or "/run/user/1000") .. "/stream-launcher.active", "r")
if streamFlag then
    streamFlag:close()
    hl.workspace_rule({ workspace = "1", layout = "master" })
end

-- Auth prompts hold focus until they're answered.
--
-- These are spawned *by* another app starting up (open Zed, it asks the
-- keyring to unlock), so the app's own window maps a moment later and takes
-- focus off the prompt that's blocking it -- you end up typing a password
-- into an editor. stay_focused keeps the prompt focused for its whole life,
-- and dim_around makes it obvious what's waiting on input.
hl.window_rule({
    name = "gcr-prompter",
    match = { class = "gcr-prompter" },
    float = true,
    center = true,
    pin = true,
    stay_focused = true,
    dim_around = true,
})

hl.window_rule({
    name = "polkit-agent",
    match = { class = "hyprpolkitagent" },
    float = true,
    center = true,
    pin = true,
    stay_focused = true,
    dim_around = true,
})
