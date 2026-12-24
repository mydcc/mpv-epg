local h = require 'tests.helper'
local t0 = h.checks
local theme = require 'theme'

local tmp = '/tmp/opencode/mpv-epg-theme-test-' .. tostring(math.random(100000, 999999))
os.execute('mkdir -p ' .. tmp)
local kde_file = tmp .. '/kdeglobals'

-- RGB parsing in supported notations
local rgb = theme.parse_rgb('#FF8000')
h.eq(rgb[1], 255, 'hex parse R')
h.eq(rgb[2], 128, 'hex parse G')
h.eq(rgb[3], 0, 'hex parse B')
local rgb2 = theme.parse_rgb('00FF80')
h.eq(rgb2[1], 0, 'bare hex R')
h.eq(rgb2[2], 255, 'bare hex G')
h.eq(rgb2[3], 128, 'bare hex B')
local rgb3 = theme.parse_rgb('98, 98, 98')
h.eq(rgb3[1], 98, 'decimal RGB R')
h.eq(rgb3[2], 98, 'decimal RGB G')
h.eq(rgb3[3], 98, 'decimal RGB B')
h.eq(theme.parse_rgb('nope'), nil, 'invalid color rejected')
h.eq(theme.parse_rgb('999,0,0'), nil, 'out of range color rejected')
h.eq(theme.parse_rgb(nil), nil, 'nil color rejected')

-- RGB -> ASS BGR hex
h.eq(theme.rgb_to_bgr_hex({254, 251, 0}), '00FBFE', 'RGB to ASS BGR conversion')
h.eq(theme.rgb_to_bgr_hex(254, 251, 0), '00FBFE', 'RGB to BGR accepts three args')

-- Fallback palette is neutral VLC-like (white/gray on black)
local fb = theme.fallback_palette
h.eq(fb.title_color, 'FFFFFF', 'fallback title white')
h.eq(fb.compact_title_color, 'FFFFFF', 'fallback compact title white')
h.eq(fb.upcoming_color, 'FFFFFF', 'fallback upcoming white')
h.eq(fb.clock_color, 'FFFFFF', 'fallback clock white')
h.eq(fb.progress_bar_color, 'FFFFFF', 'fallback progress bar white')
h.eq(fb.tomorrow_prefix_color, 'FFFFFF', 'fallback tomorrow prefix white')
h.eq(fb.no_epg_color, 'FFFFFF', 'fallback no epg white')
h.eq(fb.message_text_color, 'FFFFFF', 'fallback message white')
h.eq(fb.description_color, 'D8D8D8', 'fallback description light gray')
h.eq(fb.compact_info_color, 'D8D8D8', 'fallback compact info light gray')
h.eq(fb.upcoming_description_color, 'BFBFBF', 'fallback upcoming description gray')
h.eq(fb.background_color, '000000', 'fallback background black')
h.eq(fb.border_color, '000000', 'fallback border black')

-- Derived palette lightens dark accents for text and tints the background
local function bgr_hex_to_luminance(hex)
   local b = tonumber(hex:sub(1, 2), 16)
   local g = tonumber(hex:sub(3, 4), 16)
   local r = tonumber(hex:sub(5, 6), 16)
   return (0.299 * r + 0.587 * g + 0.114 * b) / 255
end
local red = theme.derive_palette({255, 0, 0})
h.ok(bgr_hex_to_luminance(red.title_color) >= 0.77, 'red accent lightened for title readability')
h.eq(red.clock_color, red.title_color, 'clock follows accent text')
h.eq(red.progress_bar_color, red.title_color, 'progress bar follows accent text')
h.eq(red.compact_title_color, red.title_color, 'compact title follows accent text')
h.eq(red.tomorrow_prefix_color, red.title_color, 'tomorrow prefix follows accent text')
h.eq(red.no_epg_color, red.title_color, 'no epg text follows accent text')
h.eq(red.message_text_color, red.title_color, 'message text follows accent text')
h.eq(red.description_color, 'D8D8D8', 'description stays neutral gray')
h.eq(red.upcoming_color, 'FFFFFF', 'upcoming stays white')
h.eq(red.upcoming_description_color, 'BFBFBF', 'upcoming description stays light gray')
h.eq(red.compact_info_color, 'D8D8D8', 'compact info stays light gray')
h.eq(red.border_color, '000000', 'outline stays black')
h.ok(red.background_color ~= '000000', 'background gets accent tint')
h.ok(bgr_hex_to_luminance(red.background_color) < 0.2, 'tinted background stays dark')

-- KDE config parsing
local f = io.open(kde_file, 'w')
f:write('[Colors:Selection]\nBackgroundNormal=77,77,77\n\n[General]\nAccentColor=12,34,56\naccentColorFromWallpaper=true\n')
f:close()
h.eq(theme.read_kde_file(kde_file) ~= nil, true, 'read_kde_file parses fixture')
h.eq(theme.has_kde_source({theme_kdeglobals = kde_file}), true, 'KDE source detected')
h.eq(theme.has_kde_source({theme_kdeglobals = tmp .. '/missing'}), false, 'missing KDE source detected')
local info = theme.read_kde_file(kde_file)
h.ok(info ~= nil, 'kdeglobals read')
h.eq(info.accent[1], 12, 'KDE accent R')
h.eq(info.accent[2], 34, 'KDE accent G')
h.eq(info.accent[3], 56, 'KDE accent B')
h.eq(info.selection[1], 77, 'KDE selection R')
h.eq(info.selection[2], 77, 'KDE selection G')
h.eq(info.selection[3], 77, 'KDE selection B')

-- Controlled environment for resolve priorities
local real_getenv = os.getenv
local fake_env = {}
local real_home = real_getenv('HOME')
local real_xdg = real_getenv('XDG_CONFIG_HOME')
os.getenv = function(name)
   if name == 'HOME' then return tmp .. '/home' end
   if name == 'XDG_CONFIG_HOME' then return nil end
   if fake_env[name] ~= nil then return fake_env[name] end
   return nil
end

local config = {
   theme = 'auto',
   theme_accent = '',
   theme_env = 'MPV_EPG_TEST_ACCENT',
   theme_kdeglobals = kde_file,
}
theme.set_portal_runner(nil)

local pal, source = theme.resolve(config)
h.eq(source, 'kde', 'KDE AccentColor is used when no env/portal set')
h.eq(pal.title_color, theme.derive_palette({12, 34, 56}).title_color, 'KDE accent palette derived')

fake_env['MPV_EPG_TEST_ACCENT'] = '#102030'
pal, source = theme.resolve(config)
h.eq(source, 'env', 'environment accent overrides KDE')
h.eq(pal.title_color, theme.derive_palette({16, 32, 48}).title_color, 'env accent palette derived')
h.not_contains(theme.source_signature(config), 'kdeglobals', 'env signature excludes KDE content')

config.theme_accent = '#010203'
pal, source = theme.resolve(config)
h.eq(source, 'config', 'fixed theme_accent overrides env')
h.eq(pal.title_color, theme.derive_palette({1, 2, 3}).title_color, 'fixed accent palette derived')
config.theme_accent = ''
fake_env['MPV_EPG_TEST_ACCENT'] = nil

-- Portal accent has priority over KDE when a runner returns a colour
theme.set_portal_runner(function(args)
   h.eq(args[1], 'gdbus', 'portal runner calls gdbus')
   return '(<(0.0, 1.0, 0.5)>,)'
end)
pal, source = theme.resolve(config)
h.eq(source, 'portal', 'portal accent preferred over KDE')
h.eq(pal.title_color, theme.derive_palette({0, 255, 128}).title_color, 'portal accent palette derived')
h.eq(theme.query_portal_accent()[2], 255, 'portal fraction parsed')
theme.set_portal_runner(function() return 'garbage' end)
pal, source = theme.resolve(config)
h.eq(source, 'kde', 'invalid portal output falls back to KDE')
theme.set_portal_runner(nil)

-- Selection background is used if AccentColor is absent
local kde_file2 = tmp .. '/kde-no-accent'
local f2 = io.open(kde_file2, 'w')
f2:write('[Colors:Selection]\nBackgroundNormal=10,20,30\n')
f2:close()
config.theme_kdeglobals = kde_file2
fake_env['MPV_EPG_TEST_ACCENT'] = nil
pal, source = theme.resolve(config)
h.eq(source, 'kde-selection', 'selection background used as accent fallback')
h.eq(pal.title_color, theme.derive_palette({10, 20, 30}).title_color, 'selection accent palette derived')

-- Missing file / forced fallback yields the neutral palette
config.theme_kdeglobals = tmp .. '/missing'
pal, source = theme.resolve(config)
h.eq(source, 'fallback', 'missing KDE file falls back')
h.eq(pal.title_color, 'FFFFFF', 'fallback title used')
config.theme = 'fallback'
config.theme_kdeglobals = kde_file
pal, source = theme.resolve(config)
h.eq(source, 'fallback', 'theme=fallback ignores source files')
h.eq(theme.source_signature(config), 'fallback', 'fallback signature constant')

-- Applying palette, explicit overrides and change detection
local cfg = {}
for k, v in pairs(require('settings').defaults) do cfg[k] = v end
cfg.theme = 'auto'
cfg.theme_accent = ''
cfg.theme_env = 'MPV_EPG_TEST_ACCENT'
cfg.theme_kdeglobals = kde_file
local overrides = {title_color = '123456'}
local changed = theme.apply(cfg, overrides)
h.eq(changed, true, 'first apply changes config palette')
h.eq(cfg.title_color, '123456', 'explicit override wins for its key')
h.eq(cfg.clock_color, theme.derive_palette({12, 34, 56}).clock_color, 'non-overridden keys use palette')
changed = theme.apply(cfg, overrides)
h.eq(changed, false, 'repeated apply reports no change')

-- Changing the accent file changes signature and palette
local content_sig = theme.source_signature(cfg)
local f3 = io.open(kde_file, 'w')
f3:write('[General]\nAccentColor=200,100,50\n')
f3:close()
local new_sig = theme.source_signature(cfg)
h.ok(new_sig ~= content_sig, 'kdeglobals edit changes source signature')
changed = theme.apply(cfg, overrides)
h.eq(changed, true, 'accent edit reports palette change')
h.eq(cfg.title_color, '123456', 'explicit override survives accent change')
h.eq(cfg.clock_color, theme.derive_palette({200, 100, 50}).clock_color, 'other keys adopt new accent')

-- Watcher invokes callback only on actual palette change
fake_env['MPV_EPG_TEST_ACCENT'] = '#102030'
local watch_cfg = {}
for k, v in pairs(require('settings').defaults) do watch_cfg[k] = v end
watch_cfg.theme = 'auto'
watch_cfg.theme_accent = ''
watch_cfg.theme_env = 'MPV_EPG_TEST_ACCENT'
watch_cfg.theme_kdeglobals = tmp .. '/missing'
watch_cfg.theme_refresh_interval = 2
watch_cfg._theme_overrides = {}
theme.apply(watch_cfg, watch_cfg._theme_overrides)
local watch_cb, watch_seconds = nil, nil
local handle = theme.watch(watch_cfg, function(seconds, cb)
   watch_seconds = seconds
   watch_cb = cb
   return {}
end, function()
   watch_cfg._repaints = (watch_cfg._repaints or 0) + 1
end)
h.ok(handle ~= nil, 'watch registers timer')
h.eq(watch_seconds, 2, 'watch uses refresh interval')
h.eq(watch_cfg._repaints, nil, 'no repaint before change')
watch_cb()
h.eq(watch_cfg._repaints, nil, 'unchanged accent does not repaint')
fake_env['MPV_EPG_TEST_ACCENT'] = '#00FF00'
watch_cb()
h.eq(watch_cfg._repaints, 1, 'accent change triggers one repaint')
h.eq(watch_cfg.clock_color, theme.derive_palette({0, 255, 0}).clock_color,
     'watcher applies new accent palette')
watch_cb()
h.eq(watch_cfg._repaints, 1, 'same accent does not repaint again')
watch_cfg.theme = 'fallback'
h.eq(theme.watch(watch_cfg, function() return {} end, function() end), nil,
     'fallback theme registers no watcher')
fake_env['MPV_EPG_TEST_ACCENT'] = nil

os.getenv = real_getenv
theme.set_portal_runner(nil)
os.execute('rm -rf ' .. tmp)
h.report('test_theme', t0)
