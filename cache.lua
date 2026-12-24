-------------------------------------------------------------------------------
-- EPG cache files: save, load slices, build and read index files
-------------------------------------------------------------------------------
local M = {}

-- Convert EPG source url or path to simple string and build path to cache dir
function M.url_to_cache_path(config, utils, url)
    return utils.join_path(config.epg_tmp_dir, url:gsub('[/%.:]+', ''))
end

-- Get EPG index file for get EPG slice data from cache blob
function M.load_index(index_filename)
     local index_file = io.open(index_filename)
     if not index_file then
        return nil
     end
     local cache_index = nil
     local fmts = "(.-),%s(%d+),%s(%d+)"
     for line in index_file:lines() do
         local name, from, to = line:match(fmts)
         from = tonumber(from)
         to   = tonumber(to)
         if name and from and to then
            if not cache_index then
               cache_index = {}
            end
            cache_index[name] = {from = from, to = to}
         end
     end
     index_file:close()
     return cache_index
end

-- Check have cache file for url-tvg link from current M3U playlist
function M.check(config, utils, url, msg_text, notify)
      if not url then
         return false
      end
      local filename = M.url_to_cache_path(config, utils, url)
      local filehndl = io.open(filename)
      if not filehndl then
          return false
      end

      local head = filehndl:read(#config.cache_file_head)
      filehndl:close()

      if head ~= config.cache_file_head then
          return false
      end

      -- If enabled check cache age
      if config.auto_cache_refresh then
          local info = utils.file_info(filename)
          if info and info.mtime then
              local now = os.time()
              local age = now - info.mtime
              local max_age = config.cache_refresh_days * 24 * 60 * 60
              if age > max_age then
                  notify(msg_text.expired_cache .. ' ' .. url)
                  return false -- force download
              end
          end
      end

      notify(msg_text.found_cache .. ' ' .. url .. ' ' .. msg_text.skip_download)
      return true
end

-- Save table EPG channels cache data and cache index for reuse after
function M.save(config, cache_table, output_file, source_url)
      if not source_url or not output_file or not cache_table then
         return false
      end
      local curr_name = nil
      local curr_channel = nil
      local file_cache = io.open(output_file, 'w')
      local file_cache_index = io.open(output_file .. '_index', 'w')
      if not file_cache or not file_cache_index then
         return false
      end
      local index = {}
      file_cache:write(config.cache_file_head .. '=' .. source_url, '\n')
      local fmts = '%s %s %s %s %s "%s" "%s"\n'
      for channel, val in pairs(cache_table) do
          for _, x in ipairs(val) do
             local aliases_bundl = {}
             for _, aliase in pairs(x.name) do
                 aliases_bundl[#aliases_bundl + 1] = '"' .. aliase .. '"'
             end

             local str = fmts:format(channel, (table.concat(aliases_bundl, ' ')),
                                          x.start, x.stop, x.zone, x.title, x.desc)

             if not curr_name and not curr_channel then
                local offset = file_cache:seek('cur')
                curr_channel = channel
                curr_name    = x.name
                index[channel] = { from = offset }
                for _, aliase in pairs(x.name) do
                    index[aliase] = { from = offset }
                end
                file_cache_index:write(channel, ', ', offset, ', ')
             end

             if curr_channel ~= channel then
                local offset = file_cache:seek('cur')
                file_cache_index:write(offset, '\n')
                index[curr_channel].to = offset
                for _, aliase in pairs(curr_name) do
                    index[aliase].to = offset
                    file_cache_index:write(aliase, ', ',
                                           index[aliase].from, ', ',
                                           index[aliase].to, '\n')
                end
                curr_channel = channel
                curr_name = x.name

                index[channel] = { from = offset }
                for _, aliase in pairs(x.name) do
                    index[aliase] = { from = offset }
                end
                file_cache_index:write(channel, ', ', offset, ', ')
             end
             file_cache:write(str)
          end
      end
      if curr_channel and curr_name then
         local offset = file_cache:seek('cur')
         file_cache_index:write(offset, '\n')
         index[curr_channel].to = offset
         for _, aliase in pairs(curr_name) do
             index[aliase].to = offset
             file_cache_index:write(aliase, ', ',
                                    index[aliase].from, ', ',
                                    index[aliase].to, '\n')
         end
      end
      file_cache:flush()
      file_cache:close()

      file_cache_index:flush()
      file_cache_index:close()

      return true, index
end

-- Generate index file from EPG cache file for first start in new default
-- cache mode, because old users have no index file but have cache file
function M.generate_index(cache_filename)
     local file_cache = io.open(cache_filename, 'r')
     local file_cache_index = io.open(cache_filename .. '_index', 'w')
     if not file_cache or not file_cache_index then
        return false
     end
     local index = {}
     local curr_name = nil
     local curr_channel = nil
     local fmts = '(.-)%s(.-)%s(%d+)%s(%d+)%s(%-?%d+)%s"(.-)"%s"(.-)"$'
     for line in file_cache:lines() do
         local channel, name, start, stop, zone, title, desc = line:match(fmts)
         if channel and name and start and stop and zone and title and desc then

            local aliases = {}
            for aliase in name:gmatch('"(.-)"') do
                aliases[#aliases + 1] = aliase
            end

            if not curr_channel and not curr_name then
               local offset = file_cache:seek('cur') - #line - 1
               curr_channel = channel
               curr_name    = aliases
               index[channel] = { from = offset }
               for _, aliase in ipairs(aliases) do
                  index[aliase] = { from = offset }
               end
               file_cache_index:write(channel, ', ', offset, ', ')
            end
            ---
            if curr_channel ~= channel then
               local offset = file_cache:seek('cur') - #line - 1
               file_cache_index:write(offset, '\n')
               index[curr_channel].to = offset
               for _, aliase in ipairs(curr_name) do
                  index[aliase].to = offset
                  file_cache_index:write(aliase, ', ',
                                         index[aliase].from, ', ',
                                         index[aliase].to, '\n')
               end
               curr_channel = channel
               curr_name    = aliases

               index[channel] = { from = offset }
               for _, aliase in ipairs(aliases) do
                   index[aliase] = { from = offset }
               end
               file_cache_index:write(channel, ', ', offset, ', ')
            end
         end
     end
     ---
     if curr_channel and curr_name then
        local offset = file_cache:seek('cur')
        file_cache_index:write(offset, '\n')
        index[curr_channel].to = offset
        for _, aliase in ipairs(curr_name) do
            index[aliase].to = offset
            file_cache_index:write(aliase, ', ',
                                   index[aliase].from, ', ',
                                   index[aliase].to, '\n')
        end
     end
     ---
     file_cache:close()

     file_cache_index:flush()
     file_cache_index:close()

     return true, index
end

-- Get full or slice EPG programs data from prepared cache file.
-- 'from' and 'to' are byte offsets in the cache file.
function M.load(source_file, from, to, log)
     if not source_file then
        return nil
     end
     local fmts = '(.-)%s(.-)%s(%d+)%s(%d+)%s(%-?%d+)%s"(.-)"%s"(.-)"$'
     local function parse_line(line, cache, cache_aliase)
         local channel, name, start, stop, zone, title, desc = line:match(fmts)
         if channel and name and start and stop and zone and title and desc then
            if not cache then
               cache = {}
               cache_aliase = {}
            end
            if not cache[channel] then
               cache[channel] = {}
            end

            local aliases = {}
            for aliase in name:gmatch('"(.-)"') do
                aliases[#aliases + 1] = aliase
            end

            cache[channel][#cache[channel] + 1] =
            {
                title = title;
                start = start;
                name  = aliases;
                stop  = stop;
                desc  = desc;
                zone  = tonumber(zone);
            }
            for _, aliase in pairs(aliases) do
               if aliase ~= '#' and not cache_aliase[aliase] then
                  cache_aliase[aliase] = cache[channel]
               end
            end
         end
         return cache, cache_aliase
     end

     local cache = nil
     local cache_aliase = nil
     if from and to then
        local file = io.open(source_file)
        if not file then
           return nil
        end
        file:seek('set', from)
        local size = to - from
        if size <= 0 then
           log.error('mpv-epg: bad cache offset size')
           file:close()
           return nil
        end
        local data = file:read(size)
        file:close()
        if not data then
           log.error('mpv-epg: fail get cache data from offset range')
           return nil
        end
        for line in data:gmatch('[^\r\n]+') do
           cache, cache_aliase = parse_line(line, cache, cache_aliase)
        end
     else
        local file = io.open(source_file)
        if not file then
           return nil
        end
        for line in file:lines() do
           cache, cache_aliase = parse_line(line, cache, cache_aliase)
        end
        file:close()
     end

     return cache, cache_aliase
end

return M
