-------------------------------------------------------------------------------
-- OSD overlay helpers: info messages, progress bar, clock and background
-------------------------------------------------------------------------------
local util = require 'util'

local MODE_COMPACT = 4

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
       local w = self.mp.get_osd_size()
       if w and w > 0 then
          self.ass.text = ''
          self.ov:remove()
          self.mp.set_osd_ass(0, 0, '')
          self.mp_msg.info('mpv-epg: ', msg or '???')
          self.ass:new_event() --------------- progress bar background
          self.ass:pos(0, 0) -----------------
          self.ass:append('{\\bord2}') ------- border size
          self.ass:append('{\\1a&80&}') ------ alpha
          self.ass:append('{\\1c&' .. self.config.background_color .. '&}') -- background color
          self.ass:append('{\\3c&' .. self.config.border_color .. '&}') -- border color
          self.ass:append('{\\1a&80&}') ------ alpha
          self.ass:draw_start() --------------
          self.ass:round_rect_cw(0, 2, w, self.config.background_for_info, 0)
          self.ass:draw_stop()----------------

          self.ass:new_event() --------------- progress bar background
          self.ass:append('{\\an8}') --------- text align
          self.ass:append('{\\q0}') ---------- text wrap mode
          self.ass:append('{\\bord2}') ------- border size
          self.ass:append('{\\shad0}') ------- shadow
          self.ass:append('{\\1c&' .. self.config.message_text_color .. '&}') -- text color
          self.ass:append('{\\3c&' .. self.config.border_color .. '&}') -- border color
          self.ass:append('{\\fs15\\b1}') ---- font size
          self.ass:append(msg or '???')
          self.mp.set_osd_ass(0, 0, self.ass.text)
          self.ass.text = ''
       end
   end

   -- Show progress bar and actual system time.
   -- state = { start, stop, mode }
   -- Compact mode keeps the OSD clear so the video stays unobstructed.
   function self:progress_bar(state)
      local config = self.config
      self.ass = self.assdraw.ass_new()
      if state.start == 0 or state.stop == 0 or not state.start or not state.stop then
         return 0
      end
      local progstart  = state.start
      local progstop   = state.stop
      local today_long = os.date('%Y%m%d%H%M')
      local percent = util.calculatePercentage(progstart, progstop, today_long)
      if tonumber(percent) > 100 then
         percent = 100
      end
      if state.mode == MODE_COMPACT then
         return percent
      end
      local w, h = self.mp.get_osd_size()
      local p = ((w - 14) / 100) * percent
      local bg_height = h
      if state.mode == 3 then  -- light mode
          bg_height = math.floor(h * config.background_for_light)
      end
      if w and w > 0 then
        if config.background then
        self.ass:new_event() --------------- darkness background
        self.ass:pos(0, 0) ----------------- darkness background pose
        self.ass:append('{\\bord2}') ------- border size
        self.ass:append('{\\shad0}') ------- shadow
        self.ass:append('{\\1a&' .. config.background_opacity .. '&}') ------ alpha
        self.ass:append('{\\1c&' .. config.background_color .. '&}') -- background color
        self.ass:append('{\\3c&' .. config.border_color .. '&}') -- border color
        self.ass:draw_start()---------------
        self.ass:round_rect_cw(0, 0, w, bg_height, 2)
        self.ass:draw_stop() ---------------
        end
        self.ass:new_event() --------------- progress bar background
        self.ass:append('{\\bord2}') ------- border size
        self.ass:append('{\\1c&' .. config.background_color .. '&}') -- background color
        self.ass:append('{\\3c&' .. config.border_color .. '&}') -- border color
        self.ass:append('{\\1a&80&}') ------ alpha
        self.ass:pos(7, -5) ----------------
        self.ass:draw_start() --------------
        self.ass:round_rect_cw(0, 20, w - 14, 10, 1)
        self.ass:draw_stop() ---------------

        self.ass:new_event() --------------- progress bar
        self.ass:pos(7, -5) ----------------
        self.ass:append('{\\bord0}') ------- border size
        self.ass:append('{\\shad0}') ------- shadow
        self.ass:append('{\\1a&0&}') ------- alpha
        self.ass:append('{\\1c&' .. config.progress_bar_color .. '&}') -- background color
        self.ass:append('{\\3c&' .. config.border_color .. '&}') -- border color
        self.ass:draw_start() --------------
        self.ass:rect_cw(1, 19, p, 11) -----
        self.ass:draw_stop() ---------------
        if config.clock then
        self.ass:new_event() --------------- clock background
        self.ass:pos(w - 128, 21) ------------
        self.ass:append('{\\bord2}') ------- border size
        self.ass:append('{\\shad0}') ------- shadow
        self.ass:append('{\\1a&80&}') ------ alpha
        self.ass:append('{\\1c&' .. config.background_color .. '&}') -- background color
        self.ass:append('{\\3c&' .. config.border_color .. '&}') -- border color
        self.ass:draw_start()---------------
        self.ass:rect_cw(0, 0, 121, 48, 2)
        self.ass:draw_stop()----------------

        self.ass:new_event() --------------- clock
        self.ass:pos(w - 117, 20) ------------
        local bold = config.clock_bold and 1 or 0
        self.ass:append('{\\bord2}') ------- border size
        self.ass:append('{\\shad0}') ------- shadow
        self.ass:append('{\\fs50\\b' .. bold .. '}') ---- font-size
        self.ass:append('{\\1c&' .. config.clock_color .. '&}') -- background color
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
