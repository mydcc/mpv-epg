-------------------------------------------------------------------------------
-- Normal video/stream info built from mpv properties. Pure module: callers
-- fetch media-title, metadata, duration, time-pos and chapter-list from mpv
-- and pass them in. The result feeds guide.render_compact (current table)
-- and guide.render_video_detail (flat table).
-------------------------------------------------------------------------------
local util = require 'util'

local M = {}

local function number(v)
    local n = tonumber(v)
    if n == nil or n ~= n or n == math.huge or n == -math.huge then
        return nil
    end
    return n
end

-- Seconds to H:MM:SS (hours omitted below one hour), nil when unusable.
function M.format_time(seconds)
    local s = number(seconds)
    if s == nil or s < 0 then
        return nil
    end
    s = math.floor(s)
    local h = math.floor(s / 3600)
    local m = math.floor((s % 3600) / 60)
    local sec = s % 60
    if h > 0 then
        return string.format('%d:%02d:%02d', h, m, sec)
    end
    return string.format('%d:%02d', m, sec)
end

local function truthy(v)
    return v == true or v == 1 or v == '1' or v == 'yes'
end

local function clean(s)
    local v = util.normalize(tostring(s or ''))
    if v == '' then
        return nil
    end
    return v
end

function M.display_name(path)
    local p = tostring(path or '')
    if p == '' then
        return nil
    end
    local base = p:match('([^/\\]+)$') or p
    base = base:gsub('%?.*$', ''):gsub('#.*$', '')
    local name = base:gsub('%.[^./]+$', '')
    name = util.normalize(name:gsub('%%(%x%x)', function(hex)
        return string.char(tonumber(hex, 16) or 0)
    end))
    if name == '' then
        return nil
    end
    return name
end

local function source_from(metadata, path)
    local source = clean(metadata.uploader) or clean(metadata.album_artist)
        or clean(metadata.artist) or clean(metadata.channel)
    if source then
        return source
    end
    local host = tostring(path or ''):match('^%a[%w+.-]*://([^/?#]+)')
    if host then
        return host:gsub('^.-@', ''):gsub(':%d+$', '')
    end
    return nil
end

function M.normalize_chapters(list)
    local chapters = {}
    if type(list) ~= 'table' then
        return chapters
    end
    for _, ch in ipairs(list) do
        if type(ch) == 'table' then
            local t = number(ch.time or ch.start_time or ch.start)
            if t ~= nil and t >= 0 then
                chapters[#chapters + 1] = {
                    time = t,
                    title = clean(ch.title) or '',
                    time_str = M.format_time(t),
                }
            end
        end
    end
    table.sort(chapters, function(a, b) return a.time < b.time end)
    return chapters
end

function M.current_chapter(chapters, position)
    if not chapters or #chapters == 0 then
        return nil, nil
    end
    local pos = number(position)
    if pos == nil then
        if chapters[1].time == 0 then
            return 1, chapters[1].title
        end
        return nil, nil
    end
    local index = nil
    for i, ch in ipairs(chapters) do
        if ch.time <= pos then
            index = i
        else
            break
        end
    end
    if index then
        return index, chapters[index].title
    end
    return nil, nil
end

-- props = { media_title, metadata, duration, position, percent_pos,
--           chapters, path, is_live, live_label }
function M.build(props)
    props = props or {}
    -- Tag key case varies by source: ytdl_hook writes lowercase
    -- (uploader, ytdl_description), most file demuxers write uppercase
    -- (ARTIST, TITLE). Normalize to lowercase for lookup.
    local metadata = {}
    if type(props.metadata) == 'table' then
        for k, v in pairs(props.metadata) do
            metadata[tostring(k):lower()] = v
        end
    end
    local duration = number(props.duration)
    if duration ~= nil and duration <= 0 then
        duration = nil
    end
    local position = number(props.position)
    if position ~= nil and position < 0 then
        position = nil
    end

    local is_live = truthy(props.is_live) or truthy(metadata.ytdl_is_live)
    if not is_live and duration == nil then
        is_live = true
    end

    local percent = 0
    if not is_live and duration and position ~= nil then
        percent = position / duration * 100
    else
        local pp = number(props.percent_pos)
        if pp ~= nil then
            percent = pp
        end
    end
    if percent < 0 then percent = 0 end
    if percent > 100 then percent = 100 end

    local chapters = M.normalize_chapters(props.chapters)
    local chapter_index, chapter_title = M.current_chapter(chapters, position)

    local description = clean(metadata.ytdl_description)
        or clean(metadata.description) or clean(metadata.comment) or ''

    local info_text
    if is_live then
        info_text = clean(props.live_label) or 'LIVE'
    else
        info_text = (M.format_time(position or 0) or '0:00')
            .. ' / ' .. (M.format_time(duration) or '0:00')
    end

    local title = clean(props.media_title)
        or M.display_name(props.path) or ''

    return {
        title = title,
        source = source_from(metadata, props.path),
        description = description,
        desc = description,
        duration = duration,
        position = position,
        percent = percent,
        is_live = is_live,
        info_text = info_text,
        chapters = chapters,
        chapter_index = chapter_index,
        chapter_title = chapter_title,
    }
end

return M
