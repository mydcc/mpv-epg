-------------------------------------------------------------------------------
-- Playlist metadata, lookup tables, EPG cache state and background refresh.
-- Keeps per-playlist data so channel switches do not re-read/re-download M3U.
-------------------------------------------------------------------------------
local util = require 'util'

local M = {}

function M.new(deps)
   local self = {
      mp = deps.mp,
      utils = deps.utils,
      config = deps.config,
      msg_text = deps.msg_text,
      net = deps.net,
      m3u = deps.m3u,
      cache = deps.cache,
      xmltv = deps.xmltv,
      updater_mod = deps.updater,
      SLAXML = deps.SLAXML,
      mp_msg = deps.mp_msg,
      log = deps.log,
      on_epg_changed = deps.on_epg_changed,
      on_preload_all = deps.on_preload_all,
      playlist = {path = nil, data = nil, ready = false, is_m3u = false, token = nil},
      epg_ids = {},
      has_epg_ids = false,
      url_ids = {},
      has_url_ids = false,
      epg_urls = {},
      has_epg_url = false,
      url_stream = {},
      has_url_stream = false,
      playlist_time_shift = 0,
      caches = {},
      caches_alias = {},
      caches_index = {},
      index_generation_pending = {},
   }

   local function log_notify(msg)
      self.mp_msg.info('mpv-epg: ', util.normalize(msg or '???'))
   end

   self.updater = self.updater_mod.new({
      mp = self.mp,
      utils = self.utils,
      config = self.config,
      mp_msg = self.mp_msg,
      cache = self.cache,
      net = self.net,
      xmltv = self.xmltv,
      SLAXML = self.SLAXML,
      msg_text = self.msg_text,
      log = self.log,
      on_updated = function(success, filename, url, cache_data, cache_aliase, index)
         self:on_updated(success, filename, url, cache_data, cache_aliase, index)
      end,
   })

   function self:clear_epg_state()
      self.epg_ids = {}
      self.has_epg_ids = false
      self.url_ids = {}
      self.has_url_ids = false
      self.epg_urls = {}
      self.has_epg_url = false
      self.url_stream = {}
      self.has_url_stream = false
      self.caches = {}
      self.caches_alias = {}
      self.caches_index = {}
      collectgarbage('collect')
   end

   function self:apply_playlist_data(m3u_data)
      self:clear_epg_state()
      self.playlist_time_shift = 0
      self.playlist.data = m3u_data
      if not m3u_data or not self.net.is_m3u_data(m3u_data, self.config.ignore_noepg_m3u) then
         self.playlist.is_m3u = false
         return false
      end
      self.playlist.is_m3u = true
      local parsed_ids = self.m3u.parse_epg_ids(m3u_data, self.msg_text, log_notify)
      self.epg_ids = parsed_ids.epg_ids
      self.has_epg_ids = parsed_ids.has_epg_ids
      self.url_ids = parsed_ids.url_ids
      self.has_url_ids = parsed_ids.has_url_ids
      self.url_stream = parsed_ids.url_stream
      self.has_url_stream = parsed_ids.has_url_stream
      local parsed_urls = self.m3u.parse_epg_url(m3u_data, self.msg_text, log_notify)
      self.epg_urls = {}
      for _, url in ipairs(parsed_urls.urls) do
         self.epg_urls[#self.epg_urls + 1] = url
      end
      self.has_epg_url = parsed_urls.has_url
      self.playlist_time_shift = parsed_urls.time_shift
      return parsed_ids.found
   end

   function self:rebuild_ids()
      local m3u_data = self.playlist.data
      if not m3u_data then
         return nil
      end
      local parsed = self.m3u.parse_epg_ids(m3u_data, self.msg_text, log_notify)
      self.epg_ids = parsed.epg_ids
      self.has_epg_ids = parsed.has_epg_ids
      self.url_ids = parsed.url_ids
      self.has_url_ids = parsed.has_url_ids
      self.url_stream = parsed.url_stream
      self.has_url_stream = parsed.has_url_stream
      return parsed.found
   end

   function self:load_cache_into_state(filename)
      if self.config.all_cache_in_memory then
         if not self.caches[filename] then
            local loaded, loaded_aliase = self.cache.load(filename, nil, nil, self.log)
            if loaded then
               self.caches[filename] = loaded
               self.caches_alias[filename] = loaded_aliase
            else
               self.mp_msg.warn('mpv-epg: failed to load EPG cache: ' .. filename)
            end
         end
         return
      end
      if self.caches_index[filename] then
         return
      end
      local index = self.cache.load_index(filename .. '_index')
      if index then
         self.caches_index[filename] = index
         return
      end
      if self.index_generation_pending[filename] then
         return
      end
      self.index_generation_pending[filename] = true
      self.mp.add_timeout(0.05, function()
         self.index_generation_pending[filename] = nil
         local generated, gen_index = self.cache.generate_index(filename)
         if generated then
            self.caches_index[filename] = gen_index
            if self.on_epg_changed then
               self.on_epg_changed()
            end
         end
      end)
   end

   function self:prepare_epg_cache(url, force)
      local filename, status = self.cache.status(self.config, self.utils, url)
      if status == 'fresh' or status == 'stale' then
         self:load_cache_into_state(filename)
      end
      if force or status == 'missing' or status == 'invalid' or status == 'stale' then
         local path = self.playlist and self.playlist.path or ''
         self.updater:update(url, force, path:sub(1, 4) ~= 'http')
      end
   end

   function self:setup_epg_for_playlist(force)
      if not self.playlist.is_m3u then
         return
      end
      if self.has_epg_url then
         for _, url in ipairs(self.epg_urls) do
            self:prepare_epg_cache(url, force)
         end
      elseif not self.config.ignore_noepg_m3u and self.on_preload_all then
         self.on_preload_all()
      end
   end

   -- Returns true when playlist data is ready synchronously; false when an
   -- async fetch was started (callback runs after the playlist was parsed).
   function self:ensure_playlist(path, force, callback)
      if not path then
         return false
      end
      if not force and self.playlist.path == path then
         return self.playlist.ready
      end
      self.playlist = {
         path = path,
         data = nil,
         ready = false,
         is_m3u = false,
         token = {},
      }
      local token = self.playlist.token
      if path:sub(1, 4) ~= 'http' then
         local data = self.net.load_file_to_data(path)
         if self.playlist.token ~= token then
            return false
         end
         self.playlist.ready = true
         self.playlist.token = nil
         self:apply_playlist_data(data)
         return true
      end
      self.updater:fetch_text(path, function(ok, data)
         if self.playlist.token ~= token then
            return
         end
         self.playlist.ready = true
         self.playlist.token = nil
         if ok then
            self:apply_playlist_data(data)
         else
            self.playlist.data = nil
            self.playlist.is_m3u = false
            self.mp_msg.warn('mpv-epg: playlist download failed: ' .. util.redact_url(path))
         end
         if callback then
            callback(true)
         end
      end)
      return false
   end

   function self:on_updated(success, filename, url, cache_data, cache_aliase, index)
      if not success then
         return
      end
      if index then
         self.caches_index[filename] = index
      end
      if self.config.all_cache_in_memory then
         self.caches[filename] = cache_data
         self.caches_alias[filename] = cache_aliase
      end
      local current = false
      for _, u in ipairs(self.epg_urls) do
         if u == url then
            current = true
            break
         end
      end
      if current and self.on_epg_changed then
         self.on_epg_changed()
      end
   end

   -- Candidate channel keys, best first. The list has no gaps, so the stream
   -- URL still finds the channel when the media title is unknown.
   function self:search_variants(media_title, stream_url)
      local title = util.normalize(media_title)
      local url_name = self.url_ids[stream_url]
      local variants, seen = {}, {}
      local function add(value)
         if value and value ~= '' and not seen[value] then
            seen[value] = true
            variants[#variants + 1] = value
         end
      end
      add(self.epg_ids[title])
      add(title)
      add(self.epg_ids[url_name])
      add(url_name)
      add(self.url_stream[stream_url])
      add(self.url_stream[title])
      return variants
   end

   function self:ready()
      return self.playlist.ready
   end

   function self:is_m3u()
      return self.playlist.is_m3u
   end

   function self:path()
      return self.playlist.path
   end

   function self:data()
      return self.playlist.data
   end

   function self:set_data(data)
      self.playlist.data = data
   end

   function self:time_shift()
      return self.playlist_time_shift
   end

   return self
end

return M
