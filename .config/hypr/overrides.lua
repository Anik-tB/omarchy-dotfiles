-- Anik command overrides.
-- Omarchy puts /usr/share/omarchy/bin first on PATH (default/hypr/envs.lua), so
-- a stock omarchy-* command can only be replaced from a folder placed ahead of
-- it. Only deliberate replacements live in ~/.local/share/anik-overrides/bin
-- (currently: omarchy-launch-screensaver -> Anik screensaver animation). Delete
-- files there to get Omarchy's version back.
local dir = os.getenv("HOME") .. "/.local/share/anik-overrides/bin"
local kept = {}
for entry in (os.getenv("PATH") or "/usr/local/bin:/usr/bin"):gmatch("[^:]+") do
  if entry ~= dir then table.insert(kept, entry) end
end
table.insert(kept, 1, dir)
hl.env("PATH", table.concat(kept, ":"))

-- Omarchy 4.6 moved to a layer-shell binary and dropped the org.omarchy.screensaver
-- window rules; keep fullscreen/opaque/no-anim rules for our ttfx screensaver.
o.window("^org\\.omarchy\\.screensaver$", { fullscreen = true, no_anim = true, opacity = "1.0 override 1.0 override" })
