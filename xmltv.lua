-------------------------------------------------------------------------------
-- XMLTV parser producing the internal programme cache tables
-------------------------------------------------------------------------------
local util = require 'util'

local M = {}

-- Read EPG XML data to table
function M.parse(data, SLAXML, no_description, log)
   if not data or #data == 0 then
      return {}
   end
   local programme        = {}
   local programme_aliace = {}
   local channels         = {}
   local is_programme     = false
   local is_title         = false
   local is_desc          = false
   local is_channel       = false
   local is_display_name  = false

   local start        = nil
   local stop         = nil
   local channel      = nil
   local title        = nil
   local desc         = nil
   local display_name = {}
   local channel_id   = nil

   local parser = SLAXML:parser {
     startElement = function(name)
           if name == 'programme' then
              is_programme = true
           end
           if name == 'title' and is_programme then
              is_title = true
           end
           if name == 'desc' and is_programme then
              is_desc = true
           end
           if name == 'channel' then
              is_channel = true
           end
           if name == 'display-name' and is_channel then
              is_display_name = true
           end
     end;
     attribute  = function(name, value)
           if is_programme and name == 'start' then
              start = value
           end
           if is_programme and name == 'stop' then
              stop = value
           end
           if is_programme and name == 'channel' then
              channel = value
           end
           if is_channel and name == 'id' then
              channel_id = value
           end
     end;
     closeElement = function(name)
           if name == 'programme' then
              if start and stop and channel and title then
                  local start_ts = start:match('(%d+)%s-') -- del timezone
                  local stop_ts = stop:match('(%d+)%s-')
                  if start_ts and stop_ts then
                    if not desc then
                       desc = no_description
                    end
                    desc = desc:gsub('[\r\n ]+', ' '); -- only one line
                    if not programme[channel] then
                       programme[channel] = {}
                    end
                    programme[channel][#programme[channel] + 1] =
                    {
                       title = title;
                       name = channels[channel] or {'#'};
                       start = start_ts;
                       stop = stop_ts;
                       desc = desc;
                       zone = util.get_time_zone(start);
                    }

                    if channels[channel] then
                       for _, aliase in pairs(channels[channel]) do
                           programme_aliace[aliase] = programme[channel]
                       end
                    end
                  end

                 title   = nil
                 start   = nil
                 stop    = nil
                 desc    = nil
                 channel = nil
              end
              is_programme = false
           end
           if name == 'channel' then
              if channel_id and #display_name > 0 then
                 if not channels[channel_id] then
                    channels[channel_id] = {}
                 end
                 for _, aliase in ipairs(display_name) do
                     channels[channel_id][#channels[channel_id] + 1] = aliase
                     log.info(util.normalize(channel_id), ' -> ', util.normalize(aliase))
                 end
              end
              channel_id   = nil
              display_name = {}
              is_channel = false
           end
           if name == 'display-name' then
              is_display_name = false
           end
           if name == 'title' then
              is_title = false
           end
           if name == 'desc' then
              is_desc = false
           end
     end;
     text  = function(text)
           if is_title and is_programme then
              title = text
           end
           if is_desc and is_programme then
              desc = text
           end
           if is_display_name and is_channel then
              display_name[#display_name + 1] = text
           end
     end;
   }

   local ok, err = pcall(SLAXML.parse, parser, data, {stripWhitespace = true})
   if not ok then
      log.error(err)
      return nil
   end
   return programme, programme_aliace
end

return M
