-------------------------------------------------------------------------------
-- Shared text and ASS drawing helpers of the overlay views
-------------------------------------------------------------------------------
local M = {}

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
        '{\\an%d\\pos(%d,%d)%s\\bord%d\\shad0\\b%d\\fs%d\\1c&H%s&\\3c&H%s&}%s',
        opts.anchor or 7, x, y, opts.no_wrap and '\\q2' or '',
        opts.border_size or 1, opts.bold and 1 or 0, size, color, border, body)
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

-- Width of one line in pixels: measured by libass through opts.measure, else
-- estimated from the character count.
local function text_width(opts, text, size, bold, border, ratio)
    local measured = opts.measure and opts.measure(text, size, bold, border)
    return measured or utf8_len(text) * size * ratio
end

-- Largest font size up to size at which width(text, size) fits max_w.
local function fit_size(width, text, size, max_w)
    local w = width(text, size)
    for _ = 1, 4 do
        if w <= max_w or size <= 1 then
            break
        end
        size = math.max(1, math.floor(size * max_w / w))
        w = width(text, size)
    end
    return size
end

local function key_label(k, msgs)
    local labels = {UP = '↑', DOWN = '↓', LEFT = '←', RIGHT = '→',
        PGUP = msgs.key_page_up or 'PgUp', PGDWN = msgs.key_page_down or 'PgDn'}
    return labels[k] or k
end

M.clamp = clamp
M.round = round
M.utf8_len = utf8_len
M.utf8_sub = utf8_sub
M.rect_event = rect_event
M.text_event = text_event
M.meta_event = meta_event
M.text_width = text_width
M.fit_size = fit_size
M.key_label = key_label

return M
