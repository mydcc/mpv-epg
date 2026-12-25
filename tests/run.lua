package.path = './?.lua;' .. package.path

local h = require 'tests.helper'

local tests = {
   'test_config',
   'test_util',
   'test_m3u',
   'test_xmltv',
   'test_cache',
   'test_program',
   'test_video_info',
   'test_layout',
   'test_guide',
   'test_osd',
   'test_theme',
   'test_logos',
   'test_updater',
   'test_epg_manager',
   'test_main',
}

for _, name in ipairs(tests) do
   local start_checks = h.checks
   local ok, err = xpcall(function()
      require('tests.' .. name)
   end, debug.traceback)
   if not ok then
      h.failed = h.failed + 1
      print('ERROR in ' .. name .. ': ' .. tostring(err))
   end
end

print(string.format('TOTAL: %d checks, %d passed, %d failed',
                    h.checks, h.passed, h.failed))
if h.failed > 0 then
   os.exit(1)
end
