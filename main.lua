-------------------------------------------------------------------------------
-- mpv-epg: TV programme guide overlay for IPTV M3U playlists in mpv
-------------------------------------------------------------------------------
local os      = require 'os'
local mp      = require 'mp'
local string  = require 'string'
local utils   = require 'mp.utils'
local assdraw = require 'mp.assdraw'
local mp_msg  = require('mp.msg')
-------------------------------------------------------------------------------
-- Compatibility with 5.1
-------------------------------------------------------------------------------
table.unpack = table.unpack or unpack -- luacheck: ignore
-------------------------------------------------------------------------------
-- Script module search paths
-------------------------------------------------------------------------------
local function add_script_path(dir)
   if type(dir) == 'string' and dir ~= '' then
      package.path = package.path .. ';' .. dir .. '/?.lua'
   end
end
local script_directory = mp.get_script_directory()
add_script_path(script_directory)
-- Running the script file directly (--script=/path/main.lua) can leave
-- mp.get_script_directory() empty; fall back to the file's own directory.
if debug and debug.getinfo then
   local source = debug.getinfo(1, 'S').source
   if type(source) == 'string' and source:sub(1, 1) == '@' then
      local dir = source:sub(2):match('^(.*)[/\\][^/\\]+$') or '.'
      add_script_path(dir)
   end
end
local home_dir = os.getenv('HOME')
if home_dir then
   add_script_path(home_dir .. '/.config/mpv/scripts/mpv-epg')
end

local settings   = require 'settings'
local theme      = require 'theme'
local util       = require 'util'
local net        = require 'net'
local m3u        = require 'm3u'
local xmltv      = require 'xmltv'
local cache      = require 'cache'
local program    = require 'program'
local video_info = require 'video_info'
local guide      = require 'guide'
local layout     = require 'layout'
local osd        = require 'osd'
local logos      = require 'logos'
local updater    = require 'updater'
local epg_manager = require 'epg_manager'
local browse     = require 'browse'
local bootstrap  = require 'bootstrap'
local keys       = require 'keys'
local views_mod  = require 'views'
local sources    = require 'sources'
local SLAXML     = require 'vendor.slaxml'

-- XDG portal accent-color lookup (used before KDE file fallback)
theme.set_portal_runner(theme.subprocess_portal_runner(utils))

local config, msg_text = settings.load(mp_msg)
local log = {
   info = function(...) mp_msg.info(...) end,
   error = function(...) mp_msg.error(...) end,
}
local ui = osd.new({
   mp = mp,
   assdraw = assdraw,
   mp_msg = mp_msg,
   config = config,
   msg_text = msg_text,
})

local function notify(msg)
   ui:message(msg)
end

-------------------------------------------------------------------------------
-- Force create directory for cache; without it the script stops
-------------------------------------------------------------------------------
local home = bootstrap.cache_dir({
   mp = mp, utils = utils, mp_msg = mp_msg,
   config = config, msg_text = msg_text, notify = notify,
})
if not home then
   return
end
-------------------------------------------------------------------------------
-- Channel logo service (tvg-logo -> cover-art-files for mpv-mpris/KDE Connect)
-------------------------------------------------------------------------------
logos.attach({
   mp = mp,
   utils = utils,
   config = config,
   mp_msg = mp_msg,
   net = net,
   home_linux_dir = home.linux,
   home_windows_dir = home.windows,
})
-------------------------------------------------------------------------------
-- Overlay views, EPG data, key bindings
-------------------------------------------------------------------------------
local input = keys.new(mp, config)
local views = views_mod.new({
   mp = mp, ui = ui, config = config, msg_text = msg_text, log = log,
   net = net, cache = cache, program = program, guide = guide,
   layout = layout, video_info = video_info, theme = theme,
   set_guide_keys = input.set_guide_keys,
})
local load_all_epg_cache
local epg = epg_manager.new({
   mp = mp,
   utils = utils,
   config = config,
   msg_text = msg_text,
   net = net,
   m3u = m3u,
   cache = cache,
   xmltv = xmltv,
   updater = updater,
   SLAXML = SLAXML,
   mp_msg = mp_msg,
   log = log,
   on_epg_changed = views.refresh_after_epg_update,
   on_preload_all = function()
      if load_all_epg_cache then
         load_all_epg_cache()
      end
   end,
})
local nav = browse.new({
   mp = mp,
   resolve = function(title, url)
      return views.resolve_schedule(epg:search_variants(title, url))
   end,
})
views.connect(epg, nav)
local source = sources.new({
   mp = mp, utils = utils, config = config, msg_text = msg_text, log = log,
   net = net, cache = cache, epg = epg, views = views, notify = notify,
})
load_all_epg_cache = source.preload

input.bind({
   close = function() views.hide(true) end,
   toggle_guide = views.toggle_guide,
   show_now = function() views.dispatch_show(4, 'manual') end,
   preload = source.preload,
   update = source.update,
   help = views.toggle_help,
   scroll = views.scroll,
   browse = views.browse,
   play = function() nav:play() end,
   home = views.home,
})
-------------------------------------------------------------------------------
-- Check all loaded files if is IPTV M3U playlist, load him and handle
-------------------------------------------------------------------------------
mp.register_event('file-loaded', source.load)
-------------------------------------------------------------------------------
-- Show or not epg after change channel
-------------------------------------------------------------------------------
if config.auto_show_program then
   mp.register_event('file-loaded', function()
       views.dispatch_show(config.auto_show_mode, 'auto')
   end)
end
-------------------------------------------------------------------------------
-- If selected every source or playlist source hide all visual
-------------------------------------------------------------------------------
mp.register_event('start-file', views.start_file)
views.watch()
