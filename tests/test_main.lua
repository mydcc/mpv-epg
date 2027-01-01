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
   cache_file_head = 'mpv-epg-CACHE2',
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
local local_zone = h.local_zone()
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
local osd_w, osd_h = 1920, 1080
local props = {}
local hooks = {}
local observers = {}
local async_calls = {}
local overlay = {data = '', removed = 0, updated = 0}
function overlay:remove() self.removed = self.removed + 1 end
function overlay:update() self.updated = self.updated + 1 end

local overlays_created = 0
local keybindings = {}
local handlers = {}
local timers = {}
local timeouts = {}
local osd_ass_calls = {}
local logs = {}
local osd_messages = {}
local commands = {}
local script_messages = {}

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
      if name == 'metadata' then return state.metadata end
      if name == 'chapter-list' then return state.chapters end
      if name == 'duration' then return state.duration end
      if name == 'time-pos' then return state.time_pos end
      if name == 'percent-pos' then return state.percent_pos end
      return props[name]
   end,
   get_property_number = function(name)
      if name == 'duration' then return state.duration end
      if name == 'time-pos' then return state.time_pos end
      if name == 'percent-pos' then return state.percent_pos end
      return nil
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
   get_osd_size = function() return osd_w, osd_h end,
   set_osd_ass = function(w, h, text)
      osd_ass_calls[#osd_ass_calls + 1] = {w = w, h = h, text = text}
   end,
   create_osd_overlay = function()
      overlays_created = overlays_created + 1
      if overlays_created == 1 then return overlay end
      local measure = {data = ''}
      function measure:update()
         local size = tonumber(self.data:match('\\fs(%d+)')) or 0
         local text = self.data:match('}(.*)$') or ''
         return {x0 = 0, x1 = math.min(self.res_x, #text * size * 0.5)}
      end
      return measure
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
   commandv = function(...)
      commands[#commands + 1] = {...}
   end,
   register_script_message = function(name, cb)
      script_messages[name] = cb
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
   language = 'en',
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
h.ok(keybindings['TAB'] ~= nil, 'key TAB bound')
h.ok(keybindings['c'] ~= nil, 'key c bound')
h.ok(keybindings['F1'] ~= nil, 'key F1 bound')
h.ok(keybindings['F5'] ~= nil, 'key F5 bound')
h.ok(keybindings['F6'] ~= nil, 'key F6 bound')
h.ok(keybindings['esc'] ~= nil, 'key esc bound')
h.eq(keybindings['h'], nil, 'old key h removed')
h.eq(keybindings['y'], nil, 'old key y removed')
h.eq(keybindings['n'], nil, 'old key n removed')
h.eq(keybindings['k'], nil, 'old key k removed')

-- Empty hotkey strings (script-opts disable syntax) must not bind
local keys_mod = require 'keys'
local bound = {}
local section_calls = {}
local mp_mini = {
   add_key_binding = function(key, cb) bound[key] = cb end,
   commandv = function(...) section_calls[#section_calls + 1] = {...} end,
   register_script_message = function() end,
}
local noop = function() end
local keys_empty = keys_mod.new(mp_mini, {
   key_close_program = '', key_guide_toggle = 'TAB',
   key_show_now = false,
   key_page_prev = '', key_page_next = '', key_wheel_prev = '',
   key_wheel_next = '', key_channel_prev = '', key_channel_next = '',
   key_channel_play = '', key_guide_home = '', key_jump_prev = '',
   key_jump_next = '',
})
keys_empty.bind({close = noop, toggle_guide = noop, show_now = noop,
                 preload = noop, update = noop, help = noop,
                 scroll = noop, browse = noop, play = noop, home = noop})
h.eq(bound[''], nil, 'empty hotkey string binds nothing')
h.eq(bound['TAB'] ~= nil, true, 'non-empty hotkey still binds')

local function section_text()
   for _, call in ipairs(section_calls) do
      if call[1] == 'define-section' then return call[3] end
   end
   return nil
end
h.eq(section_text(), nil, 'all page keys empty: no guide section defined')
local keys_mixed = keys_mod.new(mp_mini, {
   key_close_program = 'esc', key_guide_toggle = 'TAB',
   key_show_now = 'c',
   key_page_prev = '', key_page_next = 'DOWN', key_wheel_prev = '',
   key_wheel_next = '', key_channel_prev = '', key_channel_next = '',
   key_channel_play = '', key_guide_home = '', key_jump_prev = '',
   key_jump_next = '',
})
local mixed = section_text()
h.ok(mixed ~= nil and mixed:find('DOWN script-message', 1, true),
     'mixed case: only set page key in section')
h.eq(mixed and mixed:find('UP script-message', 1, true), nil,
     'mixed case: empty page key omitted from section')

h.ok(handlers['file-loaded'] and #handlers['file-loaded'] == 3, 'three file-loaded handlers')
h.ok(hooks['on_load'] ~= nil, 'logo on_load hook registered')
h.ok(observers['playlist-pos'] ~= nil, 'logo playlist-pos observer registered')
h.ok(script_messages['mpv-epg-page-prev'] ~= nil, 'page prev message registered')
h.ok(script_messages['mpv-epg-page-next'] ~= nil, 'page next message registered')

local function section_defined_with(needle)
   for _, cmd in ipairs(commands) do
      if cmd[1] == 'define-section' and cmd[2] == 'mpv-epg-guide-page'
         and type(cmd[3]) == 'string' and cmd[3]:find(needle, 1, true) then
         return true
      end
   end
   return false
end
local function page_section_enabled()
   local enabled = false
   for _, cmd in ipairs(commands) do
      if cmd[2] == 'mpv-epg-guide-page' then
         if cmd[1] == 'enable-section' then enabled = true end
         if cmd[1] == 'disable-section' then enabled = false end
      end
   end
   return enabled
end
h.eq(section_defined_with('UP script-message mpv-epg-page-prev'), true, 'UP bound modally')
h.eq(section_defined_with('DOWN script-message mpv-epg-page-next'), true, 'DOWN bound modally')
h.eq(section_defined_with('WHEEL_UP script-message mpv-epg-page-prev'), true, 'wheel up bound modally')
h.eq(section_defined_with('WHEEL_DOWN script-message mpv-epg-page-next'), true, 'wheel down bound modally')

local function fire(event)
   for _, cb in ipairs(handlers[event] or {}) do cb() end
end

-- Channel switch: compact overlay only, modal page keys inactive
fire('start-file')
fire('file-loaded')
h.eq(page_section_enabled(), false, 'page section disabled for compact overlay')
h.ok(overlay.data ~= '', 'compact overlay data set on channel switch')
h.not_contains(overlay.data, '\\p1', 'auto overlay is text-only without panel shapes')
h.contains(overlay.data, '\\an7\\pos(36,36)', 'auto overlay text at compact top-left corner')
h.contains(overlay.data, 'Test Channel 1 Current Show', 'auto overlay shows current show')
h.not_contains(overlay.data, 'Test Channel 1 Description', 'compact overlay omits description')
h.contains(overlay.data, 'Test Channel 1 · ', 'compact overlay shows channel info')
h.not_contains(overlay.data, 'Upcoming Show', 'auto overlay hides upcoming show')
h.not_contains(overlay.data, '\\fs50', 'auto overlay has no full-screen title style')
h.ok(osd_ass_calls[#osd_ass_calls].text ~= '', 'compact mode draws top progress bar on global OSD')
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
h.eq(overlay.res_x, 1920, 'overlay PlayResX matches OSD width')
h.eq(overlay.res_y, 1080, 'overlay PlayResY matches OSD height')
h.eq(props['cover-art-files'], ch1_logo, 'channel 1 logo published as cover art')

-- Periodic progress refresh keeps compact markup and anchor intact
local progress_timer
for _, timer in ipairs(timers) do
   if timer.seconds == 5 then progress_timer = timer end
end
h.ok(progress_timer ~= nil, 'progress timer registered')
progress_timer.callback()
h.contains(overlay.data, '\\an7\\pos(36,36)', 'progress refresh keeps text anchor')
h.contains(overlay.data, 'Test Channel 1 Current Show', 'progress refresh keeps current title')
h.contains(overlay.data, '\\an9\\pos(1676,47)', 'progress refresh keeps right info anchor')

-- Height-only resize re-renders compact overlay with the shared scale
local resize_timer
for _, tm in ipairs(timers) do
   if tm.seconds == 1 then resize_timer = tm break end
end
h.ok(resize_timer ~= nil, 'resize watcher timer registered')
osd_w, osd_h = 1920, 900
resize_timer.callback()
h.contains(overlay.data, '\\an7\\pos(30,30)', 'height-only resize re-renders compact overlay')
h.contains(overlay.data, '\\fs38', 'height-only resize scales compact title')
h.contains(overlay.data, '\\an9\\pos(1714,40)', 'height-only resize scales right info')
h.eq(osd_ass_calls[#osd_ass_calls].w, 1920, 'resize updates OSD width')
h.eq(osd_ass_calls[#osd_ass_calls].h, 900, 'resize updates OSD height')
h.eq(overlay.res_y, 900, 'resize updates overlay PlayResY to OSD height')
h.eq(overlay.res_x, 1920, 'resize updates overlay PlayResX to OSD width')
osd_w, osd_h = 1920, 1080
resize_timer.callback()
h.contains(overlay.data, '\\an7\\pos(36,36)', 'resize back restores compact corner')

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

-- TAB opens the improved full guide using enlarged typography
keybindings['TAB']()
h.eq(page_section_enabled(), true, 'page section enabled while guide open')
h.contains(overlay.data, 'Test Channel 1 Current Show', 'guide shows current show')
h.contains(overlay.data, 'Test Channel 1 Description', 'guide shows description')
h.contains(overlay.data, 'Test Channel 1 Upcoming Show', 'guide shows upcoming rows')
h.contains(overlay.data, 'Test Channel 1 Upcoming Desc', 'guide shows upcoming description')
h.contains(overlay.data, '\\fs51', 'guide uses enlarged title size')
h.contains(overlay.data, '\\fs36', 'guide uses enlarged upcoming title size')
h.contains(overlay.data, '\\fs30', 'guide uses harmonized 30 body size')
h.contains(overlay.data, '↑/↓ or Wheel scroll', 'guide footer shows modal page hint')
h.contains(overlay.data, '1/1', 'guide footer shows page indicator')
h.eq(overlay.res_x, 1920, 'full guide overlay PlayResX matches OSD width')
h.eq(overlay.res_y, 1080, 'full guide overlay PlayResY matches OSD height')
local removed_before_tab = overlay.removed
script_messages['mpv-epg-page-next']()
h.contains(overlay.data, 'Test Channel 1 Current Show', 'page next keeps current block')
script_messages['mpv-epg-page-prev']()
h.contains(overlay.data, 'Test Channel 1 Upcoming Show', 'page prev shows upcoming rows')
keybindings['TAB']()
h.eq(overlay.removed, removed_before_tab + 1, 'TAB closes visible guide')
h.eq(page_section_enabled(), false, 'page section disabled after TAB close')

-- ESC also resets state and disables page keys
keybindings['TAB']()
h.contains(overlay.data, 'Test Channel 1 Description', 'TAB reopens guide after hide')
keybindings['esc']()
h.eq(osd_ass_calls[#osd_ass_calls].text, '', 'esc clears OSD')
h.eq(page_section_enabled(), false, 'esc disables page section')
keybindings['TAB']()
h.contains(overlay.data, 'Test Channel 1 Description', 'TAB after esc opens guide again')
keybindings['TAB']()

-- Channel switch to channel 2: compact, TAB opens guide, pages stay fixed
state.media_title = 'Test Channel 2'
state.stream_url = 'http://stream.example/ch2'
state.path = 'http://stream.example/ch2'
state.playlist_pos = 1
state.playlist[1].current = false
state.playlist[2].current = true
fire('file-loaded')
h.eq(props['cover-art-files'], ch2_logo, 'channel 2 logo published as cover art')
h.eq(page_section_enabled(), false, 'page section disabled for channel 2 compact')
h.contains(overlay.data, 'Test Channel 2 Current Show', 'channel 2 compact show')
h.not_contains(overlay.data, 'Test Channel 2 Upcoming Show', 'channel 2 compact hides upcoming')
keybindings['TAB']()
h.eq(page_section_enabled(), true, 'page section enabled for channel 2 guide')
h.contains(overlay.data, 'Test Channel 2 Upcoming Show', 'TAB reveals upcoming shows')
script_messages['mpv-epg-page-next']()
h.contains(overlay.data, 'Test Channel 2 Current Show', 'page next keeps channel 2 current show')
script_messages['mpv-epg-page-prev']()
h.contains(overlay.data, 'Test Channel 2 Upcoming Show', 'page prev keeps upcoming rows')

-- CTRL/compact key c shows compact, disables page keys, auto-close hides it
keybindings['TAB']()
keybindings['c']()
h.eq(page_section_enabled(), false, 'compact key disables page section')
h.contains(overlay.data, '\\an7\\pos(36,36)', 'compact key shows compact overlay text')
h.contains(overlay.data, 'Test Channel 2 Current Show', 'compact key shows current programme')
h.not_contains(overlay.data, 'Test Channel 2 Description', 'compact key omits description')
local auto_close = timeouts[#timeouts]
h.ok(auto_close ~= nil, 'compact key schedules auto-close')
local removed_now = overlay.removed
auto_close.callback()
h.eq(overlay.removed, removed_now + 1, 'auto-close hides compact overlay')
keybindings['TAB']()
h.contains(overlay.data, 'Test Channel 2 Description', 'TAB after auto-close shows guide')
h.eq(page_section_enabled(), true, 'page section enabled after TAB post auto-close')
keybindings['TAB']()
h.eq(page_section_enabled(), false, 'page section disabled after TAB close')

-- Help key toggles a key panel that stays until closed
keybindings['F1']()
h.contains(overlay.data, 'Key bindings', 'help panel title shown')
h.contains(overlay.data, 'TAB', 'help panel lists guide key')
h.contains(overlay.data, 'ENTER', 'help panel lists switch key')
h.eq(#osd_messages, 0, 'help no longer uses the short OSD message')
local removed_before_help = overlay.removed
keybindings['F1']()
h.eq(overlay.removed, removed_before_help + 1, 'F1 closes the help panel')
keybindings['F1']()
keybindings['TAB']()
h.contains(overlay.data, 'Test Channel 2 Description', 'TAB replaces help with the guide')
keybindings['TAB']()

-- Browse other channels inside the guide without switching
h.eq(section_defined_with('LEFT script-message mpv-epg-channel-prev'), true, 'LEFT bound modally')
h.eq(section_defined_with('RIGHT script-message mpv-epg-channel-next'), true, 'RIGHT bound modally')
h.eq(section_defined_with('ENTER script-message mpv-epg-channel-play'), true, 'ENTER bound modally')
h.eq(section_defined_with('HOME script-message mpv-epg-guide-home'), true, 'HOME bound modally')
h.eq(section_defined_with('PGUP script-message mpv-epg-jump-prev'), true, 'PGUP bound modally')
h.eq(section_defined_with('PGDWN script-message mpv-epg-jump-next'), true, 'PGDWN bound modally')
local function press(name)
   local cb = script_messages['mpv-epg-' .. name]
   h.ok(cb ~= nil, name .. ' message registered')
   if cb then cb() end
end
local function play_commands()
   local found = {}
   for _, cmd in ipairs(commands) do
      if cmd[1] == 'playlist-play-index' then found[#found + 1] = cmd[2] end
   end
   return found
end
-- A third entry without EPG data must be skipped while browsing
state.playlist[3] = {filename = 'http://stream.example/ch3', title = 'No Guide Channel'}
state.playlist_count = 3
keybindings['TAB']()
h.contains(overlay.data, '←/→ channel', 'guide footer offers browsing')
press('channel-next')
h.contains(overlay.data, 'Test Channel 1 Current Show', 'next skips the channel without EPG and wraps')
h.contains(overlay.data, 'ENTER switch', 'browsed channel offers switching')
h.eq(#play_commands(), 0, 'browsing does not switch the channel')
progress_timer.callback()
h.contains(overlay.data, 'Test Channel 1 Current Show', 'progress refresh keeps the browsed channel')
local kf2 = io.open(kdeglobals_file, 'w')
kf2:write('[General]\nAccentColor=0,255,0\n')
kf2:close()
theme_timer.callback()
h.contains(overlay.data, 'Test Channel 1 Current Show', 'theme repaint keeps the browsed channel')
press('jump-next')
h.contains(overlay.data, 'Test Channel 1 Current Show', 'page jump stays on the browsed channel')
press('guide-home')
h.contains(overlay.data, 'Test Channel 2 Current Show', 'HOME returns to the playing channel')
press('channel-play')
h.eq(#play_commands(), 0, 'ENTER on the playing channel does nothing')
press('channel-prev')
h.contains(overlay.data, 'Test Channel 1 Current Show', 'previous shows channel 1')
press('channel-play')
h.eq(play_commands()[1], '0', 'ENTER switches to the browsed channel')
keybindings['TAB']()
keybindings['TAB']()
h.contains(overlay.data, 'Test Channel 2 Current Show', 'reopened guide starts on the playing channel')
press('channel-next')
keybindings['c']()
h.contains(overlay.data, 'Test Channel 2 Current Show', 'compact view always shows the playing channel')
h.contains(overlay.data, 'Test Channel 2 · ', 'compact view names the playing channel')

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
h.eq(page_section_enabled(), false, 'async compact update keeps page section disabled')
local epg2_cache = cache.url_to_cache_path(cache_config, utils_stub, epg2_url)
h.ok(io.open(epg2_cache, 'rb') ~= nil, 'async update wrote EPG cache atomically')
h.ok(io.open(epg2_cache .. '_index', 'rb') ~= nil, 'async update wrote EPG index')
h.eq(io.open(tmp_download, 'rb'), nil, 'download temp file removed')

-- Unknown channel without EPG data shows a scaled no-EPG message
state.media_title = 'Channel Ten'
state.stream_url = 'http://stream.example/ch10'
state.path = 'http://stream.example/ch10'
state.playlist_pos = 0
state.playlist_count = 1
state.playlist = {
   {filename = 'http://stream.example/ch10', title = 'Channel Ten', current = true},
}
fire('start-file')
fire('file-loaded')
h.contains(overlay.data, 'No TV program for this channel', 'no-EPG message shown for unknown channel')
h.contains(overlay.data, '{\\an8\\fs36\\b1\\1c&H', 'no-EPG message uses scaled title size')
h.ok(not overlay.data:find('[\1\7\8\12]', 1), 'no-EPG message contains no control characters')
h.eq(overlay.res_x, 1920, 'no-EPG overlay PlayResX matches OSD width')
h.eq(overlay.res_y, 1080, 'no-EPG overlay PlayResY matches OSD height')
osd_w, osd_h = 1920, 900
resize_timer.callback()
h.contains(overlay.data, '{\\an8\\fs30\\b1\\1c&H', 'height resize rescales no-EPG message')
h.eq(overlay.res_y, 900, 'no-EPG resize updates overlay PlayResY')
h.eq(osd_ass_calls[#osd_ass_calls].h, 900, 'no-EPG resize updates OSD height')
osd_w, osd_h = 1920, 1080
resize_timer.callback()
h.contains(overlay.data, '{\\an8\\fs36\\b1\\1c&H', 'no-EPG message scales back')

-- On a channel without EPG the guide still opens and browses the others
state.playlist = {
   {filename = 'http://stream.example/ch10', title = 'Channel Ten', current = true},
   {filename = 'http://stream.example/ch9', title = 'Channel Nine'},
}
state.playlist_count = 2
keybindings['TAB']()
h.contains(overlay.data, 'NOW', 'guide opens on a channel without EPG')
h.contains(overlay.data, 'No TV program for this channel', 'guide says there is no programme')
h.contains(overlay.data, '←/→ channel', 'guide without EPG offers browsing')
h.eq(page_section_enabled(), true, 'guide keys active without EPG')
progress_timer.callback()
h.contains(overlay.data, 'No TV program for this channel', 'refresh keeps the empty guide')
press('channel-next')
h.contains(overlay.data, 'Channel Nine Current Show', 'browsing from a channel without EPG')
progress_timer.callback()
h.contains(overlay.data, 'Channel Nine Current Show', 'refresh keeps browsed channel from empty guide')
press('guide-home')
h.contains(overlay.data, 'No TV program for this channel', 'HOME returns to the empty guide')
press('channel-prev')
local plays_before = #play_commands()
press('channel-play')
h.eq(play_commands()[plays_before + 1], '1', 'ENTER switches from a channel without EPG')
keybindings['TAB']()
h.eq(page_section_enabled(), false, 'TAB closes the empty guide')
keybindings['c']()
h.not_contains(overlay.data, 'NOW', 'compact view without EPG stays a short message')
h.contains(overlay.data, 'No TV program for this channel', 'compact view still reports missing EPG')
keybindings['esc']()

-- Normal video (no M3U playlist): compact view, TAB detail, live updates
state.playlist_path = 'https://www.youtube.com/watch?v=abc'
state.media_title = 'Some Video'
state.stream_url = 'https://www.youtube.com/watch?v=abc'
state.path = 'https://www.youtube.com/watch?v=abc'
state.playlist_pos = 0
state.playlist_count = 1
state.playlist = {
   {filename = 'https://www.youtube.com/watch?v=abc', title = 'Some Video', current = true},
}
state.duration = 2712
state.time_pos = 754
state.percent_pos = nil
state.metadata = {uploader = 'Some Channel', ytdl_description = 'Video description here'}
state.chapters = {{time = 0, title = 'Intro'}, {time = 600, title = 'Middle'}}
fire('start-file')
fire('file-loaded')
h.contains(overlay.data, 'Some Video', 'video auto overlay shows title')
h.contains(overlay.data, 'Some Channel · 12:34 / 45:12', 'video auto overlay shows source and position')
h.contains(overlay.data, 'Middle', 'video auto overlay shows current chapter')
h.not_contains(overlay.data, 'Video description here', 'video compact omits description')
h.eq(page_section_enabled(), false, 'video compact keeps page section disabled')

keybindings['TAB']()
h.contains(overlay.data, 'Video description here', 'video TAB shows description')
h.contains(overlay.data, 'Intro', 'video TAB lists chapters')
h.contains(overlay.data, 'Middle', 'video TAB detail lists current chapter')
h.eq(page_section_enabled(), false, 'video detail keeps page section disabled')
local removed_before_video_tab = overlay.removed
keybindings['TAB']()
h.eq(overlay.removed, removed_before_video_tab + 1, 'TAB closes video detail')

keybindings['c']()
h.contains(overlay.data, 'Some Channel · 12:34 / 45:12', 'video c key shows compact view')

local one_sec_timers = {}
for _, tm in ipairs(timers) do
   if tm.seconds == 1 then one_sec_timers[#one_sec_timers + 1] = tm end
end
h.ok(#one_sec_timers >= 2, 'video position timer registered')
h.ok(observers['duration'] ~= nil, 'video duration observer registered')
h.ok(observers['metadata'] ~= nil, 'video metadata observer registered')
state.time_pos = 1200
one_sec_timers[2].callback()
h.contains(overlay.data, '20:00 / 45:12', 'video timer refreshes position')
state.duration = 3600
observers['duration']('duration', 3600)
h.contains(overlay.data, '20:00 / 1:00:00', 'duration observer refreshes video info')
keybindings['esc']()
h.eq(osd_ass_calls[#osd_ass_calls].text, '', 'esc clears video OSD')

-- No unexpected Lua errors were logged
local errors = 0
for _, line in ipairs(logs) do
   if line:find('ERROR:', 1, true) then errors = errors + 1 end
end
h.eq(errors, 0, 'no errors logged')

os.execute('rm -rf ' .. tmp_root)
h.report('test_main', t0)
