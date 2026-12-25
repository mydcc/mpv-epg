-------------------------------------------------------------------------------
-- Shared layout metrics. One scale from window height and font_size drives the
-- improved guide, compact overlay and OSD so every size, margin and line
-- height matches.
-------------------------------------------------------------------------------
local M = {}

local REF_HEIGHT = 1080
local REF_FONT = 19
local LINE_HEIGHT = 1.25
local MIN_FONT = 6
local MAX_FONT = 48

local function round(v)
   return math.floor(v + 0.5)
end

function M.metrics(config, w, h)
   w = tonumber(w) or 1920
   h = tonumber(h) or 1080
   if w <= 0 then w = 1920 end
   if h <= 0 then h = 1080 end
   local font = tonumber(config and config.font_size)
   if not font or font ~= font or font == math.huge or font == -math.huge
      or font <= 0 then
      font = REF_FONT
   end
   if font < MIN_FONT then font = MIN_FONT end
   if font > MAX_FONT then font = MAX_FONT end
   local scale = (h / REF_HEIGHT) * (font / REF_FONT)
   local function px(v)
      local x = round(v * scale)
      if x < 1 then x = 1 end
      return x
   end
   local function line(font_px)
      local x = round(font_px * LINE_HEIGHT)
      if x < 1 then x = 1 end
      return x
   end
   local title_px = px(51)
   local compact_title_px = px(45)
   local compact_info_px = px(27)
   local clock_px = round(compact_title_px * 1.2)
   local fonts = {
      title = title_px,
      body = px(30),
      up_title = px(36),
      day = px(30),
      footer = px(30),
      clock = clock_px,
      compact_title = compact_title_px,
      compact_info = compact_info_px,
   }
   local m = {
      scale = scale,
      w = w,
      h = h,
      fonts = fonts,
      margin = px(58),
      compact_margin = px(36),
      hero_y = px(58),
      pad_y = px(9),
      pad_x = px(14),
      accent_w = px(7),
      gap = px(10),
      hero_gap = px(4),
      desc_gap = px(2),
      row_gap = px(3),
      day_gap = px(2),
      footer_gap = px(16),
      border_w = px(1),
      compact_border_w = px(2),
      rule_h = px(1),
      bar_y = px(8),
      bar_h = px(6),
      clock_y = px(16),
      message_font = px(15),
   }
   m.clock_w = round(fonts.clock * 3)
   m.compact_title_line = line(fonts.compact_title)
   m.compact_info_line = line(fonts.compact_info)
   m.text_x = m.margin + m.accent_w + m.pad_x
   m.right_x = w - m.margin - m.pad_x
   m.hero_right = w - m.margin
   m.hero_text_x = m.text_x
   m.hero_content_w = math.max(1, m.hero_right - m.hero_text_x - m.pad_x)
   m.meta_font = fonts.body
   m.meta_line = line(fonts.body)
   m.title_line = line(fonts.title)
   m.desc_line = line(fonts.body)
   m.up_title_line = line(fonts.up_title)
   m.up_time_line = line(fonts.body)
   m.day_line = line(fonts.day)
   m.footer_line = line(fonts.footer)
   m.footer_y = h - m.margin
   m.bottom_limit = h - m.margin - m.footer_line - m.footer_gap
   m.time_w = px(206)
   m.time_x = m.text_x
   m.content_x = m.time_x + m.time_w + m.gap
   m.content_w = math.max(1, m.right_x - m.content_x)
   m.title_char_ratio = 0.68
   m.compact_title_char_ratio = 0.58
   m.body_char_ratio = 0.52
   m.meta_char_ratio = 0.62
   m.max_hero_title_chars = math.max(1,
      math.floor(m.hero_content_w / (fonts.title * m.title_char_ratio)))
   m.max_hero_desc_chars = math.max(1,
      math.floor(m.hero_content_w / (fonts.body * m.body_char_ratio)))
   m.max_up_title_chars = math.max(1,
      math.floor(m.content_w / (fonts.up_title * m.title_char_ratio)))
   m.max_up_desc_chars = math.max(1,
      math.floor(m.content_w / (fonts.body * m.body_char_ratio)))
   m.max_time_chars = math.max(1,
      math.floor(m.time_w / (fonts.body * 0.58)))
   return m
end

return M
