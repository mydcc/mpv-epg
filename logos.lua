-------------------------------------------------------------------------------
-- Channel logos (tvg-logo): resolve the current M3U entry, download the logo
-- asynchronously into a cache directory and publish it via cover-art-files so
-- mpv-mpris / KDE Connect can show the channel artwork.
-------------------------------------------------------------------------------
local m3u = require 'm3u'
local util = require 'util'

local M = {}

local function safe(s)
   return (tostring(s):gsub('[^%w._%-]', '_'))
end

function M.cache_filename(entry)
   local stem = entry.id
   if not stem or stem == '' then stem = entry.tvg_name end
   if not stem or stem == '' then stem = entry.name end
   local ext = entry.logo:match('%.([%w]+)%?.*$') or entry.logo:match('%.([%w]+)$') or 'png'
   return safe(stem or 'logo') .. '.' .. ext:lower()
end

-- Default cache directory matches the former standalone helper:
-- $XDG_CACHE_HOME/mpv-logos or $HOME/.cache/mpv-logos.
function M.resolve_cache_dir(configured, getenv, expand)
   local dir = configured
   if type(dir) ~= 'string' or dir == '' then
      local xdg = getenv('XDG_CACHE_HOME')
      if xdg and xdg ~= '' then
         dir = xdg .. '/mpv-logos'
      else
         local home = getenv('HOME')
         if home and home ~= '' then
            dir = home .. '/.cache/mpv-logos'
         else
            dir = '~~home/mpv-logos'
         end
      end
   end
   if expand then
      local ok, expanded = pcall(expand, dir)
      if ok and type(expanded) == 'string' and expanded ~= '' then
         dir = expanded
      end
   end
   return dir
end

local function is_playlist_path(path)
   if type(path) ~= 'string' or path == '' then
      return false
   end
   local lower = path:lower()
   return lower:match('%.m3u8?$') ~= nil or lower:match('%.m3u8?[?#]') ~= nil
end

function M.new(deps)
   local self = {
      mp = deps.mp,
      utils = deps.utils,
      config = deps.config or {},
      mp_msg = deps.mp_msg,
      cache_dir = deps.cache_dir,
      load_playlist = deps.load_playlist,
      make_dir = deps.make_dir,
      entries = {},
      by_url = {},
      by_name = {},
      playlist_path = nil,
      downloading = {},
   }
   local cfg = self.config
   self.enabled = cfg.logo_enabled ~= false and cfg.logo_enabled ~= 'no'

   local function file_ok(p)
      local info = self.utils.file_info(p)
      return info ~= nil and info.size ~= nil and info.size > 0
   end

   function self:ensure_cache_dir()
      if self._dir_checked then
         return
      end
      self._dir_checked = true
      local info = self.utils.file_info(self.cache_dir)
      if not (info and info.is_dir) then
         if self.make_dir then
            pcall(self.make_dir, self.cache_dir)
         end
      end
   end

   function self:set_cover(path)
      local ok, err = pcall(self.mp.set_property, 'cover-art-files', path)
      if not ok then
         self.mp_msg.warn('mpv-epg logos: setting cover-art-files failed: ' .. tostring(err))
         return false
      end
      return true
   end

   local function use_entries(path, data)
      if not data then
         self.mp_msg.warn('mpv-epg logos: playlist not readable: ' .. util.redact_url(path))
         return
      end
      local entries = m3u.parse_channels(data)
      self.entries = entries
      for _, entry in ipairs(entries) do
         if entry.url and entry.url ~= '' and not self.by_url[entry.url] then
            self.by_url[entry.url] = entry
         end
         if entry.name and entry.name ~= '' and not self.by_name[entry.name] then
            self.by_name[entry.name] = entry
         end
      end
      self.mp_msg.info(string.format('mpv-epg logos: %d entries from %s',
                                     #entries, util.redact_url(path)))
   end

   -- load_playlist(path, done) may call done at once or later (remote list).
   function self:load_entries(path)
      self.playlist_path = path
      self.entries, self.by_url, self.by_name = {}, {}, {}
      if not self.load_playlist then
         return
      end
      local waiting = false
      self.load_playlist(path, function(data)
         if self.playlist_path ~= path then
            return
         end
         use_entries(path, data)
         if waiting and data then
            self:apply('playlist')
         end
      end)
      waiting = true
   end

   function self:sync_playlist()
      local plpath = self.mp.get_property('playlist-path')
      local path = self.mp.get_property('path') or ''
      local candidate = nil
      if type(plpath) == 'string' and plpath ~= '' then
         candidate = plpath
      elseif is_playlist_path(path) then
         candidate = path
      end
      if candidate and candidate ~= self.playlist_path then
         self:load_entries(candidate)
      end
      return self.playlist_path
   end

   function self:find_entry()
      self:sync_playlist()
      local path = self.mp.get_property('path') or ''

      -- Positional lookup is exact for normal M3U expansion and handles
      -- duplicate URLs/channel names better than URL/title maps.
      local pl = self.mp.get_property_native('playlist')
      local pos = self.mp.get_property_native('playlist-pos')
      local count = self.mp.get_property_native('playlist-count')
      if type(pos) == 'number' and pos >= 0 and type(count) == 'number'
         and count == #self.entries and self.entries[pos + 1] then
         return self.entries[pos + 1], 'playlist-pos'
      end

      if self.by_url[path] then
         return self.by_url[path], 'url'
      end

      if type(pl) == 'table' then
         for _, it in ipairs(pl) do
            if it.current then
               if it.filename and self.by_url[it.filename] then
                  return self.by_url[it.filename], 'playlist-url'
               end
               if it.title and self.by_name[it.title] then
                  return self.by_name[it.title], 'playlist-title'
               end
            end
         end
      end

      local title = self.mp.get_property('media-title') or ''
      if self.by_name[title] then
         return self.by_name[title], 'media-title'
      end
      return nil, ''
   end

   function self:dest_for(entry)
      return self.cache_dir .. '/' .. M.cache_filename(entry)
   end

   function self:download_logo(entry, done)
      local dest = self:dest_for(entry)
      if file_ok(dest) then
         if done then done(true, dest) end
         return
      end
      local waiters = self.downloading[entry.logo]
      if waiters then
         if done then waiters[#waiters + 1] = done end
         return
      end
      waiters = {}
      if done then waiters[#waiters + 1] = done end
      self.downloading[entry.logo] = waiters
      self:ensure_cache_dir()

      local tmp = dest .. '.tmp'
      local curl = cfg.curl_path
      if not curl or curl == '' then
         curl = 'curl'
      end
      local args = {
         curl, '-fsSL', '--retry', '2', '--connect-timeout', '10',
         '--max-time', '30', '-o', tmp, entry.logo,
      }
      local ok, spawned = pcall(self.mp.command_native_async, {
         name = 'subprocess',
         args = args,
         capture_stdout = true,
         capture_stderr = true,
         playback_only = false,
      }, function(success, res)
         self.downloading[entry.logo] = nil
         local ok_file = success and res and res.status == 0 and file_ok(tmp)
         if ok_file then
            local renamed = os.rename(tmp, dest)
            if not renamed then
               os.remove(tmp)
               ok_file = false
            end
         else
            os.remove(tmp)
         end
         if not ok_file then
            self.mp_msg.warn('mpv-epg logos: download failed: ' .. util.redact_url(entry.logo))
         end
         for _, cb in ipairs(waiters) do
            cb(ok_file, dest)
         end
      end)
      if not ok or spawned == false then
         self.downloading[entry.logo] = nil
         self.mp_msg.warn('mpv-epg logos: could not start download: ' .. util.redact_url(entry.logo))
         for _, cb in ipairs(waiters) do
            cb(false, dest)
         end
      end
   end

   function self:apply_entry(entry, source, how)
      if not self.enabled then
         return
      end
      if not entry.logo or entry.logo == '' then
         self:set_cover('')
         self.mp_msg.info(string.format('mpv-epg logos[%s]: no tvg-logo for %s',
                                        source, tostring(entry.name or '')))
         return
      end
      local dest = self:dest_for(entry)
      if file_ok(dest) then
         if (self.mp.get_property('cover-art-files') or '') ~= dest then
            self:set_cover(dest)
         end
         self.mp_msg.info(string.format('mpv-epg logos[%s/%s]: %s -> %s',
                                        source, tostring(how or ''),
                                        tostring(entry.name or ''), dest))
      else
         self.mp_msg.info(string.format('mpv-epg logos[%s/%s]: loading logo for %s',
                                        source, tostring(how or ''),
                                        tostring(entry.name or '')))
         self:download_logo(entry, function(ok, d)
            if ok then
               local now = self:find_entry()
               if now == entry then
                  self:set_cover(d)
               end
            end
         end)
      end
   end

   function self:apply(source)
      if not self.enabled then
         return
      end
      local playlist_path = self:sync_playlist()
      if not playlist_path then
         return
      end
      local path = self.mp.get_property('path') or ''
      if path == playlist_path then
         -- The M3U file itself is loading; set the cover for the start entry
         -- before mpv expands the playlist.
         local start = tonumber(self.mp.get_property('playlist-start')) or 0
         if start < 0 then
            start = 0
         end
         local entry = self.entries[start + 1]
         if entry then
            self:apply_entry(entry, source, 'playlist-start')
         end
         return
      end
      local entry, how = self:find_entry()
      if entry then
         self:apply_entry(entry, source, how)
      end
   end

   function self:apply_by_pos(pos)
      if not self.enabled then
         return
      end
      if type(pos) ~= 'number' or pos < 0 then
         return
      end
      if not self:sync_playlist() then
         return
      end
      local entry = nil
      local count = self.mp.get_property_native('playlist-count')
      if type(count) == 'number' and count == #self.entries and self.entries[pos + 1] then
         entry = self.entries[pos + 1]
      else
         local pl = self.mp.get_property_native('playlist')
         if type(pl) == 'table' and pl[pos + 1] then
            local it = pl[pos + 1]
            if it.filename and self.by_url[it.filename] then
               entry = self.by_url[it.filename]
            elseif it.title and self.by_name[it.title] then
               entry = self.by_name[it.title]
            end
         end
      end
      self.mp_msg.info(string.format('mpv-epg logos[playlist-pos]: pos=%d entry=%s',
                                     pos, entry and tostring(entry.name or '') or 'none'))
      if entry then
         self:apply_entry(entry, 'playlist-pos', 'pos')
      end
   end

   function self:start()
      if not self.enabled then
         return
      end
      self:ensure_cache_dir()
      self.mp.add_hook('on_load', 50, function()
         self:apply('on_load')
      end)
      self.mp.register_event('file-loaded', function()
         self:apply('file-loaded')
      end)
      self.mp.observe_property('playlist-pos', 'number', function(_, pos)
         self:apply_by_pos(pos)
      end)
   end

   return self
end

-- Build and start the service using the mpv runtime (main.lua wiring helper).
-- opts: mp, utils, config, mp_msg, net, home_linux_dir, home_windows_dir
function M.attach(opts)
   local config = opts.config
   local mp = opts.mp
   local utils = opts.utils
   local net = opts.net
   local cache_dir = M.resolve_cache_dir(config.logo_cache_dir, os.getenv, function(p)
      local r = mp.command_native({'expand-path', p})
      if type(r) == 'string' and r ~= '' then
         return r
      end
      return p
   end)
   local service = M.new({
      mp = mp,
      utils = utils,
      config = config,
      mp_msg = opts.mp_msg,
      cache_dir = cache_dir,
      load_playlist = function(path, done)
         if path:sub(1, 4) == 'http' then
            return net.fetch_async(mp, config, path, done)
         end
         done(net.load_file_to_data(path))
      end,
      make_dir = function(path)
         if opts.home_linux_dir then
            utils.subprocess({
               cancellable = false,
               capture_stdout = false,
               args = {'/usr/bin/mkdir', '-p', path},
            })
         elseif opts.home_windows_dir then
            utils.subprocess({
               cancellable = false,
               capture_stdout = false,
               args = {
                  'powershell', '-NoProfile', '-Command',
                  'New-Item -ItemType Directory -Force -Path "' .. path .. '"',
               },
            })
         end
      end,
   })
   service:start()
   return service
end

return M
