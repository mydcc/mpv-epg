local h = require 'tests.helper'
local t0 = h.checks
local m3u = require 'm3u'
local net = require 'net'

local msgs = {
   found_channel = 'Found TV channel',
   found_stream = 'Found stream',
   found_epg_source = 'Found TV program source',
}

local playlist = table.concat({
   '#EXTM3U url-tvg="http://example.com/epg-a.xml.gz, http://example.com/epg-b.xml" tvg-shift="+2"',
   '#EXTINF:-1 tvg-id="ch1" group-title="News",Channel One',
   'http://iptv.example/ch1',
   '#EXTINF:-1 group-title="News",Channel Two',
   'http://iptv.example/ch2',
   '#EXTINF:-1 tvg-id="ch3",Channel Three',
   'http://iptv.example/ch3',
   'http://plain.example/path/stream5.m3u8',
   '#EXTINF:-1,Channel Four',
   'http://iptv.example/ch4',
}, '\n')

local notifications = {}
local notify = function(msg) notifications[#notifications + 1] = msg end

local ids = m3u.parse_epg_ids(playlist, msgs, notify)
h.ok(ids.found, 'playlist has EPG identifiers')
h.eq(ids.epg_ids['Channel One'], 'ch1', 'tvg-id mapped from media title')
h.eq(ids.epg_ids['Channel Two'], 'Channel Two', 'title-only channel maps to itself')
h.eq(ids.epg_ids['Channel Three'], 'ch3', 'id with title mapped from media title')
h.eq(ids.epg_ids['Channel Four'], 'Channel Four', 'late title-only channel mapped')
local id_only = m3u.parse_epg_ids('#EXTM3U\n#EXTINF:-1 tvg-id="only-id"\nhttp://iptv.example/id-only', msgs, notify)
h.eq(id_only.epg_ids['only-id'], 'only-id', 'id without title maps id to itself')
h.eq(id_only.url_ids['http://iptv.example/id-only'], 'only-id', 'id-only stream maps to id')
h.eq(ids.has_epg_ids, true, 'has_epg_ids set')
h.eq(ids.has_url_ids, true, 'has_url_ids set')
h.eq(ids.url_ids['http://iptv.example/ch1'], 'Channel One', 'stream url maps to title')
h.eq(ids.url_ids['http://iptv.example/ch2'], 'Channel Two', 'title-only stream maps to title')
h.eq(ids.url_ids['http://plain.example/path/stream5.m3u8'], nil, 'bare stream is not a title map')
h.eq(ids.url_stream['http://plain.example/path/stream5.m3u8'], 'stream5.m3u8', 'bare stream mapped to slice')
h.eq(ids.url_stream['stream5.m3u8'], 'http://plain.example/path/stream5.m3u8', 'slice mapped to bare stream')
h.eq(ids.has_url_stream, true, 'has_url_stream set')
h.ok(#notifications >= 4, 'notifications emitted while parsing')

local empty_ids = m3u.parse_epg_ids(nil, msgs, notify)
h.eq(empty_ids.found, false, 'nil data yields no identifiers')
h.eq(empty_ids.has_epg_ids, false, 'nil data has_epg_ids false')

local epg = m3u.parse_epg_url(playlist, msgs, notify)
h.eq(epg.has_url, true, 'url-tvg found')
h.eq(epg.time_shift, 2, 'tvg-shift parsed')
h.eq(#epg.urls, 2, 'both EPG urls parsed')
h.eq(epg.urls[1], 'http://example.com/epg-a.xml.gz', 'first EPG url')
h.eq(epg.urls[2], 'http://example.com/epg-b.xml', 'second EPG url')

local epg_no_url = m3u.parse_epg_url('#EXTM3U\n#EXTINF:-1,X\nhttp://x/y', msgs, notify)
h.eq(epg_no_url.has_url, false, 'no url-tvg means has_url false')
h.eq(epg_no_url.time_shift, 0, 'no url-tvg means zero shift')
h.eq(#epg_no_url.urls, 0, 'no urls')

local epg_no_shift = m3u.parse_epg_url('#EXTM3U url-tvg="http://x/e.xml"', msgs, notify)
h.eq(epg_no_shift.time_shift, 0, 'missing tvg-shift is zero')

local data = '#EXTM3U url-tvg="a"\n#EXTINF:-1 x\nu'
h.eq(net.is_m3u_data(data, true), true, 'valid m3u with url-tvg accepted')
h.eq(net.is_m3u_data('#EXTM3U\n#EXTINF:-1 x\nu', true), false, 'url-tvg required when ignore_noepg')
h.eq(net.is_m3u_data('#EXTM3U\n#EXTINF:-1 x\nu', false), true, 'url-tvg optional when not ignoring')
h.eq(net.is_m3u_data('#EXTM3U x-tvg-url=http://x/e.xml\n#EXTINF:-1 x\nu', true), false,
     'unquoted x-tvg-url does not pass the EPG gate')
h.eq(net.is_m3u_data('#EXTM3U x-tvg-url="http://x/e.xml"\n#EXTINF:-1 x\nu', true), true,
     'x-tvg-url alone accepted as EPG playlist')
h.eq(net.is_m3u_data('<playlist/>', false), false, 'non-m3u rejected')
h.eq(net.is_m3u_data(nil, false), false, 'nil data rejected')

-- Channel entry parser for logos (also keeps bare URLs aligned)
local channels = m3u.parse_channels(playlist)
h.eq(#channels, 5, 'bare URL line counts as playlist entry')
h.eq(channels[1].id, 'ch1', 'channel id parsed')
h.eq(channels[1].name, 'Channel One', 'channel name parsed')
h.eq(channels[1].url, 'http://iptv.example/ch1', 'channel URL parsed')
h.eq(channels[1].logo, '', 'missing tvg-logo is empty')
h.eq(channels[4].url, 'http://plain.example/path/stream5.m3u8', 'bare URL entry has URL')
h.eq(channels[5].name, 'Channel Four', 'channel after bare URL parsed')
h.eq(#m3u.parse_channels(nil), 0, 'nil M3U has no channels')
local with_logo = m3u.parse_channels(table.concat({
   '#EXTM3U',
   '#EXTINF:-1 tvg-id="c1" tvg-name="One" tvg-logo="http://x/c1.png?a=1" group-title="G",Channel One',
   'http://stream/1',
}, '\n'))
h.eq(#with_logo, 1, 'single channel parsed')
h.eq(with_logo[1].tvg_name, 'One', 'tvg-name parsed')
h.eq(with_logo[1].logo, 'http://x/c1.png?a=1', 'tvg-logo parsed')
h.eq(with_logo[1].name, 'Channel One', 'name parsed with logo attributes')

-- CRLF playlists: the stream URL lookup key must not keep the carriage return
local crlf = m3u.parse_epg_ids((playlist:gsub('\n', '\r\n')), msgs, notify)
h.eq(crlf.url_ids['http://iptv.example/ch1'], 'Channel One', 'CRLF stream url maps to title')
h.eq(crlf.url_stream['stream5.m3u8'], 'http://plain.example/path/stream5.m3u8',
     'CRLF bare stream maps without carriage return')

-- Commas in quoted attributes and in the channel name
local commas = '#EXTM3U\n#EXTINF:-1 tvg-id="x" group-title="News, Info",Das Erste, HD\nhttp://h.example/1\n'
h.eq(m3u.parse_epg_ids(commas, msgs, notify).url_ids['http://h.example/1'], 'Das Erste, HD',
     'name starts after the first comma outside quotes')
h.eq(m3u.parse_channels(commas)[1].name, 'Das Erste, HD', 'logo entries read the same name')


-- Control characters in channel names reach neither keys nor notifications
notifications = {}
local esc_name = 'Bad' .. string.char(27) .. '[2JName'
local esc_ids = m3u.parse_epg_ids(
   '#EXTM3U\n#EXTINF:-1 tvg-id="x",' .. esc_name .. '\nhttp://h.example/1\n', msgs, notify)
h.eq(esc_ids.url_ids['http://h.example/1'], 'Bad[2JName', 'escape removed from channel name')
local esc_clean = true
for _, msg in ipairs(notifications) do
   if msg:find(string.char(27), 1, true) then esc_clean = false end
end
h.ok(esc_clean, 'notification has no escape character')

-- A tab before the EPG address does not leak credentials into the notice
notifications = {}
local tabbed = m3u.parse_epg_url(
   '#EXTM3U url-tvg="\thttp://user:SECRET@h.example/e.xml"', msgs, notify)
h.eq(tabbed.urls[1], 'http://user:SECRET@h.example/e.xml', 'tabbed EPG address trimmed')
h.ok(notifications[1] ~= nil and not notifications[1]:find('SECRET', 1, true),
     'tabbed EPG address redacted in notice')

-- x-tvg-url as the only EPG attribute (used by some providers)
local x_only = m3u.parse_epg_url('#EXTM3U x-tvg-url="http://x.example/epg.xml" tvg-shift="-1"', msgs, notify)
h.eq(x_only.has_url, true, 'x-tvg-url alone is found')
h.eq(x_only.urls[1], 'http://x.example/epg.xml', 'x-tvg-url address parsed')
h.eq(x_only.time_shift, -1, 'tvg-shift on an x-tvg-url line parsed')

-- Both attributes: url-tvg wins first, a repeated address is kept once
local both = m3u.parse_epg_url(
   '#EXTM3U url-tvg="http://x.example/e.xml" x-tvg-url="http://x.example/e.xml, http://x.example/other.xml"',
   msgs, notify)
h.eq(#both.urls, 2, 'duplicate address from both attributes kept once')
h.eq(both.urls[1], 'http://x.example/e.xml', 'url-tvg address first')
h.eq(both.urls[2], 'http://x.example/other.xml', 'extra x-tvg-url address appended')

-- Review regressions: shift survives later lines, only header attributes count
local shift_lines = m3u.parse_epg_url(
   '#EXTM3U url-tvg="http://x/U.xml" tvg-shift="2"\n#EXTM3U x-tvg-url="http://x/X.xml"', msgs, notify)
h.eq(shift_lines.time_shift, 2, 'later line without tvg-shift keeps earlier shift')
h.eq(shift_lines.urls[1], 'http://x/U.xml', 'url-tvg first across lines')
h.eq(shift_lines.urls[2], 'http://x/X.xml', 'x-tvg-url second across lines')

local only_header = m3u.parse_epg_url(table.concat({
   '#EXTM3U url-tvg="http://x/U.xml"',
   '#EXTINF:-1 tvg-name="promo x-tvg-url="http://evil.example/e.xml" end",Channel',
   'http://iptv.example/1',
}), msgs, notify)
h.eq(#only_header.urls, 1, 'EPG address smuggled into a channel line is ignored')
h.eq(only_header.urls[1], 'http://x/U.xml', 'only the header EPG address is used')

local prefixed = m3u.parse_epg_url('#EXTM3U my-x-tvg-url="http://evil.example/e.xml"', msgs, notify)
h.eq(prefixed.has_url, false, 'prefixed attribute name is not x-tvg-url')

local in_value = m3u.parse_epg_url(
   '#EXTM3U tvg-name="promo x-tvg-url="http://evil.example/e.xml" end" x-tvg-url="http://x/real.xml"',
   msgs, notify)
h.eq(#in_value.urls, 1, 'attribute-like text inside a quoted value is ignored')
h.eq(in_value.urls[1], 'http://x/real.xml', 'real header attribute after quoted value is used')

local duplicated = m3u.parse_epg_url(
   '#EXTM3U x-tvg-url="http://x/first.xml" x-tvg-url="http://x/second.xml"', msgs, notify)
h.eq(#duplicated.urls, 2, 'repeated attribute on one line keeps both values')

local unquoted = m3u.parse_epg_url('#EXTM3U x-tvg-url=http://x/e.xml', msgs, notify)
h.eq(unquoted.has_url, false, 'unquoted x-tvg-url is not an EPG source')

h.report('test_m3u', t0)
