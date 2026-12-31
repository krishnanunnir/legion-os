-- Lenovo Legion Tab Gen 2 (TB320FC / asphalt) — Hyprland 0.57+ Lua configuration
-- Installed to ~/.config/hypr/asphalt.lua and loaded from ~/.config/hypr/hyprland.lua
-- by device/asphalt/install-system.sh.

-- 8.8" 1600x2560 144Hz LTPS LCD: default to 120Hz @ 3.2x scale (500x800 exact logical px).
-- Note: scale=3 yields fractional 533.33x853.33 logical px and is rejected/coerced by Hyprland 0.57+.
-- Use `legion-refresh 60|90|120|144` to switch refresh rate dynamically.
hl.monitor({ output = "DSI-1", mode = "1600x2560@120", position = "0x0", scale = 3.2 })

-- External DisplayPort Alt-Mode monitors: sane 1x desktop scaling (not 3.2x!)
hl.monitor({ output = "DP-1", mode = "preferred", position = "auto", scale = 1 })
hl.monitor({ output = "DP-2", mode = "preferred", position = "auto", scale = 1 })
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1 })

-- GTK/XWayland integer scale closest to 3.2x
hl.env("GDK_SCALE", "3")

-- Rounded Android-16 glass geometry (prevents Style.qml hyprctl refresh from resetting to 0)
hl.config({
  decoration = {
    rounding = 22,
  },
  general = {
    gaps_out = 14,
  },
  input = {
    touchdevice = {
      output = "DSI-1",
    },
    tablet = {
      output = "DSI-1",
    },
  },
})
