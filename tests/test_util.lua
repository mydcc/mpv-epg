local h = require 'tests.helper'
local t0 = h.checks
local util = require 'util'

h.eq(util.normalize('  Hello  \r\n'), 'Hello', 'normalize trims spaces and newlines')
h.eq(util.normalize(nil), '', 'normalize handles nil')
h.eq(util.formatTime('20241231235900'), '23:59', 'formatTime extracts HH:MM')
h.eq(util.get_time_zone('20240101120000 +0100'), 1, 'positive timezone')
h.eq(util.get_time_zone('20240101120000 -0530'), -5, 'negative timezone')
h.eq(util.get_time_zone('20240101120000'), 0, 'missing timezone')

local ts = util.unixTimestamp('20240102030400')
h.eq(ts, os.time({year = 2024, month = 1, day = 2, hour = 3, min = 4}),
     'unixTimestamp converts local time')

local pct = util.calculatePercentage('20240101000000', '20240101100000', '20240101023000')
h.eq(pct, '25.00', 'calculatePercentage 25 percent')
local pct2 = util.calculatePercentage('20240101000000', '20240101100000', '20240101120000')
h.eq(pct2, '120.00', 'calculatePercentage can exceed 100')

local local_zone = math.floor(os.difftime(os.time(), os.time(os.date('!*t'))) / 3600)
h.eq(util.time_zone_shift(local_zone), 0, 'time_zone_shift zero for local zone')
local shifted = util.translate_time('20240101120000', local_zone)
h.eq(shifted, util.unixTimestamp('20240101120000'), 'translate_time local zone unchanged')

h.report('test_util', t0)
