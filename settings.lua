-------------------------------------------------------------------------------
-- Built-in defaults, UI messages and config loader for mpv-epg.
-- User-facing configuration lives in the single file config.lua.
-------------------------------------------------------------------------------
local theme = require 'theme'

local M = {}

M.defaults =
{
   -- key binding -------------------------------------------------------------
   key_update_epg     = 'F5', -- manual upgrade EPG for current playlist
   key_preload_epg    = 'F6', -- manual load all tv cache and try find channel
   key_show_program   = 'h',  -- general show tv program information
   key_show_toggle    = 'y',  -- works like key_show_program but as switcher
   key_show_now       = 'c',  -- show compact now playing overlay
   key_scroll_program = 'n',  -- scroll down current tv channel information
   key_scroll_back_program = 'k', -- scroll up current tv channel information
   key_help           = 'F1', -- show key help via mpv OSD
   key_close_program  = 'esc',-- manual close tv information
   -- manual show by update, preload, show, switch (scroll ignore it) ---------
   manual_show_mode   = 2,    -- mode 1 == manual detail, mode 2 == full detail
   manual_show_details= 2,    -- number programs if manual_show_mode == 1
   -- auto show ---------------------------------------------------------------
   auto_show_program  = true, -- show tv program if tv channel opened, changed
   auto_show_mode     = 4,    -- 1 == manual detail, 2 == full detail,
                              -- 3 == light mode, 4 == compact now playing
   auto_show_details  = 2,    -- number programs if auto_show_mode == 1
   -- auto close --------------------------------------------------------------
   auto_close_program = true, -- autoclose tv program (scroll,toggle ignored it)
   auto_close_duration= 5,    -- sec to close tv program (scroll,toggle ignored it)
   -- compact now playing (auto_show_mode == 4) -------------------------------
   compact_position      = 'top_left', -- top_left, top_right, bottom_left, bottom_right
   compact_margin        = 24,         -- distance in pixels from the screen corner
   compact_title_size    = '30',       -- current program title font size
   compact_title_color   = 'FFFFFF',   -- fallback; palette from theme.lua
   compact_info_size     = '18',       -- time and percent font size
   compact_info_color    = 'D8D8D8',   -- fallback; palette from theme.lua
   -- dynamic theme / colors ---------------------------------------------------
   theme = 'auto',                  -- auto | fallback
   theme_accent = '',               -- optional fixed accent '#RRGGBB' or 'R,G,B'
   theme_env = 'MPV_EPG_ACCENT',    -- env var with accent '#RRGGBB' for auto mode
   theme_kdeglobals = '',           -- optional path to kdeglobals, '' = auto
   theme_refresh_interval = 2,      -- sec between accent change checks, 0 = off
   theme_portal_interval = 15,      -- sec between XDG portal accent rechecks
   -- channel logos (mpv-mpris / KDE Connect artwork) ---------------------------
   logo_enabled = true,             -- download tvg-logo and set cover-art-files
   logo_cache_dir = '',             -- default: ~/.cache/mpv-logos (XDG_CACHE_HOME)
   -- update progress ---------------------------------------------------------
   update_visual_progress = true,-- enable redraw clock, progress bar / percent
   update_progress_duration = 5, -- sec to update clock, progress bar / percent
   -- time correction ---------------------------------------------------------
   force_time_shift   = 0,     -- you time shift in hours, for example: 4 or -4
   ignore_tvg_shift   = true,  -- dont use additional shift time for EPG (in m3u data)
   ignore_time_zone   = false, -- if need directly use EPG time as local time (in epg data)
   -- special -----------------------------------------------------------------
   ignore_noepg_m3u   = true, -- ignore playlist if M3U not contains EPG link
   -- system depend configuration ---------------------------------------------
   zip_software = 1,               -- 1 == gzip, 2 == 7-Zip
   curl_path    = '/usr/bin/curl', -- set fullpath to you curl installation
   zip_path     = '/usr/bin/gzip', -- set fullpath to you zip installation
   -- auto update cache -------------------------------------------------------
   auto_cache_refresh = true,   -- background refresh of stale EPG cache
   cache_refresh_days = 2,      -- set days before refresh
   ----------------------------------------------------------------------------
   -- visual/style, colors and font sizes (! use BGR colors, not RGB !)
   ----------------------------------------------------------------------------
   -- current tv program  --
   -------------------------
   title_color       = 'FFFFFF', -- fallback; accent text from theme.lua
   title_size        = '50',     -- now playing title font size
   description_color = 'D8D8D8', -- now playing description color
   description_size  = '25',     -- now playing description size
   progress_size     = '40',     -- percentual progress font size
   -------------------------
   -- upcoming tv program --
   -------------------------
   upcoming_color       = 'FFFFFF',  -- upcoming title color
   upcoming_time_size   = '25',      -- upcoming broadcast time font size
   upcoming_title_size  = '35',      -- upcoming broadcast title font size
   upcoming_description_color = 'BFBFBF', -- this day description color
   upcoming_description_size  = '17',     -- this day description size
   -------------------------
   -- tomorrow tv program --
   -------------------------
   tomorrow_prefix_color = 'FFFFFF', -- next day notice message color
   tomorrow_prefix_size  = '25',     -- next day notice message size
   -------------------------
   --  top bar and clock  --
   -------------------------
   clock = true,                  -- enable/disable clock on top right
   clock_color = 'FFFFFF',        -- clock color on top right side
   clock_bold  = true,            -- set false if clock outside screen
   progress_bar_color = 'FFFFFF', -- progress bar line color
   -------------------------
   -- darkness background --
   -------------------------
   background = true,            -- enable/disable background filling
   background_opacity = '40',    -- allow 10,20,30,40,50,60,70,80,90 opacity
   background_color   = '000000',-- fallback; accent-tinted from theme.lua
   border_color       = '000000',-- outline color for overlay text
   -------------------------
   --  background height  --
   -------------------------
   background_for_info  = '25',   -- background height for information messages
   background_for_light = '0.2',  -- background height only for light mode (0 to 1)
   --------------------------
   --  message no tv info  --
   --------------------------
   no_epg_color = 'FFFFFF',   -- fallback; accent text from theme.lua
   no_epg_size  = '25',       -- no EPG message font size
   message_text_color = 'FFFFFF', -- info banner text color
   --------------------------
   --    visual brakets    --
   --------------------------
   brakets = true,            -- on/off brakets for clock and percent progress
   --------------------------
   --  progress percents   --
   --------------------------
   progress_percentages=true, -- on/off percent or progress in top title
   --------------------------
   --   playinfo style     --
   --------------------------
   top_title_playinfo_style=1, -- 1 -- time + percent in right
                               -- 2 -- time + percent in left
                               -- 3 -- time + percent under top title
   --------------------------
   --   cache load modes   --
   --------------------------
   all_cache_in_memory = false, -- on/off store all EPG cache in RAM
                                -- false - if you EPG large, use with index file
                                -- true  - if you EPG small, use just cache file
}

M.translations =
{
    ['en_US.UTF-8'] =
    {
       no_desctiption    = 'No description';
       failed_create_dir = 'Failed create template directory';
       found_channel     = 'Found TV channel';
       found_stream      = 'Found stream';
       found_epg_source  = 'Found TV program source';
       found_cache       = 'Found cache';
       skip_download     = 'Skip download';
       unpack_tv_program = 'Unpack TV program';
       parse_tv_program  = 'Parse TV program';
       failed_parse_tv_program = "Failed parce TV program";
       save_tv_to_cache  = 'Save TV program cache';
       load_tv_cache     = 'Load TV cache';
       load_tv_cache_index = 'Load TV cache index';
       generate_cache_index= 'Generate TV cache index';
       expired_cache     = 'Cache expired, refreshing';
       tomorrow          = 'Tomorrow';
       skip              = 'Skip';
       download_tv_program = 'Download TV program';
       failed_get_data_from = 'Failed get data from';
       cache_allready_loaded = 'Cache allready loaded';
       cache_index_allready_loaded = 'Cache index allready loaded';
       no_have_cache     = 'No have cache for preload';
       no_have_tv_program= 'No have TV program for this channel';
       no_have_variable_linux   = "No have 'HOME' envilopment variable (Linux)";
       no_have_variable_windows = "No have 'LOCALAPPDATA' envilopment variable (Windows)";
       no_have_url_to_update_epg   = "The playlist does not have an EPG update link";
    };
}

function M.load(mp_msg)
   local config = {}
   for name, value in pairs(M.defaults) do
      config[name] = value
   end

   -- Overloads default values from external config
   local overrides = {}
   local success, external_conf = pcall(require, 'config')
   if success and type(external_conf) == 'table' then
      for name, value in pairs(external_conf) do
         if config[name] ~= nil then
            config[name] = value
            overrides[name] = value
         end
      end
   else
      mp_msg.warn('mpv-epg: Ignore config.lua -> ', external_conf or '')
   end

   config.cache_file_head = 'mpv-epg-CACHE'
   if config.auto_show_details <= 0 then
      config.auto_show_details = 1
   end
   if config.manual_show_details <= 0 then
      config.manual_show_details = 1
   end
   config._theme_overrides = overrides
   theme.apply(config, overrides)

   return config, M.translations['en_US.UTF-8']
end

return M
