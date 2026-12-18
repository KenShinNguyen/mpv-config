local options = { enabled = true, max_height = 1080, resize_delay = 0.3 }
require("mp.options").read_options(options, "auto-quality")

local automatic = options.enabled
local applied, pending

local function choose()
    local video = mp.get_property_native("video-params")
    local osd = mp.get_property_native("osd-dimensions")
    if not video or not osd or not video.w or not video.h
        or video.w <= 0 or video.h <= 0 or not osd.w or not osd.h then
        return "Balanced"
    end
    local w, h = video.w, video.h
    if (video.rotate or 0) % 180 == 90 then w, h = h, w end
    local width = osd.w - (osd.ml or 0) - (osd.mr or 0)
    local height = osd.h - (osd.mt or 0) - (osd.mb or 0)
    -- Match RAVU's condition: both output dimensions must grow.
    if math.min(w, h) <= options.max_height and width > w and height > h then
        return "HighQuality"
    end
    return "Balanced"
end

local function apply(name)
    if applied ~= name and mp.commandv("apply-profile", name) then
        applied = name
    end
end

local function update()
    if pending then pending:kill(); pending = nil end
    if automatic then
        pending = mp.add_timeout(math.max(0, options.resize_delay), function()
            pending = nil
            if automatic then apply(choose()) end
        end)
    end
end

for _, name in ipairs({"Auto", "HighQuality", "Balanced", "Fast"}) do
    mp.add_key_binding(nil, name, function()
        automatic = name == "Auto"
        applied = nil
        update()
        if not automatic then apply(name) end
        mp.osd_message("Video: " .. name)
    end)
end

mp.observe_property("video-params", "native", update)
mp.observe_property("osd-dimensions", "native", update)
mp.register_event("file-loaded", update)
