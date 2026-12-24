local h = require 'tests.helper'
local t0 = h.checks
local program = require 'program'
local config_mod = require 'config'

local config = {}
for k, v in pairs(config_mod.defaults) do config[k] = v end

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

local ctx = {
   config = config,
   msgs = {tomorrow = 'Tomorrow'},
   tvg_shift = 0,
   viewport = {w = 1920, h = 1080},
}

-- Compact mode: only the current programme, top-left, no background markup
local compact, cstart, cstop = program.get_tv_programm(epg, 'ch1', 4, ctx)
h.ok(compact ~= nil, 'compact mode returns data')
h.eq(#compact, 2, 'compact result holds only spacer and current programme')
h.eq(compact[1], '', 'compact first element is spacer')
h.contains(compact[2], '\\an7\\pos(24,24)', 'compact defaults to top-left with margin')
h.contains(compact[2], 'Current Show', 'compact contains current title')
h.ok(compact[2]:find('%(%d+%.%d+%%%)') ~= nil, 'compact contains progress placeholder')
h.not_contains(compact[2], 'Current Desc', 'compact omits description')
h.not_contains(compact[2], 'Upcoming Show', 'compact omits upcoming programme')
h.not_contains(compact[2], 'Tomorrow Show', 'compact omits tomorrow programme')
h.eq(cstart, stamp(now - 1800):sub(1, 12), 'compact returns current start')
h.eq(cstop, stamp(now + 1800):sub(1, 12), 'compact returns current stop')

-- Configurable corner positions
config.compact_position = 'top_right'
local tr = program.get_tv_programm(epg, 'ch1', 4, ctx)
h.contains(tr[2], '\\an9\\pos(1896,24)', 'top_right anchor')

config.compact_position = 'bottom_left'
local bl = program.get_tv_programm(epg, 'ch1', 4, ctx)
h.contains(bl[2], '\\an1\\pos(24,1056)', 'bottom_left anchor')

config.compact_position = 'bottom_right'
local br = program.get_tv_programm(epg, 'ch1', 4, ctx)
h.contains(br[2], '\\an3\\pos(1896,1056)', 'bottom_right anchor')

config.compact_position = 'nonsense'
local fallback = program.get_tv_programm(epg, 'ch1', 4, ctx)
h.contains(fallback[2], '\\an7\\pos(24,24)', 'invalid position falls back to top_left')
config.compact_position = 'top_left'

-- Custom margins and font sizes are respected
config.compact_margin = 40
config.compact_title_size = '28'
config.compact_title_color = '112233'
config.compact_info_size = '16'
config.compact_info_color = '445566'
local styled = program.get_tv_programm(epg, 'ch1', 4, ctx)
h.contains(styled[2], '\\an7\\pos(40,40)', 'custom margin used')
h.contains(styled[2], '\\fs28\\1c&H112233&', 'custom title style used')
h.contains(styled[2], '\\fs16\\1c&H445566&', 'custom info style used')
config.compact_margin = 24
config.compact_title_size = '30'
config.compact_title_color = '00FBFE'
config.compact_info_size = '18'
config.compact_info_color = 'FFFFFF'

-- Full schedule mode still contains description and upcoming programmes
local full, fstart, fstop = program.get_tv_programm(epg, 'ch1', 2, ctx)
h.ok(#full > 2, 'full mode includes upcoming programmes')
local full_text = table.concat(full)
h.contains(full_text, 'Current Show', 'full mode current title')
h.contains(full_text, 'Current Desc', 'full mode current description')
h.contains(full_text, 'Upcoming Show', 'full mode upcoming title')
h.contains(full_text, 'Tomorrow Show', 'full mode tomorrow title')
h.contains(full_text, 'Tomorrow', 'full mode tomorrow prefix')
h.eq(fstart, stamp(now - 1800):sub(1, 12), 'full mode returns current start')
h.eq(fstop, stamp(now + 1800):sub(1, 12), 'full mode returns current stop')

-- Light mode keeps upcoming but omits description
local light = program.get_tv_programm(epg, 'ch1', 3, ctx)
local light_text = table.concat(light)
h.contains(light_text, 'Current Show', 'light mode current title')
h.contains(light_text, 'Upcoming Show', 'light mode upcoming title')
h.not_contains(light_text, 'Current Desc', 'light mode omits description')

-- Unknown channel returns nil
h.eq(program.get_tv_programm(epg, 'unknown', 4, ctx), nil, 'unknown channel returns nil')
h.eq(program.get_tv_programm(nil, 'ch1', 4, ctx), nil, 'nil epg returns nil')

-- program_concat display filters
local c1 = {progress_percentages = true, brakets = true}
h.eq(program.program_concat({'A (42.50%) (test)'}, c1), 'A (42.50%) (test)', 'concat keeps markup by default')
local c2 = {progress_percentages = false, brakets = true}
h.eq(program.program_concat({'A (42.50%)'}, c2), 'A  ', 'concat removes percentages')
local c3 = {progress_percentages = true, brakets = false}
h.eq(program.program_concat({'A (42.50%)'}, c3), 'A  42.50% ', 'concat removes brackets')

h.report('test_program', t0)
