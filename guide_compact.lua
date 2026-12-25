-------------------------------------------------------------------------------
-- Compact now-playing overlay (text only)
-------------------------------------------------------------------------------
local layout = require 'layout'
local ass = require 'ass'

local M = {}

local round = ass.round
local text_event = ass.text_event
local text_width = ass.text_width
local fit_size = ass.fit_size
local sanitize = ass.sanitize
local wrap_text = ass.wrap_text

local compact_positions = {
    top_left     = {anchor = 7, right = false, bottom = false},
    top_right    = {anchor = 9, right = true,  bottom = false},
    bottom_left  = {anchor = 1, right = false, bottom = true},
    bottom_right = {anchor = 3, right = true,  bottom = true},
}

-- Compact overlay: text only, no background panel or accent bar. The title is
-- always written out in full on one line: channel and time range sit beside
-- it, move underneath when the row is too narrow, and only a title wider than
-- the whole row is scaled down. opts.measure(text, size, bold, border) returns
-- the rendered width in pixels; without it the width is estimated.
function M.render_compact(schedule, config, viewport, now_str, opts)
    local cur = schedule and schedule.current
    if not cur then
        return ''
    end
    opts = opts or {}
    local channel = sanitize(opts.channel or '')
    if channel == '' then
        channel = sanitize(cur.source or cur.channel or '')
    end
    local w = (viewport and viewport.w) or 1920
    local h = (viewport and viewport.h) or 1080
    if w <= 0 then w = 1920 end
    if h <= 0 then h = 1080 end
    local m = layout.metrics(config, w, h)
    local fonts = m.fonts
    local border = config.border_color or '000000'
    local title_color = config.title_color or 'FFFFFF'
    local info_color = config.description_color or 'D8D8D8'

    -- Compact overlay anchors in the screen corner (original compact style).
    local cm = m.compact_margin
    local pos = compact_positions[config.compact_position] or compact_positions.top_left
    local clock_reserve = 0
    if not pos.bottom and config.clock ~= false then
        clock_reserve = m.clock_w + m.gap
    end
    local right_edge = pos.bottom and (w - cm) or (m.right_x - clock_reserve)
    if right_edge < cm then right_edge = cm end

    -- Video entries carry a ready-made info_text (12:34 / 45:12 or LIVE);
    -- EPG entries use their start–stop range.
    local info_text = cur.info_text
        or ((cur.start_time or '') .. '–' .. (cur.stop_time or ''))
    if channel ~= '' and info_text ~= '' then
        info_text = channel .. ' · ' .. info_text
    elseif channel ~= '' then
        info_text = channel
    end
    local inner_w = math.max(1, right_edge - cm)
    local border_px = m.compact_border_w
    local function width(text, size, bold)
        return text_width(opts, text, size, bold, border_px,
            bold and m.compact_title_char_ratio or m.meta_char_ratio)
    end

    local info_ratio = fonts.compact_info * m.meta_char_ratio
    local info_max = math.max(1, math.floor(inner_w / info_ratio))
    local info_line = wrap_text(info_text, info_max, 1)[1] or ''
    local info_w = info_line ~= ''
        and math.min(width(info_line, fonts.compact_info, false), inner_w) or 0

    local title = sanitize(cur.title)
    local title_size = fonts.compact_title
    local title_w = width(title, title_size, true)
    local stacked = info_line ~= '' and title_w > inner_w - info_w - m.gap
    title_size = fit_size(function(t, size) return width(t, size, true) end,
        title, title_size, inner_w)

    local chapter_line = nil
    if cur.chapter_title and config.video_chapters ~= false then
        local chapter_max = math.max(1, math.floor((inner_w - info_w - m.gap)
            / (fonts.compact_title * m.compact_title_char_ratio)))
        chapter_line = wrap_text(cur.chapter_title, chapter_max, 1)[1]
    end

    local line_title = m.compact_title_line
    local line_info = m.compact_info_line
    local block_h = math.max(line_title, line_info)
    local chapter_dy = line_title + m.gap
    if stacked then
        chapter_dy = line_title + line_info
        block_h = line_title + line_info
    end
    if chapter_line then
        block_h = math.max(block_h, chapter_dy + line_info)
    end
    local py = pos.bottom and (h - cm - block_h) or cm
    if py < 0 then py = 0 end

    -- Mirror columns for right-side presets; both stay inside the corner.
    local title_x = pos.right and right_edge or cm
    local title_anchor = pos.right and 9 or 7
    local info_x, info_anchor, info_y
    if stacked then
        info_x, info_anchor, info_y = title_x, title_anchor, py + line_title
    else
        info_x = pos.right and cm or right_edge
        info_anchor = pos.right and 7 or 9
        info_y = math.max(py, py + round((line_title - line_info) / 2))
    end

    local events = {}
    local function add(ev)
        if ev and ev ~= '' then
            events[#events + 1] = ev
        end
    end

    if title ~= '' then
        add(text_event(title_x, py, title_size, title_color, border, title,
            {anchor = title_anchor, bold = true, border_size = border_px,
             no_wrap = true}))
    end
    add(text_event(info_x, info_y, fonts.compact_info, info_color, border, info_line,
        {anchor = info_anchor, bold = false, border_size = border_px}))
    if chapter_line then
        add(text_event(title_x, py + chapter_dy,
            fonts.compact_info, info_color, border, chapter_line,
            {anchor = title_anchor, bold = false, border_size = border_px}))
    end
    return table.concat(events, '\n')
end

return M
