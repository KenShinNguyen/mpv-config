local options = { enabled = true, max_height = 1080, resize_delay = 0.3 }
require("mp.options").read_options(options, "auto-quality")

local automatic = options.enabled
local applied, pending
-- Shaders set by the last applied preset. Any other shader was added by the user.
local preset_shaders = {}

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

local function shader_set(list)
    local set = {}
    for _, shader in ipairs(list) do set[shader] = true end
    return set
end

-- Presets clear glsl-shaders. With keep, put the user's shaders back, ahead of
-- the preset's so that denoise and deband still run before upscaling.
local function apply(name, keep)
    if applied == name then return end
    local before = mp.get_property_native("glsl-shaders") or {}
    if not mp.commandv("apply-profile", name) then return end
    applied = name
    local preset = mp.get_property_native("glsl-shaders") or {}
    local shaders = {}
    if keep then
        for _, shader in ipairs(before) do
            if not preset_shaders[shader] then table.insert(shaders, shader) end
        end
    end
    local user = shader_set(shaders)
    preset_shaders = {}
    for _, shader in ipairs(preset) do
        if not user[shader] then
            preset_shaders[shader] = true
            table.insert(shaders, shader)
        end
    end
    if next(user) then mp.set_property_native("glsl-shaders", shaders) end
end

local function update()
    if pending then pending:kill(); pending = nil end
    if automatic then
        pending = mp.add_timeout(math.max(0, options.resize_delay), function()
            pending = nil
            if automatic then apply(choose(), true) end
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
