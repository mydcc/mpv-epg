-------------------------------------------------------------------------------
-- Look at another channel's programme inside the guide without switching.
-- Walks mpv's own playlist, so the shown entry is exactly the one ENTER plays.
-------------------------------------------------------------------------------
local M = {}

-- deps = { mp, resolve = function(title, url) -> schedule|nil }
function M.new(deps)
   local mp = deps.mp
   -- index (1-based), title and schedule are nil while the live channel is shown
   local self = {index = nil, title = nil, schedule = nil}

   local function live_index()
      return (tonumber(mp.get_property_native('playlist-pos')) or -1) + 1
   end

   local function show(index, entry, schedule)
      self.index = index
      self.title = entry.title or ''
      self.schedule = schedule
   end

   function self:reset()
      self.index, self.title, self.schedule = nil, nil, nil
   end

   -- Next channel with EPG data in direction dir (1 or -1), wrapping around.
   -- Reaching the playing channel returns to the live view.
   function self:step(dir)
      local list = mp.get_property_native('playlist') or {}
      local live = live_index()
      local count = #list
      if count < 2 or live < 1 or live > count then
         return false
      end
      local i = self.index or live
      for _ = 1, count do
         i = (i - 1 + dir) % count + 1
         if i == live then
            break
         end
         local schedule = deps.resolve(list[i].title, list[i].filename)
         if schedule then
            show(i, list[i], schedule)
            return true
         end
      end
      self:reset()
      return true
   end

   -- Re-read the browsed schedule (programme ended or EPG updated).
   function self:refresh()
      if not self.index then
         return
      end
      local list = mp.get_property_native('playlist') or {}
      local entry = list[self.index]
      local schedule = entry and deps.resolve(entry.title, entry.filename)
      if schedule then
         show(self.index, entry, schedule)
      else
         self:reset()
      end
   end

   -- Switch to the browsed channel. Does nothing on the live view.
   function self:play()
      if self.index then
         mp.commandv('playlist-play-index', tostring(self.index - 1))
      end
   end

   return self
end

return M
