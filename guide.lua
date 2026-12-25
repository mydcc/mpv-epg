-------------------------------------------------------------------------------
-- Full programme guide: "JETZT" hero header and paged programme rows.
-- Also the entry point for the other overlay views.
-------------------------------------------------------------------------------
local layout = require 'layout'
local util = require 'util'
local ass = require 'ass'

local M = {}

local clamp = ass.clamp
local round = ass.round
local utf8_len = ass.utf8_len
local utf8_sub = ass.utf8_sub
local rect_event = ass.rect_event
local text_event = ass.text_event
local meta_event = ass.meta_event
local text_width = ass.text_width
local fit_size = ass.fit_size
local key_label = ass.key_label

M.sanitize = ass.sanitize
M.wrap_text = ass.wrap_text
M.render_compact = require('guide_compact').render_compact
M.render_video_detail = require('guide_video').render_video_detail
M.render_help = require('guide_help').render_help

local function remaining_text(cur, now_str, msgs)
    local stop_ts = util.unixTimestamp(cur.stop_bound)
    local now_ts = util.unixTimestamp(now_str or os.date('%Y%m%d%H%M'))
    local rem = math.max(0, stop_ts - now_ts)
    local minutes = math.floor(rem / 60 + 0.5)
    local hours = math.floor(minutes / 60)
    local mins = minutes % 60
    local text = string.format('%d:%02d', hours, mins)
    local prefix = msgs.remaining_prefix
    local suffix = msgs.remaining_suffix
    if prefix and prefix ~= '' then
        return prefix .. ' ' .. text
    end
    if suffix and suffix ~= '' then
        return text .. ' ' .. suffix
    end
    return text
end

local function date_suffix(day_key)
    if type(day_key) ~= 'string' or #day_key ~= 8 then
        return ''
    end
    return day_key:sub(7, 8) .. '.' .. day_key:sub(5, 6) .. '.'
end

local function day_label(day_key, schedule, msgs)
    if day_key == schedule.today_key then
        return msgs.day_today or 'Today'
    end
    if day_key == schedule.tomorrow_key then
        return msgs.tomorrow or 'Tomorrow'
    end
    return date_suffix(day_key)
end

local function day_heading(day_key, schedule, msgs)
    local label = day_label(day_key, schedule, msgs)
    local date = date_suffix(day_key)
    if date == '' or label == date then
        return label
    end
    return label .. ' · ' .. date
end

local function entry_height(metrics, desc_lines, title_line_height, desc_line_height)
    local h = metrics.pad_y + title_line_height + metrics.pad_y
    if desc_lines and #desc_lines > 0 then
        h = h + metrics.desc_gap + #desc_lines * desc_line_height
    end
    return h
end

local function build_items(schedule, metrics, msgs, show_desc)
    local items = {}
    local entry_no = 0
    local last_day = schedule.current.day_key or schedule.today_key
    for _, e in ipairs(schedule.upcoming or {}) do
        if e.day_key ~= last_day then
            items[#items + 1] = {
                kind = 'day',
                label = day_heading(e.day_key, schedule, msgs),
                height = metrics.day_line + metrics.day_gap,
            }
            last_day = e.day_key
        end
        entry_no = entry_no + 1
        local title_line = M.sanitize(e.title)
        local desc_lines = {}
        if show_desc then
            desc_lines = M.wrap_text(e.desc, metrics.max_up_desc_chars, 2)
        end
        items[#items + 1] = {
            kind = 'entry',
            entry = e,
            band = (entry_no % 2 == 0),
            title_line = title_line,
            desc_lines = desc_lines,
            height = entry_height(metrics, desc_lines, metrics.up_title_line,
                                  metrics.desc_line),
        }
    end
    return items
end

local function paginate(items, metrics)
    local pages = {}
    local page = {}
    local function cost(item)
        if item.kind == 'entry' then
            return item.height + metrics.row_gap
        end
        return item.height
    end
    local y = metrics.base_y
    for _, item in ipairs(items) do
        local c = cost(item)
        if #page > 0 and y + c > metrics.bottom_limit then
            local carry = nil
            if page[#page] and page[#page].kind == 'day' then
                carry = table.remove(page)
            end
            if #page > 0 then
                pages[#pages + 1] = page
                page = {}
            end
            y = metrics.base_y
            if carry then
                page[#page + 1] = carry
                y = y + cost(carry)
            end
        end
        page[#page + 1] = item
        y = y + c
    end
    if #page > 0 or #pages == 0 then
        pages[#pages + 1] = page
    end
    return pages
end

-- opts = { viewport={w,h}, page=1, channel='', now_str=..., msgs=...,
--          show_descriptions=true, can_browse=false, browsing=false }
-- Returns ass_text (newline-separated ASS events), page_count.
function M.render(schedule, config, opts)
    if not schedule or not schedule.current then
        return '', 1
    end
    opts = opts or {}
    local viewport = opts.viewport or {}
    local w = viewport.w or 1920
    local h = viewport.h or 1080
    if w <= 0 then w = 1920 end
    if h <= 0 then h = 1080 end
    local msgs = opts.msgs or {}
    local channel = M.sanitize(opts.channel or '')
    local show_desc = opts.show_descriptions ~= false
    local now_str = opts.now_str or os.date('%Y%m%d%H%M')
    local metrics = layout.metrics(config, w, h)
    local fonts = metrics.fonts
    local cur = schedule.current
    local border = config.border_color or '000000'
    local title_color = config.title_color or 'FFFFFF'
    local upcoming_color = config.upcoming_color or 'FFFFFF'

    local now_label = msgs.now_label or 'NOW'
    local function title_fit(text, size, max_w)
        return fit_size(function(t, s)
            return text_width(opts, t, s, true, metrics.border_w,
                metrics.title_char_ratio)
        end, text, size, max_w)
    end
    local cur_title = M.sanitize(cur.title)
    local cur_title_lines = cur_title ~= '' and {cur_title} or {}
    local cur_desc_lines = {}
    if show_desc then
        cur_desc_lines = M.wrap_text(cur.desc, metrics.max_hero_desc_chars, 2)
    end
    local hero_h = metrics.pad_y + metrics.meta_line + metrics.hero_gap
        + #cur_title_lines * metrics.title_line
    if #cur_desc_lines > 0 then
        hero_h = hero_h + metrics.desc_gap + #cur_desc_lines * metrics.desc_line
    end
    hero_h = hero_h + metrics.pad_y
    metrics.hero_h = hero_h
    metrics.base_y = metrics.hero_y + hero_h + metrics.gap

    local items = build_items(schedule, metrics, msgs, show_desc)
    local pages = paginate(items, metrics)
    local page_count = #pages
    local page = clamp(math.floor(tonumber(opts.page) or 1), 1, page_count)

    local events = {}
    local function add(ev)
        if ev and ev ~= '' then
            events[#events + 1] = ev
        end
    end

    -- Hero header: JETZT / channel / date left, time + remaining right
    local hy = metrics.hero_y
    add(rect_event(metrics.margin, hy, metrics.hero_right, hy + hero_h,
        config.background_color or '000000', '30'))
    add(rect_event(metrics.margin, hy, metrics.margin + metrics.accent_w, hy + hero_h,
        title_color, '00'))
    local meta_y = hy + metrics.pad_y
    local left_rest = {}
    if channel ~= '' then
        left_rest[#left_rest + 1] = channel
    end
    local hero_day_key = cur.day_key or schedule.today_key
    left_rest[#left_rest + 1] = day_heading(hero_day_key, schedule, msgs)
    -- A channel without EPG data has a placeholder entry without times.
    local right_meta = ''
    if not cur.placeholder then
        right_meta = cur.start_time .. '–' .. cur.stop_time
            .. '  ·  ' .. remaining_text(cur, now_str, msgs)
    end
    local meta_ratio = metrics.meta_font * (metrics.meta_char_ratio or 0.62)
    -- Truncate the left text to the hero width minus the right meta text.
    local right_measured = utf8_len(right_meta) * meta_ratio
    local available_left = metrics.hero_content_w - right_measured - metrics.pad_x
    local max_rest = math.max(6, math.floor(available_left / meta_ratio)
        - utf8_len(now_label) - 3)
    local rest_text = M.wrap_text(table.concat(left_rest, ' · '), max_rest, 1)[1] or ''
    local prefix = ' · '
    if rest_text == '' then
        prefix = ''
    end
    add(meta_event(metrics.hero_text_x, meta_y, metrics.meta_font, border,
        now_label, title_color, upcoming_color, prefix .. rest_text,
        {border_size = metrics.border_w}))
    if right_meta ~= '' then
        add(text_event(metrics.hero_right - metrics.pad_x, meta_y,
            metrics.meta_font, title_color, border, right_meta,
            {anchor = 9, bold = true, border_size = metrics.border_w}))
    end

    local title_y = meta_y + metrics.meta_line + metrics.hero_gap
    for i, line in ipairs(cur_title_lines) do
        add(text_event(metrics.hero_text_x, title_y + (i - 1) * metrics.title_line,
            title_fit(line, fonts.title, metrics.hero_content_w),
            title_color, border, line,
            {bold = true, border_size = metrics.border_w, no_wrap = true}))
    end
    if #cur_desc_lines > 0 then
        local desc_y = title_y + #cur_title_lines * metrics.title_line
            + metrics.desc_gap
        for i, line in ipairs(cur_desc_lines) do
            add(text_event(metrics.hero_text_x, desc_y + (i - 1) * metrics.desc_line,
                fonts.body, config.description_color or 'D8D8D8', border, line,
                {bold = false, border_size = metrics.border_w}))
        end
    end

    -- Upcoming rows for the selected page (height follows actual content)
    local y = metrics.base_y
    for _, item in ipairs(pages[page]) do
        if item.kind == 'day' then
            add(text_event(metrics.text_x, y, fonts.day,
                config.tomorrow_prefix_color or 'FFFFFF', border,
                item.label, {bold = true, border_size = metrics.border_w}))
            local rule_y = y + metrics.day_line - metrics.day_gap
            add(rect_event(metrics.margin, rule_y, w - metrics.margin,
                rule_y + metrics.rule_h,
                config.tomorrow_prefix_color or 'FFFFFF', 'A0'))
            y = y + item.height
        else
            local e = item.entry
            if item.band then
                add(rect_event(metrics.margin, y, w - metrics.margin, y + item.height,
                    config.background_color or '000000', 'A0'))
            end
            local row_time = e.start_time .. '–' .. e.stop_time
            local row_time_y = y + metrics.pad_y
                + round((metrics.up_title_line - metrics.up_time_line) / 2)
            add(text_event(metrics.time_x, row_time_y, fonts.body,
                upcoming_color, border,
                utf8_sub(row_time, metrics.max_time_chars),
                {bold = true, border_size = metrics.border_w}))
            add(text_event(metrics.content_x, y + metrics.pad_y,
                title_fit(item.title_line, fonts.up_title, metrics.content_w),
                upcoming_color, border, item.title_line,
                {bold = true, border_size = metrics.border_w, no_wrap = true}))
            if #item.desc_lines > 0 then
                local desc_y = y + metrics.pad_y + metrics.up_title_line
                    + metrics.desc_gap
                for i, line in ipairs(item.desc_lines) do
                    add(text_event(metrics.content_x,
                        desc_y + (i - 1) * metrics.desc_line,
                        fonts.body,
                        config.upcoming_description_color or 'BFBFBF', border,
                        line, {bold = false, border_size = metrics.border_w}))
                end
            end
            y = y + item.height + metrics.row_gap
        end
    end

    -- Footer: key hints left, page indicator right
    local k_prev = config.key_page_prev or 'UP'
    local k_next = config.key_page_next or 'DOWN'
    local k_now = config.key_show_now or 'c'
    local k_close = config.key_close_program or 'esc'
    local scroll_keys = key_label(k_prev, msgs) .. '/' .. key_label(k_next, msgs)
    if config.key_wheel_prev and config.key_wheel_prev ~= ''
       and config.key_wheel_next and config.key_wheel_next ~= '' then
        scroll_keys = scroll_keys .. ' ' .. (msgs.hint_or or 'or') .. ' '
            .. (msgs.hint_wheel or 'Wheel')
    end
    local hints = {scroll_keys .. ' ' .. (msgs.hint_scroll or 'scroll')}
    if opts.can_browse and config.key_channel_prev and config.key_channel_next then
        hints[#hints + 1] = key_label(config.key_channel_prev, msgs) .. '/'
            .. key_label(config.key_channel_next, msgs) .. ' '
            .. (msgs.hint_channel or 'channel')
    end
    if opts.browsing then
        if config.key_channel_play then
            hints[#hints + 1] = key_label(config.key_channel_play, msgs) .. ' '
                .. (msgs.hint_play or 'switch')
        end
        if config.key_guide_home then
            hints[#hints + 1] = key_label(config.key_guide_home, msgs) .. ' '
                .. (msgs.hint_home or 'back')
        end
    end
    hints[#hints + 1] = k_now .. ' ' .. (msgs.hint_now or 'now')
    hints[#hints + 1] = k_close .. ' ' .. (msgs.hint_close or 'close')
    local hint = table.concat(hints, '   ·   ')
    add(text_event(metrics.text_x, metrics.footer_y, fonts.footer,
        config.upcoming_description_color or 'BFBFBF', border, hint,
        {anchor = 1, bold = false, border_size = metrics.border_w}))
    add(text_event(metrics.right_x, metrics.footer_y, fonts.footer,
        upcoming_color, border,
        string.format('%d/%d', page, page_count),
        {anchor = 3, bold = true, border_size = metrics.border_w}))

    return table.concat(events, '\n'), page_count
end

return M
