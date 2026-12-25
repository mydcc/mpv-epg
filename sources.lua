-------------------------------------------------------------------------------
-- Playlist and EPG sources: load on playlist change, refresh, preload
-------------------------------------------------------------------------------
local M = {}

function M.new(deps)
   local mp, utils, config = deps.mp, deps.utils, deps.config
   local msg_text, log, net, cache = deps.msg_text, deps.log, deps.net, deps.cache
   local epg, views, notify = deps.epg, deps.views, deps.notify
   local show_video, dispatch_show = views.show_video, views.dispatch_show
   local playlist_is_m3u = views.playlist_is_m3u

   -------------------------------------------------------------------------------
   -- For find channels use all EPG data from all cached sources
   -------------------------------------------------------------------------------
   local function load_all_epg_cache()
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
       dispatch_show(config.manual_show_mode, 'manual')
   end
   local function update_current_epg()
      if not playlist_is_m3u() then
         -- No EPG behind a normal video/stream: refresh its info instead.
         if config.video_enabled then
            show_video(views.kind() == 'video' and views.show_mode() or 4,
               views.kind() == 'video' and views.show_type() or 'manual')
         end
         return
      end
      local playlist = mp.get_property('playlist-path')
      if not playlist then
         return
      end
      local function after_reload()
         if epg.has_epg_url then
            epg:setup_epg_for_playlist(true)
            if views.is_visible() then
               dispatch_show(views.show_mode(), views.show_type())
            else
               dispatch_show(config.manual_show_mode, 'manual')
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
          -- An M3U playlist replaces a possibly shown video overlay; a video
          -- overlay is already handled by the file-loaded auto handler.
          if epg:is_m3u() or not views.is_visible() then
             dispatch_show(config.auto_show_mode, 'auto')
          end
       end)
       if sync then
          epg:setup_epg_for_playlist(false)
          -- With auto_show_program the separate file-loaded handler shows it.
          if not config.auto_show_program then
             dispatch_show(config.auto_show_mode, 'auto')
          end
       end
   end

   return {
      update = update_current_epg,
      preload = load_all_epg_cache,
      load = load_epg,
   }
end

return M
