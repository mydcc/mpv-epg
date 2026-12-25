local h = require 'tests.helper'
local t0 = h.checks
local util = require 'util'

h.eq(util.normalize('  Hello  \r\n'), 'Hello', 'normalize trims spaces and newlines')
h.eq(util.normalize(nil), '', 'normalize handles nil')
h.eq(util.formatTime('20241231235900'), '23:59', 'formatTime extracts HH:MM')
h.eq(util.get_time_zone('20240101120000 +0100'), 1, 'positive timezone')
h.eq(util.get_time_zone('20240101120000 -0530'), -5.5, 'negative half-hour timezone')
h.eq(util.get_time_zone('20240101120000 +0545'), 5.75, 'quarter-hour timezone')
h.eq(util.get_time_zone('20240101120000'), 0, 'missing timezone')

local ts = util.unixTimestamp('20240102030400')
h.eq(ts, os.time({year = 2024, month = 1, day = 2, hour = 3, min = 4}),
     'unixTimestamp converts local time')

local pct = util.calculatePercentage('20240101000000', '20240101100000', '20240101023000')
h.eq(pct, '25.00', 'calculatePercentage 25 percent')
local pct2 = util.calculatePercentage('20240101000000', '20240101100000', '20240101120000')
h.eq(pct2, '120.00', 'calculatePercentage can exceed 100')

-- Programme times are converted through UTC, so the result does not depend on
-- whether summer time is in effect now.
h.eq(util.utc_timestamp('19700102000000'), 86400, 'utc_timestamp epoch day')
h.eq(util.utc_timestamp('20270715120000'), 1815652800, 'utc_timestamp summer date')
h.eq(util.translate_time('20270715140000', 2), 1815652800, 'summer offset +0200')
h.eq(util.translate_time('20270715173000', 5.5), 1815652800, 'half-hour offset')
h.eq(util.translate_time('20270715140000', 2, 1), 1815652800 - 3600, 'extra shift in hours')
h.eq(util.translate_time('20270715120000', nil), util.unixTimestamp('20270715120000'),
     'no zone means local time')

h.eq(util.redact_url('http://user:secret@host.example:8080/xmltv.php?username=u&password=p'),
     'http://host.example:8080/…', 'URL credentials, path and query are removed')
h.eq(util.redact_url('https://host.example'), 'https://host.example', 'bare URL unchanged')
h.eq(util.redact_url('/home/me/pl.m3u'), '/home/me/pl.m3u', 'local path unchanged')

-- Addresses from playlists go to curl only as http(s) addresses, never options
local net = require 'net'
local function joined(args) return ' ' .. table.concat(args, ' ') .. ' ' end
local args = net.curl_args({curl_path = ''}, '-Ksecret', {max_time = 30, output = '/tmp/o'})
h.eq(args[1], 'curl', 'default curl binary')
h.eq(args[#args - 1], '--', 'options end before the address')
h.eq(args[#args], '-Ksecret', 'address is the last argument')
h.contains(joined(args), ' --proto =http,https ', 'only http and https')
h.contains(joined(args), ' --globoff ', 'braces in addresses are literal')
h.contains(joined(args), ' -o /tmp/o ', 'output file')
h.contains(joined(args), ' --max-time 30 ', 'time limit')
h.contains(joined(net.curl_args({}, 'file:///x', {allow_file = true})), ' --proto =http,https,file ',
           'local playlists may name local files')

h.report('test_util', t0)
