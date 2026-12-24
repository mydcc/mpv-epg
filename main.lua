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

local timer
-------------------------------------------------------------------------------
-- Application state
-------------------------------------------------------------------------------
local curr_program_list  = nil
local curr_program_start = 0
local curr_program_stop  = 0
local program_is_visible = false
local curr_show_mode = 2
local curr_show_type = 'auto'
local overlay_suppressed = false
local curr_program_original = nil
local curr_program_offset = 0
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

local function update_bounds(start_bound, stop_bound)
   if start_bound then
      curr_program_start = start_bound
      curr_program_stop = stop_bound
   end
end

-- After preparing M3U and EPG data, find the channel programme and show it.
-- mode: 1 = manual detail, 2 = full detail, 3 = light, 4 = compact now playing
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

  local w, h = mp.get_osd_size()
  local prog_ctx = {
     config = config,
     msgs = msg_text,
     tvg_shift = epg:time_shift(),
     viewport = {w = w, h = h},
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
                     local result, cstart, cstop =
                         program.get_tv_programm(tvdata, channelID, mode, prog_ctx)
                     if result then
                        data = result
                        update_bounds(cstart, cstop)
                        break
                     end
                     result, cstart, cstop =
                         program.get_tv_programm(aliase, channelID, mode, prog_ctx)
                     if result then
                        data = result
                        update_bounds(cstart, cstop)
                        break
                     end
                  end
               end
           end
        end
        ---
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
               local result, cstart, cstop =
                   program.get_tv_programm(tvdata, channelID, mode, prog_ctx)
               if result then
                  data = result
                  update_bounds(cstart, cstop)
                  break
               end
           end
        end
        if data then
           break
        end
        if channelID and epg.caches_alias then
           for _, tvdata in pairs(epg.caches_alias) do
               local result, cstart, cstop =
                   program.get_tv_programm(tvdata, channelID, mode, prog_ctx)
               if result then
                  data = result
                  update_bounds(cstart, cstop)
                  break
               end
           end
        end
        if data then
           break
        end
     end
  end
  ---
  local mode_manual  = 1
  local mode_auto    = 2
  local mode_light   = 3
  local mode_compact = 4
  local detail_level
  if show_type == 'auto' then
     detail_level = config.auto_show_details + 1
  elseif show_type == 'manual' then
     detail_level = config.manual_show_details + 1
  end

  if not data then
     local fmts = '{\\an8\\fs%s\\b1\\1c&H%s&}%s'
     ov.data = fmts:format(config.no_epg_size,
                           config.no_epg_color,
                           msg_text.no_have_tv_program)
     ui.ass.text = ''
     curr_program_list = nil
     curr_program_original = nil
     curr_program_offset = 0
     program_is_visible = false
     curr_program_start = 0
     curr_program_stop  = 0
  else
     if mode == mode_manual then
        local table_slice = {
            table.unpack(data, 1, detail_level) -- luacheck: ignore
        }
        ov.data = program.program_concat(table_slice, config)
     elseif mode == mode_auto or mode == mode_compact then
        ov.data = program.program_concat(data, config)
     elseif mode == mode_light then
        local light_slice = { data[2], data[3] }
        ov.data = program.program_concat(light_slice, config)
     else
        ov.data = program.program_concat(data, config)
     end
     curr_show_mode = mode
     curr_show_type = show_type
     curr_program_list = data
     curr_program_original = {}
     for i, v in ipairs(data) do
        curr_program_original[i] = v
     end
     curr_program_offset = 0
     program_is_visible = true
  end
  local w2, h2 = mp.get_osd_size()
  progressBar()
  mp.set_osd_ass(w2, h2, ui.ass.text)
  ov:update()
  if config.auto_close_program then
     timer = mp.add_timeout(config.auto_close_duration, function()
         timer = nil
         ov:remove()
         program_is_visible = false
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
   elseif curr_program_list == nil and config.auto_show_program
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
-- Scroll TV programs (compact mode opens the full schedule first)
-------------------------------------------------------------------------------
local function render_scrolled()
   local src = curr_program_original or curr_program_list or {}
   curr_program_offset = math.max(0, math.min(curr_program_offset,
                                             math.max(0, #src - 1)))
   local list = {}
   for i = curr_program_offset + 1, #src do
      list[#list + 1] = src[i]
   end
   curr_program_list = list
   ov.data = program.program_concat(list, config)
   progressBar()
   local w, h = mp.get_osd_size()
   mp.set_osd_ass(w, h, ui.ass.text)
   ov:update()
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
   if not curr_program_list then
      return
   end
   if not curr_program_original then
      curr_program_original = {}
      for i, v in ipairs(curr_program_list) do
         curr_program_original[i] = v
      end
      curr_program_offset = 0
   end
   if #curr_program_list == 0 then
      show_epg(2, 'manual')
      if timer then
         timer:kill()
         timer = nil
      end
      return
   end
   if timer then
      timer:kill()
      timer = nil
   end
   curr_program_offset = curr_program_offset + delta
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
   curr_program_list = {}
   curr_program_original = nil
   curr_program_offset = 0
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
if config.key_show_toggle then
   mp.add_key_binding(config.key_show_toggle, function()
       local full_visible = program_is_visible and curr_show_type == 'manual'
           and curr_show_mode == config.manual_show_mode
       if full_visible then
          hide_overlay(true)
       else
          -- force ignore timer for toggle key
          show_epg(config.manual_show_mode, 'manual')
          if timer then
             timer:kill()
             timer = nil
          end
       end
   end)
end
---
if config.key_show_program then
   mp.add_key_binding(config.key_show_program, function()
       show_epg(config.manual_show_mode, 'manual')
   end)
end
---
if config.key_show_now then
   mp.add_key_binding(config.key_show_now, function()
       show_epg(4, 'manual')
   end)
end
---
if config.key_scroll_program then
   mp.add_key_binding(config.key_scroll_program, next_programms)
end
---
if config.key_scroll_back_program then
   mp.add_key_binding(config.key_scroll_back_program, prev_programms)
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
          'mpv-epg: %s guide | %s toggle | %s now | %s/%s scroll | %s update | %s preload | %s close | %s help',
          config.key_show_program or '-', config.key_show_toggle or '-',
          config.key_show_now or '-', config.key_scroll_program or '-',
          config.key_scroll_back_program or '-', config.key_update_epg or '-',
          config.key_preload_epg or '-', config.key_close_program or '-',
          config.key_help or '-'), 5)
   end)
end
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
local wx
mp.add_periodic_timer(1, function()
  local ww, hh = mp.get_osd_size()
  if ww ~= wx and program_is_visible then
     progressBar()
     mp.set_osd_ass(ww, hh, ui.ass.text)
     wx = ww
  end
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
         local percent = progressBar()
         -- first element can be empty, take next element with current program
         local id = 1
         if curr_program_list[1] and #curr_program_list[1] == 0 then
            id = id + 1
         end
         if curr_program_list[id] then
            local detail_level
            if curr_show_type == 'auto' then
               detail_level = config.auto_show_details + 1
            elseif curr_show_type == 'manual' then
               detail_level = config.manual_show_details + 1
            end

            local title, ch =
            curr_program_list[id]:gsub('%(%d+%.%d+%%%)', function()
               return '(' .. percent .. '%)'
            end, 1)
            if ch == 1 then -- only one replace can be
               curr_program_list[id] = title
               if curr_program_original then
                  local src_idx = curr_program_offset + id
                  if curr_program_original[src_idx] then
                     curr_program_original[src_idx] = title
                  end
               end
               if curr_show_mode == 1 then
                  local table_slice = {
                      table.unpack(curr_program_list, 1, detail_level) -- luacheck: ignore
                  }
                  ov.data = program.program_concat(table_slice, config)
               elseif curr_show_mode == 2 then
                  ov.data = program.program_concat(curr_program_list, config)
               elseif curr_show_mode == 3 then
                  local light_slice = { curr_program_list[2], curr_program_list[3] }
                  ov.data = program.program_concat(light_slice, config)
               else
                  ov.data = program.program_concat(curr_program_list, config)
               end
               ov:update()
            end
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
   if program_is_visible and curr_program_list then
      local had_timer = timer
      show_epg(curr_show_mode, curr_show_type)
      if not had_timer and timer then
         timer:kill()
         timer = nil
      end
   end
end)
-------------------------------------------------------------------------------
