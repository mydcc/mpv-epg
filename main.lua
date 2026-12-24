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

local config_mod = require 'config'
local theme      = require 'theme'
local util       = require 'util'
local net        = require 'net'
local m3u        = require 'm3u'
local xmltv      = require 'xmltv'
local cache      = require 'cache'
local program    = require 'program'
local osd        = require 'osd'
local logos      = require 'logos'
local SLAXML     = require 'vendor.slaxml'

-- XDG portal accent-color lookup (used before KDE file fallback)
theme.set_portal_runner(theme.subprocess_portal_runner(utils))

local config, msg_text = config_mod.load(mp_msg)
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

local timer
-------------------------------------------------------------------------------
-- Application state
-------------------------------------------------------------------------------
local curr_playlist = nil -- current path for check, this is IPTV m3u or not
local curr_playlist_time_shift = 0
local curr_program_list  = nil
local curr_program_start = 0
local curr_program_stop  = 0
local program_is_visible = false
local curr_show_mode = 2
local curr_show_type = 'auto'
-------------------------------------------------------------------------------
-- Lookup tables built from the current M3U playlist
-------------------------------------------------------------------------------
local list_epg_ids = {} -- list_epg_ids[normalized_tv_media_title] = tvg-id
local ihas_epg_ids = false
local list_url_ids = {} -- list_url_ids[stream_url] = normalized_tv_media_title
local ihas_url_ids = false
local list_epg_url = {} -- list_epg_url[index+1] = url_to_epg_xml_archive
local ihas_epg_url = false
local list_url_stream = {} -- lookup by stream URL / last path slice
local ihas_url_stream = false
-------------------------------------------------------------------------------
-- Prepared EPG cache data
-------------------------------------------------------------------------------
local list_epg_cache = {}
local list_epg_cache_aliace = {}
local list_epg_cache_index = {}

local function clear_epg_state()
   list_epg_ids = {}
   ihas_epg_ids = false
   list_url_ids = {}
   ihas_url_ids = false
   list_epg_url = {}
   ihas_epg_url = false
   list_url_stream = {}
   ihas_url_stream = false
   list_epg_cache = {}
   list_epg_cache_aliace = {}
   list_epg_cache_index = {}
   collectgarbage('collect')
end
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
local logo_service = logos.attach({
   mp = mp,
   utils = utils,
   config = config,
   mp_msg = mp_msg,
   net = net,
   home_linux_dir = home_linux_dir,
   home_windows_dir = home_windows_dir,
})
-------------------------------------------------------------------------------
-- Playlist loading helpers
-------------------------------------------------------------------------------
local function new_file_is_m3u()
   local path = curr_playlist
   if not path then
      return false
   end
   local data
   if path:sub(1, 4) == 'http' then
      data = net.download_to_data(config, utils, path, 0, 1024)
   else
      data = net.load_file_to_data(path, 0, 1024)
   end
   if not data then
      return false
   end
   return net.is_m3u_data(data, config.ignore_noepg_m3u)
end

local function get_m3u_data()
   if not new_file_is_m3u() then
      return nil
   end
   local playlist = curr_playlist
   if playlist and playlist:sub(1, 4) == 'http' then
      return net.download_to_data(config, utils, playlist)
   end
   return net.load_file_to_data(playlist)
end

local function get_epg_ids_from_m3u()
   local m3u_data = get_m3u_data()
   if not m3u_data then
      return
   end
   local parsed = m3u.parse_epg_ids(m3u_data, msg_text, notify)
   list_epg_ids = parsed.epg_ids
   ihas_epg_ids = parsed.has_epg_ids
   list_url_ids = parsed.url_ids
   ihas_url_ids = parsed.has_url_ids
   list_url_stream = parsed.url_stream
   ihas_url_stream = parsed.has_url_stream
   return parsed.found
end

local function get_epg_url_from_m3u()
   local m3u_data = get_m3u_data()
   if not m3u_data then
      return
   end
   local parsed = m3u.parse_epg_url(m3u_data, msg_text, notify)
   for _, url in ipairs(parsed.urls) do
      list_epg_url[#list_epg_url + 1] = url
   end
   ihas_epg_url = parsed.has_url
   curr_playlist_time_shift = parsed.time_shift
   return ihas_epg_url
end
-------------------------------------------------------------------------------
-- Get EPG data from url-tvg M3U links and prepare cache/index
-------------------------------------------------------------------------------
local function get_epg_data(force_download)
    if ihas_epg_url then
       for _, url in pairs(list_epg_url) do
           local filename  = cache.url_to_cache_path(config, utils, url)
           local fileshort = filename:match('.+/(.-)$')
           if not cache.check(config, utils, url, msg_text, notify) or force_download then
              notify(msg_text.download_tv_program .. ' ' .. url)
              local data
              if url:find('%.gz$') or url:find('%.zip$') then
                 net.download_to_file(config, utils, url, filename)
                 notify(msg_text.unpack_tv_program)
                 data = net.extract_file_to_data(config, utils, mp_msg, filename)
              else
                 data = net.download_to_data(config, utils, url)
              end
              --
              if data then
                 notify(msg_text.parse_tv_program)
                 local cache_data, cache_aliace =
                     xmltv.parse(data, SLAXML, msg_text.no_desctiption, log)

                 data = nil -- luacheck: ignore
                 collectgarbage('collect')

                 if not cache_data then
                    notify(msg_text.failed_parse_tv_program .. ' ' .. fileshort)
                    return
                 end

                 notify(msg_text.save_tv_to_cache)
                 local saved, index = cache.save(config, cache_data, filename, url)
                 if saved then
                    list_epg_cache_index[filename] = index
                 end

                 if config.all_cache_in_memory then
                    list_epg_cache[filename] = cache_data
                    list_epg_cache_aliace[filename] = cache_aliace
                 else
                    cache_data = nil -- luacheck: ignore
                    cache_aliace = nil -- luacheck: ignore
                    collectgarbage('collect')
                 end
              else
                 notify(msg_text.failed_get_data_from .. ' ' .. url)
              end
           elseif not list_epg_cache[filename] then
             -- load all cache in memory
             if config.all_cache_in_memory then
                notify(msg_text.load_tv_cache .. ' ' .. fileshort)
                local loaded, loaded_aliace = cache.load(filename, nil, nil, log)
                if loaded then
                   list_epg_cache[filename] = loaded
                   list_epg_cache_aliace[filename] = loaded_aliace
                else
                   notify(msg_text.failed_get_data_from .. ' ' .. fileshort)
                end
             else -- load cache index file instead cache file
                 notify(msg_text.load_tv_cache_index .. ' ' .. fileshort .. '_index')
                 local index = cache.load_index(filename .. '_index')
                 if index then
                    list_epg_cache_index[filename] = index
                 else
                    notify(msg_text.failed_get_data_from .. ' ' .. fileshort .. '_index')
                    notify(msg_text.generate_cache_index .. ' ' .. fileshort .. '_index')
                    local generated, gen_index = cache.generate_index(filename)
                    if generated then
                       list_epg_cache_index[filename] = gen_index
                    end
                 end
             end
           else
                notify(msg_text.cache_allready_loaded)
           end
       end
    end
end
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
  if not new_file_is_m3u() then
     return
  end
  if not ihas_epg_url and config.ignore_noepg_m3u then
     return
  end
  if timer then
     timer:kill()
     timer = nil
  end
  local data = nil
  local search_variants = {}

  -- tv id     | try find from tvg-id channel name
  search_variants[#search_variants + 1] =
  list_epg_ids[util.normalize(mp.get_property('media-title'))]

  -- tv media  | try find raw media title if no have tvg-id
  search_variants[#search_variants + 1] =
  util.normalize(mp.get_property('media-title'))

  -- tv title  | try find from media title stream url, if no have tvg-id
  search_variants[#search_variants + 1] =
  list_url_ids[mp.get_property('stream-open-filename')]

  -- tv stream | try find from stream url slice, if no have other info
  search_variants[#search_variants + 1] =
  list_url_stream[mp.get_property('stream-open-filename')]

  -- tv stream | try find from stream url slice, if no have other info
  search_variants[#search_variants + 1] =
  list_url_stream[util.normalize(mp.get_property('media-title'))]

  local w, h = mp.get_osd_size()
  local prog_ctx = {
     config = config,
     msgs = msg_text,
     tvg_shift = curr_playlist_time_shift,
     viewport = {w = w, h = h},
  }

  -- use index file cache for dynamically EPG load
  if not config.all_cache_in_memory then
     for _, channelID in ipairs(search_variants) do
        if channelID then
           for filename, index_cache in pairs(list_epg_cache_index) do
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
        if channelID and list_epg_cache then
           for _, tvdata in pairs(list_epg_cache) do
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
        if channelID and list_epg_cache_aliace then
           for _, tvdata in pairs(list_epg_cache_aliace) do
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
     program_is_visible = true
  end
  local w2, h2 = mp.get_osd_size()
  progressBar()
  mp.set_osd_ass(w2, h2, ui.ass.text)
  ov:update()
  if config.auto_close_program then
     timer = mp.add_timeout(config.auto_close_duration, function()
         ov:remove()
         program_is_visible = false
         mp.set_osd_ass(0, 0, '')
     end)
  end
end
-------------------------------------------------------------------------------
-- Scroll TV programs down (in compact mode open the full schedule first)
-------------------------------------------------------------------------------
local function next_programms()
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
    if #curr_program_list == 0 then
       -- force full detail
       local full_detail = 2
       show_epg(full_detail, 'manual')
    end
    if timer then
       timer:kill()
       timer = nil
    end
    table.remove(curr_program_list, 1)
    ov.data = program.program_concat(curr_program_list, config)
    progressBar()
    local w, h = mp.get_osd_size()
    mp.set_osd_ass(w, h, ui.ass.text)
    ov:update()
    program_is_visible = true
end
-------------------------------------------------------------------------------
-- Force update EPG data for current M3U
-------------------------------------------------------------------------------
local function update_current_epg()
   local force_update = true
   if new_file_is_m3u() then
       clear_epg_state()
       if get_epg_ids_from_m3u() then
          if get_epg_url_from_m3u() then
             get_epg_data(force_update)
          else
             notify(msg_text.no_have_url_to_update_epg)
             return
          end
       end
    end
    show_epg(config.manual_show_mode, 'manual')
end
-------------------------------------------------------------------------------
-- For find channels use all EPG data from all cached sources
-------------------------------------------------------------------------------
local function load_all_epg_cache()
    local filelist = utils.readdir(config.epg_tmp_dir, 'files')
    if filelist and #filelist > 0 then
       for _, file in pairs(filelist) do
           local fullpath = utils.join_path(config.epg_tmp_dir, file)
           -- force load all EPG cache into RAM
           if config.all_cache_in_memory and not fullpath:find('_index$') then
              if not list_epg_cache[fullpath] then
                 notify(msg_text.load_tv_cache .. ' ' .. file)
                 local loaded = cache.load(fullpath, nil, nil, log)
                 if loaded then
                    config.ignore_noepg_m3u = false
                    get_epg_ids_from_m3u()
                    list_epg_cache[fullpath] = loaded
                 else
                    notify(msg_text.skip .. ' ' .. file)
                 end
              else
                  notify(msg_text.cache_allready_loaded)
              end
           end
           -- force load only index of EPG cache into RAM
           if not config.all_cache_in_memory and fullpath:find('_index$') then
              if not list_epg_cache_index[fullpath] then
                 notify(msg_text.load_tv_cache_index .. ' ' .. file)
                 local index = cache.load_index(fullpath)
                 if index then
                    config.ignore_noepg_m3u = false
                    get_epg_ids_from_m3u()
                    local cache_file_path = fullpath:gsub('_index$', '')
                    list_epg_cache_index[cache_file_path] = index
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
    if playlist == curr_playlist then
       return
    end
    curr_playlist = playlist
    if new_file_is_m3u() then
       clear_epg_state()
       if get_epg_ids_from_m3u() then
          if get_epg_url_from_m3u() then
             get_epg_data()
          elseif not config.ignore_noepg_m3u then
              load_all_epg_cache()
          end
       end
    end

    -- With auto_show_program the separate file-loaded handler shows the EPG.
    if not config.auto_show_program then
       show_epg(config.auto_show_mode, 'auto')
    end
end
-------------------------------------------------------------------------------
-- Set key bindings
-------------------------------------------------------------------------------
if config.key_close_program then
   mp.add_key_binding(config.key_close_program, function()
       if timer then
          timer:kill()
          timer = nil
       end
       ui:clear()
       program_is_visible = false
       curr_program_list  = {}
   end)
end
---
local toggle_state = true
if config.key_show_toggle then
   mp.add_key_binding(config.key_show_toggle, function()
       if toggle_state then
          -- force ignore timer for toggle key
          show_epg(config.manual_show_mode, 'manual')
          if timer then
             timer:kill()
             timer = nil
          end
       else
           if timer then
              timer:kill()
              timer = nil
           end
           ui:clear()
           program_is_visible = false
           curr_program_list  = {}
       end
       toggle_state = not toggle_state
   end)
end
---
if config.key_show_program then
   mp.add_key_binding(config.key_show_program, function()
       show_epg(config.manual_show_mode, 'manual')
   end)
end
---
if config.key_close_program then
   mp.add_key_binding(config.key_scroll_program, next_programms)
end
---
if config.key_preload_epg then
   mp.add_key_binding(config.key_preload_epg, load_all_epg_cache)
end
---
if config.key_update_epg then
   mp.add_key_binding(config.key_update_epg, update_current_epg)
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
    if timer then
       timer:kill()
       timer = nil
    end
    program_is_visible = false
    curr_program_list  = {}
    ui:clear()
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
