-------------------------------------------------------------------------------
-- curl requests and playlist source helpers
-------------------------------------------------------------------------------
local M = {}

-- curl command for an address taken from a playlist: http(s) only (files only
-- for local playlists), never read as an option or as a glob pattern, and an
-- https address is never redirected down to plain http.
-- opts: output, max_time, max_filesize, allow_file
function M.curl_args(config, source_url, opts)
   opts = opts or {}
   local curl = config.curl_path
   if not curl or curl == '' then
      curl = 'curl'
   end
   local url = tostring(source_url or ''):gsub('^[%c%s]+', ''):lower()
   local is_https = url:sub(1, 8) == 'https://'
   local args = {curl, '-fsSL', '--globoff', '--retry', '2',
      '--connect-timeout', '10', '--max-time', tostring(opts.max_time or 60),
      '--proto', opts.allow_file and '=http,https,file' or '=http,https',
      '--proto-redir', is_https and '=https' or '=http,https'}
   if opts.max_filesize then
      args[#args + 1] = '--max-filesize'
      args[#args + 1] = tostring(opts.max_filesize)
   end
   if opts.output then
      args[#args + 1] = '-o'
      args[#args + 1] = opts.output
   end
   args[#args + 1] = '--'
   args[#args + 1] = source_url
   return args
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
      args = M.curl_args(config, source_url,
         {max_time = 60, max_filesize = 64 * 1024 * 1024}),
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

-- Check if loaded M3U data is an IPTV playlist
function M.is_m3u_data(data, ignore_noepg)
   if not data then
      return false
   end
   if ignore_noepg and not data:find('url%-tvg="') and not data:find('x%-tvg%-url="') then
      return false
   end
   if data:find('#EXTINF') and data:find('#EXTM3U') then
      return true
   end
   return false
end

return M
