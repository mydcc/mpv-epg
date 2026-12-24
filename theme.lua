-------------------------------------------------------------------------------
-- Dynamic color palette for mpv-epg.
-- Sources (highest priority first):
--   1. config.theme_accent ('#RRGGBB' or 'R,G,B')
--   2. environment variable named by config.theme_env
--   3. XDG desktop portal accent-color (via injected D-Bus runner)
--   4. KDE kdeglobals: [General] AccentColor, then [Colors:Selection] BackgroundNormal
--   5. neutral VLC-style fallback: white/gray text, black outline/background
-- Accent values are RGB; colours written back to config are ASS BGR hex.
-------------------------------------------------------------------------------
local M = {}

local WHITE = {255, 255, 255}
local BLACK = {0, 0, 0}

local function clamp(v)
   if v < 0 then return 0 end
   if v > 255 then return 255 end
   return math.floor(v + 0.5)
end

local function mix(c1, c2, t)
   return {
      c1[1] + (c2[1] - c1[1]) * t,
      c1[2] + (c2[2] - c1[2]) * t,
      c1[3] + (c2[3] - c1[3]) * t,
   }
end

function M.luminance(c)
   return (0.299 * c[1] + 0.587 * c[2] + 0.114 * c[3]) / 255
end

local function lighten_to(c, target)
   local lum = M.luminance(c)
   if lum >= target then
      return {c[1], c[2], c[3]}
   end
   local t = (target - lum) / (1 - lum)
   if t < 0 then t = 0 end
   if t > 1 then t = 1 end
   return mix(c, WHITE, t)
end

function M.rgb_to_bgr_hex(r, g, b)
   if type(r) == 'table' then
      r, g, b = r[1], r[2], r[3]
   end
   return string.format('%02X%02X%02X', clamp(b), clamp(g), clamp(r))
end

-- Accept '#RRGGBB', 'RRGGBB', '0xRRGGBB' or 'R,G,B' (decimal 0-255).
function M.parse_rgb(value)
   if type(value) ~= 'string' then
      return nil
   end
   local s = value:gsub('^%s+', ''):gsub('%s+$', '')
   if s == '' then
      return nil
   end
   local r, g, b = s:match('^(%d+)%s*,%s*(%d+)%s*,%s*(%d+)$')
   if r then
      r, g, b = tonumber(r), tonumber(g), tonumber(b)
      if r <= 255 and g <= 255 and b <= 255 then
         return {r, g, b}
      end
      return nil
   end
   s = s:gsub('^#', ''):gsub('^0[xX]', '')
   if #s == 6 and s:match('^%x%x%x%x%x%x$') then
      return {
         tonumber(s:sub(1, 2), 16),
         tonumber(s:sub(3, 4), 16),
         tonumber(s:sub(5, 6), 16),
      }
   end
   return nil
end

M.color_keys = {
   'title_color',
   'description_color',
   'upcoming_color',
   'upcoming_description_color',
   'tomorrow_prefix_color',
   'clock_color',
   'progress_bar_color',
   'background_color',
   'no_epg_color',
   'compact_title_color',
   'compact_info_color',
   'border_color',
   'message_text_color',
}

M.fallback_palette = {
   title_color = 'FFFFFF',
   description_color = 'D8D8D8',
   upcoming_color = 'FFFFFF',
   upcoming_description_color = 'BFBFBF',
   tomorrow_prefix_color = 'FFFFFF',
   clock_color = 'FFFFFF',
   progress_bar_color = 'FFFFFF',
   background_color = '000000',
   no_epg_color = 'FFFFFF',
   compact_title_color = 'FFFFFF',
   compact_info_color = 'D8D8D8',
   border_color = '000000',
   message_text_color = 'FFFFFF',
}

function M.derive_palette(accent)
   local text = lighten_to(accent, 0.78)
   local text_hex = M.rgb_to_bgr_hex(text)
   local background = mix(accent, BLACK, 0.82)
   return {
      title_color = text_hex,
      description_color = 'D8D8D8',
      upcoming_color = 'FFFFFF',
      upcoming_description_color = 'BFBFBF',
      tomorrow_prefix_color = text_hex,
      clock_color = text_hex,
      progress_bar_color = text_hex,
      background_color = M.rgb_to_bgr_hex(background),
      no_epg_color = text_hex,
      compact_title_color = text_hex,
      compact_info_color = 'D8D8D8',
      border_color = '000000',
      message_text_color = text_hex,
   }
end

function M.kde_paths(config)
   local paths = {}
   if config and type(config.theme_kdeglobals) == 'string' and config.theme_kdeglobals ~= '' then
      paths[#paths + 1] = config.theme_kdeglobals
      return paths
   end
   local xdg = os.getenv('XDG_CONFIG_HOME')
   if xdg and xdg ~= '' then
      paths[#paths + 1] = xdg .. '/kdeglobals'
   end
   local home = os.getenv('HOME')
   if home and home ~= '' then
      paths[#paths + 1] = home .. '/.config/kdeglobals'
   end
   return paths
end

function M.read_kde_file(path)
   local file = io.open(path, 'r')
   if not file then
      return nil
   end
   local content = file:read('*all')
   file:close()
   if not content then
      return nil
   end
   local info = {path = path, content = content}
   local section = nil
   for line in content:gmatch('[^\r\n]+') do
      local sec = line:match('^%s*%[([^%]]+)%]%s*$')
      if sec then
         section = sec
      else
         local key, value = line:match('^%s*([^=]-)%s*=(.*)$')
         if key and value then
            key = key:gsub('%s+$', ''):lower()
            if section == 'General' and key == 'accentcolor' then
               info.accent = M.parse_rgb(value)
            elseif section == 'Colors:Selection' and key == 'backgroundnormal' then
               info.selection = M.parse_rgb(value)
            end
         end
      end
   end
   return info
end

local function read_kde(config)
   local first_info = nil
   for _, path in ipairs(M.kde_paths(config)) do
      local info = M.read_kde_file(path)
      if info and not first_info then
         first_info = info
      end
      if info and (info.accent or info.selection) then
         return info
      end
   end
   return first_info
end

function M.has_kde_source(config)
   for _, path in ipairs(M.kde_paths(config)) do
      local file = io.open(path, 'r')
      if file then
         file:close()
         return true
      end
   end
   return false
end

local portal_runner = nil

-- Runner receives an argv table and returns stdout on success or nil.
function M.set_portal_runner(fn)
   portal_runner = fn
end

function M.subprocess_portal_runner(utils)
   return function(args)
      if package.config:sub(1, 1) ~= '/' then
         return nil
      end
      local ok, res = pcall(utils.subprocess, {
         args = args,
         capture_stdout = true,
         capture_size = 65536,
         cancellable = false,
      })
      if ok and res and res.status == 0 then
         return res.stdout
      end
      return nil
   end
end

-- Poll accent sources; call on_change only when the palette actually changed.
-- add_timer is mp.add_periodic_timer or a compatible test stub.
function M.watch(config, add_timer, on_change)
   local refresh_interval = tonumber(config.theme_refresh_interval) or 0
   if config.theme == 'fallback' or refresh_interval <= 0 then
      return nil
   end
   local signature = M.source_signature(config)
   local portal_interval = tonumber(config.theme_portal_interval) or 15
   local elapsed_portal = 0
   return add_timer(refresh_interval, function()
      local sig = M.source_signature(config)
      elapsed_portal = elapsed_portal + refresh_interval
      -- KDE file changes already trigger via signature; poll portal for other desktops.
      local check_portal = portal_interval > 0 and elapsed_portal >= portal_interval
          and not M.has_kde_source(config)
      if sig ~= signature or check_portal then
         if sig ~= signature then
            signature = sig
         end
         if check_portal then
            elapsed_portal = 0
         end
         local changed = M.apply(config, config._theme_overrides)
         if changed and on_change then
            on_change()
         end
      end
   end)
end

function M.query_portal_accent()
   if not portal_runner then
      return nil
   end
   local ok, out = pcall(portal_runner, {
      'gdbus', 'call', '--session',
      '--dest', 'org.freedesktop.portal.Desktop',
      '--object-path', '/org/freedesktop/portal/desktop',
      '--method', 'org.freedesktop.portal.Settings.Read',
      'org.freedesktop.appearance', 'accent-color',
   })
   if not ok or type(out) ~= 'string' then
      return nil
   end
   local vals = {}
   for v in out:gmatch('%d+%.%d+') do
      vals[#vals + 1] = tonumber(v)
      if #vals == 3 then break end
   end
   if #vals < 3 then
      return nil
   end
   for i = 1, 3 do
      if vals[i] < 0 or vals[i] > 1.001 then
         return nil
      end
   end
   return {clamp(vals[1] * 255), clamp(vals[2] * 255), clamp(vals[3] * 255)}
end

-- Cheap change detector for polling; avoids spawning D-Bus on every tick.
function M.source_signature(config)
   if config.theme == 'fallback' then
      return 'fallback'
   end
   local direct = M.parse_rgb(config.theme_accent or '')
   if direct then
      return 'accent:' .. M.rgb_to_bgr_hex(direct)
   end
   local env_name = config.theme_env or ''
   if env_name ~= '' then
      local env_rgb = M.parse_rgb(os.getenv(env_name) or '')
      if env_rgb then
         return 'env:' .. env_name .. ':' .. M.rgb_to_bgr_hex(env_rgb)
      end
   end
   local info = read_kde(config)
   return 'kde:' .. tostring(config.theme_kdeglobals or '') .. ':' ..
          (info and info.content or '')
end

function M.resolve(config)
   if config.theme == 'fallback' then
      return M.fallback_palette, 'fallback'
   end
   local direct = M.parse_rgb(config.theme_accent or '')
   if direct then
      return M.derive_palette(direct), 'config'
   end
   local env_name = config.theme_env or ''
   if env_name ~= '' then
      local env_rgb = M.parse_rgb(os.getenv(env_name) or '')
      if env_rgb then
         return M.derive_palette(env_rgb), 'env'
      end
   end
   local portal_rgb = M.query_portal_accent()
   if portal_rgb then
      return M.derive_palette(portal_rgb), 'portal'
   end
   local info = read_kde(config)
   if info and info.accent then
      return M.derive_palette(info.accent), 'kde'
   end
   if info and info.selection then
      return M.derive_palette(info.selection), 'kde-selection'
   end
   return M.fallback_palette, 'fallback'
end

-- Apply resolved palette to config; explicit config.lua colors in overrides win.
-- Returns changed (boolean) and source name.
function M.apply(config, overrides)
   local palette, source = M.resolve(config)
   local changed = false
   for _, key in ipairs(M.color_keys) do
      local value = palette[key]
      if overrides and overrides[key] ~= nil then
         value = overrides[key]
      end
      if value ~= nil and config[key] ~= value then
         config[key] = value
         changed = true
      end
   end
   return changed, source
end

return M
