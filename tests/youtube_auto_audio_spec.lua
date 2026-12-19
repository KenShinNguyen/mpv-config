local hook, selected, props
mp = {
    add_hook = function(name, priority, fn)
        assert(name == "on_load" and priority == 8)
        hook = fn
    end,
    get_property = function(name, default) return props[name] or default end,
    set_property = function(name, value)
        assert(name == "file-local-options/ytdl-format")
        selected = value
    end,
}
dofile("scripts/youtube-auto-audio.lua")
local function choose(url, format)
    props, selected = {path=url, ["ytdl-format"]=format}, nil
    hook()
    return selected
end
local url = "https://www.youtube.com/watch?v=abc"
local selector = assert(choose(url, "bv*+ba/b"))
assert(choose("ytdl://https://youtu.be/abc") == selector)
assert(choose("https://music.youtube.com/watch?v=abc") == selector)
assert(not choose(url, "337+251"))
assert(not choose(url, "b[protocol^=m3u8]"))
assert(not choose("https://notyoutube.com/watch"))
assert(not choose("https://youtube.com.example.org/watch"))
assert(not choose("/tmp/anime.mkv"))
assert(not choose(nil))
if arg[1] == "--selector" then print(selector) end
