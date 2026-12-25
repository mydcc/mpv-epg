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
      add_script_path(source:sub(2):match('^(.*)/[^/]+$'))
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
local guide      = require 'guide'
local layout     = require 'layout'
local osd        = require 'osd'
local logos      = require 'logos'
local updater    = require 'updater'
local epg_manager = require 'epg_manager'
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
local ov = ui.ov

local function notify(msg)
   ui:message(msg)
end

local function log_notify(msg)
   mp_msg.info('mpv-epg: ', msg or '???')
end

-- Modal input section: arrow/wheel paging only while the full guide is open.
local PAGE_SECTION = 'mpv-epg-guide-page'
local page_section_lines = {}
local page_section_enabled = false
local function add_page_key(key, message)
   if key and key ~= '' then
      page_section_lines[#page_section_lines + 1] = key .. ' script-message ' .. message
   end
end
add_page_key(config.key_page_prev, 'mpv-epg-page-prev')
add_page_key(config.key_page_next, 'mpv-epg-page-next')
add_page_key(config.key_wheel_prev, 'mpv-epg-page-prev')
add_page_key(config.key_wheel_next, 'mpv-epg-page-next')
if #page_section_lines > 0 then
   mp.commandv('define-section', PAGE_SECTION,
      table.concat(page_section_lines, '\n'), 'force')
end
local function set_page_keys_enabled(enabled)
   if #page_section_lines == 0 then
      return
   end
   enabled = not not enabled
   if enabled == page_section_enabled then
      return
   end
   page_section_enabled = enabled
   if enabled then
      mp.commandv('enable-section', PAGE_SECTION)
   else
      mp.commandv('disable-section', PAGE_SECTION)
   end
end

local timer
-------------------------------------------------------------------------------
-- Application state
-------------------------------------------------------------------------------
local curr_schedule = nil
local curr_program_start = 0
local curr_program_stop  = 0
local program_is_visible = false
local no_epg_visible = false
local curr_show_mode = 2
local curr_show_type = 'auto'
local overlay_suppressed = false
local curr_guide_page = 1
local curr_guide_pages = 1
local epg
local load_all_epg_cache
-------------------------------------------------------------------------------
-- Force create directory for cache
-- If Failed exit from script
-------------------------------------------------------------------------------
local home_linux_dir = os.getenv('HOME')
local home_windows_dir = os.getenv('LOCALAPPDATA')

if not home_linux_dir and not home_windows_dir then
   mp.set_osd_ass(0, 0, msg_text.no_have_variable_linux .. '\n' ..
                        msg_text.no_have_variable_windows .. '\n')
   mp_msg.error(msg_text.no_have_variable_linux, '\n',
                msg_text.no_have_variable_windows, '\n')
   return
end

if home_linux_dir then
   config.epg_tmp_dir = home_linux_dir .. '/.cache/mpv-epg'
   local stat = utils.subprocess({
         cancellable    = false,
         capture_stdout = false,
         args = {'/usr/bin/mkdir', '-p', config.epg_tmp_dir }
   })
   if stat.status ~= 0 then
      notify(msg_text.failed_create_dir .. ' ' .. config.epg_tmp_dir)
      return
   end
elseif home_windows_dir then
   config.epg_tmp_dir = mp.command_native({"expand-path", "~~home/"}) .. "/mpv-epg"

   utils.subprocess({
       args = {
           'powershell', '-NoProfile', '-Command',
           'New-Item -ItemType Directory -Force -Path "' .. config.epg_tmp_dir .. '"'
       },
       cancellable = false
   })

   local info = utils.file_info(config.epg_tmp_dir)
   if not info.is_dir then
      notify(msg_text.failed_create_dir .. ' ' .. config.epg_tmp_dir)
      return
   end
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
   home_linux_dir = home_linux_dir,
   home_windows_dir = home_windows_dir,
})
-------------------------------------------------------------------------------
-- Overlay helpers
-------------------------------------------------------------------------------
local function progressBar()
   return ui:progress_bar({
      start = curr_program_start,
      stop = curr_program_stop,
      mode = curr_show_mode,
   })
end

local function update_overlay(w, h)
   ov.res_x = w
   ov.res_y = h
   ov:update()
end

local function update_bounds(schedule)
   if schedule and schedule.current then
      curr_program_start = schedule.current.start_bound
      curr_program_stop = schedule.current.stop_bound
   end
end

local function render_no_epg_message(w, h)
   local metrics = layout.metrics(config, w, h)
   local fmts = '{\\an8\\fs%s\\b1\\1c&H%s&}%s'
   ov.data = fmts:format(metrics.fonts.up_title,
                         config.no_epg_color,
                         msg_text.no_have_tv_program)
end

local function render_schedule_content(w, h)
   if not curr_schedule then
      return
   end
   local now_str = os.date('%Y%m%d%H%M')
   if curr_show_mode == 4 then
      ov.data = guide.render_compact(curr_schedule, config, {w = w, h = h}, now_str, {
         channel = mp.get_property('media-title') or '',
         msgs = msg_text,
      })
      curr_guide_pages = 1
      curr_guide_page = 1
   else
      local text, pages = guide.render(curr_schedule, config, {
         viewport = {w = w, h = h},
         page = curr_guide_page,
         channel = mp.get_property('media-title') or '',
         msgs = msg_text,
         now_str = now_str,
         show_descriptions = curr_show_mode ~= 3,
      })
      curr_guide_pages = pages
      if curr_guide_page > pages then
         curr_guide_page = pages
      end
      if curr_guide_page < 1 then
         curr_guide_page = 1
      end
      ov.data = text
   end
end

-- After preparing M3U and EPG data, find the channel programme and show it.
-- mode: 1/2 full guide, 3 light guide (no descriptions), 4 compact now playing
-- show_type: 'auto' or 'manual'
local function show_epg(mode, show_type)
  if not epg:ready() or not epg:is_m3u() then
     return
  end
  if not epg.has_epg_url and config.ignore_noepg_m3u then
     return
  end
  if timer then
     timer:kill()
     timer = nil
  end
  overlay_suppressed = false
  local data = nil
  local search_variants = epg:search_variants(
     mp.get_property('media-title'),
     mp.get_property('stream-open-filename'))
  local prog_ctx = {
     config = config,
     tvg_shift = epg:time_shift(),
  }

  -- use index file cache for dynamically EPG load
  if not config.all_cache_in_memory then
     for _, channelID in ipairs(search_variants) do
        if channelID then
           for filename, index_cache in pairs(epg.caches_index) do
               if index_cache[channelID] then
                  local entry = index_cache[channelID]
                  local from = entry.from
                  local to = entry.to
                  if from and to then
                     local tvdata,
                           aliase = cache.load(filename, from, to, log)
                     local result = program.get_schedule(tvdata, channelID, prog_ctx)
                     if result then
                        data = result
                        update_bounds(result)
                        break
                     end
                     result = program.get_schedule(aliase, channelID, prog_ctx)
                     if result then
                        data = result
                        update_bounds(result)
                        break
                     end
                  end
               end
           end
        end
        if data then
           break
        end
     end
  end

  -- use full file preloaded EPG cache
  if config.all_cache_in_memory then
     for _, channelID in ipairs(search_variants) do
        if channelID and epg.caches then
           for _, tvdata in pairs(epg.caches) do
               local result = program.get_schedule(tvdata, channelID, prog_ctx)
               if result then
                  data = result
                  update_bounds(result)
                  break
               end
           end
        end
        if data then
           break
        end
        if channelID and epg.caches_alias then
           for _, tvdata in pairs(epg.caches_alias) do
               local result = program.get_schedule(tvdata, channelID, prog_ctx)
               if result then
                  data = result
                  update_bounds(result)
                  break
               end
           end
        end
        if data then
           break
        end
     end
  end

  local w, h = mp.get_osd_size()
  if not data then
     render_no_epg_message(w, h)
     ui.ass.text = ''
     curr_schedule = nil
     curr_guide_page = 1
     curr_guide_pages = 1
     program_is_visible = false
     no_epg_visible = true
     curr_program_start = 0
     curr_program_stop  = 0
     set_page_keys_enabled(false)
  else
     curr_schedule = data
     curr_show_mode = mode
     curr_show_type = show_type
     curr_guide_page = 1
     curr_guide_pages = 1
     render_schedule_content(w, h)
     program_is_visible = true
     no_epg_visible = false
     set_page_keys_enabled(mode ~= 4)
  end
  progressBar()
  mp.set_osd_ass(w, h, ui.ass.text)
  update_overlay(w, h)
  if config.auto_close_program then
     timer = mp.add_timeout(config.auto_close_duration, function()
         timer = nil
         ov:remove()
         program_is_visible = false
         no_epg_visible = false
         set_page_keys_enabled(false)
         mp.set_osd_ass(0, 0, '')
     end)
  end
end
-------------------------------------------------------------------------------
-- EPG refresh, playlist metadata and cache preparation
-------------------------------------------------------------------------------
local function refresh_after_epg_update()
   if program_is_visible then
      local had_timer = timer
      show_epg(curr_show_mode, curr_show_type)
      if not had_timer and timer then
         timer:kill()
         timer = nil
      end
   elseif curr_schedule == nil and config.auto_show_program
          and not overlay_suppressed then
      show_epg(config.auto_show_mode, 'auto')
   end
end

epg = epg_manager.new({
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
   on_epg_changed = refresh_after_epg_update,
   on_preload_all = function()
      if load_all_epg_cache then
         load_all_epg_cache()
      end
   end,
})
-------------------------------------------------------------------------------
-- Page through the full guide (compact mode opens the full schedule first)
-------------------------------------------------------------------------------
local function render_scrolled()
   progressBar()
   local w, h = mp.get_osd_size()
   render_schedule_content(w, h)
   mp.set_osd_ass(w, h, ui.ass.text)
   update_overlay(w, h)
   program_is_visible = true
end

local function scroll_programm(delta)
   if curr_show_mode == 4 then
      show_epg(2, 'manual')
      if timer then
         timer:kill()
         timer = nil
      end
      return
   end
   if not curr_schedule then
      return
   end
   if timer then
      timer:kill()
      timer = nil
   end
   curr_guide_page = math.max(1,
      math.min(curr_guide_pages or 1, (curr_guide_page or 1) + delta))
   render_scrolled()
end

local function next_programms()
   scroll_programm(1)
end

local function prev_programms()
   scroll_programm(-1)
end
-------------------------------------------------------------------------------
-- Force update EPG data for current M3U (background, old cache stays active)
-------------------------------------------------------------------------------
local function update_current_epg()
   local playlist = mp.get_property('playlist-path')
   if not playlist then
      return
   end
   local function after_reload()
      if epg.has_epg_url then
         epg:setup_epg_for_playlist(true)
         if program_is_visible then
            show_epg(curr_show_mode, curr_show_type)
         else
            show_epg(config.manual_show_mode, 'manual')
         end
      else
         notify(msg_text.no_have_url_to_update_epg)
      end
   end
   local sync = epg:ensure_playlist(playlist, true, after_reload)
   if sync then
      after_reload()
   end
end
-------------------------------------------------------------------------------
-- For find channels use all EPG data from all cached sources
-------------------------------------------------------------------------------
load_all_epg_cache = function()
    if not epg:data() and epg:path() and epg:path():sub(1, 4) ~= 'http' then
       epg:set_data(net.load_file_to_data(epg:path()))
    end
    local filelist = utils.readdir(config.epg_tmp_dir, 'files')
    if filelist and #filelist > 0 then
       for _, file in pairs(filelist) do
           local fullpath = utils.join_path(config.epg_tmp_dir, file)
           -- force load all EPG cache into RAM
           if config.all_cache_in_memory and not fullpath:find('_index$') then
              if not epg.caches[fullpath] then
                 notify(msg_text.load_tv_cache .. ' ' .. file)
                 local loaded = cache.load(fullpath, nil, nil, log)
                 if loaded then
                    config.ignore_noepg_m3u = false
                    epg:rebuild_ids()
                    epg.caches[fullpath] = loaded
                 else
                    notify(msg_text.skip .. ' ' .. file)
                 end
              else
                  notify(msg_text.cache_allready_loaded)
              end
           end
           -- force load only index of EPG cache into RAM
           if not config.all_cache_in_memory and fullpath:find('_index$') then
              if not epg.caches_index[fullpath] then
                 notify(msg_text.load_tv_cache_index .. ' ' .. file)
                 local index = cache.load_index(fullpath)
                 if index then
                    config.ignore_noepg_m3u = false
                    epg:rebuild_ids()
                    local cache_file_path = fullpath:gsub('_index$', '')
                    epg.caches_index[cache_file_path] = index
                 else
                    notify(msg_text.skip .. ' ' .. file)
                 end
              else
                  notify(msg_text.cache_index_allready_loaded)
              end
           end
       end
    else
        notify(msg_text.no_have_cache)
    end
    show_epg(config.manual_show_mode, 'manual')
end
-------------------------------------------------------------------------------
-- Load M3U playlist and EPG data when the playlist changes
-------------------------------------------------------------------------------
local function load_epg()
    local playlist = mp.get_property('playlist-path')
    if not playlist then
       return
    end
    if epg:path() == playlist then
       return
    end
    local sync = epg:ensure_playlist(playlist, false, function()
       epg:setup_epg_for_playlist(false)
       show_epg(config.auto_show_mode, 'auto')
    end)
    if sync then
       epg:setup_epg_for_playlist(false)
       -- With auto_show_program the separate file-loaded handler shows the EPG.
       if not config.auto_show_program then
          show_epg(config.auto_show_mode, 'auto')
       end
    end
end
-------------------------------------------------------------------------------
-- Set key bindings
-------------------------------------------------------------------------------
local function hide_overlay(suppress)
   if timer then
      timer:kill()
      timer = nil
   end
   ui:clear()
   program_is_visible = false
   no_epg_visible = false
   curr_schedule = nil
   curr_guide_page = 1
   curr_guide_pages = 1
   set_page_keys_enabled(false)
   if suppress then
      overlay_suppressed = true
   end
end

if config.key_close_program then
   mp.add_key_binding(config.key_close_program, function()
       hide_overlay(true)
   end)
end
---
if config.key_guide_toggle then
   mp.add_key_binding(config.key_guide_toggle, function()
       local guide_visible = program_is_visible and curr_show_mode ~= 4
       if guide_visible then
          hide_overlay(true)
       else
          show_epg(config.manual_show_mode, 'manual')
          if timer then
             timer:kill()
             timer = nil
          end
       end
   end)
end
---
if config.key_show_now then
   mp.add_key_binding(config.key_show_now, function()
       show_epg(4, 'manual')
   end)
end
---
if config.key_preload_epg then
   mp.add_key_binding(config.key_preload_epg, load_all_epg_cache)
end
---
if config.key_update_epg then
   mp.add_key_binding(config.key_update_epg, update_current_epg)
end
---
if config.key_help then
   mp.add_key_binding(config.key_help, function()
       mp.osd_message(string.format(
          'mpv-epg: %s guide | %s now | %s/%s or %s/%s page | %s update | %s preload | %s close | %s help',
          config.key_guide_toggle or '-', config.key_show_now or '-',
          config.key_page_prev or '-', config.key_page_next or '-',
          config.key_wheel_prev or '-', config.key_wheel_next or '-',
          config.key_update_epg or '-', config.key_preload_epg or '-',
          config.key_close_program or '-', config.key_help or '-'), 5)
   end)
end
mp.register_script_message('mpv-epg-page-prev', prev_programms)
mp.register_script_message('mpv-epg-page-next', next_programms)
-------------------------------------------------------------------------------
-- Check all loaded files if is IPTV M3U playlist, load him and handle
-------------------------------------------------------------------------------
mp.register_event('file-loaded', load_epg)
-------------------------------------------------------------------------------
-- Show or not epg after change channel
-------------------------------------------------------------------------------
if config.auto_show_program then
   mp.register_event('file-loaded', function()
       show_epg(config.auto_show_mode, 'auto')
   end)
end
-------------------------------------------------------------------------------
-- If selected every source or playlist source hide all visual
-------------------------------------------------------------------------------
mp.register_event('start-file', function()
    hide_overlay(false)
    overlay_suppressed = false
end)
-------------------------------------------------------------------------------
-- If window size changed resize progress bar and clock, every 1 sec check it
-------------------------------------------------------------------------------
local wx, wh
mp.add_periodic_timer(1, function()
  local ww, hh = mp.get_osd_size()
  if (ww ~= wx or hh ~= wh) and (program_is_visible or no_epg_visible)
     and ww and ww > 0 then
     progressBar()
     if curr_schedule then
        render_schedule_content(ww, hh)
     elseif no_epg_visible then
        render_no_epg_message(ww, hh)
     end
     update_overlay(ww, hh)
     mp.set_osd_ass(ww, hh, ui.ass.text)
  end
  wx, wh = ww, hh
end)
-------------------------------------------------------------------------------
-- If tv program visible update clock, progress bar and percent value for title
-------------------------------------------------------------------------------
if config.update_visual_progress then
mp.add_periodic_timer(config.update_progress_duration, function()
   if program_is_visible and type(curr_program_stop) == 'string' then
      local today_long = os.date('%Y%m%d%H%M')
      if today_long >= curr_program_stop then
         -- save timer because it is changed in show_epg()
         local has_timer = timer
         if curr_show_type == 'auto' then
            show_epg(config.auto_show_mode, 'auto')
         elseif curr_show_type == 'manual' then
            show_epg(config.manual_show_mode, 'manual')
         end
         if not has_timer and timer then
            timer:kill()
            timer = nil
         end
      else
         local w, h = mp.get_osd_size()
         progressBar()
         if curr_schedule then
            render_schedule_content(w, h)
            update_overlay(w, h)
         end
         mp.set_osd_ass(w, h, ui.ass.text)
      end
   end
end)
end
-------------------------------------------------------------------------------
-- Dynamic theme watcher: detect KDE/portal/env accent changes and repaint
-------------------------------------------------------------------------------
theme.watch(config, mp.add_periodic_timer, function()
   if program_is_visible and curr_schedule then
      local had_timer = timer
      show_epg(curr_show_mode, curr_show_type)
      if not had_timer and timer then
         timer:kill()
         timer = nil
      end
   end
end)
-------------------------------------------------------------------------------
