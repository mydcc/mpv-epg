--[[
mpv-epg configuration (shipped defaults reference)

Loaded by settings.lua via require('config'); must return a Lua 5.1 table.
Omitted keys fall back to the built-in defaults in settings.lua. Personal
settings belong in script-opts/mpv-epg.conf, which overrides this file.
]]

return {
    -- Hotkeys (mpv key names; false disables a binding) ----------------------
    key_guide_toggle        = 'TAB', -- full guide on/off (stays open)
    key_show_now            = 'c',   -- compact now-playing overlay
    -- Page keys are active only while the full guide is open:
    key_page_prev           = 'UP',       -- previous page
    key_page_next           = 'DOWN',     -- next page
    key_wheel_prev          = 'WHEEL_UP', -- previous page (mouse wheel up)
    key_wheel_next          = 'WHEEL_DOWN', -- next page (mouse wheel down)
    key_channel_prev        = 'LEFT',     -- show previous channel's programme
    key_channel_next        = 'RIGHT',    -- show next channel's programme
    key_channel_play        = 'ENTER',    -- switch to the shown channel
    key_guide_home          = 'HOME',     -- back to the playing channel
    key_jump_prev           = 'PGUP',     -- 5 pages back
    key_jump_next           = 'PGDWN',    -- 5 pages forward
    key_update_epg          = 'F5',  -- reload M3U and refresh EPG in background
    key_preload_epg         = 'F6',  -- preload all cached EPG sources
    key_help                = 'F1',  -- show key help
    key_close_program       = 'esc', -- close overlay

    -- Overlay behavior --------------------------------------------------------
    auto_show_program       = true, -- show overlay on channel switch/start
    auto_show_mode           = 4,   -- 1/2 full guide, 3 light (no descriptions), 4 compact
    manual_show_mode         = 2,   -- 1/2 full guide, 3 light, 4 compact
    auto_close_program       = true, -- close overlay automatically
    auto_close_duration      = 5,   -- seconds until auto-close
    update_visual_progress   = true, -- update clock/progress while visible
    update_progress_duration = 5,   -- seconds between updates

    -- Compact now-playing overlay --------------------------------------------
    compact_position   = 'top_left', -- top_left, top_right, bottom_left, bottom_right

    -- Normal videos and streams (items outside an M3U playlist) ---------------
    -- c shows the compact view (title, source, position/duration or LIVE,
    -- current chapter); TAB shows the detail view with description and
    -- chapter list. The top bar shows playback progress with chapter ticks.
    video_enabled           = true,
    video_chapters          = true, -- chapter line, bar ticks and chapter list
    video_description_lines = 6,    -- description lines in the detail view (0 = off)

    -- Language ---------------------------------------------------------------
    language = 'auto', -- auto (system locale), 'de' or 'en'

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
    ignore_noepg_m3u = true,     -- skip playlists without url-tvg/x-tvg-url
    force_time_shift = 0,        -- extra EPG shift in hours
    ignore_tvg_shift = true,     -- ignore tvg-shift from M3U header
    ignore_time_zone = false,    -- treat programme times as local time

    -- External tools ----------------------------------------------------------
    curl_path = '/usr/bin/curl',
    zip_path = '/usr/bin/gzip',
    zip_software = 1, -- 1 = gzip, 2 = 7-Zip

    -- Typography and layout (colors come from the dynamic theme) -------------
    font_size = 19, -- einzige Schriftgröße; Guide, Kompaktansicht, Zeilen und Abstände skalieren mit
    background = true,
    background_opacity = '40',
    background_for_info = '25',
    background_for_light = '0.2',
    clock = true,
    clock_bold = true,

    -- Manual color overrides (BGR hex: BBGGRR; uncomment to bypass theme) -----
    -- title_color               = 'FFFFFF',
    -- description_color         = 'D8D8D8',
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
