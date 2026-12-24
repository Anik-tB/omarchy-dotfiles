-- Learn how to configure Hyprland: https://wiki.hypr.land/Configuring/Start/

-- Omarchy's bootstrap keeps path setup out of this user config.
dofile((os.getenv("OMARCHY_PATH") or "/usr/share/omarchy") .. "/default/hypr/bootstrap.lua")

-- Disable all Omarchy default bindings. Add your own in hypr/bindings.lua.
-- omarchy_default_bindings = false
--
-- Or disable only bindings for Omarchy's preinstalled apps/web apps while
-- keeping core window-manager bindings:
-- omarchy_preinstalled_bindings = false

-- Load Omarchy defaults.
-- Your own gestures replace Omarchy's defaults.
omarchy_default_gestures = false

require("default.hypr.omarchy")

-- Put your personal overrides in these files. They're loaded after Omarchy's
-- defaults so package updates can improve the defaults without rewriting your
-- ~/.config/hypr files.
require("hypr.monitors")
require("hypr.input")
require("hypr.bindings")
require("hypr.looknfeel")
require("hypr.autostart")
require("hypr.type-to-search")
require("hypr.hidden-focus")
require("hypr.overrides")

-- Toggle config flags dynamically.
require("default.hypr.toggles")

-- Apple Liquid Glass blur behind translucent shell overlays while keeping text legible.
hl.config({
  decoration = {
    blur = {
      enabled = true,
      size = 9,
      passes = 3,
      new_optimizations = true,
      xray = false,
      contrast = 1.02,
      brightness = 0.64, -- holds white windows back so light text stays readable
      noise = 0.015,
      vibrancy = 0.54,
      vibrancy_darkness = 0.25,
      popups = true,
    },
  },
})

-- Add any other personal Hyprland configuration below.
-- o.window("qemu", { workspace = "5" })

-- btop needs at least 80x24 cells for cpu+mem+net+proc; the stock 875x600
-- float is borderline with this Ghostty font, so give it room.
o.window({ class = "org.omarchy.btop", tag = "floating-window" }, { size = { 1280, 780 } })

-- Square corners on popped-out (SUPER+O) windows; Omarchy defaults them to 8.
o.window({ tag = "pop" }, { rounding = 0 })

-- Disable animations for VS Code and code editors on Intel UHD 620 for instant, lag-free open/close
o.window("([cC]ode|com\\.microsoft\\.VSCode|antigravity-ide)", { no_anim = true, animation = "none" })

