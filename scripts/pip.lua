-- Let mpv restore the saved options, respecting edits made while in PiP.
local active = false
mp.add_key_binding(nil, "toggle", function()
    local ok
    if active then
        ok = mp.commandv("apply-profile", "pip", "restore")
    else
        ok = mp.commandv("apply-profile", "pip")
    end
    if ok then active = not active end
end)
