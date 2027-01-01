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
h.eq(config.cache_file_head, 'mpv-epg-CACHE2', 'cache header')
h.eq(config.auto_cache_refresh, true, 'background EPG refresh enabled by default')
h.eq(config.theme, 'auto', 'default theme auto')
h.eq(config.theme_refresh_interval, 2, 'default theme refresh interval')
h.eq(config.theme_env, 'MPV_EPG_ACCENT', 'default accent env var')
h.eq(config.logo_enabled, true, 'channel logos enabled by default')
h.eq(config.logo_cache_dir, '', 'default logo cache dir empty (resolved automatically)')
h.eq(config.key_guide_toggle, 'TAB', 'key TAB: full guide on/off')
h.eq(config.key_show_now, 'c', 'key c: compact now playing')
h.eq(config.key_page_prev, 'UP', 'key UP: previous page (modal)')
h.eq(config.key_page_next, 'DOWN', 'key DOWN: next page (modal)')
h.eq(config.key_wheel_prev, 'WHEEL_UP', 'wheel up: previous page (modal)')
h.eq(config.key_wheel_next, 'WHEEL_DOWN', 'wheel down: next page (modal)')
h.eq(config.key_update_epg, 'F5', 'key F5: refresh EPG')
h.eq(config.key_preload_epg, 'F6', 'key F6: preload EPG caches')
h.eq(config.key_help, 'F1', 'key F1: help')
h.eq(config.key_close_program, 'esc', 'key esc: close overlay')
h.ok(type(config.title_color) == 'string' and #config.title_color == 6,
     'resolved title color is six hex digits')
h.ok(type(msgs) == 'table' and type(msgs.tomorrow) == 'string', 'messages available')
h.eq(config.language, 'auto', 'language defaults to auto')
h.eq(config.font_size, 19, 'single font size default')
h.eq(settings.defaults.compact_margin, nil, 'no separate compact margin key')
h.eq(settings.defaults.compact_title_size, nil, 'no separate compact title size key')
h.eq(settings.defaults.compact_info_size, nil, 'no separate compact info size key')
h.eq(settings.defaults.title_size, nil, 'no separate guide title size key')
h.eq(settings.defaults.upcoming_title_size, nil, 'no separate upcoming title size key')
h.eq(settings.defaults.description_size, nil, 'no separate description size key')
h.eq(settings.defaults.no_epg_size, nil, 'no separate no-epg size key')
h.eq(settings.defaults.compact_title_color, nil, 'no separate compact title color key')
h.eq(settings.defaults.compact_info_color, nil, 'no separate compact info color key')
h.eq(package.loaded['config'].title_color, nil,
     'shipped config.lua leaves colors to dynamic theme')
h.eq(settings.defaults.key_update_epg, 'F5', 'built-in default F5')
h.eq(settings.defaults.key_show_now, 'c', 'built-in default c')
h.eq(settings.defaults.key_guide_toggle, 'TAB', 'built-in guide toggle TAB')
h.ok(type(settings.defaults) == 'table', 'settings exposes defaults')
for name, key in pairs({key_channel_prev = 'LEFT', key_channel_next = 'RIGHT',
      key_channel_play = 'ENTER', key_guide_home = 'HOME',
      key_jump_prev = 'PGUP', key_jump_next = 'PGDWN'}) do
   h.eq(settings.defaults[name], key, 'built-in default ' .. name)
   h.eq(config[name], key, 'shipped config ' .. name)
end

-- Overrides from config.lua, unknown keys ignored
local real_config = package.loaded['config']
package.loaded['config'] = {
   compact_position = 'bottom_right',
   auto_show_mode = 2,
   unknown_key = 'ignored',
   cache_file_head = 'ignored-too',
}
local merged = settings.load(mp_msg)
h.eq(merged.compact_position, 'bottom_right', 'user compact_position override')
h.eq(merged.auto_show_mode, 2, 'user auto_show_mode override')
h.eq(merged.unknown_key, nil, 'unknown config keys ignored')
h.eq(merged.cache_file_head, 'mpv-epg-CACHE2', 'cache header not overridable')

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

-- Explicit language selection and message tables
package.loaded['config'] = { language = 'en' }
local cfg_en, msgs_en = settings.load(mp_msg)
h.eq(cfg_en.language, 'en', 'language override en kept')
h.eq(msgs_en.tomorrow, 'Tomorrow', 'English messages selected')
h.eq(msgs_en.day_today, 'Today', 'English today label')
h.eq(msgs_en.hint_scroll, 'scroll', 'English scroll hint')
package.loaded['config'] = { language = 'de' }
local cfg_de, msgs_de = settings.load(mp_msg)
h.eq(cfg_de.language, 'de', 'language override de kept')
h.eq(msgs_de.tomorrow, 'Morgen', 'German messages selected')
h.eq(msgs_de.day_today, 'Heute', 'German today label')
h.eq(msgs_de.no_desctiption, 'Keine Beschreibung', 'German no-description text')
h.eq(msgs_de.hint_scroll, 'blättern', 'German scroll hint')

-- script-opts layer: ~~/script-opts/mpv-epg.conf and --script-opts=mpv-epg-*
-- Stubs mp.options with the real mpv 0.42 semantics: booleans coerce
-- "no"/"false" to false, numbers coerce numeric strings, strings stay raw
-- (including ""), unknown keys are ignored, the table is mutated in place.
local read_identifiers = {}
local stub_conf = {
   compact_position = 'top_right',
   font_size = '31',
   auto_show_program = 'no',
   key_update_epg = '',
   theme = 'fallback',
   title_color = '123456',
   cache_file_head = 'HACK',
   unknown_thing = '1',
}
package.loaded['mp.options'] = nil
package.preload['mp.options'] = function()
   return {
      read_options = function(opts, identifier)
         read_identifiers[#read_identifiers + 1] = identifier
         local conf = stub_conf
         for name, raw in pairs(conf) do
            local def = opts[name]
            if def ~= nil then
               if type(def) == 'boolean' then
                  opts[name] = not (raw == 'no' or raw == 'false')
               elseif type(def) == 'number' then
                  opts[name] = tonumber(raw) or def
               else
                  opts[name] = raw
               end
            end
         end
      end,
   }
end

package.loaded['config'] = {
   compact_position = 'bottom_right', font_size = 20,
   key_update_epg = 'F9', auto_show_program = true,
   theme = 'auto', title_color = 'ABCDEF',
}
local so_cfg = settings.load(mp_msg)
h.eq(read_identifiers[1], 'mpv-epg', 'script-opts read with identifier mpv-epg')
h.eq(so_cfg.compact_position, 'top_right', 'script-opts overrides config.lua')
h.eq(so_cfg.font_size, 31, 'numeric script-opts value coerced')
h.eq(so_cfg.auto_show_program, false, 'boolean script-opts value coerced')
h.eq(so_cfg.key_update_epg, '', 'empty string survives (binding disabled)')
h.eq(so_cfg.unknown_thing, nil, 'unknown script-opts keys ignored')
h.eq(so_cfg.cache_file_head, 'mpv-epg-CACHE2', 'cache header not overridable')
h.eq(so_cfg._theme_overrides.title_color, '123456', 'script-opts color recorded for theme')
h.eq(so_cfg._theme_overrides.theme, 'fallback', 'script-opts theme recorded')
h.eq(so_cfg.title_color, '123456', 'script-opts color applied through theme')

-- Type poisoning: config.lua values with the wrong Lua type (the
-- documented boolean hotkey disable) must not change how script-opts
-- values are parsed; the template handed to read_options is normalized
-- to each default's type before mpv sees it.
package.loaded['config'] = {
   key_show_now = false, font_size = '22', auto_show_program = false,
}
stub_conf = { key_show_now = 'c', font_size = '26', auto_show_program = 'yes' }
local poison_cfg = settings.load(mp_msg)
h.eq(poison_cfg.key_show_now, 'c', 'script-opts re-enables hotkey disabled in config.lua')
h.eq(poison_cfg.font_size, 26, 'script-opts number wins over string config value')
h.eq(poison_cfg.auto_show_program, true, 'script-opts yes coerced to true')

-- Untouched keys keep their config.lua value (incl. boolean disable)
stub_conf = {}
local untouched_cfg = settings.load(mp_msg)
h.eq(untouched_cfg.key_show_now, false, 'config.lua hotkey disable survives empty script-opts')

-- Without mp.options (plain LuaJIT harness) the loader still works and
-- the config.lua layer still applies
package.loaded['config'] = { language = 'de', compact_position = 'bottom_right' }
package.preload['mp.options'] = nil
package.loaded['mp.options'] = nil
local plain_cfg, plain_msgs = settings.load(mp_msg)
h.eq(plain_cfg.compact_position, 'bottom_right', 'config.lua layer applies without mp.options')
h.eq(plain_msgs.tomorrow, 'Morgen', 'german messages without mp.options')

package.loaded['config'] = real_config
h.report('test_config', t0)
