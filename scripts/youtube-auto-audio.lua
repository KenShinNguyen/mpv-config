-- Resolve before ytdl_hook (10). A manual quality-menu selection (9) wins.
local options = {transport = "auto", preset = ""}
require("mp.options").read_options(options, "youtube-auto-audio")
local hosts = {
    ["youtube.com"]=true, ["www.youtube.com"]=true, ["m.youtube.com"]=true,
    ["music.youtube.com"]=true, ["youtu.be"]=true,
}

local languages = {
    "[language_preference=10]",
    "[format_note~='(?i)original']",
    "[language^=en][language!$=-desc]",
    "[language^=vi][language!$=-desc]",
    "[format_note!~=?'(?i)dubbed'][language!$=?-desc]",
}
local heights = {balanced=1440, battery=1080, quality=2160, ["4k"]=2160, live=1080}

local function prefer_hls(id)
    if options.transport ~= "auto" then return options.transport == "hls" end
    if options.preset == "live" then return true end
    return id and mp.get_property_native("user-data/http-ytproxy/prefer-hls") == tostring(id)
end

local function selector()
    local pos = mp.get_property_number("playlist-pos", -1)
    local id = pos >= 0 and mp.get_property_number("playlist/" .. pos .. "/id")
    local hls = prefer_hls(id)
    local height = heights[options.preset]
    local retry = mp.get_property_native("user-data/mpv/reload")
    local render = mp.get_property_native("user-data/mpv/render")
    if id and retry and retry.id == id and retry.height and render and render.automatic then
        height = math.min(height or retry.height, retry.height)
    end
    local choices = {}
    -- Keep language ahead of transport. Try hardware-friendly formats before
    -- relaxing codec and height constraints, so AV1-only videos still play.
    local filters = {""}
    if height then
        local cap = "[height<=?" .. height .. "]"
        filters = {cap, ""}
        if heights[options.preset] then table.insert(filters, 1, cap .. "[vcodec!^=?av01]") end
    end
    for _, language in ipairs(languages) do
        for _, filter in ipairs(filters) do
            if hls then
                choices[#choices + 1] = "b[protocol^=m3u8]" .. filter .. language
            end
            choices[#choices + 1] = "bv" .. filter .. "+ba" .. language
            choices[#choices + 1] = "b" .. filter .. language
        end
    end
    choices[#choices + 1] = "bv*+ba/b"
    return table.concat(choices, "/")
end

mp.add_hook("on_load", 8, function()
    local url = mp.get_property("stream-open-filename", mp.get_property("path", ""))
    url = url:lower():gsub("^ytdl://", "")
    if not hosts[url:match("^https?://([^/]+)/")] then return end
    local format = mp.get_property("ytdl-format", "")
    if format ~= "bv*+ba/b" and format ~= "" and format ~= "ytdl" then return end
    mp.set_property("file-local-options/ytdl-format", selector())
end)
