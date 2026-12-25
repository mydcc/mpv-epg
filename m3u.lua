-------------------------------------------------------------------------------
-- M3U playlist parsing for channel identifiers and EPG sources
-------------------------------------------------------------------------------
local util = require 'util'

local M = {}

-- Channel name of an #EXTINF line: everything after the first comma that is
-- not part of a quoted attribute value. nil when there is none.
local function display_name(line)
   local attributes = line:gsub('"[^"]*"', function(v) return string.rep('_', #v) end)
   local comma = attributes:find(',', 1, true)
   if comma and comma < #line then
      return line:sub(comma + 1)
   end
end

-- Parse channel entries (URL, tvg-id/tvg-name, name, tvg-logo) from M3U data.
-- Bare URL lines are kept as entries so playlist position stays aligned with mpv.
function M.parse_channels(m3u_data)
   local entries = {}
   if not m3u_data then
      return entries
   end
   local pending = nil
   for raw in m3u_data:gmatch('[^\n]+') do
      local line = raw:gsub('\r$', '')
      if line:sub(1, 7) == '#EXTINF' then
         pending = {
            id = line:match('tvg%-id="([^"]*)"') or '',
            tvg_name = line:match('tvg%-name="([^"]*)"') or '',
            logo = line:match('tvg%-logo="([^"]*)"') or '',
            name = display_name(line) or '',
         }
      elseif line ~= '' and line:sub(1, 1) ~= '#' then
         if pending then
            pending.url = line
            entries[#entries + 1] = pending
            pending = nil
         else
            entries[#entries + 1] = {
               id = '', tvg_name = '', logo = '', name = '', url = line,
            }
         end
      end
   end
   return entries
end

-- Parse tvg-id, channel names and stream URL lookup tables from M3U data.
-- In `show_epg` we can get media-title + stream_url and use lookup tables to
-- find tvg-id, title or stream url slice (see comments in show_epg).
function M.parse_epg_ids(m3u_data, msgs, notify)
   local result = {
      epg_ids = {},
      has_epg_ids = false,
      url_ids = {},
      has_url_ids = false,
      url_stream = {},
      has_url_stream = false,
      found = false,
   }
   if not m3u_data then
      return result
   end

   local curr_name = nil
   for raw in m3u_data:gmatch('[^\n]+') do
       local line = raw:gsub('\r$', '')
       if line:find('#EXTINF') then
          local name = display_name(line)
          local id   = line:match('tvg%-id="(.-)"')
          if name and id then
             name = util.normalize(name)
             notify(msgs.found_channel .. ' ' .. name)
             result.epg_ids[name] = id
             result.has_epg_ids = true
             curr_name = name
          elseif name then
             curr_name = util.normalize(name)
             result.epg_ids[curr_name] = curr_name
          elseif id then
             curr_name = id
             result.epg_ids[id] = id
             result.has_epg_ids = true
          end
       elseif line:find('://') and not line:find(' ') then
          if curr_name then
             notify(msgs.found_stream .. ' ' .. curr_name)
             result.url_ids[line] = curr_name
             result.has_url_ids = true
             curr_name = nil
          else
             local stream_slice_path = line:match('[^/]+$')
             if stream_slice_path then
                result.url_stream[line] = stream_slice_path
                result.url_stream[stream_slice_path] = line
                result.has_url_stream = true
             end
          end
       end
   end
   result.found = (result.has_epg_ids or result.has_url_ids or result.has_url_stream)
   return result
end

-- Parse url-tvg/x-tvg-url links and tvg-shift time from M3U data.
-- Only attributes on #EXTM3U header lines count. They are consumed as a
-- sequence of name="value" pairs, so attr-like text inside a quoted value,
-- on channel lines or in prefixed names (my-x-tvg-url) cannot smuggle in
-- an EPG address. url-tvg addresses come first, also across lines, and an
-- address listed twice is used once. A tvg-shift from any header line
-- applies; a line without one does not reset an earlier shift.
function M.parse_epg_url(m3u_data, msgs, notify)
   local result = {
      urls = {},
      has_url = false,
      time_shift = 0,
   }
   if not m3u_data then
      return result
   end

   local function header_attributes(line)
      local attributes = {}
      local rest = line:sub(8)
      while rest do
         local from, to, name, value = rest:find('%s+([%w%-]+)="([^"]*)"')
         if not from then
            break
         end
         attributes[#attributes + 1] = {name = name, value = value}
         rest = rest:sub(to + 1)
      end
      return attributes
   end

   local seen = {}
   local function collect(value)
      for url in value:gmatch('[^,%s]+') do
         if not seen[url] then
            seen[url] = true
            notify(msgs.found_epg_source .. ' ' .. util.redact_url(url))
            result.urls[#result.urls + 1] = url
            result.has_url = true
         end
      end
   end

   for _, wanted in ipairs({'url-tvg', 'x-tvg-url'}) do
      for line in m3u_data:gmatch('[^\n]+') do
         if line:sub(1, 7) == '#EXTM3U' then
            for _, attr in ipairs(header_attributes(line)) do
               if attr.name == wanted then
                  collect(attr.value)
               end
            end
         end
      end
   end

   for line in m3u_data:gmatch('[^\n]+') do
      if line:sub(1, 7) == '#EXTM3U' then
         for _, attr in ipairs(header_attributes(line)) do
            local shift = attr.name == 'tvg-shift' and tonumber(attr.value) or nil
            if shift then
               result.time_shift = shift
            end
         end
      end
   end
   return result
end

return M
