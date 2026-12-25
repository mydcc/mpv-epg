-------------------------------------------------------------------------------
-- OSD overlay helpers: info messages, progress bar, clock and background
-------------------------------------------------------------------------------
local ass = require 'ass'
local layout = require 'layout'
local util = require 'util'

local MODE_COMPACT = 4

local function round(v)
   return math.floor(v + 0.5)
end

local M = {}

function M.new(deps)
   local self = {
      mp = deps.mp,
      assdraw = deps.assdraw,
      mp_msg = deps.mp_msg,
      config = deps.config,
      msg_text = deps.msg_text,
   }
   self.ov = self.mp.create_osd_overlay('ass-events')
   self.ass = self.assdraw.ass_new()

   -- Show information message in overlay UI and terminal
   function self:message(msg)
       local w, h = self.mp.get_osd_size()
       if w and w > 0 then
          local text = ass.sanitize(msg or '???'):gsub('[%c]', ' ')
          local m = layout.metrics(self.config, w, h)
          local bg_h = round((tonumber(self.config.background_for_info) or 25) * m.scale)
          if bg_h < 1 then bg_h = 1 end
          self.ass.text = ''
          self.ov:remove()
          self.mp.set_osd_ass(0, 0, '')
          self.mp_msg.info('mpv-epg: ', text)
          self.ass:new_event() --------------- progress bar background
          self.ass:pos(0, 0) -----------------
          self.ass:append('{\\bord' .. m.border_w .. '}') ------- border size
          self.ass:append('{\\1a&80&}') ------ alpha
          self.ass:append('{\\1c&' .. self.config.background_color .. '&}') -- background color
          self.ass:append('{\\3c&' .. self.config.border_color .. '&}') -- border color
          self.ass:draw_start() --------------
          self.ass:round_rect_cw(0, 2, w, bg_h, 0)
          self.ass:draw_stop()----------------

          self.ass:new_event() --------------- progress bar background
          self.ass:append('{\\an8}') --------- text align
          self.ass:append('{\\q0}') ---------- text wrap mode
          self.ass:append('{\\bord' .. m.border_w .. '}') ------- border size
          self.ass:append('{\\shad0}') ------- shadow
          self.ass:append('{\\1c&' .. self.config.message_text_color .. '&}') -- text color
          self.ass:append('{\\3c&' .. self.config.border_color .. '&}') -- border color
          self.ass:append('{\\fs' .. m.message_font .. '\\b1}') ---- font size
          self.ass:append(text)
          self.mp.set_osd_ass(0, 0, self.ass.text)
          self.ass.text = ''
       end
   end

   -- Rendered width of one line of text in OSD pixels, measured by libass.
   -- Returns nil when mpv cannot tell, so callers fall back to an estimate.
   -- Bounds are clipped to the canvas, so wide text is measured scaled down.
   function self:text_width(text, size, bold, border, res_w, res_h)
      if not (res_w and res_w > 0 and res_h and res_h > 0) then
         return nil
      end
      if not self.measure then
         self.measure = self.mp.create_osd_overlay('ass-events')
         self.measure.hidden = true
         self.measure.compute_bounds = true
      end
      for _, divisor in ipairs({1, 4, 16}) do
         local font = math.max(1, math.floor(size / divisor))
         self.measure.res_x, self.measure.res_y = res_w, res_h
         self.measure.data = string.format(
            '{\\an7\\pos(0,0)\\q2\\bord%d\\b%d\\fs%d}%s',
            border, bold and 1 or 0, font, text)
         local r = self.measure:update()
         if type(r) ~= 'table' or not r.x0 or not r.x1 then
            return nil
         end
         if r.x1 < res_w - 1 then
            return (r.x1 - r.x0) * size / font
         end
      end
      return nil
   end

   -- Show progress bar and actual system time.
   -- state = { start, stop, mode } for EPG wall-clock bounds, or
   -- { percent, duration, chapters, mode } for a normal video. Chapters
   -- are tick marks at their start times; live streams pass percent = 0
   -- and draw the empty track only.
   -- Compact mode draws the top progress bar and clock without the
   -- full-screen darkness background.
   function self:progress_bar(state)
      local config = self.config
      self.ass = self.assdraw.ass_new()
      local percent
      if state.percent ~= nil then
         percent = tonumber(state.percent) or 0
      elseif state.start == 0 or state.stop == 0 or not state.start or not state.stop then
         return 0
      else
         local today_long = os.date('%Y%m%d%H%M')
         percent = util.calculatePercentage(state.start, state.stop, today_long)
      end
      if tonumber(percent) > 100 then
         percent = 100
      end
      if tonumber(percent) < 0 then
         percent = 0
      end
      local compact = (state.mode == MODE_COMPACT)
      local w, h = self.mp.get_osd_size()
      if w and w > 0 then
        local m = layout.metrics(config, w, h)
        local bg_height = h
        if state.mode == 3 then  -- light mode
            bg_height = math.floor(h * config.background_for_light)
        end
        if config.background and not compact then
        self.ass:new_event() --------------- darkness background
        self.ass:pos(0, 0) ----------------- darkness background pose
        self.ass:append('{\\bord' .. math.max(1, round(2 * m.scale)) .. '}') ------- border size
        self.ass:append('{\\shad0}') ------- shadow
        self.ass:append('{\\1a&' .. config.background_opacity .. '&}') ------ alpha
        self.ass:append('{\\1c&' .. config.background_color .. '&}') -- background color
        self.ass:append('{\\3c&' .. config.border_color .. '&}') -- border color
        self.ass:draw_start()---------------
        self.ass:round_rect_cw(0, 0, w, bg_height, math.max(1, round(2 * m.scale)))
        self.ass:draw_stop() ---------------
        end
        local x1 = m.margin
        local x2 = w - m.margin
        if x2 > x1 then
          local y1 = m.bar_y
          local y2 = m.bar_y + m.bar_h
          local shape_border = math.max(1, round(2 * m.scale))
          local radius = math.max(1, round(m.bar_h / 2))
          self.ass:new_event() --------------- progress bar background
          self.ass:pos(0, 0)
          self.ass:append('{\\bord' .. shape_border .. '}') ------- border size
          self.ass:append('{\\shad0}') ------- shadow
          self.ass:append('{\\1c&' .. config.background_color .. '&}') -- background color
          self.ass:append('{\\3c&' .. config.border_color .. '&}') -- border color
          self.ass:append('{\\1a&80&}') ------ alpha
          self.ass:draw_start() --------------
          self.ass:round_rect_cw(x1, y1, x2, y2, radius)
          self.ass:draw_stop() ---------------

          local inset = math.max(1, round(m.scale))
          local fill_y1 = y1 + inset
          local fill_y2 = y2 - inset
          local fill_x1 = x1 + inset
          local full_w = (x2 - x1) - 2 * inset
          local fill_w = math.max(0, math.floor(full_w * percent / 100))
          if fill_w > 0 and fill_y2 > fill_y1 then
            self.ass:new_event() --------------- progress bar
            self.ass:pos(0, 0)
            self.ass:append('{\\bord0}') ------- border size
            self.ass:append('{\\shad0}') ------- shadow
            self.ass:append('{\\1a&0&}') ------- alpha
            self.ass:append('{\\1c&' .. config.progress_bar_color .. '&}') -- bar color
            self.ass:draw_start() --------------
            self.ass:rect_cw(fill_x1, fill_y1, fill_x1 + fill_w, fill_y2)
            self.ass:draw_stop() ---------------
          end
          local duration = tonumber(state.duration)
          if type(state.chapters) == 'table' and duration and duration > 0
             and full_w > 0 then
             local tick_w = math.max(1, round(2 * m.scale))
             for _, ch in ipairs(state.chapters) do
                local t = tonumber(ch.time or ch.start_time or ch.start)
                if t and t > 0 and t < duration then
                   local tick_x = fill_x1 + math.floor(full_w * t / duration)
                   self.ass:new_event() ----------- chapter tick
                   self.ass:pos(0, 0)
                   self.ass:append('{\\bord0}') ------- border size
                   self.ass:append('{\\shad0}') ------- shadow
                   self.ass:append('{\\1a&0&}') ------- alpha
                   self.ass:append('{\\1c&' .. config.title_color .. '&}')
                   self.ass:draw_start() ----------
                   self.ass:rect_cw(tick_x, y1, tick_x + tick_w, y2)
                   self.ass:draw_stop() -----------
                end
             end
          end
        end
        if config.clock then
        self.ass:new_event() --------------- clock
        self.ass:append('{\\an9}')
        self.ass:pos(m.right_x, m.clock_y) ------------
        local bold = config.clock_bold and 1 or 0
        local clock_border = compact and m.compact_border_w or m.border_w
        self.ass:append('{\\bord' .. clock_border .. '}') ------- border size
        self.ass:append('{\\shad0}') ------- shadow
        self.ass:append('{\\fs' .. m.fonts.clock .. '\\b' .. bold .. '}') ---- font-size
        self.ass:append('{\\1c&' .. config.clock_color .. '&}') -- clock color
        self.ass:append('{\\3c&' .. config.border_color .. '&}') -- border color
        self.ass:append(os.date('%H:%M')) --
        end
      end
      return percent
   end

   function self:set_osd_text()
      local w, h = self.mp.get_osd_size()
      self.mp.set_osd_ass(w, h, self.ass.text)
   end

   function self:clear()
      self.ov:remove()
      self.ass.text = ''
      self.mp.set_osd_ass(0, 0, '')
   end

   return self
end

return M
