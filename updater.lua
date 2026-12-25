-------------------------------------------------------------------------------
-- Asynchronous EPG download/extract/parse/save for stale-while-revalidate.
-- Network and archive work run through mp.command_native_async subprocesses;
-- XML parsing and atomic cache writes happen in the completion callback.
-------------------------------------------------------------------------------
local util = require 'util'

local M = {}

function M.new(deps)
   local self = {
      mp = deps.mp,
      utils = deps.utils,
      config = deps.config,
      mp_msg = deps.mp_msg,
      cache = deps.cache,
      net = deps.net,
      xmltv = deps.xmltv,
      SLAXML = deps.SLAXML,
      msg_text = deps.msg_text,
      log = deps.log,
      on_updated = deps.on_updated,
      in_progress = {},
      pending_force = {},
   }

   local function curl_binary()
      local curl = self.config.curl_path
      if not curl or curl == '' then
         curl = 'curl'
      end
      return curl
   end

   function self:is_busy(url)
      return self.in_progress[url] ~= nil
   end

   function self:finish(url, success, filename, cache_data, cache_aliase, index)
      self.in_progress[url] = nil
      if self.on_updated then
         local ok, err = pcall(self.on_updated, success, filename, url,
                               cache_data, cache_aliase, index)
         if not ok then
            self.mp_msg.warn('mpv-epg: EPG update callback failed: ' .. tostring(err))
         end
      end
      if self.pending_force[url] then
         self.pending_force[url] = nil
         self:update(url, true)
      end
   end

   function self:fail(url, filename, reason)
      self.mp_msg.warn(string.format('mpv-epg: EPG update failed for %s: %s',
                                     util.redact_url(url), tostring(reason)))
      self:finish(url, false, filename)
   end

   function self:parse_and_save(url, filename, data)
      if not data or #data == 0 then
         self:fail(url, filename, 'empty data')
         return
      end
      local cache_data, cache_aliase =
          self.xmltv.parse(data, self.SLAXML, self.msg_text.no_desctiption, self.log)
      data = nil -- luacheck: ignore
      collectgarbage('collect')
      if not cache_data then
         self:fail(url, filename, 'parse error')
         return
      end
      local saved, index = self.cache.save_atomic(self.config, cache_data,
                                                  filename, url)
      if not saved then
         self:fail(url, filename, 'cache write error')
         return
      end
      self.mp_msg.info('mpv-epg: EPG cache updated: ' .. util.redact_url(url))
      self:finish(url, true, filename, cache_data, cache_aliase, index)
   end

   function self:extract_and_process(url, filename, archive)
      local zip_software = self.config.zip_software
      local args
      if zip_software == 1 then
         args = { self.config.zip_path, '-c', '-d', archive }
      elseif zip_software == 2 then
         args = { self.config.zip_path, 'x', '-so', archive }
      else
         os.remove(archive)
         self:fail(url, filename, 'invalid zip_software setting')
         return
      end
      local ok, spawned = pcall(self.mp.command_native_async, {
         name = 'subprocess',
         args = args,
         capture_stdout = true,
         capture_stderr = true,
         capture_size = 1024 * 1024 * 1024,
         playback_only = false,
      }, function(success, res)
         os.remove(archive)
         if not (success and res and res.status == 0 and type(res.stdout) == 'string') then
            self:fail(url, filename, 'archive extraction')
            return
         end
         self:parse_and_save(url, filename, res.stdout)
      end)
      if not ok or spawned == false then
         os.remove(archive)
         self:fail(url, filename, 'could not start extraction')
      end
   end

   -- Download and update one EPG URL asynchronously. force schedules another
   -- run if an update for this URL is already in progress.
   function self:update(url, force)
      if not url or url == '' then
         return
      end
      if self.in_progress[url] then
         if force then
            self.pending_force[url] = true
         end
         return
      end
      self.in_progress[url] = true
      local filename = self.cache.url_to_cache_path(self.config, self.utils, url)
      local is_archive = url:find('%.gz$') or url:find('%.zip$')
      local tmp = filename .. (is_archive and '.archive.tmp' or '.xml.tmp')
      os.remove(tmp)
      self.mp_msg.info('mpv-epg: updating EPG: ' .. util.redact_url(url))
      local args = {
         curl_binary(), '-fsSL', '--retry', '2', '--connect-timeout', '10',
         '--max-time', '180', '-o', tmp, url,
      }
      local ok, spawned = pcall(self.mp.command_native_async, {
         name = 'subprocess',
         args = args,
         capture_stdout = false,
         capture_stderr = true,
         playback_only = false,
      }, function(success, res)
         if not (success and res and res.status == 0) then
            os.remove(tmp)
            self:fail(url, filename, 'download')
            return
         end
         if is_archive then
            self:extract_and_process(url, filename, tmp)
         else
            local data = self.net.load_file_to_data(tmp)
            os.remove(tmp)
            self:parse_and_save(url, filename, data)
         end
      end)
      if not ok or spawned == false then
         os.remove(tmp)
         self:fail(url, filename, 'could not start download')
      end
   end

   -- Fetch arbitrary text (remote M3U playlist) asynchronously.
   function self:fetch_text(url, callback)
      local args = {
         curl_binary(), '-fsSL', '--retry', '2', '--connect-timeout', '10',
         '--max-time', '60', url,
      }
      local ok, spawned = pcall(self.mp.command_native_async, {
         name = 'subprocess',
         args = args,
         capture_stdout = true,
         capture_stderr = true,
         capture_size = 1024 * 1024 * 1024,
         playback_only = false,
      }, function(success, res)
         local good = success and res and res.status == 0 and type(res.stdout) == 'string'
         callback(good, good and res.stdout or nil)
      end)
      if not ok or spawned == false then
         callback(false, nil)
      end
   end

   return self
end

return M
