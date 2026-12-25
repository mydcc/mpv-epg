local h = require 'tests.helper'
local t0 = h.checks
local osd = require 'osd'
local settings = require 'settings'

local config = {}
for k, v in pairs(settings.defaults) do config[k] = v end

local draw_calls = 0
local round_rects = {}
local rect_calls = {}
local function new_ass()
   local a = {text = ''}
   function a:new_event() end
   function a:pos(x, y) self.text = self.text .. string.format('pos(%s,%s);', x, y) end
   function a:append(s) self.text = self.text .. s end
   function a:draw_start() end
   function a:draw_stop() end
   function a:round_rect_cw(x1, y1, x2, y2, r)
      draw_calls = draw_calls + 1
      round_rects[#round_rects + 1] = {x1, y1, x2, y2, r}
   end
   function a:rect_cw(x1, y1, x2, y2)
      draw_calls = draw_calls + 1
      rect_calls[#rect_calls + 1] = {x1, y1, x2, y2}
   end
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
local osd_w, osd_h = 1920, 1080
local osd_logs = {}
local mp = {
   get_osd_size = function() return osd_w, osd_h end,
   set_osd_ass = function(w, h, text) osd_calls[#osd_calls + 1] = {w = w, h = h, text = text} end,
   create_osd_overlay = function(kind)
      h.eq(kind, 'ass-events', 'overlay type ass-events')
      return overlay
   end,
}
local ui = osd.new({
   mp = mp,
   assdraw = {ass_new = new_ass},
   mp_msg = {info = function(...) osd_logs[#osd_logs + 1] = table.concat({...}, ' ') end},
   config = config,
   msg_text = {},
})

local now = os.time()
local start_bound = os.date('%Y%m%d%H%M', now - 15 * 60) .. '00'
local stop_bound = os.date('%Y%m%d%H%M', now + 45 * 60) .. '00'

-- Compact mode draws the top progress bar and clock but no full-screen background
local p = ui:progress_bar({
   start = start_bound, stop = stop_bound, mode = 4,
})
h.ok(tonumber(p) >= 24 and tonumber(p) <= 26, 'compact progress percent computed')
h.ok(draw_calls > 0, 'compact mode draws progress bar/clock shapes')
h.contains(ui.ass.text, os.date('%H:%M'), 'compact mode draws clock text')
local compact_full_bg = false
for _, r in ipairs(round_rects) do
   if r[1] == 0 and r[2] == 0 and r[3] >= 1920 and r[4] >= 1000 then
      compact_full_bg = true
   end
end
h.eq(compact_full_bg, false, 'compact mode omits full-screen darkness background')
h.not_contains(ui.ass.text, 'pos(1792,21)', 'compact clock has no background box')
local compact_track = false
for _, r in ipairs(round_rects) do
   if r[1] == 58 and r[2] == 8 and r[3] == 1862 and r[4] == 14 then
      compact_track = true
   end
end
h.eq(compact_track, true, 'compact progress bar spans shared layout margins')
h.eq(#rect_calls, 1, 'compact fill bar drawn once')
local fr = rect_calls[1]
h.eq(fr[1], 59, 'progress fill inset from track left')
h.eq(fr[2], 9, 'progress fill inset from track top')
h.eq(fr[4], 13, 'progress fill inset from track bottom')
h.ok(fr[3] > fr[1] and fr[3] <= 1861, 'progress fill width stays inside track')
h.contains(ui.ass.text, '\\an9', 'compact clock right-top anchored')
h.contains(ui.ass.text, 'pos(1848,16)', 'compact clock aligned to shared right text edge')
h.contains(ui.ass.text, '\\fs54', 'compact clock is larger than compact title')
h.contains(ui.ass.text, '\\bord2}{\\shad0}{\\fs54', 'compact clock shares the 2 px compact border')

-- Full mode draws full-screen background plus the same shared bar and clock
draw_calls = 0
round_rects = {}
rect_calls = {}
local p2 = ui:progress_bar({
   start = start_bound, stop = stop_bound, mode = 2,
})
h.ok(tonumber(p2) >= 24 and tonumber(p2) <= 26, 'full mode percent computed')
h.ok(draw_calls > 0, 'full mode draws background/bar/clock shapes')
h.contains(ui.ass.text, os.date('%H:%M'), 'full mode draws clock text')
local full_bg, full_track = false, false
for _, r in ipairs(round_rects) do
   if r[1] == 0 and r[2] == 0 and r[3] == 1920 and r[4] == 1080 and r[5] == 2 then
      full_bg = true
   end
   if r[1] == 58 and r[2] == 8 and r[3] == 1862 and r[4] == 14 and r[5] == 3 then
      full_track = true
   end
end
h.ok(full_bg, 'full mode keeps full-screen darkness background')
h.ok(full_track, 'full mode shares progress bar track geometry')
h.eq(#rect_calls, 1, 'full mode draws only the fill rect')
h.contains(ui.ass.text, 'pos(1848,16)', 'full mode shares compact clock position')
h.contains(ui.ass.text, '\\fs54', 'full mode shares compact clock size')
h.contains(ui.ass.text, '\\bord1}{\\shad0}{\\fs54', 'full mode clock keeps the 1 px border')
h.not_contains(ui.ass.text, 'pos(1792,21)', 'full mode clock has no separate box')

-- Shared window scale: 720p shrinks bar, margins and clock together
osd_w, osd_h = 1280, 720
draw_calls = 0
round_rects = {}
rect_calls = {}
ui:progress_bar({start = start_bound, stop = stop_bound, mode = 4})
local small_track = false
for _, r in ipairs(round_rects) do
   if r[1] == 39 and r[2] == 5 and r[3] == 1241 and r[4] == 9 then
      small_track = true
   end
end
h.eq(small_track, true, '720p progress bar scales with window and shared margins')
h.contains(ui.ass.text, 'pos(1232,11)', '720p clock position scales with window')
h.contains(ui.ass.text, '\\fs36', '720p compact clock font scales with window')
osd_w, osd_h = 1920, 1080

-- Zero bounds draw nothing
draw_calls = 0
ui.ass.text = 'stale'
local p3 = ui:progress_bar({start = 0, stop = 0, mode = 2})
h.eq(p3, 0, 'zero bounds return zero')
h.eq(ui.ass.text, '', 'zero bounds clear OSD text')
h.eq(draw_calls, 0, 'zero bounds draw nothing')

-- Console message writes to OSD and clears overlay
round_rects = {}
local before = #osd_calls
ui:message('hello')
h.ok(#osd_calls == before + 2, 'message writes clear and text osd calls')
h.contains(osd_calls[#osd_calls].text, 'hello', 'message text in osd')
h.contains(osd_calls[#osd_calls].text, '\\bord1', 'message text uses shared outline width')
h.contains(osd_calls[#osd_calls].text, '\\fs15\\b1', 'message text uses scaled font size')
h.eq(overlay.removed, 1, 'message removes overlay')
h.eq(ui.ass.text, '', 'ass text cleared after message')
local msg_rect
for _, r in ipairs(round_rects) do
   if r[1] == 0 and r[2] == 2 and r[3] == 1920 then msg_rect = r end
end
h.ok(msg_rect ~= nil, 'message banner drawn across OSD width')
h.eq(msg_rect and msg_rect[4], 25, 'message banner height at reference scale')

-- Video progress: explicit percent, chapter ticks, live track ----------------
osd_w, osd_h = 1920, 1080
draw_calls = 0
round_rects = {}
rect_calls = {}
local vp = ui:progress_bar({
   percent = 50, mode = 4, duration = 600,
   chapters = {{time = 0}, {time = 300}, {time = 600}},
})
h.eq(vp, 50, 'video percent used as given')
h.eq(#rect_calls, 2, 'video fill plus one interior chapter tick')
local tick = rect_calls[2]
h.ok(tick[1] > 900 and tick[1] < 1000, 'chapter tick at half duration')
h.eq(tick[2], 8, 'chapter tick spans track top')
h.eq(tick[4], 14, 'chapter tick spans track bottom')

draw_calls = 0
round_rects = {}
rect_calls = {}
local lp = ui:progress_bar({percent = 0, mode = 4})
h.eq(lp, 0, 'live percent stays zero')
h.eq(#rect_calls, 0, 'live progress draws no fill')
local live_track = false
for _, r in ipairs(round_rects) do
   if r[1] == 58 and r[2] == 8 and r[3] == 1862 and r[4] == 14 then
      live_track = true
   end
end
h.eq(live_track, true, 'live progress still draws the track')

-- Message scales with window height too
osd_w, osd_h = 1280, 720
round_rects = {}
ui:message('small')
h.contains(osd_calls[#osd_calls].text, '\\fs10\\b1', '720p message font scales')
local small_rect
for _, r in ipairs(round_rects) do
   if r[1] == 0 and r[2] == 2 and r[3] == 1280 then small_rect = r end
end
h.ok(small_rect ~= nil, '720p message banner drawn')
h.eq(small_rect and small_rect[4], 17, '720p message banner height scales')
osd_w, osd_h = 1920, 1080


-- Message text is plain text: no ASS tags, escape sequences or newlines survive
osd_logs = {}
ui:message('Bad {\\fs999\\pos(0,0)} ' .. string.char(27) .. '[2J text\n{\\p1}')
local payload = osd_calls[#osd_calls].text
h.not_contains(payload, '{\\fs999', 'message ASS font injection neutralised')
h.not_contains(payload, '{\\p1}', 'message ASS drawing injection neutralised')
h.contains(payload, '(/fs999', 'message braces and backslashes neutralised')
h.ok(payload:find(string.char(27), 1, true) == nil and payload:find('\n', 1, true) == nil,
     'message payload has no escape or newline')
h.ok(osd_logs[#osd_logs] ~= nil and not osd_logs[#osd_logs]:find(string.char(27), 1, true)
     and not osd_logs[#osd_logs]:find('\n', 1, true),
     'message log line has no escape or newline')

h.report('test_osd', t0)
