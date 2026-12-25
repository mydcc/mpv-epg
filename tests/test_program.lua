local h = require 'tests.helper'
local t0 = h.checks
local program = require 'program'
local settings = require 'settings'

local config = {}
for k, v in pairs(settings.defaults) do config[k] = v end

local local_zone = math.floor(os.difftime(os.time(), os.time(os.date('!*t'))) / 3600)
local function stamp(ts)
   return os.date('%Y%m%d%H%M', ts) .. '00'
end
local now = os.time()
local epg = {
   ch1 = {
      {
         title = 'Previous Show', desc = 'Previous Desc', zone = local_zone,
         start = stamp(now - 7200), stop = stamp(now - 1800),
         name = {'Channel One'},
      },
      {
         title = 'Current Show', desc = 'Current Desc', zone = local_zone,
         start = stamp(now - 1800), stop = stamp(now + 1800),
         name = {'Channel One'},
      },
      {
         title = 'Upcoming Show', desc = 'Upcoming Desc', zone = local_zone,
         start = stamp(now + 3600), stop = stamp(now + 5400),
         name = {'Channel One'},
      },
      {
         title = 'Tomorrow Show', desc = 'Tomorrow Desc', zone = local_zone,
         start = stamp(now + 24 * 3600), stop = stamp(now + 25 * 3600),
         name = {'Channel One'},
      },
   },
}
local ctx = {config = config, msgs = {tomorrow = 'Tomorrow'}, tvg_shift = 0}
local sched = program.get_schedule(epg, 'ch1', ctx)
h.ok(sched ~= nil, 'schedule returned for known channel')
h.ok(sched.current ~= nil, 'current programme present')
h.eq(sched.current.title, 'Current Show', 'current title')
h.eq(sched.current.desc, 'Current Desc', 'current description')
h.eq(sched.current.start_time, os.date('%H:%M', now - 1800), 'current start time formatted')
h.eq(sched.current.stop_time, os.date('%H:%M', now + 1800), 'current stop time formatted')
h.eq(sched.current.start_bound, os.date('%Y%m%d%H%M', now - 1800), 'current start bound')
h.eq(sched.current.stop_bound, os.date('%Y%m%d%H%M', now + 1800), 'current stop bound')
h.eq(#sched.upcoming, 2, 'two upcoming programmes included')
h.eq(sched.upcoming[1].title, 'Upcoming Show', 'first upcoming title')
h.eq(sched.upcoming[1].desc, 'Upcoming Desc', 'first upcoming description')
h.eq(sched.upcoming[2].title, 'Tomorrow Show', 'second upcoming title')
h.eq(sched.today_key, os.date('%Y%m%d'), 'today key stored')
h.eq(sched.tomorrow_key, os.date('%Y%m%d', now + 24 * 3600), 'tomorrow key stored')

-- Today-only schedule has only current
local no_upcoming = program.get_schedule({ch1 = {
   {title = 'Only Current', desc = 'D', zone = local_zone,
    start = stamp(now - 600), stop = stamp(now + 600)},
}}, 'ch1', ctx)
h.ok(no_upcoming ~= nil, 'schedule with only current works')
h.eq(#no_upcoming.upcoming, 0, 'no upcoming entries')

-- Unknown channel or missing EPG returns nil
h.eq(program.get_schedule(epg, 'unknown', ctx), nil, 'unknown channel returns nil')
h.eq(program.get_schedule(nil, 'ch1', ctx), nil, 'nil epg returns nil')

-- Channel with no current programme returns nil
local past = program.get_schedule({ch1 = {
   {title = 'Past', desc = '', zone = local_zone,
    start = stamp(now - 7200), stop = stamp(now - 3600)},
}}, 'ch1', ctx)
h.eq(past, nil, 'channel without current programme returns nil')

-- Description fallback newlines preserved for the renderer
local multiline = program.get_schedule({ch1 = {
   {title = 'Multi', desc = 'Line one\nLine two', zone = local_zone,
    start = stamp(now - 600), stop = stamp(now + 600)},
}}, 'ch1', ctx)
h.eq(multiline.current.desc, 'Line one\nLine two', 'multiline description kept for wrapping')

-- tvg_shift is ignored by default; with ignore_tvg_shift=false it shifts times
local shifted_cfg = {}
for k, v in pairs(config) do shifted_cfg[k] = v end
shifted_cfg.ignore_tvg_shift = false
local shift_epg = {ch1 = {
   {title = 'Shifted Current', desc = 'Shifted', zone = local_zone,
    start = stamp(now + 1800), stop = stamp(now + 5400)},
}}
local ignored = program.get_schedule(shift_epg, 'ch1',
   {config = config, tvg_shift = 1})
h.eq(ignored, nil, 'tvg_shift ignored with default ignore_tvg_shift=true')
local shifted = program.get_schedule(shift_epg, 'ch1',
   {config = shifted_cfg, tvg_shift = 1})
h.ok(shifted ~= nil, 'tvg_shift applied when ignore_tvg_shift=false')
h.eq(shifted.current.title, 'Shifted Current', 'tvg_shift selects shifted current programme')

h.report('test_program', t0)
