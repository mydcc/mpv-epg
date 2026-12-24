local h = require 'tests.helper'
local t0 = h.checks
local osd = require 'osd'
local config_mod = require 'config'

local config = {}
for k, v in pairs(config_mod.defaults) do config[k] = v end

local draw_calls = 0
local function new_ass()
   local a = {text = ''}
   function a:new_event() end
   function a:pos(x, y) self.text = self.text .. string.format('pos(%s,%s);', x, y) end
   function a:append(s) self.text = self.text .. s end
   function a:draw_start() end
   function a:draw_stop() end
   function a:round_rect_cw(...) draw_calls = draw_calls + 1 end
   function a:rect_cw(...) draw_calls = draw_calls + 1 end
   return a
end

local osd_calls = {}
local overlay = {
   data = nil,
   removed = 0,
   updated = 0,
   remove = function(self) self.removed = self.removed + 1 end,
   update = function(self) self.updated = self.updated + 1 end,
}
local mp = {
   get_osd_size = function() return 1920, 1080 end,
   set_osd_ass = function(w, h, text) osd_calls[#osd_calls + 1] = {w = w, h = h, text = text} end,
   create_osd_overlay = function(kind)
      h.eq(kind, 'ass-events', 'overlay type ass-events')
      return overlay
   end,
}
local ui = osd.new({
   mp = mp,
   assdraw = {ass_new = new_ass},
   mp_msg = {info = function() end},
   config = config,
   msg_text = {},
})

local now = os.time()
local start_bound = os.date('%Y%m%d%H%M', now - 15 * 60) .. '00'
local stop_bound = os.date('%Y%m%d%H%M', now + 45 * 60) .. '00'

-- Compact mode computes percent but draws nothing on the global OSD
local p = ui:progress_bar({
   start = start_bound, stop = stop_bound, mode = 4,
})
h.ok(tonumber(p) >= 24 and tonumber(p) <= 26, 'compact progress percent computed')
h.eq(ui.ass.text, '', 'compact mode leaves global OSD empty')
h.eq(draw_calls, 0, 'compact mode draws no rectangles')

-- Full mode draws background/bar/clock
local p2 = ui:progress_bar({
   start = start_bound, stop = stop_bound, mode = 2,
})
h.ok(tonumber(p2) >= 24 and tonumber(p2) <= 26, 'full mode percent computed')
h.ok(draw_calls > 0, 'full mode draws background/bar/clock shapes')
h.contains(ui.ass.text, os.date('%H:%M'), 'full mode draws clock text')

-- Zero bounds draw nothing
draw_calls = 0
ui.ass.text = 'stale'
local p3 = ui:progress_bar({start = 0, stop = 0, mode = 2})
h.eq(p3, 0, 'zero bounds return zero')
h.eq(ui.ass.text, '', 'zero bounds clear OSD text')
h.eq(draw_calls, 0, 'zero bounds draw nothing')

-- Console message writes to OSD and clears overlay
local before = #osd_calls
ui:message('hello')
h.ok(#osd_calls == before + 2, 'message writes clear and text osd calls')
h.contains(osd_calls[#osd_calls].text, 'hello', 'message text in osd')
h.eq(overlay.removed, 1, 'message removes overlay')
h.eq(ui.ass.text, '', 'ass text cleared after message')

h.report('test_osd', t0)
