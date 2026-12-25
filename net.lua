-------------------------------------------------------------------------------
-- Download, archive extraction and playlist source helpers
-------------------------------------------------------------------------------
local M = {}

-- curl command for an address taken from a playlist: http(s) only (files only
-- for local playlists), never read as an option or as a glob pattern.
-- opts: output, max_time, allow_file
function M.curl_args(config, source_url, opts)
   local curl = config.curl_path
   if not curl or curl == '' then
      curl = 'curl'
   end
   local args = {curl, '-fsSL', '--globoff', '--retry', '2',
      '--connect-timeout', '10', '--max-time', tostring(opts.max_time or 60),
      '--proto', opts.allow_file and '=http,https,file' or '=http,https',
      '--proto-redir', '=http,https'}
   if opts.output then
      args[#args + 1] = '-o'
      args[#args + 1] = opts.output
   end
   args[#args + 1] = '--'
   args[#args + 1] = source_url
   return args
end

-- Utilite for download data to file
function M.download_to_file(config, utils, source_url, output_file, range_start, range_final)
      local args
      if range_start and range_final then
         assert(range_start <= range_final)
         args =
         {
             config.curl_path,
             '-L',
             '-s',
             '-r',
             range_start .. '-' .. range_final,
             source_url,
             '-o',
             output_file
         }
      else
         args =
         {
             config.curl_path,
             '-L',
             '-s',
             source_url,
             '-o',
             output_file
         }
      end
      local data = utils.subprocess(
      {
          cancellable    = false,
          capture_stdout = false,
          args = args
      })
      if data.status ~= 0 then
         return false
      end
      return true
end

-- Utilite for load file from filesystem
function M.load_file_to_data(source_file, range_start, range_final)
    local filehndl = io.open(source_file)
    if not filehndl then
       return nil
    end
    if range_start and range_final then
       assert(range_start <= range_final)
       if range_start == range_final then
          range_final = range_final + 1
       end
       filehndl:seek('set', range_start)
       local data = filehndl:read(range_final - range_start)
       filehndl:close()
       return data
    end
    local data = filehndl:read('*all')
    filehndl:close()
    return data
end

-- Download text without blocking; done(data) gets nil on failure.
function M.fetch_async(mp, config, source_url, done)
   local ok, spawned = pcall(mp.command_native_async, {
      name = 'subprocess',
      args = M.curl_args(config, source_url, {max_time = 60}),
      capture_stdout = true,
      capture_stderr = true,
      capture_size = 64 * 1024 * 1024,
      playback_only = false,
   }, function(success, res)
      local good = success and res and res.status == 0
      done(good and res.stdout or nil)
   end)
   if not ok or spawned == false then
      done(nil)
   end
end

-- Utilite for extract archive in memory
function M.extract_file_to_data(config, utils, mp_msg, source_file)
   if not source_file then
      return nil
   end

   local args
   if config.zip_software == 1 then
      args = { config.zip_path, '-c', '-d', source_file }
   elseif config.zip_software == 2 then
      args = { config.zip_path, 'x', '-so', source_file }
   else
      mp_msg.error("mpv-epg: invalid zip_software setting (" .. tostring(config.zip_software) .. ")")
      return nil
   end

   local data = utils.subprocess(
   {
       capture_size   = 1024 * 1024 * 1024,
       cancellable    = false,
       capture_stdout = true,
       args = args
   })
   if data.status ~= 0 then
      return nil
   end
   return data.stdout
end

-- Check if loaded M3U data is an IPTV playlist
function M.is_m3u_data(data, ignore_noepg)
   if not data then
      return false
   end
   if ignore_noepg and not data:find('url%-tvg') then
      return false
   end
   if data:find('#EXTINF') and data:find('#EXTM3U') then
      return true
   end
   return false
end

return M
