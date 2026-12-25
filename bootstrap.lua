-------------------------------------------------------------------------------
-- Create the EPG cache directory for the current platform
-------------------------------------------------------------------------------
local os = require 'os'

local M = {}

-- Sets config.epg_tmp_dir and creates it. Returns the HOME and LOCALAPPDATA
-- values, or nil when no cache directory is available.
function M.cache_dir(deps)
   local mp, utils, mp_msg = deps.mp, deps.utils, deps.mp_msg
   local config, msg_text, notify = deps.config, deps.msg_text, deps.notify

   local home_linux_dir = os.getenv('HOME')
   local home_windows_dir = os.getenv('LOCALAPPDATA')

   if not home_linux_dir and not home_windows_dir then
      mp.set_osd_ass(0, 0, msg_text.no_have_variable_linux .. '\n' ..
                           msg_text.no_have_variable_windows .. '\n')
      mp_msg.error(msg_text.no_have_variable_linux, '\n',
                   msg_text.no_have_variable_windows, '\n')
      return nil
   end

   if home_linux_dir then
      config.epg_tmp_dir = home_linux_dir .. '/.cache/mpv-epg'
      local stat = utils.subprocess({
            cancellable    = false,
            capture_stdout = false,
            args = {'/usr/bin/mkdir', '-p', config.epg_tmp_dir }
      })
      if stat.status ~= 0 then
         notify(msg_text.failed_create_dir .. ' ' .. config.epg_tmp_dir)
         return nil
      end
   elseif home_windows_dir then
      config.epg_tmp_dir = mp.command_native({"expand-path", "~~home/"}) .. "/mpv-epg"

      utils.subprocess({
          args = {
              'powershell', '-NoProfile', '-Command',
              'New-Item -ItemType Directory -Force -Path "' .. config.epg_tmp_dir .. '"'
          },
          cancellable = false
      })

      local info = utils.file_info(config.epg_tmp_dir)
      if not (info and info.is_dir) then
         notify(msg_text.failed_create_dir .. ' ' .. config.epg_tmp_dir)
         return nil
      end
   end

   return {linux = home_linux_dir, windows = home_windows_dir}
end

return M
