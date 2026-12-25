-------------------------------------------------------------------------------
-- Key binding panel
-------------------------------------------------------------------------------
local layout = require 'layout'
local ass = require 'ass'

local M = {}

local rect_event = ass.rect_event
local text_event = ass.text_event
local key_label = ass.key_label

-- Key help panel listing the active bindings; disabled keys are skipped.
-- opts = { viewport={w,h}, msgs=... }
function M.render_help(config, opts)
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
    local text_color = config.upcoming_color or 'FFFFFF'

    local function keys(...)
        local labels = {}
        for i = 1, select('#', ...) do
            local k = config[(select(i, ...))]
            if k and k ~= '' then
                labels[#labels + 1] = key_label(k, msgs)
            end
        end
        return table.concat(labels, '/')
    end
    local rows = {}
    local function row(label, description)
        if label ~= '' then
            rows[#rows + 1] = {label, description or ''}
        end
    end
    row(keys('key_guide_toggle'), msgs.help_guide)
    row(keys('key_show_now'), msgs.help_now)
    row(keys('key_update_epg'), msgs.help_update)
    row(keys('key_preload_epg'), msgs.help_preload)
    row(keys('key_help'), msgs.help_help)
    row(keys('key_close_program'), msgs.help_close)
    rows[#rows + 1] = {msgs.help_in_guide or '', heading = true}
    row(keys('key_page_prev', 'key_page_next'), msgs.help_page)
    if keys('key_wheel_prev', 'key_wheel_next') ~= '' then
        row(msgs.hint_wheel or 'Wheel', msgs.help_page)
    end
    row(keys('key_jump_prev', 'key_jump_next'), msgs.help_jump)
    row(keys('key_channel_prev', 'key_channel_next'), msgs.help_channel)
    row(keys('key_channel_play'), msgs.help_play)
    row(keys('key_guide_home'), msgs.help_home)

    local top = m.hero_y
    local row_h = m.day_line + m.row_gap
    local panel_h = m.pad_y + m.title_line + m.gap + #rows * row_h + m.pad_y
    local events = {}
    local function add(ev)
        if ev and ev ~= '' then
            events[#events + 1] = ev
        end
    end
    add(rect_event(m.margin, top, m.hero_right, top + panel_h,
        config.background_color or '000000', '30'))
    add(rect_event(m.margin, top, m.margin + m.accent_w, top + panel_h,
        title_color, '00'))
    add(text_event(m.text_x, top + m.pad_y, fonts.title, title_color, border,
        msgs.help_title or 'Key bindings',
        {bold = true, border_size = m.border_w}))
    local y = top + m.pad_y + m.title_line + m.gap
    for _, r in ipairs(rows) do
        if r.heading then
            add(text_event(m.text_x, y, fonts.day, title_color, border, r[1],
                {bold = true, border_size = m.border_w}))
        else
            add(text_event(m.text_x, y, fonts.body, title_color, border, r[1],
                {bold = true, border_size = m.border_w}))
            add(text_event(m.content_x, y, fonts.body, text_color, border, r[2],
                {bold = false, border_size = m.border_w}))
        end
        y = y + row_h
    end
    return table.concat(events, '\n')
end

return M
