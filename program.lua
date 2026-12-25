-------------------------------------------------------------------------------
-- Structured schedule extraction from EPG channel programme lists.
-------------------------------------------------------------------------------
local util = require 'util'

local M = {}

-- ctx = { config, tvg_shift }
-- Returns { current = {...}, upcoming = {...}, today_key = 'YYYYMMDD' }
-- or nil when the channel has no current programme.
function M.get_schedule(el, channel, ctx)
    if not el or not el[channel] then
        return nil
    end
    local config = ctx.config
    local today_long = os.date('%Y%m%d%H%M')
    local today_key = today_long:sub(1, 8)
    local yesterday = os.date('%Y%m%d', os.time() - 24 * 60 * 60)
    local tomorrow_key = os.date('%Y%m%d', os.time() + 24 * 60 * 60)
    local local_zone = os.difftime(os.time(), os.time(os.date('!*t'))) / 60 / 60
    local tvg_shift = ctx.tvg_shift or 0
    local schedule = {
        current = nil,
        upcoming = {},
        today_key = today_key,
        tomorrow_key = tomorrow_key,
    }

    for _, n in ipairs(el[channel]) do
        if config.ignore_tvg_shift then
            tvg_shift = 0
        end
        if config.ignore_time_zone then
            n.zone = local_zone
        end
        local tv_zone = (n.zone + tvg_shift) + config.force_time_shift
        local prog_ts = util.translate_time(n.start, tv_zone)
        local progdate = os.date('%Y%m%d', prog_ts)
        if progdate == today_key or progdate == yesterday or progdate == tomorrow_key then
            local start_ts = util.translate_time(n.start, tv_zone)
            local stop_ts = util.translate_time(n.stop, tv_zone)
            local progstart = os.date('%Y%m%d%H%M', start_ts)
            local progstop = os.date('%Y%m%d%H%M', stop_ts)
            if progstart <= today_long and progstop >= today_long then
                schedule.current = {
                    title = n.title or '',
                    desc = n.desc or '',
                    start_time = util.formatTime(progstart),
                    stop_time = util.formatTime(progstop),
                    start_bound = progstart,
                    stop_bound = progstop,
                    day_key = progdate,
                }
            elseif progstart > today_long then
                schedule.upcoming[#schedule.upcoming + 1] = {
                    title = n.title or '',
                    desc = n.desc or '',
                    start_time = util.formatTime(progstart),
                    stop_time = util.formatTime(progstop),
                    start_bound = progstart,
                    stop_bound = progstop,
                    day_key = progdate,
                }
            end
        end
    end

    if not schedule.current then
        return nil
    end
    return schedule
end

return M
