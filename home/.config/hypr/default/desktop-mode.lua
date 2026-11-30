-- Load the controller that belongs to the selected Mewline shell. Older
-- packages have no integration; leave their normal tiling session alone.
local resolver = io.popen([[sh "$HOME/.local/bin/mewline-qs-dir.sh"]], "r")
if not resolver then return end
local qs = resolver:read("*l")
local ok = resolver:close()
if not ok or not qs or qs == "" then return end
local controller = qs .. "/../hyprland/desktop-mode.lua"
local file = io.open(controller, "r")
if file then
    file:close()
    return dofile(controller)
end
