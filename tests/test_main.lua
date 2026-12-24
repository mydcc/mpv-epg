local h = require 'tests.helper'
local t0 = h.checks

local tmp_root = '/tmp/opencode/mpv-epg-main-test-' .. tostring(math.random(100000, 999999))
local home = tmp_root .. '/home'
local cache_dir = home .. '/.cache/mpv-epg'
local logo_cache_dir = tmp_root .. '/logos'
os.execute('mkdir -p ' .. cache_dir .. ' ' .. logo_cache_dir)
local ch1_logo = logo_cache_dir .. '/ch1.png'
local ch2_logo = logo_cache_dir .. '/ch2.png'
for _, path in ipairs({ch1_logo, ch2_logo}) do
   local f = assert(io.open(path, 'w'))
   f:write('PNG')
   f:close()
end

-- Build an EPG cache for the test playlist under the temporary HOME
local cache = require 'cache'
local cache_config = {
   epg_tmp_dir = cache_dir,
   cache_file_head = 'mpv-epg-CACHE',
   auto_cache_refresh = false,
   cache_refresh_days = 2,
}
local utils_stub = {}
utils_stub.join_path = function(a, b) return a .. '/' .. b end
utils_stub.file_info = function(path)
   if path == cache_dir or path == logo_cache_dir then
      return {mtime = os.time(), size = 0, is_dir = true}
   end
   local f = io.open(path)
   if not f then return nil end
   local stat = f:seek('end')
   f:close()
   return {mtime = os.time(), size = stat, is_dir = false}
end
utils_stub.readdir = function() return nil end
local subprocess_calls = {}
utils_stub.subprocess = function(opts)
   subprocess_calls[#subprocess_calls + 1] = opts.args
   if opts.args[1] == 'gdbus' then
      return {status = 1, stdout = ''}
   end
   return {status = 0, stdout = ''}
end

local function stamp(ts)
   return os.date('%Y%m%d%H%M', ts) .. '00'
end
local local_zone = math.floor(os.difftime(os.time(), os.time(os.date('!*t'))) / 3600)
local now = os.time()
local function channel_programmes(prefix)
   return {
      {title = prefix .. ' Current Show', desc = prefix .. ' Description',
       zone = local_zone, start = stamp(now - 1800), stop = stamp(now + 1800),
       name = {prefix}},
      {title = prefix .. ' Upcoming Show', desc = prefix .. ' Upcoming Desc',
       zone = local_zone, start = stamp(now + 3600), stop = stamp(now + 5400),
       name = {prefix}},
   }
end
local epg_url = 'http://example.com/epg.xml'
local cache_file = cache.url_to_cache_path(cache_config, utils_stub, epg_url)
local saved = cache.save(cache_config, {
   ch1 = channel_programmes('Test Channel 1'),
   ch2 = channel_programmes('Test Channel 2'),
}, cache_file, epg_url)
h.eq(saved, true, 'test cache saved')

local playlist_file = tmp_root .. '/playlist.m3u'
local pf = io.open(playlist_file, 'w')
pf:write(table.concat({
   '#EXTM3U url-tvg="' .. epg_url .. '"',
   '#EXTINF:-1 tvg-id="ch1" tvg-name="Test One" tvg-logo="http://logos.example/ch1.png",Test Channel 1',
   'http://stream.example/ch1',
   '#EXTINF:-1 tvg-id="ch2" tvg-name="Test Two" tvg-logo="http://logos.example/ch2.png",Test Channel 2',
   'http://stream.example/ch2',
}, '\n'))
pf:close()

-- Stub the mpv Lua API before loading main.lua
local state = {
   playlist_path = playlist_file,
   media_title = 'Test Channel 1',
   stream_url = 'http://stream.example/ch1',
   path = 'http://stream.example/ch1',
   playlist_pos = 0,
   playlist_count = 2,
   playlist = {
      {filename = 'http://stream.example/ch1', title = 'Test Channel 1', current = true},
      {filename = 'http://stream.example/ch2', title = 'Test Channel 2'},
   },
}
local props = {}
local hooks = {}
local observers = {}
local async_calls = {}
local overlay = {data = '', removed = 0, updated = 0}
function overlay:remove() self.removed = self.removed + 1 end
function overlay:update() self.updated = self.updated + 1 end

local keybindings = {}
local handlers = {}
local timers = {}
local timeouts = {}
local osd_ass_calls = {}
local logs = {}
local osd_messages = {}

local function new_ass()
   local a = {text = ''}
   function a:new_event() end
   function a:pos(x, y) self.text = self.text .. string.format('pos(%s,%s);', x, y) end
   function a:append(s) self.text = self.text .. s end
   function a:draw_start() end
   function a:draw_stop() end
   function a:round_rect_cw(...) end
   function a:rect_cw(...) end
   return a
end

local mp_stub = {
   get_script_directory = function() return '.' end,
   get_property = function(name)
      if name == 'playlist-path' then return state.playlist_path end
      if name == 'media-title' then return state.media_title end
      if name == 'stream-open-filename' then return state.stream_url end
      if name == 'path' then return state.path end
      if name == 'playlist-start' then return 0 end
      if name == 'cover-art-files' then return props['cover-art-files'] or '' end
      return props[name]
   end,
   get_property_native = function(name)
      if name == 'playlist' then return state.playlist end
      if name == 'playlist-pos' then return state.playlist_pos end
      if name == 'playlist-count' then return state.playlist_count end
      return props[name]
   end,
   set_property = function(name, value)
      props[name] = value
   end,
   add_hook = function(name, priority, cb)
      hooks[name] = cb
   end,
   observe_property = function(name, kind, cb)
      observers[name] = cb
   end,
   command_native_async = function(opts, cb)
      async_calls[#async_calls + 1] = {args = opts.args, cb = cb}
      return true
   end,
   get_osd_size = function() return 1920, 1080 end,
   set_osd_ass = function(w, h, text)
      osd_ass_calls[#osd_ass_calls + 1] = {w = w, h = h, text = text}
   end,
   create_osd_overlay = function()
      return overlay
   end,
   add_key_binding = function(key, cb)
      keybindings[key] = cb
   end,
   register_event = function(name, cb)
      handlers[name] = handlers[name] or {}
      handlers[name][#handlers[name] + 1] = cb
   end,
   add_timeout = function(seconds, cb)
      local timer = {seconds = seconds, callback = cb, killed = false}
      function timer:kill() self.killed = true end
      timeouts[#timeouts + 1] = timer
      return timer
   end,
   add_periodic_timer = function(seconds, cb)
      local timer = {seconds = seconds, callback = cb, killed = false}
      function timer:kill() self.killed = true end
      timers[#timers + 1] = timer
      return timer
   end,
   command_native = function(cmd)
      if cmd[1] == 'expand-path' then return cmd[2] end
      return cmd[1]
   end,
   osd_message = function(text, duration)
      osd_messages[#osd_messages + 1] = {text = text, duration = duration}
   end,
}
local msg_stub = {
   info = function(...) logs[#logs + 1] = table.concat({...}, ' ') end,
   warn = function(...) logs[#logs + 1] = 'WARN: ' .. table.concat({...}, ' ') end,
   error = function(...) logs[#logs + 1] = 'ERROR: ' .. table.concat({...}, ' ') end,
}
local assdraw_stub = {ass_new = new_ass}

package.preload['mp'] = function() return mp_stub end
package.preload['mp.utils'] = function() return utils_stub end
package.preload['mp.assdraw'] = function() return assdraw_stub end
package.preload['mp.msg'] = function() return msg_stub end

local theme = require 'theme'
local kdeglobals_file = tmp_root .. '/kdeglobals'
local kf0 = io.open(kdeglobals_file, 'w')
kf0:write('[General]\nAccentColor=255,0,0\n')
kf0:close()
package.loaded['config'] = {
   theme = 'auto',
   theme_kdeglobals = kdeglobals_file,
   theme_env = '',
   theme_refresh_interval = 2,
   theme_portal_interval = 0,
   logo_enabled = true,
   logo_cache_dir = logo_cache_dir,
}

local real_getenv = os.getenv
os.getenv = function(name)
   if name == 'HOME' then return home end
   if name == 'LOCALAPPDATA' then return nil end
   return real_getenv(name)
end

local ok, err = xpcall(function()
   dofile('main.lua')
end, debug.traceback)
os.getenv = real_getenv
h.ok(ok, 'main.lua loads with stubbed mpv API: ' .. tostring(err))
h.ok(keybindings['h'] ~= nil, 'key h bound')
h.ok(keybindings['y'] ~= nil, 'key y bound')
h.ok(keybindings['n'] ~= nil, 'key n bound')
h.ok(keybindings['k'] ~= nil, 'key k bound')
h.ok(keybindings['c'] ~= nil, 'key c bound')
h.ok(keybindings['F1'] ~= nil, 'key F1 bound')
h.ok(keybindings['F5'] ~= nil, 'key F5 bound')
h.ok(keybindings['F6'] ~= nil, 'key F6 bound')
h.ok(handlers['file-loaded'] and #handlers['file-loaded'] == 3, 'three file-loaded handlers')
h.ok(hooks['on_load'] ~= nil, 'logo on_load hook registered')
h.ok(observers['playlist-pos'] ~= nil, 'logo playlist-pos observer registered')

local function fire(event)
   for _, cb in ipairs(handlers[event] or {}) do cb() end
end

-- Channel switch: compact overlay only, no curl, no full-screen background
fire('start-file')
fire('file-loaded')
h.ok(overlay.data ~= '', 'compact overlay data set on channel switch')
h.contains(overlay.data, '\\an7\\pos(24,24)', 'auto overlay anchored top-left')
h.contains(overlay.data, 'Test Channel 1 Current Show', 'auto overlay shows current show')
h.not_contains(overlay.data, 'Test Channel 1 Description', 'auto overlay hides description')
h.not_contains(overlay.data, 'Upcoming Show', 'auto overlay hides upcoming show')
h.not_contains(overlay.data, '\\fs50', 'auto overlay has no full-screen title style')
h.eq(osd_ass_calls[#osd_ass_calls].text, '', 'compact mode leaves global OSD empty')
local mkdir_calls, curl_calls = 0, 0
for _, args in ipairs(subprocess_calls) do
   if args[1] == '/usr/bin/mkdir' then mkdir_calls = mkdir_calls + 1 end
   if args[1] == '/usr/bin/curl' then curl_calls = curl_calls + 1 end
end
h.eq(mkdir_calls, 1, 'mkdir subprocess ran once')
h.eq(curl_calls, 0, 'no download subprocess ran')
local red_title = theme.derive_palette({255, 0, 0}).title_color
local blue_title = theme.derive_palette({0, 0, 255}).title_color
h.contains(overlay.data, '1c&H' .. red_title .. '&', 'initial accent comes from KDE file')
h.contains(overlay.data, '3c&H000000&', 'compact overlay uses configured border color')
h.ok(#timeouts >= 1, 'auto-close timer scheduled for compact overlay')
h.ok(overlay.updated >= 1, 'overlay update called')
h.eq(props['cover-art-files'], ch1_logo, 'channel 1 logo published as cover art')

-- Periodic progress refresh keeps compact markup and anchor intact
local progress_timer
for _, timer in ipairs(timers) do
   if timer.seconds == 5 then progress_timer = timer end
end
h.ok(progress_timer ~= nil, 'progress timer registered')
progress_timer.callback()
h.contains(overlay.data, '\\an7\\pos(24,24)', 'progress refresh keeps anchor markup')
h.contains(overlay.data, 'Test Channel 1 Current Show', 'progress refresh keeps current title')
h.not_contains(overlay.data, '(24,24%)', 'progress refresh does not corrupt position')
h.ok(overlay.data:find('%(%d+%.%d+%%%)') ~= nil, 'progress refresh keeps percentage placeholder')

-- Automatic theme change: rewrite kdeglobals, poll timer repaints visible overlay
local kf = io.open(kdeglobals_file, 'w')
kf:write('[General]\nAccentColor=0,0,255\n')
kf:close()
local theme_timer
for _, tm in ipairs(timers) do
   if tm.seconds == 2 then theme_timer = tm end
end
h.ok(theme_timer ~= nil, 'theme watcher timer registered')
theme_timer.callback()
h.contains(overlay.data, '1c&H' .. blue_title .. '&', 'live accent change repaints overlay')
h.not_contains(overlay.data, '1c&H' .. red_title .. '&', 'old accent color replaced')

-- Manual full schedule via h
keybindings['h']()
h.contains(overlay.data, 'Test Channel 1 Current Show', 'manual overlay shows current show')
h.contains(overlay.data, 'Test Channel 1 Description', 'manual overlay shows description')
h.contains(overlay.data, 'Test Channel 1 Upcoming Show', 'manual overlay shows upcoming shows')
keybindings['esc']()
h.eq(osd_ass_calls[#osd_ass_calls].text, '', 'esc clears OSD')

-- Channel switch to channel 2, then n opens the full schedule
state.media_title = 'Test Channel 2'
state.stream_url = 'http://stream.example/ch2'
state.path = 'http://stream.example/ch2'
state.playlist_pos = 1
state.playlist[1].current = false
state.playlist[2].current = true
fire('file-loaded')
h.eq(props['cover-art-files'], ch2_logo, 'channel 2 logo published as cover art')
h.contains(overlay.data, 'Test Channel 2 Current Show', 'channel 2 compact show')
h.not_contains(overlay.data, 'Test Channel 2 Upcoming Show', 'channel 2 compact hides upcoming')
keybindings['n']()
h.contains(overlay.data, 'Test Channel 2 Upcoming Show', 'n reveals upcoming shows from compact')
h.eq(timeouts[#timeouts].killed, true, 'n keeps the schedule visible by killing auto-close')

-- Scrolling forward removes the spacer then the current programme; p goes back
keybindings['n']()
h.contains(overlay.data, 'Test Channel 2 Current Show', 'first n scroll keeps current show')
keybindings['n']()
h.not_contains(overlay.data, 'Test Channel 2 Current Show', 'second n scroll hides current show')
h.contains(overlay.data, 'Test Channel 2 Upcoming Show', 'second n scroll shows upcoming show')
keybindings['k']()
h.contains(overlay.data, 'Test Channel 2 Current Show', 'p scrolls back to current show')
keybindings['k']()
h.contains(overlay.data, 'Test Channel 2 Current Show', 'second p scroll reaches top')

-- Toggle y: visible full schedule hides, hidden state shows again
local removed_before = overlay.removed
keybindings['y']()
h.eq(overlay.removed, removed_before + 1, 'y hides visible full schedule')
keybindings['y']()
h.contains(overlay.data, 'Test Channel 2 Description', 'y shows full schedule when hidden')
keybindings['y']()
h.eq(overlay.removed, removed_before + 2, 'y hides full schedule again')

-- Regression: esc resets visibility so the next y shows instead of hiding
keybindings['y']()
h.contains(overlay.data, 'Test Channel 2 Description', 'y shows after previous hide')
keybindings['esc']()
h.eq(osd_ass_calls[#osd_ass_calls].text, '', 'esc clears OSD')
keybindings['y']()
h.contains(overlay.data, 'Test Channel 2 Description', 'y after esc shows full schedule again')
keybindings['y']()
h.eq(overlay.removed, removed_before + 4, 'y hides again before compact test')

-- Compact overlay on demand via i, auto-close, then y still shows full schedule
keybindings['c']()
h.contains(overlay.data, '\\an7\\pos(24,24)', 'i shows compact overlay')
h.contains(overlay.data, 'Test Channel 2 Current Show', 'compact key shows current programme')
h.not_contains(overlay.data, 'Test Channel 2 Description', 'compact key omits description')
local auto_close = timeouts[#timeouts]
h.ok(auto_close ~= nil, 'compact key schedules auto-close')
local removed_now = overlay.removed
auto_close.callback()
h.eq(overlay.removed, removed_now + 1, 'auto-close hides compact overlay')
keybindings['y']()
h.contains(overlay.data, 'Test Channel 2 Description', 'y after auto-close shows full schedule')
keybindings['y']()

-- Help key shows configured keys via mpv OSD
keybindings['F1']()
h.ok(#osd_messages == 1, 'help key sends one OSD message')
h.contains(osd_messages[1].text, 'mpv-epg:', 'help text has prefix')
h.contains(osd_messages[1].text, 'guide', 'help text lists guide key')
h.contains(osd_messages[1].text, 'now', 'help text lists now key')
h.contains(osd_messages[1].text, 'update', 'help text lists update key')

-- Background refresh for a new playlist without EPG cache:
-- file-loaded must not run sync curl; async callback parses and shows EPG.
local epg2_url = 'http://example.com/epg2.xml'
local playlist2_file = tmp_root .. '/playlist2.m3u'
local p2 = io.open(playlist2_file, 'w')
p2:write(table.concat({
   '#EXTM3U url-tvg="' .. epg2_url .. '"',
   '#EXTINF:-1 tvg-id="ch9",Channel Nine',
   'http://stream.example/ch9',
}, '\n'))
p2:close()
local function utc_stamp(ts)
   return os.date('!%Y%m%d%H%M%S', ts)
end
local xml2 = string.format([[
<?xml version="1.0" encoding="UTF-8"?>
<tv>
  <channel id="ch9"><display-name>Channel Nine</display-name></channel>
  <programme start="%s +0000" stop="%s +0000" channel="ch9">
    <title>Channel Nine Current Show</title><desc>Nine description</desc>
  </programme>
</tv>
]], utc_stamp(now - 1800), utc_stamp(now + 1800))
local async_before = #async_calls
state.playlist_path = playlist2_file
state.media_title = 'Channel Nine'
state.stream_url = 'http://stream.example/ch9'
state.path = 'http://stream.example/ch9'
state.playlist_pos = 0
state.playlist_count = 1
state.playlist = {
   {filename = 'http://stream.example/ch9', title = 'Channel Nine', current = true},
}
fire('start-file')
fire('file-loaded')
h.ok(#async_calls > async_before, 'missing EPG cache starts async download')
local download_call
for i = async_before + 1, #async_calls do
   local args = async_calls[i].args
   if args and args[#args] == epg2_url then
      download_call = async_calls[i]
   end
end
h.ok(download_call ~= nil, 'async curl call uses EPG url')
local curl_sync = 0
for _, args in ipairs(subprocess_calls) do
   if args[1] == '/usr/bin/curl' then curl_sync = curl_sync + 1 end
end
h.eq(curl_sync, 0, 'file-loaded performs no synchronous curl download')
local tmp_download
for i, a in ipairs(download_call.args) do
   if a == '-o' then tmp_download = download_call.args[i + 1] end
end
h.ok(tmp_download ~= nil, 'async curl writes temp file')
local tf = io.open(tmp_download, 'w')
tf:write(xml2)
tf:close()
download_call.cb(true, {status = 0})
h.not_contains(tostring(overlay.data), 'Test Channel 2', 'old channel overlay replaced')
h.contains(overlay.data, 'Channel Nine Current Show', 'async EPG update shows current programme')
local epg2_cache = cache.url_to_cache_path(cache_config, utils_stub, epg2_url)
h.ok(io.open(epg2_cache, 'rb') ~= nil, 'async update wrote EPG cache atomically')
h.ok(io.open(epg2_cache .. '_index', 'rb') ~= nil, 'async update wrote EPG index')
h.eq(io.open(tmp_download, 'rb'), nil, 'download temp file removed')

-- No unexpected Lua errors were logged
local errors = 0
for _, line in ipairs(logs) do
   if line:find('ERROR:', 1, true) then errors = errors + 1 end
end
h.eq(errors, 0, 'no errors logged')

os.execute('rm -rf ' .. tmp_root)
h.report('test_main', t0)
