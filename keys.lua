-------------------------------------------------------------------------------
-- Key bindings and the modal key section of the open guide
-------------------------------------------------------------------------------
local M = {}

-- actions: close, toggle_guide, show_now, preload, update, help, scroll(delta),
-- browse(dir), play, home
function M.new(mp, config)
   local self = {}

   local PAGE_SECTION = 'mpv-epg-guide-page'
   local page_section_lines = {}
   local page_section_enabled = false
   local function add_page_key(key, message)
      if key and key ~= '' then
         page_section_lines[#page_section_lines + 1] = key .. ' script-message ' .. message
      end
   end
   add_page_key(config.key_page_prev, 'mpv-epg-page-prev')
   add_page_key(config.key_page_next, 'mpv-epg-page-next')
   add_page_key(config.key_wheel_prev, 'mpv-epg-page-prev')
   add_page_key(config.key_wheel_next, 'mpv-epg-page-next')
   add_page_key(config.key_channel_prev, 'mpv-epg-channel-prev')
   add_page_key(config.key_channel_next, 'mpv-epg-channel-next')
   add_page_key(config.key_channel_play, 'mpv-epg-channel-play')
   add_page_key(config.key_guide_home, 'mpv-epg-guide-home')
   add_page_key(config.key_jump_prev, 'mpv-epg-jump-prev')
   add_page_key(config.key_jump_next, 'mpv-epg-jump-next')
   if #page_section_lines > 0 then
      mp.commandv('define-section', PAGE_SECTION,
         table.concat(page_section_lines, '\n'), 'force')
   end
   local function set_page_keys_enabled(enabled)
      if #page_section_lines == 0 then
         return
      end
      enabled = not not enabled
      if enabled == page_section_enabled then
         return
      end
      page_section_enabled = enabled
      if enabled then
         mp.commandv('enable-section', PAGE_SECTION)
      else
         mp.commandv('disable-section', PAGE_SECTION)
      end
   end

   self.set_guide_keys = set_page_keys_enabled

   function self.bind(actions)
      local function bind(key, fn)
         if key and key ~= '' then
            mp.add_key_binding(key, fn)
         end
      end
      bind(config.key_close_program, actions.close)
      bind(config.key_guide_toggle, actions.toggle_guide)
      bind(config.key_show_now, actions.show_now)
      bind(config.key_preload_epg, actions.preload)
      bind(config.key_update_epg, actions.update)
      bind(config.key_help, actions.help)

      local function message(name, fn)
         mp.register_script_message('mpv-epg-' .. name, fn)
      end
      message('page-prev', function() actions.scroll(-1) end)
      message('page-next', function() actions.scroll(1) end)
      message('jump-prev', function() actions.scroll(-5) end)
      message('jump-next', function() actions.scroll(5) end)
      message('channel-prev', function() actions.browse(-1) end)
      message('channel-next', function() actions.browse(1) end)
      message('channel-play', actions.play)
      message('guide-home', actions.home)
   end

   return self
end

return M
