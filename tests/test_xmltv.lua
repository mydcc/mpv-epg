local h = require 'tests.helper'
local t0 = h.checks
local xmltv = require 'xmltv'
local SLAXML = require 'vendor.slaxml'

local logs = {}
local log = {
   info = function(...) logs[#logs + 1] = table.concat({...}, ' ') end,
   error = function(...) logs[#logs + 1] = 'ERROR: ' .. table.concat({...}, ' ') end,
}

local xml = [[
<?xml version="1.0" encoding="UTF-8"?>
<tv>
  <channel id="ch1">
    <display-name>Channel One</display-name>
    <display-name>Ch One</display-name>
  </channel>
  <channel id="ch2">
    <display-name>Channel Two</display-name>
  </channel>
  <programme start="20240101120000 +0100" stop="20240101130000 +0100" channel="ch1">
    <title>Show A</title>
    <desc>Line one
line two</desc>
  </programme>
  <programme start="20240101130000 +0100" stop="20240101140000 +0100" channel="ch1">
    <title>Show B</title>
  </programme>
  <programme start="20240101140000 -0500" stop="20240101150000 -0500" channel="ch2">
    <title>Show C</title>
    <desc>Other channel</desc>
  </programme>
</tv>
]]

local prog, aliace = xmltv.parse(xml, SLAXML, 'No description', log)
h.ok(prog ~= nil, 'xmltv returns programme table')
h.ok(aliace ~= nil, 'xmltv returns alias table')
h.eq(#prog['ch1'], 2, 'two programmes for ch1')
h.eq(#prog['ch2'], 1, 'one programme for ch2')
h.eq(prog['ch1'][1].title, 'Show A', 'title parsed')
h.eq(prog['ch1'][1].start, '20240101120000', 'start timestamp without timezone')
h.eq(prog['ch1'][1].stop, '20240101130000', 'stop timestamp without timezone')
h.eq(prog['ch1'][1].zone, 1, 'start timezone parsed')
h.eq(prog['ch1'][1].desc, 'Line one line two', 'description whitespace collapsed')
h.eq(prog['ch1'][2].desc, 'No description', 'missing description fallback')
h.eq(prog['ch1'][1].name[1], 'Channel One', 'channel display-name attached')
h.ok(aliace['Channel One'] == prog['ch1'], 'alias Channel One points to ch1 programmes')
h.ok(aliace['Ch One'] == prog['ch1'], 'alias Ch One points to ch1 programmes')
h.ok(aliace['Channel Two'] == prog['ch2'], 'alias Channel Two points to ch2 programmes')
h.eq(prog['ch2'][1].zone, -5, 'negative timezone parsed')
h.ok(#logs >= 2, 'display-name mappings logged')

local empty = xmltv.parse('', SLAXML, 'No description', log)
h.ok(type(empty) == 'table', 'empty xml data returns empty table')


-- A programme without numeric start/stop is skipped, not stored with nil fields
local bad_xml = [[
<tv>
  <channel id="ch1"><display-name>Channel One</display-name></channel>
  <programme start="bad" stop="20240101130000 +0100" channel="ch1">
    <title>Broken</title>
  </programme>
  <programme start="20240101120000 +0100" stop="20240101130000 +0100" channel="ch1">
    <title>Good</title>
  </programme>
</tv>]]
local bad_prog = xmltv.parse(bad_xml, SLAXML, 'No description', log)
h.eq(#bad_prog['ch1'], 1, 'programme with invalid start skipped')
h.eq(bad_prog['ch1'][1].title, 'Good', 'valid programme kept')
h.ok(type(bad_prog['ch1'][1].start) == 'string' and type(bad_prog['ch1'][1].stop) == 'string',
     'stored programme times are strings')

-- Display names with entities for ESC/newline cannot forge log lines
logs = {}
local esc_xml = [[
<tv>
  <channel id="chE"><display-name>Show&#27;[2JFAKE&#10;Line</display-name></channel>
  <programme start="20240101120000 +0100" stop="20240101130000 +0100" channel="chE">
    <title>Show</title>
  </programme>
</tv>]]
xmltv.parse(esc_xml, SLAXML, 'No description', log)
local log_clean = true
for _, line in ipairs(logs) do
   if line:find(string.char(27), 1, true) or line:find('\n', 1, true) then log_clean = false end
end
h.ok(log_clean, 'xmltv log lines have no escape or newline')

h.report('test_xmltv', t0)
