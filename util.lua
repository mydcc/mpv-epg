-------------------------------------------------------------------------------
-- Pure time and string helpers (no mpv dependencies)
-------------------------------------------------------------------------------
local M = {}

function M.normalize(s)
    return (s or "")
        :gsub("\r", "")
        :gsub("\n", "")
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

-- Extract timezone value
function M.get_time_zone(timestring)
   local sign, hour = timestring:match('%d+%s-([+%-])(%d%d)%d%d')
   if not sign then
      return 0
   end
   if not hour then
      return 0
   end
   if sign == '+' then
      return tonumber(hour)
   end
   if sign == '-' then
      return -tonumber(hour)
   end
end

-- Get difference beetwen current time zone and program time zone
function M.time_zone_shift(programm_time_zone)
   local local_time_zone = os.difftime(os.time(), os.time(os.date("!*t")))
   local_time_zone = math.floor(local_time_zone / 60 / 60)
   if programm_time_zone > local_time_zone then
      return -(programm_time_zone - local_time_zone)
   end
   if programm_time_zone < local_time_zone then
      return local_time_zone - programm_time_zone
   end
   return 0
end

-- Convert tv program time to local user time
function M.translate_time(prog_time, prog_zone)
     return M.unixTimestamp(prog_time) + (M.time_zone_shift(prog_zone) * 60 * 60)
end

return M
