local h = require 'tests.helper'
local t0 = h.checks
local logos = require 'logos'
local m3u = require 'm3u'

local tmp = '/tmp/opencode/mpv-epg-logos-test-' .. tostring(math.random(100000, 999999))
local cache_dir = tmp .. '/mpv-logos'
local playlist_file = tmp .. '/pl.m3u'
local other_playlist = tmp .. '/other.m3u'
os.execute('mkdir -p ' .. cache_dir)

local function write_file(path, content)
   local f = assert(io.open(path, 'w'))
   f:write(content)
   f:close()
end

-- Pre-cached logos (as already present in ~/.cache/mpv-logos)
write_file(cache_dir .. '/c1.png', 'PNG')
write_file(cache_dir .. '/dup1.png', 'PNG')
write_file(cache_dir .. '/dup2.png', 'PNG')
write_file(cache_dir .. '/other.png', 'PNG')

local m3u_text = table.concat({
   '#EXTM3U',
   '#EXTINF:-1 tvg-id="c1" tvg-name="One" tvg-logo="http://logos.example/c1.png?token=1" group-title="G",Channel One',
   'http://stream.example/1',
   '#EXTINF:-1 tvg-id="c2" tvg-name="Two" tvg-logo="http://logos.example/two.jpg",Channel Two',
   'http://stream.example/2',
   '#EXTINF:-1 tvg-id="" tvg-name="" tvg-logo="",No Logo',
   'http://stream.example/3',
   '#EXTINF:-1 tvg-name="FourName" tvg-logo="http://logos.example/four",Channel Four',
   'http://stream.example/4',
   '#EXTINF:-1 tvg-id="dup1" tvg-logo="http://logos.example/dup1.png",Same Name',
   'http://stream.example/dup',
   '#EXTINF:-1 tvg-id="dup2" tvg-logo="http://logos.example/dup2.png",Same Name',
   'http://stream.example/dup',
   '#EXTINF:-1 tvg-id="broken" tvg-logo="http://logos.example/broken.png",Broken Logo',
   'http://stream.example/7',
}, '\n')
local other_text = table.concat({
   '#EXTM3U',
   '#EXTINF:-1 tvg-id="other" tvg-logo="http://logos.example/other.png",Other',
   'http://stream.example/other',
}, '\n')
write_file(playlist_file, m3u_text)
write_file(other_playlist, other_text)

local function file_info(path)
   if path == cache_dir then
      return {size = 0, is_dir = true}
   end
   local f = io.open(path, 'rb')
   if not f then return nil end
   local size = f:seek('end') or 0
   f:close()
   return {size = size, is_dir = false}
end

-- Cache filename / directory helpers -----------------------------------------
h.eq(logos.cache_filename({id = 'c1', tvg_name = 'One', name = 'Channel One',
                           logo = 'http://x/logo.png?x=1'}),
     'c1.png', 'cache name uses id and extension')
h.eq(logos.cache_filename({id = '', tvg_name = 'One', name = 'Channel One',
                           logo = 'http://x/logo.JPG'}),
     'One.jpg', 'cache name uses tvg_name and lower extension')
h.eq(logos.cache_filename({id = '', tvg_name = '', name = 'Channel One',
                           logo = 'http://x/logo'}),
     'Channel_One.png', 'cache name uses sanitized channel name and png default')
h.eq(logos.cache_filename({id = 'a/b..c', tvg_name = '', name = '',
                           logo = 'http://x/logo.jpeg'}),
     'a_b..c.jpeg', 'cache name sanitizes path separators')

local envs = {HOME = '/home/tester', XDG_CACHE_HOME = '/xdg/cache'}
h.eq(logos.resolve_cache_dir('', function(k) return envs[k] end),
     '/xdg/cache/mpv-logos', 'default cache dir uses XDG_CACHE_HOME')
h.eq(logos.resolve_cache_dir('', function(k)
        if k == 'HOME' then return '/home/tester' end
     end),
     '/home/tester/.cache/mpv-logos', 'default cache dir uses HOME/.cache')
h.eq(logos.resolve_cache_dir('', function() return nil end,
                             function(p) return '/expanded/' .. p end),
     '/expanded/~~home/mpv-logos', 'fallback default cache dir expands ~~home')
h.eq(logos.resolve_cache_dir('/custom/logos', function() return envs end,
                             function(p) return p end),
     '/custom/logos', 'configured cache dir used')
h.eq(logos.resolve_cache_dir('~/logos', function() return envs end,
                             function() return '/home/tester/logos' end),
     '/home/tester/logos', 'configured tilde path expanded')

-- Fake mpv environment ---------------------------------------------------------
local state = {
   properties = {path = '', ['media-title'] = '', ['playlist-start'] = 0},
   playlist_path = nil,
   native = {playlist = nil, ['playlist-pos'] = -1, ['playlist-count'] = 0},
   cover = '',
}
local hooks, events, observers = {}, {}, {}
local set_props = {}
local async_calls = {}
local infos, warnings = {}, {}
local loader_calls = {}
local defer_load, deferred = false, nil
local make_dirs = {}

local mp = {
   get_property = function(name)
      if name == 'cover-art-files' then return state.cover end
      if name == 'playlist-path' then return state.playlist_path end
      return state.properties[name]
   end,
   get_property_native = function(name)
      return state.native[name]
   end,
   set_property = function(name, value)
      if name == 'cover-art-files' then state.cover = value end
      set_props[#set_props + 1] = {name = name, value = value}
   end,
   add_hook = function(name, prio, cb) hooks[name] = cb end,
   register_event = function(name, cb) events[name] = cb end,
   observe_property = function(name, kind, cb) observers[name] = cb end,
   command_native_async = function(opts, cb)
      async_calls[#async_calls + 1] = {opts = opts, cb = cb}
      return true
   end,
}
local mp_msg = {
   info = function(...) infos[#infos + 1] = table.concat({...}, ' ') end,
   warn = function(...) warnings[#warnings + 1] = table.concat({...}, ' ') end,
}
local utils = {file_info = file_info}

local function service(config_overrides)
   local config = {logo_enabled = true, curl_path = '/usr/bin/curl'}
   for k, v in pairs(config_overrides or {}) do config[k] = v end
   return logos.new({
      mp = mp,
      utils = utils,
      config = config,
      mp_msg = mp_msg,
      cache_dir = cache_dir,
      load_playlist = function(path, done)
         loader_calls[#loader_calls + 1] = path
         if defer_load then
            deferred = {path = path, done = done}
            return
         end
         if path == playlist_file then return done(m3u_text) end
         if path == other_playlist then return done(other_text) end
         done(nil)
      end,
      make_dir = function(path) make_dirs[#make_dirs + 1] = path end,
   })
end

local svc = service()
svc:start()
h.ok(hooks['on_load'] ~= nil, 'on_load hook registered')
h.ok(events['file-loaded'] ~= nil, 'file-loaded event registered')
h.ok(observers['playlist-pos'] ~= nil, 'playlist-pos observer registered')

-- Initial playlist file load: early cover for playlist-start entry
state.properties.path = playlist_file
state.properties['media-title'] = 'pl.m3u'
state.playlist_path = nil
state.native = {playlist = {{filename = playlist_file, current = true}}, ['playlist-pos'] = 0, ['playlist-count'] = 1}
hooks['on_load']()
h.eq(#loader_calls, 1, 'playlist loaded on first on_load')
h.eq(loader_calls[1], playlist_file, 'playlist path read from path property')
h.eq(state.cover, cache_dir .. '/c1.png', 'cached logo published for playlist-start entry')

-- Repeated on_load does not reload the same playlist, republishes cached logo
state.cover = ''
hooks['on_load']()
h.eq(#loader_calls, 1, 'playlist not reloaded on repeat on_load')
h.eq(state.cover, cache_dir .. '/c1.png', 'repeat on_load republishes cached logo')

-- Channel 1 (cached logo)
state.properties.path = 'http://stream.example/1'
state.playlist_path = playlist_file
state.properties['media-title'] = 'Channel One'
state.native = {
   playlist = {
      {filename = 'http://stream.example/1', title = 'Channel One', current = true},
      {filename = 'http://stream.example/2', title = 'Channel Two'},
   },
   ['playlist-pos'] = 0,
   ['playlist-count'] = 7,
}
state.cover = ''
events['file-loaded']()
h.eq(state.cover, cache_dir .. '/c1.png', 'channel 1 cached logo set')

-- Channel 2 (logo needs async download)
state.properties.path = 'http://stream.example/2'
state.properties['media-title'] = 'Channel Two'
state.native['playlist-pos'] = 1
events['file-loaded']()
h.eq(#async_calls, 1, 'missing logo starts async download')
h.eq(state.cover, cache_dir .. '/c1.png', 'cover not replaced before download finishes')
local args = async_calls[1].opts.args
h.eq(args[1], '/usr/bin/curl', 'download uses configured curl path')
local found_out = false
for i, a in ipairs(args) do
   if a == '-o' and args[i + 1] == cache_dir .. '/c2.jpg.tmp' then found_out = true end
end
h.eq(found_out, true, 'download writes to temp cache file')
h.eq(args[#args], 'http://logos.example/two.jpg', 'download requests tvg-logo URL')
local logo_limit
for i, a in ipairs(args) do if a == '--max-filesize' then logo_limit = args[i + 1] end end
h.eq(logo_limit, '16777216', 'logo download size limited')
write_file(cache_dir .. '/c2.jpg.tmp', 'JPG')
async_calls[1].cb(true, {status = 0})
h.eq(state.cover, cache_dir .. '/c2.jpg', 'downloaded logo published when still current')
local f = io.open(cache_dir .. '/c2.jpg', 'rb')
h.ok(f ~= nil, 'downloaded logo renamed into cache')
if f then f:close() end
f = io.open(cache_dir .. '/c2.jpg.tmp', 'rb')
h.eq(f, nil, 'temp file gone after successful download')

-- Channel without tvg-logo clears cover art
state.properties.path = 'http://stream.example/3'
state.properties['media-title'] = 'No Logo'
state.native['playlist-pos'] = 2
events['file-loaded']()
h.eq(state.cover, '', 'entry without tvg-logo clears cover-art-files')

-- Duplicate URLs and names: positional lookup picks the right logo
state.properties.path = 'http://stream.example/dup'
state.properties['media-title'] = 'Same Name'
state.native['playlist-pos'] = 5
observers['playlist-pos'](nil, 5)
h.eq(state.cover, cache_dir .. '/dup2.png', 'second duplicate entry uses positional entry 6')
state.native['playlist-pos'] = 4
observers['playlist-pos'](nil, 4)
h.eq(state.cover, cache_dir .. '/dup1.png', 'first duplicate entry uses positional entry 5')

-- Failed download keeps current cover and logs a warning
state.properties.path = 'http://stream.example/7'
state.properties['media-title'] = 'Broken Logo'
state.native['playlist-pos'] = 6
events['file-loaded']()
h.eq(#async_calls, 2, 'broken logo starts another download')
local cover_before = state.cover
async_calls[2].cb(false, {status = 7})
h.eq(state.cover, cover_before, 'failed download leaves cover unchanged')
local has_warn = false
for _, line in ipairs(warnings) do
   if line:find('download failed', 1, true) then has_warn = true end
end
h.eq(has_warn, true, 'failed download warns')

-- New playlist path reloads entries
state.playlist_path = other_playlist
state.properties.path = 'http://stream.example/other'
state.properties['media-title'] = 'Other'
state.native = {
   playlist = {{filename = 'http://stream.example/other', title = 'Other', current = true}},
   ['playlist-pos'] = 0,
   ['playlist-count'] = 1,
}
events['file-loaded']()
h.eq(loader_calls[#loader_calls], other_playlist, 'changed playlist reloaded')
h.eq(state.cover, cache_dir .. '/other.png', 'logo from new playlist applied')

-- Cached logo only sets property when it differs
state.cover = cache_dir .. '/other.png'
local set_count = #set_props
events['file-loaded']()
h.eq(#set_props, set_count, 'same cover path is not set again')

-- Missing playlist warns and does not crash
state.playlist_path = tmp .. '/missing.m3u'
state.properties.path = 'http://stream.example/x'
state.properties['media-title'] = 'X'
events['file-loaded']()
local missing_warn = false
for _, line in ipairs(warnings) do
   if line:find('playlist not readable', 1, true) then missing_warn = true end
end
h.eq(missing_warn, true, 'unreadable playlist warns')

-- A remote playlist arrives later: nothing blocks, the cover follows
defer_load = true
state.cover = ''
state.playlist_path = 'http://lists.example/get.php?username=bob&password=pw'
state.properties.path = 'http://stream.example/1'
state.native = {playlist = {{filename = 'http://stream.example/1', current = true}},
   ['playlist-pos'] = -1, ['playlist-count'] = 7}
local slow = service()
slow:apply('on_load')
h.ok(deferred ~= nil, 'remote playlist requested')
h.eq(state.cover, '', 'no cover before the playlist arrived')
deferred.done(m3u_text)
h.eq(state.cover, cache_dir .. '/c1.png', 'cover applied once the playlist arrived')

local first = deferred
state.playlist_path = 'http://lists.example/second.m3u'
slow:apply('on_load')
first.done(m3u_text)
h.eq(#slow.entries, 0, 'late reply for a former playlist is ignored')
deferred.done(nil)
for _, line in ipairs(warnings) do
   h.ok(not line:find('password', 1, true), 'warnings hold no credentials: ' .. line)
end
for _, line in ipairs(infos) do
   h.ok(not line:find('password', 1, true), 'log holds no credentials: ' .. line)
end
defer_load = false

-- Disabled service registers nothing and does nothing
local hooks2, events2, observers2 = {}, {}, {}
mp.add_hook = function(n) hooks2[n] = true end
mp.register_event = function(n) events2[n] = true end
mp.observe_property = function(n) observers2[n] = true end
local disabled = service({logo_enabled = false})
disabled:start()
disabled:apply('test')
h.eq(next(hooks2), nil, 'disabled logo service registers no hook')
h.eq(next(events2), nil, 'disabled logo service registers no event')
h.eq(next(observers2), nil, 'disabled logo service registers no observer')

os.execute('rm -rf ' .. tmp)
h.report('test_logos', t0)
