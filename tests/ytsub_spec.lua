local s = dofile('tests/playback_stub.lua')
local mp, p = s.mp, s.props
local data, cached
function mp.options.read_options(o) o.source_lang = 'en' end
function mp.utils.file_info() return {is_dir=true,is_file=cached,size=200} end
function mp.utils.parse_json() return data end
function mp.set_property_number(k,v) p[k]=v; return true end
dofile('scripts/ytsub.lua')
s.keys.auto()
p['user-data/mpv/ytdl/json-subprocess-result'] = {stdout='invalid'}
s.keys.auto()
data = {id='abc',automatic_captions={}}
s.keys.auto()
local vtt = {{ext='vtt'}}
data.automatic_captions.en = vtt
s.keys.auto()
assert(#s.commands == 0 and s.message:find('Không tải'))
cached = true
s.keys.auto()
assert(s.last():find('abc.en.vtt select',1,true))
data.automatic_captions = {['ja-orig']=vtt}
s.keys.auto()
assert(s.last():find('abc.ja-orig.vtt select',1,true))
data.automatic_captions.en = vtt
p['track-list'] = {{type='sub',id=9,['external-filename']='/fake/mpv/config/abc.en.vtt'}}
s.keys.auto()
assert(p['secondary-sid']==9)
data.automatic_captions = {['en-orig']=vtt,en=vtt}
s.keys.auto()
assert(#s.commands == 5 and s.last():find('abc.en-orig.vtt select',1,true))
cached = false
local calls,args=0
function mp.command_native(command)
    calls=calls+1
    args=table.concat(command.args,' ')
    return {status=1,stderr='HTTP Error 429: Too Many Requests'}
end
s.keys.auto()
s.keys.auto()
assert(calls==1)
cached=true
s.keys.auto()
assert(calls==1 and s.last():find('abc.en-orig.vtt select',1,true))
cached=false
s.now=121
s.keys.auto()
assert(calls==2)
assert(not args:find('cookies',1,true) and args:find(' -- abc',1,true))
p['ytdl-raw-options'] = {['cookies-from-browser']='brave',proxy='http://127.0.0.1:1',['sub-lang']='vi.*'}
s.now=300
s.keys.auto()
assert(calls==3)
assert(args:find('--cookies-from-browser brave --proxy http://127.0.0.1:1 -- abc',1,true))
assert(not args:find('vi.*',1,true))
print('ytsub_spec: OK')
