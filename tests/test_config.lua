local h = require 'tests.helper'
local t0 = h.checks
local settings = require 'settings'

local warnings = {}
local mp_msg = {warn = function(...) warnings[#warnings + 1] = table.concat({...}, '') end}

-- Real single config.lua shipped with the project
package.loaded['config'] = nil
local config, msgs = settings.load(mp_msg)
h.eq(config.auto_show_mode, 4, 'default auto_show_mode is compact')
h.eq(config.compact_position, 'top_left', 'default compact position')
h.eq(config.compact_margin, 24, 'default compact margin')
h.eq(config.cache_file_head, 'mpv-epg-CACHE', 'cache header')
h.eq(config.auto_show_details, 2, 'auto details default')
h.eq(config.manual_show_details, 2, 'manual details default')
h.eq(config.auto_cache_refresh, true, 'background EPG refresh enabled by default')
h.eq(config.theme, 'auto', 'default theme auto')
h.eq(config.theme_refresh_interval, 2, 'default theme refresh interval')
h.eq(config.theme_env, 'MPV_EPG_ACCENT', 'default accent env var')
h.eq(config.logo_enabled, true, 'channel logos enabled by default')
h.eq(config.logo_cache_dir, '', 'default logo cache dir empty (resolved automatically)')
h.eq(config.key_show_program, 'h', 'key h: full guide')
h.eq(config.key_show_toggle, 'y', 'key y: toggle full guide')
h.eq(config.key_show_now, 'c', 'key c: compact now playing')
h.eq(config.key_scroll_program, 'n', 'key n: next programme')
h.eq(config.key_scroll_back_program, 'k', 'key k: previous programme')
h.eq(config.key_update_epg, 'F5', 'key F5: refresh EPG')
h.eq(config.key_preload_epg, 'F6', 'key F6: preload EPG caches')
h.eq(config.key_help, 'F1', 'key F1: help')
h.eq(config.key_close_program, 'esc', 'key esc: close overlay')
h.ok(type(config.title_color) == 'string' and #config.title_color == 6,
     'resolved title color is six hex digits')
h.ok(type(msgs) == 'table' and msgs.tomorrow == 'Tomorrow', 'english messages available')
h.eq(package.loaded['config'].title_color, nil,
     'shipped config.lua leaves colors to dynamic theme')
h.eq(settings.defaults.key_update_epg, 'F5', 'built-in default F5')
h.eq(settings.defaults.key_show_now, 'c', 'built-in default c')
h.ok(type(settings.defaults) == 'table', 'settings exposes defaults')

-- Overrides from config.lua, unknown keys ignored, invalid details clamped
local real_config = package.loaded['config']
package.loaded['config'] = {
   compact_position = 'bottom_right',
   auto_show_mode = 2,
   auto_show_details = 0,
   manual_show_details = -3,
   unknown_key = 'ignored',
   cache_file_head = 'ignored-too',
}
local merged = settings.load(mp_msg)
h.eq(merged.compact_position, 'bottom_right', 'user compact_position override')
h.eq(merged.auto_show_mode, 2, 'user auto_show_mode override')
h.eq(merged.auto_show_details, 1, 'auto_show_details clamped to >= 1')
h.eq(merged.manual_show_details, 1, 'manual_show_details clamped to >= 1')
h.eq(merged.unknown_key, nil, 'unknown config keys ignored')
h.eq(merged.cache_file_head, 'mpv-epg-CACHE', 'cache header not overridable')

-- Forced fallback palette and explicit per-key color override
package.loaded['config'] = { theme = 'fallback' }
local fallback_cfg = settings.load(mp_msg)
h.eq(fallback_cfg.title_color, 'FFFFFF', 'fallback title white')
h.eq(fallback_cfg.description_color, 'D8D8D8', 'fallback description light gray')
h.eq(fallback_cfg.background_color, '000000', 'fallback background black')
h.eq(fallback_cfg.border_color, '000000', 'fallback border black')
h.eq(fallback_cfg.message_text_color, 'FFFFFF', 'fallback message text white')
h.eq(fallback_cfg._theme_overrides.theme, 'fallback', 'overrides tracked for theme reload')

package.loaded['config'] = { theme = 'fallback', title_color = '123456' }
local override_cfg = settings.load(mp_msg)
h.eq(override_cfg.title_color, '123456', 'explicit config.lua color overrides palette')
h.eq(override_cfg.description_color, 'D8D8D8', 'other colors still come from palette')

package.loaded['config'] = real_config
h.report('test_config', t0)
