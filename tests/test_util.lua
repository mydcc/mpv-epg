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


-- Control characters never survive normalization (log/OSD safety)
h.eq(util.normalize('Bad' .. string.char(27) .. '[2JName'), 'Bad[2JName',
     'normalize removes escape characters')
h.eq(util.normalize('a\tb\nc\rd'), 'abcd', 'normalize removes tab and line breaks')

-- Redaction also holds for non-standard address spellings
h.eq(util.redact_url('\thttp://user:SECRET@host.example/x'), 'http://host.example/…',
     'tab-prefixed address is redacted')
h.eq(util.redact_url('  https://user:SECRET@host.example/x?q=1'), 'https://host.example/…',
     'space-prefixed address is redacted')
h.eq(util.redact_url('//user:SECRET@host.example/x'), '//host.example/…',
     'protocol-relative address is redacted')
h.eq(util.redact_url('http:\\user:SECRET@host.example\\x'), 'http://host.example/…',
     'backslash address is redacted')
h.eq(util.redact_url('user:SECRET@host.example/x'), 'host.example/…',
     'address without scheme is redacted')
h.eq(util.redact_url('C:\\Users\\me\\pl.m3u'), 'C:\\Users\\me\\pl.m3u',
     'Windows path unchanged')

-- curl: an https address must not be redirected down to plain http
local function arg_after(args, flag)
   for i, a in ipairs(args) do if a == flag then return args[i + 1] end end
end
h.eq(arg_after(net.curl_args({}, 'https://host.example/e.xml', {}), '--proto-redir'),
     '=https', 'https address is not redirected to http')
h.eq(arg_after(net.curl_args({}, 'http://host.example/e.xml', {}), '--proto-redir'),
     '=http,https', 'http address keeps http redirects')
h.eq(arg_after(net.curl_args({}, 'http://host.example/e.xml', {max_filesize = 12345}),
              '--max-filesize'), '12345', 'download size limit passed to curl')

-- Windows cache directory: file_info may return nil for a missing directory
local bootstrap = require 'bootstrap'
local real_getenv = os.getenv
os.getenv = function(name)
   if name == 'HOME' then return nil end
   if name == 'LOCALAPPDATA' then return 'C:\\Users\\me' end
   return real_getenv(name)
end
local boot_notices = {}
local boot_ok, boot_result = pcall(bootstrap.cache_dir, {
   mp = {set_osd_ass = function() end, command_native = function(cmd) return cmd[2] end},
   utils = {subprocess = function() return {status = 0} end,
            file_info = function() return nil end},
   mp_msg = {error = function() end},
   config = {},
   msg_text = {failed_create_dir = 'Failed to create'},
   notify = function(msg) boot_notices[#boot_notices + 1] = msg end,
})
os.getenv = real_getenv
h.ok(boot_ok, 'missing Windows cache dir is handled, not a crash: ' .. tostring(boot_result))
h.eq(boot_result, nil, 'missing Windows cache dir reports failure')
h.ok(boot_notices[1] ~= nil and boot_notices[1]:find('Failed to create', 1, true) ~= nil,
     'missing Windows cache dir notifies')

h.eq(util.redact_url('h.example/e.xml?token=SECRET'), 'h.example/…',
     'bare host address with query is redacted')
h.eq(util.redact_url('http://user:SECRET\\@h.example/e.xml'), 'http://h.example/…',
     'backslash before @ does not leak userinfo')
h.eq(util.redact_url('http://user:SE'), 'http://',
     'authority fragment with non-numeric port is dropped')
h.eq(util.redact_url('http://[::1]:8080/e.xml?token=SECRET'), 'http://[::1]:8080/…',
     'IPv6 host with numeric port unchanged')

h.report('test_util', t0)
