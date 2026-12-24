-------------------------------------------------------------------------------
-- EPG programme lookup and overlay text formatting for all display modes
-------------------------------------------------------------------------------
local util = require 'util'

local M = {}

local MODE_LIGHT   = 3
local MODE_COMPACT = 4

local compact_positions = {
   top_left     = {anchor = 7, right = false, bottom = false},
   top_right    = {anchor = 9, right = true,  bottom = false},
   bottom_left  = {anchor = 1, right = false, bottom = true},
   bottom_right = {anchor = 3, right = true,  bottom = true},
}

local function compact_now_title(config, viewport, progress, start, stop, title)
   local pos = compact_positions[config.compact_position] or compact_positions.top_left
   local w = (viewport and viewport.w) or 0
   local h = (viewport and viewport.h) or 0
   local margin = tonumber(config.compact_margin) or 24
   local x = margin
   local y = margin
   if pos.right and w > 0 then
      x = math.max(margin, w - margin)
   end
   if pos.bottom and h > 0 then
      y = math.max(margin, h - margin)
   end
   local fmts =
   '{\\an%d\\pos(%d,%d)\\bord2\\shad0\\3c&H%s&\\fs%s\\1c&H%s&}%s\\N' ..
   '{\\fs%s\\1c&H%s&}(%s%%) (%s – %s)'
   return fmts:format(pos.anchor, x, y,
                      config.border_color,
                      config.compact_title_size,
                      config.compact_title_color,
                      title,
                      config.compact_info_size,
                      config.compact_info_color,
                      progress, start, stop)
end

-- Try find channel in EPG data table, make formatted strings for mpv overlay.
-- ctx = { config, msgs, tvg_shift, viewport = {w, h} }
-- Returns program list and the current programme start/stop bounds.
function M.get_tv_programm(el, channel, mode, ctx)
  local config = ctx.config
  if not el or not el[channel] then
     return
  end
  local mode_light   = (mode == MODE_LIGHT)
  local mode_compact = (mode == MODE_COMPACT)
  local program = {}
  local program_next_day = {}
  local now = { title = '' }
  local today_long  = os.date('%Y%m%d%H%M')
  local today_short = string.sub(today_long, 1, 8)
  local yesterday   = os.date('%Y%m%d', os.time() - 24 * 60 * 60)
  local tomorrow    = os.date('%Y%m%d', os.time() + 24 * 60 * 60)
  local local_zone  = os.difftime(os.time(), os.time(os.date("!*t"))) / 60 / 60
  local tvg_shift   = ctx.tvg_shift or 0
  local curr_start  = nil
  local curr_stop   = nil

  for _, n in ipairs(el[channel]) do
      if config.ignore_tvg_shift then
         tvg_shift = 0
      end
      if config.ignore_time_zone then
         n.zone = local_zone
      end
      local tv_zone = (n.zone + tvg_shift) + config.force_time_shift
      ---------------------------------------------------------------
      local progdate  = os.date("%Y%m%d", util.translate_time(n.start, tv_zone))
      if progdate == today_short or
         progdate == yesterday   or
         progdate == tomorrow then
         local progstart = os.date("%Y%m%d%H%M", util.translate_time(n.start, tv_zone))
         local progstop  = os.date("%Y%m%d%H%M", util.translate_time(n.stop, tv_zone))
         local start = util.formatTime(progstart)
         local stop  = util.formatTime(progstop)
        if progstart <= today_long and progstop >= today_long then
           curr_start = progstart
           curr_stop  = progstop
           local progress = util.calculatePercentage(progstart, progstop, today_long)
           if mode_compact then
              now.title = compact_now_title(config, ctx.viewport, progress,
                                            start, stop, n.title)
           else
              ---
              if config.top_title_playinfo_style == 1 then
                 local fmts =
                 '{\\b1\\bord2\\3c&H%s&\\fs%s\\1c&H%s}%s {\\fs%s}(%s%%) (%s - %s)\\N'
                 -- set current channel programme
                 now.title = fmts:format(config.border_color,
                                         config.title_size,
                                         config.title_color, n.title,
                                         config.progress_size, progress, start, stop)
              end
              ---
              if config.top_title_playinfo_style == 2 then
                 local fmts =
                 '{\\3c&H%s&\\fs%s\\1c&H%s}(%s%%) (%s - %s)  {\\b1\\bord2\\3c&H%s&\\fs%s\\1c&H%s}%s \\N'
                 -- set current channel programme
                 now.title = fmts:format(config.border_color,
                                         config.progress_size,
                                         config.title_color,
                                         progress, start, stop,
                                         config.border_color,
                                         config.title_size,
                                         config.title_color, n.title)
              end
              ---
              if config.top_title_playinfo_style == 3 then
                  local fmts =
                  '{\\3c&H%s&\\fs%s\\1c&H%s}(%s%%) (%s - %s) \\N {\\b1\\bord2\\3c&H%s&\\fs%s\\1c&H%s}%s \\N'
                  -- set current channel programme
                  now.title = fmts:format(config.border_color,
                                          config.progress_size,
                                          config.title_color,
                                          progress, start, stop,
                                          config.border_color,
                                          config.title_size,
                                          config.title_color, n.title)
              end
              -- inject programme description between title and upcoming programmes
              if not mode_light then
                  local fmts_description =
                  '%s{\\a5\\q0\\bord2\\fs%s\\b1\\1c&%s&\\3c&%s&} %s\\N\\N'
                  now.title = fmts_description:format(now.title,
                                                      config.description_size,
                                                      config.description_color,
                                                      config.border_color, n.desc)
              end
           end

        elseif progstart > today_long then
           if not mode_compact then
              if not mode_light then
                   local fmts = '{\\b1\\be\\3c&H%s&\\fs%s\\1c&H%s&}(%s – %s){\\b0\\fs%s} %s'..
                                ' \n {\\1c&%s&\\b0\\bord0\\fs%s\\q3} %s\\N'
                   -- set upcoming channel programmes
                   local prog = fmts:format(config.border_color,
                                               config.upcoming_time_size,
                                               config.upcoming_color, start, stop,
                                               config.upcoming_title_size,
                                               n.title,
                                               config.upcoming_description_color,
                                               config.upcoming_description_size,
                                               n.desc:gsub('\n', ''))

                   if progdate == tomorrow then
                       local fmts_tomorrow = '{\\b1\\be\\3c&H%s&\\fs%s\\1c&H%s&}%s %s'
                       program_next_day[#program_next_day + 1] =
                       fmts_tomorrow:format(config.border_color,
                                           config.tomorrow_prefix_size,
                                           config.tomorrow_prefix_color,
                                           ctx.msgs.tomorrow, prog)
                   else
                       program[#program + 1] = prog
                   end
              else -- light mode
                   local fmts_light = '{\\b1\\be\\3c&H%s&\\fs%s\\1c&H%s&}(%s – %s){\\b0\\fs%s} %s\\N'
                   local prog = fmts_light:format(config.border_color,
                                                  config.upcoming_time_size,
                                                  config.upcoming_color, start, stop,
                                                  config.upcoming_title_size,
                                                  n.title)
                   if progdate == tomorrow then
                      local fmts_tomorrow = '{\\b1\\be\\3c&H%s&\\fs%s\\1c&H%s&}%s %s'
                      program_next_day[#program_next_day + 1] =
                      fmts_tomorrow:format(config.border_color,
                                           config.tomorrow_prefix_size,
                                           config.tomorrow_prefix_color,
                                           ctx.msgs.tomorrow, prog)
                   else
                      program[#program + 1] = prog
                   end
              end
           end
        end
     end
  end
  table.insert(program, 1, "") -- this empty element for correct scroll down
  table.insert(program, 2, now.title) -- first empty element, next curr program
  for _, prog in ipairs(program_next_day) do
    table.insert(program, prog)
  end
  return program, curr_start, curr_stop
end

-- This is small hack, for add options hide brakets and options hide percents,
-- dont touch common application logic, just filter result output formated text
function M.program_concat(tab, config)
    local text = table.concat(tab)
    if config.progress_percentages == false then
       text = text:gsub('%(.-%%%)', ' ')
    end
    ---
    if config.brakets == false then
       text = text:gsub('[%(%)]+', ' ')
    end
    return text
end

return M
