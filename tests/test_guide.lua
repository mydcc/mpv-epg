local h = require 'tests.helper'
local t0 = h.checks
local guide = require 'guide'
local settings = require 'settings'

local config = {}
for k, v in pairs(settings.defaults) do config[k] = v end
local en = settings.translations['en_US.UTF-8']
local de = settings.translations['de_DE.UTF-8']

local sched = {
   today_key = '20240101',
   tomorrow_key = '20240102',
   current = {
      title = 'Current Programme',
      desc = 'Current description text',
      start_time = '00:00',
      stop_time = '01:00',
      start_bound = '202401010000',
      stop_bound = '202401010100',
      day_key = '20240101',
   },
   upcoming = {},
}
local now_str = '202401010030'

-- Wrapping and sanitizing helpers ---------------------------------------------
local long = string.rep('Wort ', 40)
local wrapped = guide.wrap_text(long, 20, 2)
h.ok(#wrapped >= 1 and #wrapped <= 2, 'wrap_text respects max lines')
h.ok(guide.wrap_text(long, 20, 2)[#guide.wrap_text(long, 20, 2)]:find('…', 1, true) ~= nil,
     'truncated text ends with ellipsis')
local sanitized = guide.sanitize('  A {bad} \\ string \n with   spaces ')
h.eq(sanitized, 'A (bad) / string with spaces', 'sanitize removes ASS/braces/backslash/newlines')
h.eq(#guide.wrap_text('', 20, 2), 0, 'empty text wraps to no lines')
local exact = guide.wrap_text('one two three', 13, 1)
h.eq(#exact, 1, 'exact single line fits')
h.not_contains(exact[1], '…', 'fitting text gets no ellipsis')
local chunked = guide.wrap_text(string.rep('A', 30), 10, 2)
h.eq(#chunked, 2, 'long word wraps into max lines')
h.eq(chunked[1], string.rep('A', 10), 'long word chunked to max chars')
h.eq(chunked[2], string.rep('A', 9) .. '…', 'truncated long word ends with ellipsis')

-- Compact overlay (original text style + channel/time right) ----------------
local copts = {channel = 'Test Channel', msgs = en}
local compact = guide.render_compact(sched, config, {w = 1920, h = 1080}, now_str, copts)
h.not_contains(compact, '\\p1', 'compact text-only has no background/border shapes')
h.not_contains(compact, 'm 24 24 l', 'compact text-only has no panel rectangle')
h.not_contains(compact, '\\fsp', 'compact text is not stretched with letter spacing')
h.contains(compact, '\\an7\\pos(36,36)', 'compact title anchored at original corner margin')
h.contains(compact, '\\an9\\pos(1676,47)', 'compact info right-aligned before compact clock zone')
h.contains(compact, '\\fs45', 'compact title matches original compact title size')
h.contains(compact, '\\fs27', 'compact info matches original compact info size')
h.contains(compact, 'Current Programme', 'compact shows current title')
h.contains(compact, 'Test Channel · 00:00–01:00', 'compact shows channel and time range')
h.not_contains(compact, 'Current description text', 'compact omits description')
h.not_contains(compact, '50%', 'compact has no progress percentage')
h.not_contains(compact, 'NOW', 'compact has no NOW label')
h.not_contains(compact, '0:30 left', 'compact has no remaining time')
h.contains(compact, '\\3c&H' .. config.border_color .. '&', 'compact uses border color')
h.contains(compact, '\\1c&H' .. config.title_color .. '&', 'compact title uses guide title color')
h.contains(compact, '\\1c&H' .. config.description_color .. '&', 'compact info uses guide description color')
h.not_contains(compact, '\\N', 'compact title lines are separate events')

local compact_cfg = {}
for k, v in pairs(config) do compact_cfg[k] = v end
compact_cfg.compact_position = 'bottom_right'
compact_cfg.title_color = '112233'
compact_cfg.description_color = '445566'
local br = guide.render_compact(sched, compact_cfg, {w = 1920, h = 1080}, now_str, copts)
h.contains(br, '\\an9\\pos(1884,988)', 'compact bottom_right mirrors title to right corner')
h.contains(br, '\\an7\\pos(36,999)', 'compact bottom_right info at left corner')
h.contains(br, '\\1c&H112233&', 'compact uses custom title color')
h.contains(br, '\\1c&H445566&', 'compact uses custom info color')
compact_cfg.compact_position = 'nonsense'
h.contains(guide.render_compact(sched, compact_cfg, {w = 1920, h = 1080}, now_str, copts),
           '\\an7\\pos(36,36)', 'invalid compact position falls back to top_left')
h.eq(guide.render_compact(nil, config, {w = 1920, h = 1080}, now_str), '',
     'compact render without schedule is empty')

local long_compact = guide.render_compact({
   current = {
      title = string.rep('Langer Titel ', 20),
      desc = 'ignored description',
      start_time = '10:00', stop_time = '11:00',
      start_bound = '202401011000', stop_bound = '202401011100',
      day_key = '20240101',
   },
}, config, {w = 1920, h = 1080}, '202401011030', {channel = 'Kanal', msgs = en})
h.not_contains(long_compact, '\\N', 'long compact title uses separate line events')
h.not_contains(long_compact, '…', 'long compact title is never cut off')
h.contains(long_compact, string.rep('Langer Titel ', 19) .. 'Langer Titel', 'long compact title written out in full')
h.not_contains(long_compact, '\\fs45', 'over-long compact title shrinks to stay on one line')
h.contains(long_compact, '\\q2', 'compact title disables libass auto wrapping')
h.not_contains(long_compact, 'ignored description', 'compact ignores description text')

local normal_compact = guide.render_compact({
   current = {
      title = 'Nord Nord Mord - Sievers und die Stille Nacht',
      desc = '', start_time = '22:25', stop_time = '00:45',
      start_bound = '202401012225', stop_bound = '202401012245',
      day_key = '20240101',
   },
}, config, {w = 1920, h = 1080}, now_str, {channel = 'tagesschau24', msgs = de})
h.contains(normal_compact, '\\fs45', 'normal title keeps original compact title size')
h.contains(normal_compact, 'Nord Nord Mord - Sievers und die Stille Nacht',
           'normal title fits on one line at original compact size')
h.not_contains(normal_compact, '\\pos(36,92)', 'normal title does not wrap')

local bottom_cfg = {}
for k, v in pairs(config) do bottom_cfg[k] = v end
bottom_cfg.compact_position = 'bottom_right'
local bottom_long = guide.render_compact({
   current = {
      title = string.rep('Langer Titel ', 20),
      desc = '',
      start_time = '10:00', stop_time = '11:00',
      start_bound = '202401011000', stop_bound = '202401011100',
      day_key = '20240101',
   },
}, bottom_cfg, {w = 1920, h = 1080}, '202401011030', {channel = 'Kanal', msgs = en})
h.contains(bottom_long, '\\an9\\pos(1884,954)', 'stacked bottom title sits above the info line')
h.contains(bottom_long, '\\an9\\pos(1884,1010)', 'stacked bottom info line sits on the corner grid')

local compact_sanitized = guide.render_compact({
   current = {
      title = 'Bad {title} \\ here', desc = '', start_time = '10:00',
      stop_time = '11:00', start_bound = '202401011000', stop_bound = '202401011100',
      day_key = '20240101',
   },
}, config, {w = 1920, h = 1080}, '202401011030', {channel = 'K', msgs = de})
h.contains(compact_sanitized, 'Bad (title) / here', 'compact text sanitized')
h.contains(compact_sanitized, 'K · 10:00–11:00', 'compact keeps channel and time range')
h.not_contains(compact_sanitized, 'JETZT', 'compact has no German NOW label')

-- One compact scale: viewport height and font_size scale compact and OSD
local compact_720 = guide.render_compact(sched, config, {w = 1280, h = 720}, now_str, copts)
h.contains(compact_720, '\\fs30', 'compact title scales with window height')
h.contains(compact_720, '\\fs18', 'compact info scales with window height')
h.contains(compact_720, '\\an7\\pos(24,24)', 'compact corner margin scales with window height')

local big_cfg = {}
for k, v in pairs(config) do big_cfg[k] = v end
big_cfg.font_size = 38
local compact_big = guide.render_compact(sched, big_cfg, {w = 1920, h = 1080}, now_str, copts)
h.contains(compact_big, '\\fs90', 'font_size scales compact title')
h.contains(compact_big, '\\fs54', 'font_size scales compact info')
h.contains(compact_big, '\\an7\\pos(72,72)', 'font_size scales compact corner position')

-- Measured text width decides layout; compact border is 2 px ------------------
h.contains(compact, '\\bord2', 'compact text uses a 2 px border at 1080p')
local function titled(title)
   return {current = {title = title, desc = '', start_time = '10:00', stop_time = '11:00'}}
end
local function measure_per_char(factor)
   return function(text, size)
      return select(2, text:gsub('[^\128-\191]', '')) * size * factor
   end
end
local wide_title = string.rep('W', 50)
local function render_measured(factor)
   return guide.render_compact(titled(wide_title), config, {w = 1920, h = 1080}, now_str,
      {channel = 'Kanal', msgs = en, measure = measure_per_char(factor)})
end
local narrow = render_measured(0.4)
h.contains(narrow, '\\an9\\pos(1676,47)', 'narrow text keeps info beside the title')
h.contains(narrow, '\\fs45', 'narrow text keeps the title size')
local stacked = render_measured(0.7)
h.contains(stacked, '\\an7\\pos(36,92)', 'title too wide for one row pushes info underneath')
h.contains(stacked, '\\fs45', 'title keeps its size when the full row is enough')
local shrunk = render_measured(1.0)
h.contains(shrunk, wide_title, 'very wide title stays complete')
h.contains(shrunk, '\\fs32', 'very wide title shrinks to the available width')

-- Channel browsing footer and key help panel ----------------------------------
local browse_opts = {viewport = {w = 1920, h = 1080}, channel = 'Kanal', msgs = de,
                     now_str = now_str, can_browse = true}
local browse_full = guide.render(sched, config, browse_opts)
h.contains(browse_full, '←/→ Sender', 'footer offers channel browsing')
h.not_contains(browse_full, 'umschalten', 'footer hides switch hint on the live channel')
browse_opts.browsing = true
local browsed = guide.render(sched, config, browse_opts)
h.contains(browsed, 'ENTER umschalten', 'footer offers switching while browsing')
h.contains(browsed, 'HOME zurück', 'footer offers jumping back while browsing')
h.not_contains(guide.render(sched, config, {viewport = {w = 1920, h = 1080}, msgs = de,
   now_str = now_str}), '←/→', 'single channel has no browse hint')

local help = guide.render_help(config, {viewport = {w = 1920, h = 1080}, msgs = de})
for _, needle in ipairs({'Tastenbelegung', 'TAB', 'Programmübersicht', 'F5', 'F6', 'F1',
                         '←/→', 'ENTER', 'HOME', 'Bild↑/Bild↓', '↑/↓', 'Mausrad'}) do
   h.contains(help, needle, 'help panel lists ' .. needle)
end
local no_f6 = {}
for k, v in pairs(config) do no_f6[k] = v end
no_f6.key_preload_epg = false
h.not_contains(guide.render_help(no_f6, {viewport = {w = 1920, h = 1080}, msgs = de}), 'F6',
               'help panel skips disabled keys')

-- Improved full EPG overview ---------------------------------------------------
local function make_full_schedule(n_today, n_tomorrow)
   local upcoming = {}
   for i = 1, n_today or 0 do
      upcoming[#upcoming + 1] = {
         title = string.format('Today Show %02d', i),
         desc = 'Description today ' .. i .. ' with some words to wrap nicely.',
         start_time = string.format('%02d:00', (i + 1) % 24),
         stop_time = string.format('%02d:30', (i + 1) % 24),
         start_bound = '202401010000',
         stop_bound = '202401010100',
         day_key = '20240101',
      }
   end
   for i = 1, n_tomorrow or 0 do
      upcoming[#upcoming + 1] = {
         title = string.format('Tomorrow Show %02d', i),
         desc = 'Description tomorrow ' .. i,
         start_time = '08:00',
         stop_time = '09:00',
         start_bound = '202401010000',
         stop_bound = '202401010100',
         day_key = '20240102',
      }
   end
   return {
      today_key = '20240101',
      tomorrow_key = '20240102',
      current = {
         title = 'Current Programme', desc = 'Current description text',
         start_time = '00:00', stop_time = '01:00',
         start_bound = '202401010000', stop_bound = '202401010100',
         day_key = '20240101',
      },
      upcoming = upcoming,
   }
end

local guide_sched = make_full_schedule(3, 2)
local full, pages = guide.render(guide_sched, config, {
   viewport = {w = 1920, h = 1080}, page = 1, channel = 'Test Channel',
   now_str = now_str, msgs = en,
})
h.eq(pages, 1, 'compact full guide schedule fits one page')
h.contains(full, '\\fs51', 'guide title uses restored 51 size')
h.contains(full, '\\fs36', 'upcoming title uses restored 36 size')
h.contains(full, '\\fs30', 'body/meta/day/footer use harmonized 30 size')
h.contains(full, '\\pos(79,109)', 'guide title at hero position')
h.contains(full, '\\pos(79,67)', 'hero meta line at top')
h.contains(full, 'Test Channel', 'hero meta shows channel')
h.contains(full, 'Today · 01.01.', 'hero meta shows localized today + date')
h.contains(full, 'NOW', 'hero meta shows NOW label')
h.contains(full, '0:30 left', 'hero meta shows remaining time')
h.contains(full, 'Current Programme', 'current title rendered')
h.contains(full, 'Current description text', 'current description rendered')
h.contains(full, '00:00–01:00', 'current time range rendered')
h.contains(full, 'Today Show 01', 'first upcoming title rendered')
h.contains(full, 'Tomorrow Show 01', 'tomorrow title rendered')
h.contains(full, 'Tomorrow · 02.01.', 'tomorrow separator shown with date')
h.ok(select(2, full:gsub('Tomorrow · 02%.01%.', '')) == 1, 'tomorrow separator appears once')
h.not_contains(full, '\\N', 'wrapped lines are separate events')
h.contains(full, '↑/↓ or Wheel scroll', 'footer shows page key hint')
h.contains(full, 'c now', 'footer shows compact key hint')
h.contains(full, 'esc close', 'footer shows close hint')
h.contains(full, '1/1', 'footer page indicator')

-- Titles in the full guide are written out, scaled only when wider than the column
local title_sched = make_full_schedule(1, 0)
local hero_title = string.rep('Hero Titel ', 8) .. 'Ende'
local row_title = string.rep('Zeilen Titel ', 8) .. 'Ende'
title_sched.current.title = hero_title
title_sched.upcoming[1].title = row_title
local function render_titles(factor)
   return guide.render(title_sched, config, {viewport = {w = 1920, h = 1080}, msgs = en,
      now_str = now_str, measure = factor and measure_per_char(factor)})
end
local roomy = render_titles(0.3)
h.contains(roomy, hero_title, 'long hero title written out in full')
h.contains(roomy, row_title, 'long upcoming title written out in full')
h.contains(roomy, '\\fs51', 'fitting hero title keeps its size')
h.contains(roomy, '\\fs36', 'fitting upcoming title keeps its size')
local tight = render_titles(0.8)
h.contains(tight, hero_title, 'too wide hero title stays complete')
h.contains(tight, row_title, 'too wide upcoming title stays complete')
h.not_contains(tight, '\\fs51', 'too wide hero title shrinks')
h.not_contains(tight, '\\fs36', 'too wide upcoming title shrinks')
h.contains(render_titles(nil), hero_title, 'estimated width keeps the title complete')

-- A channel without EPG data: placeholder header without times
local empty_sched = {today_key = '20240101', tomorrow_key = '20240102', upcoming = {},
   current = {title = 'No TV program', desc = '', day_key = '20240101', placeholder = true}}
local empty_ok, empty_full = pcall(guide.render, empty_sched, config,
   {viewport = {w = 1920, h = 1080}, channel = 'Leer', msgs = en, now_str = now_str, can_browse = true})
h.ok(empty_ok, 'placeholder schedule renders: ' .. tostring(empty_full))
h.contains(tostring(empty_full), 'No TV program', 'placeholder shows the message')
h.not_contains(tostring(empty_full), 'left', 'placeholder has no remaining time')

-- Multi-line descriptions use the fixed shared line height
local long_desc = string.rep('Wort ', 80)
local wrap_sched = make_full_schedule(0, 0)
wrap_sched.current.desc = long_desc
local wrapped_full = guide.render(wrap_sched, config, {
   viewport = {w = 1920, h = 1080}, page = 1, channel = 'X',
   now_str = now_str, msgs = en,
})
h.not_contains(wrapped_full, '\\N', 'multi-line description uses separate events')
h.contains(wrapped_full, '\\pos(79,175)', 'first description line at hero offset')
h.contains(wrapped_full, '\\pos(79,213)', 'second description line spaced by 38px line height')
h.contains(wrapped_full, '…', 'long description truncated with ellipsis')

-- Pagination with many entries
local big_guide = make_full_schedule(14, 4)
local p1, page_count = guide.render(big_guide, config, {
   viewport = {w = 1920, h = 1080}, page = 1, channel = 'Big',
   now_str = now_str, msgs = en,
})
h.ok(page_count > 2, 'large schedule spans multiple pages')
h.contains(p1, '1/' .. page_count, 'page 1 indicator')
h.contains(p1, 'Today Show 01', 'page 1 has first upcoming show')
local p2 = guide.render(big_guide, config, {
   viewport = {w = 1920, h = 1080}, page = 2, channel = 'Big',
   now_str = now_str, msgs = en,
})
h.contains(p2, '2/' .. page_count, 'page 2 indicator')
h.contains(p2, 'Current Programme', 'current programme appears on later pages')
h.contains(p2, 'Current description text', 'current description appears on later pages')
h.eq(p2:find('Today Show 01', 1, true) ~= nil, false, 'page 2 does not repeat page 1 rows')
local last_page = guide.render(big_guide, config, {
   viewport = {w = 1920, h = 1080}, page = 999, channel = 'Big',
   now_str = now_str, msgs = en,
})
h.contains(last_page, page_count .. '/' .. page_count, 'out-of-range page clamps to last page')
h.contains(last_page, 'Tomorrow Show 04', 'last page shows final entries')

-- Light mode omits descriptions and needs no more pages
local light1, light_pages = guide.render(big_guide, config, {
   viewport = {w = 1920, h = 1080}, page = 1, channel = 'Big',
   now_str = now_str, msgs = en, show_descriptions = false,
})
local _, full_pages = guide.render(big_guide, config, {
   viewport = {w = 1920, h = 1080}, page = 1, channel = 'Big',
   now_str = now_str, msgs = en,
})
h.ok(light_pages <= full_pages, 'light guide needs no more pages than full')
h.not_contains(light1, 'Description today', 'light guide omits upcoming descriptions')
h.not_contains(light1, 'Current description text', 'light guide omits current description')
h.contains(light1, 'Current Programme', 'light guide still shows current title')

-- Large font pagination: no blank pages, every page carries rows
local big_font_cfg = {}
for k, v in pairs(config) do big_font_cfg[k] = v end
big_font_cfg.font_size = 48
local large_sched = make_full_schedule(3, 2)
local _, large_pages = guide.render(large_sched, big_font_cfg, {
   viewport = {w = 1920, h = 1080}, page = 1, channel = 'Big',
   now_str = now_str, msgs = en,
})
h.ok(large_pages >= 2, 'large font splits schedule into multiple pages')
for pno = 1, large_pages do
   local ptext = guide.render(large_sched, big_font_cfg, {
      viewport = {w = 1920, h = 1080}, page = pno, channel = 'Big',
      now_str = now_str, msgs = en,
   })
   h.contains(ptext, 'Show ', 'large font page ' .. pno .. ' contains a programme row')
   h.contains(ptext, pno .. '/' .. large_pages, 'large font page ' .. pno .. ' footer')
end

-- Hero date follows the current programme day, not always today
local yday = make_full_schedule(0, 0)
yday.today_key = '20240102'
yday.tomorrow_key = '20240103'
yday.current.day_key = '20240101'
local yday_out = guide.render(yday, config, {
   viewport = {w = 1920, h = 1080}, page = 1, channel = 'X',
   now_str = '202401020030', msgs = en,
})
h.contains(yday_out, ' · X · 01.01.', 'hero shows current programme date from its own day')
h.not_contains(yday_out, 'Today · 02.01.', 'hero does not label yesterday show as today')

-- 720p render uses the scaled typography
local tv = guide.render(guide_sched, config, {
   viewport = {w = 1280, h = 720}, page = 1, channel = 'No name',
   now_str = now_str, msgs = en,
})
h.ok(#tv > 0, '720p viewport renders')
h.contains(tv, '\\fs34', '720p guide title scales to 34')
h.contains(tv, '\\fs20', '720p body scales to 20')
h.contains(tv, 'No name', 'header channel rendered')

-- Normal video compact view: source + position/duration, chapter line -------
local video_current = {
   title = 'Some Video',
   source = 'Some Channel',
   info_text = '12:34 / 45:12',
   chapter_title = 'Middle',
   description = 'Video description here',
}
local vcompact = guide.render_compact({current = video_current}, config,
   {w = 1920, h = 1080}, now_str, {channel = '', msgs = en})
h.contains(vcompact, 'Some Video', 'video compact shows title')
h.contains(vcompact, 'Some Channel · 12:34 / 45:12', 'video compact shows source and position')
h.contains(vcompact, 'Middle', 'video compact shows current chapter')
h.not_contains(vcompact, 'Video description here', 'video compact omits description')
h.not_contains(vcompact, '–', 'video compact has no EPG time range')

local no_chapter_cfg = {}
for k, v in pairs(config) do no_chapter_cfg[k] = v end
no_chapter_cfg.video_chapters = false
local vcompact_no_ch = guide.render_compact({current = video_current},
   no_chapter_cfg, {w = 1920, h = 1080}, now_str, {channel = '', msgs = en})
h.not_contains(vcompact_no_ch, 'Middle', 'video_chapters=false hides chapter line')

-- Video detail view: description + chapter list, current highlighted --------
local function make_video(n_chapters, desc)
   local chapters = {}
   for i = 1, n_chapters do
      chapters[i] = {
         time = (i - 1) * 600,
         title = string.format('Chapter %02d', i),
         time_str = string.format('%d:%02d', math.floor((i - 1) * 10 / 60),
                                  ((i - 1) * 10) % 60),
      }
   end
   return {
      title = 'Some Video',
      source = 'Some Channel',
      info_text = '12:34 / 45:12',
      description = desc,
      chapters = chapters,
      chapter_index = 2,
   }
end

local detail = guide.render_video_detail(
   make_video(3, 'Video description here'), config,
   {viewport = {w = 1920, h = 1080}, msgs = en})
h.contains(detail, 'Some Video', 'detail shows title')
h.contains(detail, 'Some Channel', 'detail shows source')
h.contains(detail, '12:34 / 45:12', 'detail shows position/duration')
h.contains(detail, 'Video description here', 'detail shows description')
h.contains(detail, 'Chapter 01', 'detail lists first chapter')
h.contains(detail, 'Chapter 02', 'detail lists current chapter')
h.contains(detail, '\\p1', 'detail draws a panel background')
h.contains(detail, 'c now', 'detail footer shows compact hint')
h.contains(detail, 'esc close', 'detail footer shows close hint')

local empty_detail = guide.render_video_detail(make_video(1, ''), config,
   {viewport = {w = 1920, h = 1080}, msgs = en})
h.contains(empty_detail, 'No description', 'detail shows placeholder without description')

local many = make_video(30, 'Some description')
many.chapter_index = 15
local many_detail = guide.render_video_detail(many, config,
   {viewport = {w = 1920, h = 1080}, msgs = en})
h.contains(many_detail, 'Chapter 15', 'many chapters: current chapter stays visible')
h.not_contains(many_detail, 'Chapter 01', 'many chapters: list is windowed')
h.contains(many_detail, '…', 'many chapters: truncation is marked')

h.report('test_guide', t0)
