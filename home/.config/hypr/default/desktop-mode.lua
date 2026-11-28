local mode = {}
local parking = "special:mewline-minimized"
local signature = os.getenv("HYPRLAND_INSTANCE_SIGNATURE")
local runtime = os.getenv("XDG_RUNTIME_DIR")
local journal = runtime and signature and (runtime .. "/hypr/" .. signature .. "/mewline-desktop-state")
local active, owned, parked, maximized = false, {}, {}, {}
local previous_resize
local configured = false
local changing = false

local function save()
    assert(journal, "Desktop mode requires a Hyprland runtime directory")
    local file, reason = io.open(journal .. ".tmp", "w")
    assert(file, reason)
    local lines = { active and "on\n" or "off\n" }
    if previous_resize ~= nil then
        lines[#lines + 1] = "resize\t" .. (previous_resize and "1" or "0") .. "\n"
    end
    for id in pairs(owned) do
        lines[#lines + 1] = "float\t" .. id .. "\n"
    end
    for id in pairs(maximized) do
        lines[#lines + 1] = "maximized\t" .. id .. "\n"
    end
    for id, workspace in pairs(parked) do
        lines[#lines + 1] = id .. "\t" .. workspace .. "\n"
    end
    local written, write_error = file:write(table.concat(lines))
    local closed, close_error = file:close()
    assert(written, write_error)
    assert(closed, close_error)
    assert(os.rename(journal .. ".tmp", journal))
end

local function read()
    local file = journal and io.open(journal, "r")
    if not file then
        return
    end
    active = file:read("*l") == "on"
    for line in file:lines() do
        local key, value = line:match("^([^\t]+)\t(.+)$")
        if key == "resize" then
            previous_resize = value == "1"
        elseif key == "float" and value:match("^[0-9a-f]+$") then
            owned[value] = true
        elseif key == "maximized" and value:match("^[0-9a-f]+$") then
            maximized[value] = true
        elseif key and key:match("^[0-9a-f]+$") and not value:match("^special:") then
            parked[key] = value
        end
    end
    file:close()
end

local function plugin_ready()
    for _, plugin in ipairs(hl.get_loaded_plugins()) do
        if plugin.name == "hyprbars" and plugin.version == "1.0-meowrch" then
            return true
        end
    end
    return false
end

local function set_bars(enabled)
    if plugin_ready() then
        hl.config({ plugin = { hyprbars = { enabled = enabled } } })
    end
end

local function configure_bars()
    if configured or not plugin_ready() then
        return
    end
    local function command(action)
        -- The patched plugin substitutes the stable ID of the clicked window.
        return [[hyprctl eval 'MewlineDesktop.]] .. action .. [[("{window_id}")']]
    end
    hl.config({ plugin = { hyprbars = {
        enabled = active,
        bar_height = 28,
        bar_text_size = 11,
        bar_text_align = "left",
        bar_part_of_window = true,
        bar_precedence_over_border = true,
        on_double_click = command("maximize"),
    } } })
    for _, button in ipairs({
        { "close", "×", "rgb(e78284)" },
        { "maximize", "□", "rgb(a6d189)" },
        { "minimize", "−", "rgb(e5c890)" },
    }) do
        hl.plugin.hyprbars.add_button({
            bg_color = button[3], fg_color = "rgb(242437)", size = 16,
            icon = button[2], action = command(button[1]),
        })
    end
    configured = true
end

local function window_for(id)
    if type(id) ~= "string" or not id:match("^[0-9a-f]+$") then
        return nil
    end
    return hl.get_window("stableid:" .. id)
end

local function regular(window)
    return window and window.mapped and not window.hidden and window.workspace
        and not window.workspace.special and not window.pinned
        and not window.group and (window.fullscreen or 0) == 0
end

local function fit_window(window)
    local monitor = window.monitor
    if not monitor then
        return
    end
    local inset = monitor.reserved
    local x = monitor.x + inset.left + 12
    local y = monitor.y + inset.top + 40
    local width = monitor.width - inset.left - inset.right - 24
    local height = monitor.height - inset.top - math.max(64, inset.bottom) - 52
    if width <= 0 or height <= 0 then
        return
    end
    local w = math.min(window.size.x, math.floor(width * 0.9))
    local h = math.min(window.size.y, math.floor(height * 0.9))
    if w < window.size.x or h < window.size.y then
        hl.dispatch(hl.dsp.window.resize({ window = window, x = w, y = h }))
    end
    local wx = math.floor(math.max(x, math.min(window.at.x, x + width - w)))
    local wy = math.floor(math.max(y, math.min(window.at.y, y + height - h)))
    hl.dispatch(hl.dsp.window.move({ window = window, x = wx, y = wy }))
end

local function float_window(window)
    if regular(window) and not window.floating then
        local id = window.stable_id
        owned[id] = true
        save()
        hl.dispatch(hl.dsp.window.float({ window = window, action = "enable" }))
        if window.floating then
            fit_window(window)
        else
            owned[id] = nil
            save()
        end
    end
end

local function restore(window, id)
    if not parked[id] then
        return
    end
    if window and window.workspace and window.workspace.addressable_name == parking then
        hl.dispatch(hl.dsp.window.move({ window = window, workspace = parked[id], follow = false }))
        assert(window.workspace and window.workspace.addressable_name ~= parking, "Could not restore window " .. id)
    end
    parked[id] = nil
    save()
end

local function unmaximize(window)
    if window and window.fullscreen == 1 then
        hl.dispatch(hl.dsp.window.fullscreen({ window = window, mode = "maximized", action = "unset" }))
    end
end

local function apply_mode(enabled)
    if enabled then
        assert(plugin_ready(), "Install the compatible Meowrch Hyprbars build to use Desktop Mode")
        configure_bars()
        if previous_resize == nil then
            previous_resize = hl.get_config("general.resize_on_border") == true
        end
        active = true
        save()
        hl.config({ general = { resize_on_border = true } })
        set_bars(true)
        for _, window in ipairs(hl.get_windows()) do
            float_window(window)
        end
    else
        for id in pairs(maximized) do
            unmaximize(window_for(id))
            maximized[id] = nil
        end
        for id in pairs(parked) do
            restore(window_for(id), id)
        end
        for id in pairs(owned) do
            local window = window_for(id)
            if regular(window) and window.floating then
                hl.dispatch(hl.dsp.window.float({ window = window, action = "disable" }))
                assert(not window.floating, "Could not return window " .. id .. " to tiling")
            end
            owned[id] = nil
        end
        set_bars(false)
        if previous_resize ~= nil then
            hl.config({ general = { resize_on_border = previous_resize } })
            previous_resize = nil
        end
        active = false
        save()
    end
end

function mode.set_enabled(enabled)
    if changing or (enabled == active and (enabled or not next(parked))) then
        return
    end
    changing = true
    local ok, reason = pcall(apply_mode, enabled)
    changing = false
    if not ok then
        error(reason, 0)
    end
end

function mode.toggle()
    mode.set_enabled(not active)
end

function mode.activate(id)
    if not active then
        return
    end
    local window = window_for(id)
    if window then
        restore(window, id)
        hl.dispatch(hl.dsp.focus({ window = window }))
        if window.floating then
            hl.dispatch(hl.dsp.window.alter_zorder({ window = window, mode = "top" }))
        end
    end
end

function mode.minimize(id)
    local window = window_for(id)
    if active and window and window.fullscreen == 1 and window.floating then
        unmaximize(window)
        maximized[id] = nil
    end
    if not active or not regular(window) then
        return
    end
    parked[id] = window.workspace.addressable_name
    save()
    hl.dispatch(hl.dsp.window.move({ window = window, workspace = parking, follow = false }))
    if not window.workspace or window.workspace.addressable_name ~= parking then
        parked[id] = nil
        save()
        error("Could not minimize window " .. id, 0)
    end
end

function mode.maximize(id)
    local window = window_for(id)
    if active and window and window.floating and window.workspace and not window.workspace.special and not window.pinned then
        if (window.fullscreen or 0) == 0 then
            maximized[id] = true
            save()
            hl.dispatch(hl.dsp.window.fullscreen({ window = window, mode = "maximized", action = "set" }))
            if window.fullscreen ~= 1 then
                maximized[id] = nil
                save()
            end
        elseif window.fullscreen == 1 then
            unmaximize(window)
            maximized[id] = nil
            save()
        end
    end
end

function mode.close(id)
    local window = window_for(id)
    if active and window and window.workspace and not window.workspace.special and not window.pinned then
        hl.dispatch(hl.dsp.window.close({ window = window }))
    end
end

read()
MewlineDesktop = mode
configure_bars()

-- Keep the journal independent of Quickshell and of the config Lua VM.
-- If the plugin disappears, return the windows before turning off the dock.
hl.on("config.reloaded", function()
    configure_bars()
    if active then
        if plugin_ready() then
            hl.config({ general = { resize_on_border = true } })
        else
            mode.set_enabled(false)
        end
    end
end)
hl.on("window.open", function(window)
    if active and plugin_ready() then
        float_window(window)
    end
end)
hl.on("window.close", function(window)
    local id = window and window.stable_id
    if id and (owned[id] or parked[id] or maximized[id]) then
        owned[id], parked[id], maximized[id] = nil, nil, nil
        save()
    end
end)
hl.on("window.update_state", function(window, changes)
    local id = window and window.stable_id
    if not changing and id and owned[id] and changes.float == false then
        owned[id] = nil
        save()
    end
end)
hl.on("window.move_to_workspace", function(window)
    local id = window and window.stable_id
    if id and parked[id] and window.workspace and window.workspace.addressable_name ~= parking then
        parked[id] = nil
        save()
    end
end)

return mode
