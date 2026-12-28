local s = dofile("tests/playback_stub.lua")
local p, cached, data = s.props, {}, nil
local function track(id, lang, src)
    return {type="sub", id=id, lang=lang, ["external-filename"]=src}
end
local function reset()
    s.events["end-file"]()
    p.sid, p["secondary-sid"] = "5", "no"
    p["sub-visibility"], p["secondary-sub-visibility"] = "no", "yes"
    p["track-list"] = {track(5,"eng"), track(17,"vie")}
end
function mp.utils.file_info(path)
    return {is_dir=true, is_file=cached[path], size=160}
end
function mp.utils.parse_json() return data end
function mp.set_property(key,value)
    p[key:gsub("^file%-local%-options/", "")] = value
    return true
end
local original = mp.commandv
function mp.commandv(cmd, path, mode, title, lang)
    if cmd == "sub-add" then
        assert(cached[path] and mode == "auto")
        table.insert(p["track-list"],track(25,lang,path))
    end
    return original(cmd, path, mode, title, lang)
end
local calls, callback, aborted = 0
function mp.command_native_async(cmd, cb)
    calls, callback = calls+1, cb
    assert(table.concat(cmd.args, " "):find("--sub-langs vi ",1,true))
    return calls
end
function mp.abort_async_command(id) aborted = id end

dofile("scripts/ytsub.lua")
local toggle = s.keys.bilingual
reset()
toggle()
assert(p.sid=="17" and p["secondary-sid"]=="5" and p["sub-visibility"]=="yes")
toggle()
assert(p.sid=="5" and p["secondary-sid"]=="no" and p["sub-visibility"]=="no")
p["track-list"] = {track(5,"en-US")}
toggle()
assert(p.sid=="5" and calls==0)
local vtt = {{ext="vtt"}}
p["user-data/mpv/ytdl/json-subprocess-result"] = {stdout="test"}
p["demuxer-via-network"] = true
data = {id="abc",extractor_key="Youtube",subtitles={vi=vtt},automatic_captions={["vi-orig"]=vtt}}
toggle()
assert(calls==1 and p.sid=="5")
toggle()
assert(aborted==1)
callback(true, {status=0})
assert(p.sid=="5" and #s.commands==0)
toggle()
callback(true, {status=1, stderr="HTTP Error 429: Too Many Requests"})
toggle()
assert(calls==2 and p.sid=="5" and s.message:find("429"))
cached["/fake/mpv/config/abc.vi.vtt"]=true
toggle()
assert(calls==2 and p.sid=="25" and p["secondary-sid"]=="5")
toggle()
toggle()
assert(#s.commands==1 and p.sid=="25") -- track reused
reset()
cached={}
p["track-list"]={track(5,"en-orig")}
s.now=130
toggle()
assert(calls==3)
s.events["end-file"]()
cached["/fake/mpv/config/abc.vi.vtt"]=true
callback(true,{status=0})
assert(p.sid=="5" and #s.commands==1)
cached={}
toggle()
assert(calls==4)
p.sid="no"
cached["/fake/mpv/config/abc.vi.vtt"]=true
callback(true,{status=0})
assert(p.sid=="no" and #s.commands==1)
print("bilingual_spec: OK")
