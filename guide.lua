-------------------------------------------------------------------------------
-- ASS overlay rendering: "JETZT" hero header + paged programme rows and
-- compact text overlay. Text is wrapped/truncated and sanitized for ASS.
-------------------------------------------------------------------------------
local layout = require 'layout'
local util = require 'util'

local M = {}

local compact_positions = {
    top_left     = {anchor = 7, right = false, bottom = false},
    top_right    = {anchor = 9, right = true,  bottom = false},
    bottom_left  = {anchor = 1, right = false, bottom = true},
    bottom_right = {anchor = 3, right = true,  bottom = true},
}

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function round(v)
    return math.floor(v + 0.5)
end

local function utf8_len(s)
    local _, count = s:gsub('[^\128-\191]', '')
    return count
end

local function utf8_sub(s, n)
    if n <= 0 then
        return ''
    end
    local bytes = 0
    local chars = 0
    for i = 1, #s do
        local b = s:byte(i)
        if b < 128 or b >= 192 then
            chars = chars + 1
            if chars > n then
                break
            end
        end
        bytes = i
    end
    return s:sub(1, bytes)
end

function M.sanitize(text)
    local s = tostring(text or '')
    s = s:gsub('\\', '/'):gsub('{', '('):gsub('}', ')')
    s = s:gsub('%s+', ' '):gsub('^%s+', ''):gsub('%s+$', '')
    return s
end

-- Word-wrap text to at most max_lines lines of max_chars characters.
-- Adds an ellipsis when content is truncated.
function M.wrap_text(text, max_chars, max_lines)
    local s = M.sanitize(text)
    if s == '' or max_lines <= 0 then
        return {}
    end
    max_chars = math.max(1, math.floor(max_chars))
    local lines = {}
    local current = ''
    local cur_len = 0
    local truncated = false

    local function flush()
        if current ~= '' then
            lines[#lines + 1] = current
            current = ''
            cur_len = 0
        end
    end

    for word in s:gmatch('%S+') do
        local remaining = word
        while remaining ~= '' do
            local wlen = utf8_len(remaining)
            if cur_len == 0 and wlen > max_chars then
                local chunk = utf8_sub(remaining, max_chars)
                lines[#lines + 1] = chunk
                remaining = remaining:sub(#chunk + 1)
                if #lines >= max_lines then
                    truncated = true
                    break
                end
            else
                local add = (cur_len == 0) and wlen or (cur_len + 1 + wlen)
                if add <= max_chars then
                    if cur_len == 0 then
                        current = remaining
                    else
                        current = current .. ' ' .. remaining
                    end
                    cur_len = add
                    remaining = ''
                else
                    flush()
                    if #lines >= max_lines then
                        truncated = true
                        break
                    end
                end
            end
        end
        if truncated and #lines >= max_lines then
            break
        end
    end

    if not truncated then
        if current ~= '' then
            if #lines < max_lines then
                lines[#lines + 1] = current
            else
                truncated = true
            end
        end
    end

    if truncated and #lines > 0 then
        local last = lines[#lines]
        if utf8_len(last) >= max_chars then
            last = utf8_sub(last, max_chars - 1)
        end
        lines[#lines] = last .. '…'
    end
    return lines
end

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

local function rect_event(x1, y1, x2, y2, color, alpha)
    if x2 <= x1 or y2 <= y1 then
        return nil
    end
    return string.format(
        '{\\an7\\pos(0,0)\\p1\\bord0\\shad0\\1c&H%s&\\1a&H%s&}' ..
        'm %d %d l %d %d %d %d %d %d{\\p0}',
        color, alpha, x1, y1, x2, y1, x2, y2, x1, y2)
end

local function text_event(x, y, size, color, border, body, opts)
    opts = opts or {}
    return string.format(
        '{\\an%d\\pos(%d,%d)\\bord%d\\shad0\\b%d\\fs%d\\1c&H%s&\\3c&H%s&}%s',
        opts.anchor or 7, x, y, opts.border_size or 1,
        opts.bold and 1 or 0, size, color, border, body)
end

local function meta_event(x, y, size, border, label, label_color,
                          rest_color, rest_text, opts)
    opts = opts or {}
    local body = '{\\1c&H' .. label_color .. '&}' .. label
        .. '{\\1c&H' .. rest_color .. '&}' .. rest_text
    return string.format(
        '{\\an%d\\pos(%d,%d)\\bord%d\\shad0\\b1\\fs%d\\1c&H%s&\\3c&H%s&}%s',
        opts.anchor or 7, x, y, opts.border_size or 1, size,
        rest_color, border, body)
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
        local title_line = M.wrap_text(e.title, metrics.max_up_title_chars, 1)[1] or ''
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

-- Compact overlay: text-only single-row header, no background panel or
-- accent bar. Large accent title left; channel and time range right.
function M.render_compact(schedule, config, viewport, now_str, opts)
    local cur = schedule and schedule.current
    if not cur then
        return ''
    end
    opts = opts or {}
    local channel = M.sanitize(opts.channel or '')
    if channel == '' then
        channel = M.sanitize(cur.source or cur.channel or '')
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
    local info_ratio = fonts.compact_info * (m.meta_char_ratio or 0.62)
    local info_max = math.max(1, math.floor(inner_w / info_ratio))
    local info_line = M.wrap_text(info_text, info_max, 1)[1] or ''
    local info_w = round(utf8_len(info_line) * info_ratio)
    local title_avail = math.max(1, inner_w - math.min(info_w, inner_w) - m.gap)
    local compact_title_ratio = m.compact_title_char_ratio or 0.58
    local title_max = math.max(1,
        math.floor(title_avail / (fonts.compact_title * compact_title_ratio)))
    local title_lines = M.wrap_text(cur.title, title_max, 2)

    local chapter_line = nil
    if cur.chapter_title and config.video_chapters ~= false then
        chapter_line = M.wrap_text(cur.chapter_title, title_max, 1)[1]
    end

    local line_title = m.compact_title_line
    local line_info = m.compact_info_line
    local block_h = math.max(#title_lines * line_title, line_info)
    if chapter_line then
        block_h = math.max(block_h,
            #title_lines * line_title + m.gap + line_info)
    end
    local py = pos.bottom and (h - cm - block_h) or cm
    if py < 0 then py = 0 end
    local info_y = py + round((line_title - line_info) / 2)
    if info_y < py then info_y = py end

    -- Mirror columns for right-side presets; both stay inside the corner.
    local title_x = pos.right and right_edge or cm
    local title_anchor = pos.right and 9 or 7
    local info_x = pos.right and cm or right_edge
    local info_anchor = pos.right and 7 or 9

    local events = {}
    local function add(ev)
        if ev and ev ~= '' then
            events[#events + 1] = ev
        end
    end

    for i, line in ipairs(title_lines) do
        add(text_event(title_x, py + (i - 1) * line_title, fonts.compact_title,
            title_color, border, line,
            {anchor = title_anchor, bold = true, border_size = m.border_w}))
    end
    add(text_event(info_x, info_y, fonts.compact_info, info_color, border, info_line,
        {anchor = info_anchor, bold = false, border_size = m.border_w}))
    if chapter_line then
        add(text_event(title_x,
            py + #title_lines * line_title + m.gap,
            fonts.compact_info, info_color, border, chapter_line,
            {anchor = title_anchor, bold = false, border_size = m.border_w}))
    end
    return table.concat(events, '\n')
end

-- Detail view for a normal video/stream (video_info.build result):
-- NOW meta line, large title, truncated description and the chapter list
-- with the current chapter highlighted. Chapters are windowed around the
-- current one so the current chapter is always visible.
-- opts = { viewport={w,h}, msgs=... }
function M.render_video_detail(video, config, opts)
    if not video or not video.title or video.title == '' then
        return ''
    end
    opts = opts or {}
    local viewport = opts.viewport or {}
    local w = viewport.w or 1920
    local h = viewport.h or 1080
    if w <= 0 then w = 1920 end
    if h <= 0 then h = 1080 end
    local msgs = opts.msgs or {}
    local m = layout.metrics(config, w, h)
    local fonts = m.fonts
    local border = config.border_color or '000000'
    local title_color = config.title_color or 'FFFFFF'
    local upcoming_color = config.upcoming_color or 'FFFFFF'

    local hy = m.hero_y
    local meta_y = hy + m.pad_y
    local title_y = meta_y + m.meta_line + m.hero_gap
    local title_lines = M.wrap_text(video.title, m.max_hero_title_chars, 2)
    local desc_y = title_y + #title_lines * m.title_line + m.desc_gap

    local desc_max = math.floor(tonumber(config.video_description_lines) or 6)
    if desc_max < 0 then desc_max = 0 end
    if desc_max > 12 then desc_max = 12 end
    local desc_lines = {}
    if desc_max > 0 then
        desc_lines = M.wrap_text(video.description or video.desc or '',
            m.max_hero_desc_chars, desc_max)
        if #desc_lines == 0 then
            desc_lines = { msgs.no_desctiption or msgs.no_description
                or 'No description' }
        end
    end
    local chapters_y = desc_y
    if #desc_lines > 0 then
        chapters_y = desc_y + #desc_lines * m.desc_line + m.gap
    end

    local chapters = {}
    if config.video_chapters ~= false and type(video.chapters) == 'table' then
        chapters = video.chapters
    end
    local row_h = m.pad_y + m.up_title_line + m.pad_y
    local max_rows = 0
    if #chapters > 0 then
        max_rows = math.floor((m.bottom_limit - chapters_y) / row_h)
        if max_rows < 0 then max_rows = 0 end
    end
    local show_ellipsis = #chapters > max_rows and max_rows >= 2
    local data_rows = show_ellipsis and (max_rows - 1) or max_rows
    local first = 1
    if #chapters > data_rows and data_rows > 0 then
        local cur = tonumber(video.chapter_index) or 1
        first = cur - math.floor(data_rows / 2)
        if first < 1 then first = 1 end
        local max_first = #chapters - data_rows + 1
        if first > max_first then first = max_first end
    end
    local row_count = 0
    if data_rows > 0 then
        row_count = math.min(#chapters, first + data_rows - 1) - first + 1
        if row_count < 0 then row_count = 0 end
    end

    local panel_h = m.pad_y + m.meta_line + m.hero_gap
        + #title_lines * m.title_line + m.pad_y
    if #desc_lines > 0 then
        panel_h = panel_h + m.desc_gap + #desc_lines * m.desc_line
    end
    if row_count > 0 then
        panel_h = panel_h + m.gap + row_count * row_h
        if show_ellipsis then
            panel_h = panel_h + m.up_title_line
        end
    end
    panel_h = panel_h + m.pad_y

    local events = {}
    local function add(ev)
        if ev and ev ~= '' then
            events[#events + 1] = ev
        end
    end

    add(rect_event(m.margin, hy, m.hero_right, hy + panel_h,
        config.background_color or '000000', '30'))
    add(rect_event(m.margin, hy, m.margin + m.accent_w, hy + panel_h,
        title_color, '00'))

    local now_label = msgs.now_label or 'NOW'
    local source = M.sanitize(video.source or '')
    local prefix = source ~= '' and (' · ' .. source) or ''
    add(meta_event(m.hero_text_x, meta_y, m.meta_font, border,
        now_label, title_color, upcoming_color, prefix,
        {border_size = m.border_w}))
    add(text_event(m.hero_right - m.pad_x, meta_y, m.meta_font,
        title_color, border, M.sanitize(video.info_text or ''),
        {anchor = 9, bold = true, border_size = m.border_w}))

    for i, line in ipairs(title_lines) do
        add(text_event(m.hero_text_x, title_y + (i - 1) * m.title_line,
            fonts.title, title_color, border, line,
            {bold = true, border_size = m.border_w}))
    end
    for i, line in ipairs(desc_lines) do
        add(text_event(m.hero_text_x, desc_y + (i - 1) * m.desc_line,
            fonts.body, config.description_color or 'D8D8D8', border, line,
            {bold = false, border_size = m.border_w}))
    end

    local y = chapters_y
    for i = first, first + row_count - 1 do
        local ch = chapters[i]
        local is_current = (i == tonumber(video.chapter_index))
        local color = is_current and title_color or upcoming_color
        if is_current then
            add(rect_event(m.margin, y, w - m.margin, y + row_h,
                config.background_color or '000000', 'A0'))
        end
        local time_str = ch.time_str or tostring(ch.time or ch.start_time or '')
        add(text_event(m.time_x, y + m.pad_y, fonts.body, color, border,
            utf8_sub(time_str, m.max_time_chars),
            {bold = true, border_size = m.border_w}))
        local ch_title = M.wrap_text(ch.title or '',
            m.max_up_title_chars, 1)[1] or ''
        add(text_event(m.content_x, y + m.pad_y, fonts.up_title, color,
            border, ch_title, {bold = true, border_size = m.border_w}))
        y = y + row_h
    end
    if show_ellipsis and row_count > 0 then
        add(text_event(m.time_x, y, fonts.body,
            config.upcoming_description_color or 'BFBFBF', border, '…',
            {bold = false, border_size = m.border_w}))
    end

    local k_now = config.key_show_now or 'c'
    local k_close = config.key_close_program or 'esc'
    local hint = string.format('%s %s   ·   %s %s',
        k_now, msgs.hint_now or 'now', k_close, msgs.hint_close or 'close')
    add(text_event(m.text_x, m.footer_y, fonts.footer,
        config.upcoming_description_color or 'BFBFBF', border, hint,
        {anchor = 1, bold = false, border_size = m.border_w}))

    return table.concat(events, '\n')
end

-- opts = { viewport={w,h}, page=1, channel='', now_str=..., msgs=...,
--          show_descriptions=true }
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
    local cur_title_lines = M.wrap_text(cur.title, metrics.max_hero_title_chars, 1)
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
    local remaining = remaining_text(cur, now_str, msgs)
    local right_meta = cur.start_time .. '–' .. cur.stop_time
        .. '  ·  ' .. remaining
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
    add(text_event(metrics.hero_right - metrics.pad_x, meta_y, metrics.meta_font,
        title_color, border, right_meta,
        {anchor = 9, bold = true, border_size = metrics.border_w}))

    local title_y = meta_y + metrics.meta_line + metrics.hero_gap
    for i, line in ipairs(cur_title_lines) do
        add(text_event(metrics.hero_text_x, title_y + (i - 1) * metrics.title_line,
            fonts.title, title_color, border, line,
            {bold = true, border_size = metrics.border_w}))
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
                fonts.up_title, upcoming_color,
                border, item.title_line,
                {bold = true, border_size = metrics.border_w}))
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
    local function key_label(k)
        local arrows = {UP = '↑', DOWN = '↓', LEFT = '←', RIGHT = '→'}
        return arrows[k] or k
    end
    local k_prev = config.key_page_prev or 'UP'
    local k_next = config.key_page_next or 'DOWN'
    local k_now = config.key_show_now or 'c'
    local k_close = config.key_close_program or 'esc'
    local scroll_keys = key_label(k_prev) .. '/' .. key_label(k_next)
    if config.key_wheel_prev and config.key_wheel_prev ~= ''
       and config.key_wheel_next and config.key_wheel_next ~= '' then
        scroll_keys = scroll_keys .. ' ' .. (msgs.hint_or or 'or') .. ' '
            .. (msgs.hint_wheel or 'Wheel')
    end
    local hint = string.format('%s %s   ·   %s %s   ·   %s %s',
        scroll_keys, msgs.hint_scroll or 'scroll',
        k_now, msgs.hint_now or 'now',
        k_close, msgs.hint_close or 'close')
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
