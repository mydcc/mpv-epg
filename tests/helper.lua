local M = {passed = 0, failed = 0, checks = 0}

local function show(value)
   if type(value) == 'string' then
      return string.format('%q', value)
   end
   return tostring(value)
end

function M.ok(condition, name)
   M.checks = M.checks + 1
   if condition then
      M.passed = M.passed + 1
   else
      M.failed = M.failed + 1
      print('FAIL: ' .. name)
   end
end

function M.eq(actual, expected, name)
   M.ok(actual == expected, name .. ' (expected ' .. show(expected) ..
        ', got ' .. show(actual) .. ')')
end

function M.contains(text, needle, name)
   M.ok(type(text) == 'string' and text:find(needle, 1, true) ~= nil,
        name .. ' (missing ' .. show(needle) .. ' in ' .. show(text) .. ')')
end

function M.not_contains(text, needle, name)
   M.ok(type(text) == 'string' and text:find(needle, 1, true) == nil,
        name .. ' (unexpected ' .. show(needle) .. ')')
end

function M.report(name, start_checks)
   print(string.format('%s: %d checks', name, M.checks - start_checks))
end

-- UTC offset in hours that is valid now, including summer time.
function M.local_zone()
   local now = math.floor(os.time() / 60) * 60
   local util = require 'util'
   return (util.utc_timestamp(os.date('%Y%m%d%H%M', now)) - now) / 3600
end

return M
