-- Keep only your personal keybinding overrides here. Add new bindings or
-- unbind defaults before replacing them.

-- See current bindings and descriptions:
--   omarchy menu keybindings --print

-- To disable every Omarchy default binding, set this in
-- ~/.config/hypr/hyprland.lua before require("default.hypr.omarchy"), then add
-- only the bindings you want below:
--   omarchy_default_bindings = false

-- To disable all preinstalled app/webapp bindings, set:
--   omarchy_preinstalled_bindings = false

-- Add a new binding.
-- o.bind("SUPER + SHIFT + R", "SSH", "alacritty -e ssh your-server")

-- Change an existing binding by unbinding it first, then binding the key again.
-- This example changes SUPER+SPACE from the launcher to the Omarchy root menu.
-- hl.unbind("SUPER + SPACE")
-- o.bind("SUPER + SPACE", "Omarchy menu", "omarchy-menu toggle root")

-- Disable a default binding without replacing it.
-- hl.unbind("SUPER + SHIFT + B")

-- Logitech MX Keys examples:
-- o.bind("SUPER + SHIFT + S", nil, "omarchy-capture-screenshot")
o.bind("SUPER + H", nil, "voxtype record toggle")
-- o.bind("SUPER + PERIOD", nil, "omarchy-shell shell toggle omarchy.emojis")

-- Window overview (galawaydude.overview plugin) with Super + D.
o.bind("SUPER + D", "Overview", { panel = "galawaydude.overview" })

-- Replace SUPER+SHIFT+ALT+G (was: WhatsApp web app) with ZapFast.
o.rebind("SUPER + SHIFT + ALT + G", "ZapFast", { launch = "zapfast", focus = "^zapfast$" })


-- Dictation keys from before Alt + Space and Right Alt became the defaults.
-- Remove these lines to give the keys back to applications.
if o.dictation_installed and o.dictation_installed() then
  o.bind("SUPER + CTRL + X", "Toggle dictation", "omarchy-dictation toggle")
  o.bind_hold("F9", "Start dictation (push-to-talk)", "omarchy-dictation start", "Stop dictation (push-to-talk)", "omarchy-dictation stop")
end

-- SUPER+T (was: toggle window floating/tiling). The same toggle, but a window
-- that comes out of the tiles too big for the space under the bar, or lying
-- under the bar, is fitted to that space instead. A browser floats at the
-- full size of the screen otherwise, and with a clear bar its top edge shows
-- through the bar's widgets.
-- Fits a floating window that is too big for the space under the bar, or
-- lying under the bar, to that space. A window that already fits is left be.
local function fit_under_bar(target)
  local window = hl.get_window(target)
  if not window or not window.floating or (window.fullscreen or 0) ~= 0 then return end

  local monitor = window.monitor
  if not monitor or not monitor.width then return end

  local width = math.floor(monitor.width / monitor.scale)
  local height = math.floor(monitor.height / monitor.scale)
  if (monitor.transform or 0) % 2 == 1 then
    width, height = height, width
  end

  local reserved = monitor.reserved or {}
  local left, top = reserved.left or 0, reserved.top or 0
  local room_w = width - left - (reserved.right or 0)
  local room_h = height - top - (reserved.bottom or 0)

  local size, at = window.size or {}, window.at or {}
  local w, h = size.x or size[1] or 0, size.y or size[2] or 0
  local x, y = at.x or at[1] or 0, at.y or at[2] or 0
  local origin_x, origin_y = monitor.x or 0, monitor.y or 0

  local fits = w <= room_w and h <= room_h
    and x >= origin_x + left and y >= origin_y + top
    and x + w <= origin_x + left + room_w and y + h <= origin_y + top + room_h
  if fits then return end

  -- Fill the space under the bar, edge to edge, as it looked when the bar
  -- was solid and hid the strip of window behind it. The top border stays
  -- just clear of the bar.
  local border = tonumber((hl.get_config("general:border_size"))) or 2
  hl.dispatch(hl.dsp.window.resize({ x = room_w, y = room_h - border, relative = false, window = window }))
  hl.dispatch(hl.dsp.window.move({
    x = origin_x + left,
    y = origin_y + top + border,
    relative = false,
    window = window,
  }))
end

local function toggle_floating_fit(which)
  -- The focused window, unless one is named (toggle_floating_fit("address:0x...")).
  local before = type(which) == "string" and hl.get_window(which) or hl.get_active_window()
  if not before or not before.address then
    hl.dispatch(hl.dsp.window.float({ action = "toggle" }))
    return
  end
  local target = "address:" .. before.address
  hl.dispatch(hl.dsp.window.float({ action = "toggle", window = target }))
  -- The window takes its floating size a moment after the toggle.
  hl.timer(function() fit_under_bar(target) end, { timeout = 40, type = "oneshot" })
end

-- The same for a window that opens floating: an app with a float rule that
-- asks for the whole screen (one that remembers being maximised, say) would
-- open under the bar.
hl.on("window.open", function(window)
  if not window or not window.address then return end
  local target = "address:" .. window.address
  hl.timer(function() fit_under_bar(target) end, { timeout = 80, type = "oneshot" })
end)

-- The calculator floats by Omarchy's rule; keep it calculator-sized whatever
-- size it last remembered.
o.window("omacalc", { size = { 380, 560 } })
o.window("omacalc", { center = true })

-- Named globally so the keybindings menu, and `hyprctl dispatch
-- toggle_floating_fit`, can run it too.
_G.toggle_floating_fit = toggle_floating_fit
o.bind_expressions[toggle_floating_fit] = "toggle_floating_fit"
o.rebind("SUPER + T", "Toggle window floating/tiling", toggle_floating_fit)

-- Greek and math symbol picker (galawaydude.symbols plugin) with Super + Ctrl + M.
o.bind("SUPER + CTRL + M", "Symbols", { panel = "galawaydude.symbols" })
