-------------------------------------------------------------------------------
-- Detail view for a normal video or stream
-------------------------------------------------------------------------------
local layout = require 'layout'
local ass = require 'ass'

local M = {}

local utf8_sub = ass.utf8_sub
local rect_event = ass.rect_event
local text_event = ass.text_event
local meta_event = ass.meta_event
local sanitize = ass.sanitize
local wrap_text = ass.wrap_text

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
    local title_lines = wrap_text(video.title, m.max_hero_title_chars, 2)
    local desc_y = title_y + #title_lines * m.title_line + m.desc_gap

    local desc_max = math.floor(tonumber(config.video_description_lines) or 6)
    if desc_max < 0 then desc_max = 0 end
    if desc_max > 12 then desc_max = 12 end
    local desc_lines = {}
    if desc_max > 0 then
        desc_lines = wrap_text(video.description or video.desc or '',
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
    local source = sanitize(video.source or '')
    local prefix = source ~= '' and (' · ' .. source) or ''
    add(meta_event(m.hero_text_x, meta_y, m.meta_font, border,
        now_label, title_color, upcoming_color, prefix,
        {border_size = m.border_w}))
    add(text_event(m.hero_right - m.pad_x, meta_y, m.meta_font,
        title_color, border, sanitize(video.info_text or ''),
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
        local ch_title = wrap_text(ch.title or '',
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

return M
