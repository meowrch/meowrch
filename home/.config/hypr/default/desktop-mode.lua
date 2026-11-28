-- Load the controller that belongs to the selected Mewline shell. Older
-- packages have no integration; leave their normal tiling session alone.
local qs = os.getenv("MEWLINE_QS_DIR")
local integration = "/usr/share/mewline-qs/hyprland"
if qs and qs ~= "" then integration = qs .. "/../hyprland" end
local controller = integration .. "/desktop-mode.lua"
local file = io.open(controller, "r")
if file then
    file:close()
    return dofile(controller)
end
