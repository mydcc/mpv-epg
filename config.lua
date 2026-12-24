--[[
mpv-epg configuration (single file)

Loaded by settings.lua via require('config'); must return a Lua 5.1 table.
Omitted keys fall back to the built-in defaults in settings.lua.
]]

return {
    -- Hotkeys (mpv key names; false disables a binding) ----------------------
    key_show_program        = 'h',   -- full guide, auto-closes
    key_show_toggle         = 'y',   -- full guide on/off (stays open)
    key_show_now            = 'c',   -- compact now-playing overlay
    key_scroll_program      = 'n',   -- next programme / open guide from compact
    key_scroll_back_program = 'k',   -- previous programme
    key_update_epg          = 'F5',  -- reload M3U and refresh EPG in background
    key_preload_epg         = 'F6',  -- preload all cached EPG sources
    key_help                = 'F1',  -- show key help
    key_close_program       = 'esc', -- close overlay

    -- Overlay behavior --------------------------------------------------------
    auto_show_program       = true, -- show overlay on channel switch/start
    auto_show_mode           = 4,   -- 1 detail, 2 full, 3 light, 4 compact now
    auto_show_details        = 2,   -- entries with auto_show_mode = 1
    manual_show_mode         = 2,   -- 1 detail, 2 full
    manual_show_details      = 2,   -- entries with manual_show_mode = 1
    auto_close_program       = true, -- close overlay automatically
    auto_close_duration      = 5,   -- seconds until auto-close
    update_visual_progress   = true, -- update clock/progress while visible
    update_progress_duration = 5,   -- seconds between updates

    -- Compact now-playing overlay --------------------------------------------
    compact_position   = 'top_left', -- top_left, top_right, bottom_left, bottom_right
    compact_margin     = 24,         -- pixels from screen corner
    compact_title_size = '30',       -- programme title font size
    compact_info_size  = '18',       -- time/percentage font size

    -- Accent theme ------------------------------------------------------------
    theme = 'auto',                  -- auto (portal/KDE/env accent) or fallback
    theme_accent = '',               -- fixed accent: '#RRGGBB' or 'R,G,B'
    theme_env = 'MPV_EPG_ACCENT',    -- env var with '#RRGGBB' for auto mode
    theme_kdeglobals = '',           -- optional kdeglobals path, '' = auto-detect
    theme_refresh_interval = 2,      -- seconds between local accent checks
    theme_portal_interval = 15,      -- seconds between portal rechecks (no kdeglobals)

    -- Channel logos (mpv-mpris / KDE Connect) --------------------------------
    logo_enabled = true,             -- publish tvg-logo as cover-art-files
    logo_cache_dir = '',             -- '' = $XDG_CACHE_HOME/mpv-logos or ~/.cache/mpv-logos

    -- EPG cache and time -----------------------------------------------------
    auto_cache_refresh = true,   -- refresh stale cache in background
    cache_refresh_days = 2,      -- cache age before refresh
    all_cache_in_memory = false, -- false = index slices, true = full cache in RAM
    ignore_noepg_m3u = true,     -- skip playlists without url-tvg
    force_time_shift = 0,        -- extra EPG shift in hours
    ignore_tvg_shift = true,     -- ignore tvg-shift from M3U header
    ignore_time_zone = false,    -- treat programme times as local time

    -- External tools ----------------------------------------------------------
    curl_path = '/usr/bin/curl',
    zip_path = '/usr/bin/gzip',
    zip_software = 1, -- 1 = gzip, 2 = 7-Zip

    -- Typography and layout (colors come from the dynamic theme) -------------
    title_size = '50',
    description_size = '25',
    progress_size = '40',
    upcoming_title_size = '35',
    upcoming_time_size = '25',
    upcoming_description_size = '17',
    tomorrow_prefix_size = '25',
    no_epg_size = '25',
    background = true,
    background_opacity = '40',
    background_for_info = '25',
    background_for_light = '0.2',
    clock = true,
    clock_bold = true,
    brakets = true,
    progress_percentages = true,
    top_title_playinfo_style = 1, -- 1 right, 2 left, 3 under title

    -- Manual color overrides (BGR hex: BBGGRR; uncomment to bypass theme) -----
    -- title_color               = 'FFFFFF',
    -- compact_title_color       = 'FFFFFF',
    -- description_color         = 'D8D8D8',
    -- compact_info_color        = 'D8D8D8',
    -- upcoming_color            = 'FFFFFF',
    -- upcoming_description_color = 'BFBFBF',
    -- tomorrow_prefix_color     = 'FFFFFF',
    -- clock_color               = 'FFFFFF',
    -- progress_bar_color        = 'FFFFFF',
    -- background_color          = '000000',
    -- border_color              = '000000',
    -- no_epg_color              = 'FFFFFF',
    -- message_text_color        = 'FFFFFF',
}
