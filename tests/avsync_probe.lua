-------------------------------------------------------------------------------
-- Optional mpv probe for A/V sync measurements alongside mpv-epg.
-- Usage:
--   MPV_PROBE_OUT=/tmp/probe.csv MPV_SWITCH_INTERVAL=3 MPV_PROBE_DURATION=12 \
--   mpv --no-config --vo=null --ao=null --script=tests/avsync_probe.lua ...
-- Columns: elapsed,time-pos,avsync,frame-drop-count,decoder-frame-drop-count,
--          vo-delayed-frame-count,mistimed-frame-count,total-avsync-change
-------------------------------------------------------------------------------
local out_path = os.getenv('MPV_PROBE_OUT')
if out_path then
   local out = assert(io.open(out_path, 'w'))
   out:write('elapsed,time-pos,avsync,frame-drop-count,decoder-frame-drop-count,' ..
             'vo-delayed-frame-count,mistimed-frame-count,total-avsync-change\n')
   local elapsed = 0

   local function sample()
      local function num(name)
         local v = mp.get_property_number(name)
         if v == nil then return 0 end
         return v
      end
      out:write(string.format('%.2f,%.3f,%.4f,%d,%d,%d,%d,%.4f\n',
         elapsed,
         num('time-pos'),
         num('avsync'),
         num('frame-drop-count'),
         num('decoder-frame-drop-count'),
         num('vo-delayed-frame-count'),
         num('mistimed-frame-count'),
         num('total-avsync-change')))
      out:flush()
   end

   mp.add_periodic_timer(0.5, sample)

   local interval = tonumber(os.getenv('MPV_SWITCH_INTERVAL') or '3')
   local duration = tonumber(os.getenv('MPV_PROBE_DURATION') or '12')
   local switching = os.getenv('MPV_PROBE_NO_SWITCH') == nil
   if switching and interval > 0 then
      local next_switch = interval
      mp.add_periodic_timer(0.5, function()
         elapsed = elapsed + 0.5
         if elapsed >= next_switch and elapsed < duration - 1 then
            next_switch = next_switch + interval
            mp.commandv('playlist-next')
         end
         if elapsed >= duration then
            sample()
            out:close()
            mp.command('quit')
         end
      end)
   else
      mp.add_periodic_timer(0.5, function()
         elapsed = elapsed + 0.5
         if elapsed >= duration then
            sample()
            out:close()
            mp.command('quit')
         end
      end)
   end
end
