-------------------------------------------------------------------------------
-- Pure time and string helpers (no mpv dependencies)
-------------------------------------------------------------------------------
local M = {}

function M.normalize(s)
    return tostring(s or ""):gsub("[%c]", "")
        :gsub("%s+$", "")
        :gsub("^%s+", "")
end

-- Convert YYYYMMDDHHmm string to unix timestamp
function M.unixTimestamp(s)
   local fmt = '(%d%d%d%d)(%d%d)(%d%d)(%d%d)(%d%d)'
   local year, month, day, hour, min = s:match(fmt)
   return os.time({
      day = tonumber(day),
      month = tonumber(month),
      year = tonumber(year),
      hour = tonumber(hour),
      min = tonumber(min),
   })
end

-- Calculate tv show progress in percents
function M.calculatePercentage(start, stop, now)
   start = tonumber(M.unixTimestamp(start))
   stop = tonumber(M.unixTimestamp(stop))
   now = tonumber(M.unixTimestamp(now))
   return string.format('%0.2f', (now - start) / (stop - start) * 100)
end

-- Extract hours and minutes from xmltv timestamp and format to HH:MM
function M.formatTime(time)
    return string.sub(time, 9, 12):gsub(('.'):rep(2), '%1:'):sub(1, -2)
end

-- UTC offset of an XMLTV timestamp in hours, e.g. 5.5 for '+0530'.
function M.get_time_zone(timestring)
   local sign, hour, min = timestring:match('%d+%s-([+%-])(%d%d)(%d%d)')
   if not sign then
      return 0
   end
   local offset = tonumber(hour) + tonumber(min) / 60
   return sign == '-' and -offset or offset
end

-- Unix timestamp of a 'YYYYMMDDHHmm' string that is given in UTC.
-- Calendar arithmetic only: os.time() would apply the local summer time.
function M.utc_timestamp(s)
   local year, month, day, hour, min =
      s:match('(%d%d%d%d)(%d%d)(%d%d)(%d%d)(%d%d)')
   year, month, day = tonumber(year), tonumber(month), tonumber(day)
   if month <= 2 then
      year = year - 1
   end
   local era = math.floor(year / 400)
   local yoe = year - era * 400
   local doy = math.floor((153 * ((month + 9) % 12) + 2) / 5) + day - 1
   local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
   local days = era * 146097 + doe - 719468
   return days * 86400 + tonumber(hour) * 3600 + tonumber(min) * 60
end

-- Unix timestamp of a programme time. zone is its UTC offset in hours, nil
-- means local time. shift moves the programme earlier by that many hours.
function M.translate_time(prog_time, zone, shift)
   local ts
   if zone then
      ts = M.utc_timestamp(prog_time) - zone * 3600
   else
      ts = M.unixTimestamp(prog_time)
   end
   return ts - (shift or 0) * 3600
end

-- Scheme and host only, for logs and messages: IPTV addresses carry the
-- credentials in user info, path or query. Local paths stay unchanged.
function M.redact_url(url)
   local text = tostring(url or ''):gsub('^[%c%s]+', '')
   local function host(authority)
      local cleaned = authority:gsub('^.*@', '')
      local truncated = cleaned:find('\\', 1, true) ~= nil
      cleaned = cleaned:gsub('\\.*$', '')
      if cleaned:sub(1, 1) ~= '[' then
         local port = cleaned:match(':([^:]*)$')
         if port and not port:match('^%d*$') then
            cleaned = ''
         end
      end
      return cleaned, truncated
   end
   if text:sub(1, 2) == '//' or text:sub(1, 2) == '\\\\' then
      local authority, rest = text:sub(3):match('^([^/?#]*)(.*)$')
      local cleaned, truncated = host(authority)
      return '//' .. cleaned .. ((rest ~= '' or truncated) and '/…' or '')
   end
   local scheme, sep, authority, rest =
      text:match('^(%a[%w+.-]*):([/\\]*)([^/?#]*)(.*)$')
   if scheme and #scheme > 1 and sep ~= '' then
      local cleaned, truncated = host(authority)
      return scheme .. '://' .. cleaned .. ((rest ~= '' or truncated) and '/…' or '')
   end
   local segment = text:match('^([^/?#]*)')
   if segment and segment:find('@', 1, true) then
      local tail = text:sub(#segment + 1)
      local cleaned = host(segment)
      return cleaned .. (tail ~= '' and '/…' or '')
   end
   if segment and segment:find('.', 1, true) and not segment:find('\\', 1, true)
      and not segment:find(':', 1, true) then
      local tail = text:sub(#segment + 1)
      return segment .. (tail ~= '' and '/…' or '')
   end
   return text
end

return M
