-------------------------------------------------------------------------------
-- EPG cache files: save, load slices, build and read index files
-------------------------------------------------------------------------------
local util = require 'util'

local M = {}

local function hash(text, factor)
    local h = 5381
    for i = 1, #text do
        h = (h * factor + text:byte(i)) % 4294967296
    end
    return string.format('%08x', h)
end

-- One programme per line, tab separated:
-- channel, aliases (separated by \31), start, stop, zone, title, description.
local LINE = '^([^\t]*)\t([^\t]*)\t(%d+)\t(%d+)\t(%-?[%d.]+)\t([^\t]*)\t([^\t]*)$'

local function clean(value)
    return (tostring(value or ''):gsub('[%c]', ' '))
end

local function split_aliases(field)
    local aliases = {}
    for alias in field:gmatch('[^\31]+') do
        aliases[#aliases + 1] = alias
    end
    return aliases
end

-- Former cache format (header 'mpv-epg-CACHE=<address>' and lines
-- 'channel "alias" ... start stop zone "title" "desc"'): still readable, and
-- converted to the tab format by status() instead of being discarded.
local OLD_HEAD = 'mpv-epg-CACHE='
local OLD_LINE = '(.-)%s(.-)%s(%d+)%s(%d+)%s(%-?%d+)%s"(.-)"%s"(.-)"$'

local function parse_old_line(line)
    local channel, names, start, stop, zone, title, desc = line:match(OLD_LINE)
    if not channel then
       return nil
    end
    local aliases = {}
    for aliase in names:gmatch('"(.-)"') do
        aliases[#aliases + 1] = aliase
    end
    return channel, aliases, start, stop, zone, title, desc
end

local function parse_any_line(line)
    local channel, names, start, stop, zone, title, desc = line:match(LINE)
    if channel then
       return channel, split_aliases(names), start, stop, zone, title, desc
    end
    return parse_old_line(line)
end

-- Cache file path for an EPG source url or path: host or file name for humans,
-- hash of the full address for uniqueness. Never contains credentials.
function M.url_to_cache_path(config, utils, url)
    local authority = url:match('^%a[%w+.-]*://([^/?#]*)')
    local label = authority and authority:gsub('^.*@', '')
        or url:match('[^/\\]*$')
    label = label:gsub('[^%w._-]', '_'):sub(1, 40)
    return utils.join_path(config.epg_tmp_dir,
        label .. '-' .. hash(url, 33) .. hash(url, 131))
end

local function first_line(path)
    local file = io.open(path)
    if not file then
       return nil
    end
    local line = file:read('*l')
    file:close()
    return line
end

local function head_kind(line, current_head)
    if line and line:sub(1, #OLD_HEAD) == OLD_HEAD then
       return 'old'
    end
    if line and current_head and line:sub(1, #current_head) == current_head then
       return 'current'
    end
    return nil
end

local function freshness(config, utils, path)
    if config.auto_cache_refresh then
       local info = utils.file_info(path)
       if info and info.mtime then
          local age = os.time() - info.mtime
          if age > config.cache_refresh_days * 24 * 60 * 60 then
             return 'stale'
          end
       end
    end
    return 'fresh'
end

-- Convert a former-format cache to the tab format (new header without the
-- raw address). On failure the old file is left untouched.
local function migrate_old_cache(config, url, old_path, new_path)
    local file = io.open(old_path)
    if not file then
       return false
    end
    local data = {}
    for line in file:lines() do
       local channel, aliases, start, stop, zone, title, desc = parse_old_line(line)
       if channel then
          if not data[channel] then
             data[channel] = {}
          end
          data[channel][#data[channel] + 1] = {title = title, name = aliases,
             start = start, stop = stop, zone = tonumber(zone) or 0, desc = desc}
       end
    end
    file:close()
    if not M.save_atomic(config, data, new_path, url) then
       return false
    end
    if old_path ~= new_path then
       os.remove(old_path)
       os.remove(old_path .. '_index')
    end
    return true
end

-- Get EPG index file for get EPG slice data from cache blob
function M.load_index(index_filename)
     local index_file = io.open(index_filename)
     if not index_file then
        return nil
     end
     local cache_index = nil
     local fmts = '^(.*),%s(%d+),%s(%d+)$'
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

-- Inspect cache validity. A former-format cache (under either file name) is
-- converted to the current format first; a former file name is only taken
-- over after its header was recognized.
-- Returns filename and state: 'missing' | 'invalid' | 'fresh' | 'stale'.
function M.status(config, utils, url)
      if not url then
         return nil, 'missing'
      end
      local filename = M.url_to_cache_path(config, utils, url)
      local line = first_line(filename)
      local kind = head_kind(line, config.cache_file_head)
      if kind == 'old' then
         local state = freshness(config, utils, filename)
         if not migrate_old_cache(config, url, filename, filename) then
            return filename, 'invalid'
         end
         return filename, state
      end
      if kind == 'current' then
         return filename, freshness(config, utils, filename)
      end
      if line ~= nil then
         return filename, 'invalid'
      end
      local old_path = utils.join_path(config.epg_tmp_dir, (url:gsub('[/%.:]+', '')))
      line = first_line(old_path)
      kind = head_kind(line, config.cache_file_head)
      if kind == 'old' then
         local state = freshness(config, utils, old_path)
         if not migrate_old_cache(config, url, old_path, filename) then
            return filename, 'invalid'
         end
         return filename, state
      end
      if kind == 'current' then
         if not os.rename(old_path, filename) then
            return filename, 'invalid'
         end
         os.rename(old_path .. '_index', filename .. '_index')
         return filename, freshness(config, utils, filename)
      end
      if line ~= nil then
         return filename, 'invalid'
      end
      return filename, 'missing'
end

function M.is_usable(config, utils, url)
      local _, state = M.status(config, utils, url)
      return state == 'fresh' or state == 'stale'
end

-- Check have cache file for url-tvg link from current M3U playlist
function M.check(config, utils, url, msg_text, notify)
      local _, state = M.status(config, utils, url)
      if state == 'missing' or state == 'invalid' then
         return false
      end
      if state == 'stale' then
         notify(msg_text.expired_cache .. ' ' .. util.redact_url(url))
         return false -- force download
      end
      notify(msg_text.found_cache .. ' ' .. util.redact_url(url) .. ' ' .. msg_text.skip_download)
      return true
end

-- Save table EPG channels cache data and cache index for reuse after.
-- Programme entries without numeric start/stop are skipped; missing text
-- fields become empty and a missing zone becomes 0, so one malformed
-- programme cannot break saving the rest. Channel and alias names are
-- cleaned of control characters in the data lines and in the index.
function M.save(config, cache_table, output_file, source_url)
      if not source_url or not output_file or not cache_table then
         return false
      end
      local curr_name = nil
      local curr_channel = nil
      local file_cache = io.open(output_file, 'w')
      local file_cache_index = io.open(output_file .. '_index', 'w')
      if not file_cache or not file_cache_index then
         if file_cache then file_cache:close() end
         if file_cache_index then file_cache_index:close() end
         return false
      end
      local index = {}
      file_cache:write(config.cache_file_head .. '=' .. util.redact_url(source_url), '\n')
      for channel, val in pairs(cache_table) do
          if type(val) == 'table' then
          for _, x in ipairs(val) do
             local start = x.start and tostring(x.start) or nil
             local stop = x.stop and tostring(x.stop) or nil
             if start and stop and start:match('^%d+$') and stop:match('^%d+$') then
                local clean_channel = clean(channel)
                local aliases = {}
                for _, aliase in pairs(x.name or {}) do
                    aliases[#aliases + 1] = clean(aliase)
                end
                local zone = tonumber(x.zone) or 0
                local str = table.concat({clean_channel, table.concat(aliases, '\31'),
                    start, stop, zone, clean(x.title), clean(x.desc)}, '\t') .. '\n'

                if not curr_name and not curr_channel then
                   local offset = file_cache:seek('cur')
                   curr_channel = clean_channel
                   curr_name = aliases
                   index[clean_channel] = { from = offset }
                   for _, aliase in ipairs(aliases) do
                       index[aliase] = { from = offset }
                   end
                   file_cache_index:write(clean_channel, ', ', offset, ', ')
                end

                if curr_channel ~= clean_channel then
                   local offset = file_cache:seek('cur')
                   file_cache_index:write(offset, '\n')
                   index[curr_channel].to = offset
                   for _, aliase in ipairs(curr_name) do
                       index[aliase].to = offset
                       file_cache_index:write(aliase, ', ',
                                              index[aliase].from, ', ',
                                              index[aliase].to, '\n')
                   end
                   curr_channel = clean_channel
                   curr_name = aliases

                   index[clean_channel] = { from = offset }
                   for _, aliase in ipairs(aliases) do
                       index[aliase] = { from = offset }
                   end
                   file_cache_index:write(clean_channel, ', ', offset, ', ')
                end
                file_cache:write(str)
             end
          end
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

local function replace_file(src, dst)
     local ok = os.rename(src, dst)
     if not ok then
        -- Windows os.rename does not replace existing files.
        os.remove(dst)
        ok = os.rename(src, dst)
     end
     return ok
end

-- Write cache and index to temp files, then replace the live files.
-- Keeps the previous cache intact if validation or saving fails.
function M.save_atomic(config, cache_table, output_file, source_url)
     if not output_file then
        return false
     end
     local tmp_file = output_file .. '.tmp'
     local tmp_index = tmp_file .. '_index'
     local saved, index = M.save(config, cache_table, tmp_file, source_url)
     if not saved then
        os.remove(tmp_file)
        os.remove(tmp_index)
        return false
     end
     if not replace_file(tmp_file, output_file) then
        os.remove(tmp_file)
        os.remove(tmp_index)
        return false
     end
     if not replace_file(tmp_index, output_file .. '_index') then
        os.remove(tmp_index)
        return false
     end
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
     for line in file_cache:lines() do
         local channel, aliases = parse_any_line(line)
         if channel then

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
     local function parse_line(line, cache, cache_aliase)
         local channel, aliases, start, stop, zone, title, desc = parse_any_line(line)
         if channel then
            if not cache then
               cache = {}
               cache_aliase = {}
            end
            if not cache[channel] then
               cache[channel] = {}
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
