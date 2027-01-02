-- Let mpv restore the saved options, respecting edits made while in PiP.
local active = false
local pending

-- mpv places the window using its size before autofit shrinks it, so the window
-- ends up away from the corner. Apply geometry again once the new size is in use.
local function place()
    pending = nil
    local geometry = mp.get_property("geometry", "")
    if not active or geometry == "" then return end
    mp.set_property("geometry", "")
    mp.set_property("geometry", geometry)
end

mp.add_key_binding(nil, "toggle", function()
    if pending then pending:kill(); pending = nil end
    local ok
    if active then
        ok = mp.commandv("apply-profile", "pip", "restore")
    else
        ok = mp.commandv("apply-profile", "pip")
    end
    if not ok then return end
    active = not active
    if active then pending = mp.add_timeout(0.3, place) end
end)
