local hook, selected, props, opts
package.loaded["mp.options"] = {read_options = function(options) opts = options end}
mp = {
    add_hook = function(name, priority, fn)
        assert(name == "on_load" and priority == 8)
        hook = fn
    end,
    get_property = function(name, default) return props[name] or default end,
    get_property_native = function(name) return props[name] end,
    get_property_number = function(name, default) return props[name] or default end,
    set_property = function(name, value)
        assert(name == "file-local-options/ytdl-format")
        selected = value
    end,
}
dofile("scripts/youtube-auto-audio.lua")
local function choose(url, format, prefer, stream, retry, automatic)
    props, selected = {path=url, ["ytdl-format"]=format, ["stream-open-filename"]=stream,
        ["playlist-pos"]=0, ["playlist/0/id"]=42, ["user-data/http-ytproxy/prefer-hls"]=prefer}, nil
    props["user-data/mpv/reload"] = retry
    props["user-data/mpv/render"] = {automatic=automatic}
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
assert(choose("mpv://play/abc", nil, nil, url) == selector)
assert(choose(url, nil, "41") == selector)
assert(choose(url, nil, "42"):find("b[protocol^=m3u8]",1,true) == 1)
assert(not choose(url, "137+140", "42"))
local retry = {id=42, height=720}
assert(choose(url, nil, nil, nil, retry, true):find("[height<=?720]",1,true))
assert(choose(url, nil, nil, nil, retry, false) == selector)
assert(not choose(url, "137+140", nil, nil, retry, true))
retry.id=41
assert(choose(url, nil, nil, nil, retry, true) == selector)
opts.transport = "dash"
assert(choose(url, nil, "42") == selector)
opts.transport = "auto"
opts.preset = arg[2] or ""
if arg[1] == "--selector" then print(choose(url, nil, arg[3])) end
