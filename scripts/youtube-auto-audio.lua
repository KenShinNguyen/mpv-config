-- Pick audio before ytdl_hook (10). A manual quality-menu selection (9) wins.
local hosts = {
    ["youtube.com"]=true, ["www.youtube.com"]=true, ["m.youtube.com"]=true,
    ["music.youtube.com"]=true, ["youtu.be"]=true,
}

-- yt-dlp marks YouTube originals with language_preference 10. Older
-- extractors may supply only a format note. Match both DASH and muxed HLS.
local choices = {}
for _, filter in ipairs({
    "[language_preference=10]",
    "[format_note~='(?i)original']",
    "[language^=en][language!$=-desc]",
    "[language^=vi][language!$=-desc]",
    "[format_note!~=?'(?i)dubbed'][language!$=?-desc]",
}) do
    choices[#choices + 1] = "bv+ba" .. filter
    choices[#choices + 1] = "b" .. filter
end
-- Preserve playback when the extractor provides no usable language labels.
choices[#choices + 1] = "bv*+ba/b"
local selector = table.concat(choices, "/")

mp.add_hook("on_load", 8, function()
    local url = mp.get_property("path", ""):lower():gsub("^ytdl://", "")
    if not hosts[url:match("^https?://([^/]+)/")] then return end
    local format = mp.get_property("ytdl-format", "")
    if format ~= "bv*+ba/b" and format ~= "" and format ~= "ytdl" then return end
    mp.set_property("file-local-options/ytdl-format", selector)
end)
