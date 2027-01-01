-------------------------------------------------------------------------------
-- Built-in defaults, UI messages and config loader for mpv-epg.
-- User configuration: script-opts/mpv-epg.conf (survives updates) on top of
-- the shipped config.lua defaults reference inside the script directory.
-------------------------------------------------------------------------------
local theme = require 'theme'

local M = {}

M.defaults = {
    -- Hotkeys ----------------------------------------------------------------
    key_update_epg          = 'F5',
    key_preload_epg         = 'F6',
    key_guide_toggle        = 'TAB',
    key_show_now            = 'c',
    key_page_prev           = 'UP',
    key_page_next           = 'DOWN',
    key_wheel_prev          = 'WHEEL_UP',
    key_wheel_next          = 'WHEEL_DOWN',
    key_channel_prev        = 'LEFT',
    key_channel_next        = 'RIGHT',
    key_channel_play        = 'ENTER',
    key_guide_home          = 'HOME',
    key_jump_prev           = 'PGUP',
    key_jump_next           = 'PGDWN',
    key_help                = 'F1',
    key_close_program       = 'esc',

    -- Overlay behavior -------------------------------------------------------
    manual_show_mode         = 2,    -- 1/2 full guide, 3 light, 4 compact now
    auto_show_program        = true,
    auto_show_mode           = 4,    -- 1/2 full guide, 3 light, 4 compact now
    auto_close_program       = true,
    auto_close_duration      = 5,
    update_visual_progress   = true,
    update_progress_duration = 5,

    -- Compact now-playing overlay --------------------------------------------
    compact_position      = 'top_left',

    -- Normal videos and streams (non-M3U items) -------------------------------
    video_enabled            = true,
    video_chapters           = true,
    video_description_lines  = 6,

    -- Language and dynamic accent theme --------------------------------------
    language                 = 'auto',
    theme                    = 'auto',
    theme_accent             = '',
    theme_env                = 'MPV_EPG_ACCENT',
    theme_kdeglobals         = '',
    theme_refresh_interval   = 2,
    theme_portal_interval    = 15,

    -- Channel logos ----------------------------------------------------------
    logo_enabled   = true,
    logo_cache_dir = '',

    -- EPG cache and time -----------------------------------------------------
    force_time_shift    = 0,
    ignore_tvg_shift    = true,
    ignore_time_zone    = false,
    ignore_noepg_m3u    = true,
    auto_cache_refresh  = true,
    cache_refresh_days  = 2,
    all_cache_in_memory = false,

    -- External tools ---------------------------------------------------------
    zip_software = 1,
    curl_path    = '/usr/bin/curl',
    zip_path     = '/usr/bin/gzip',

    -- Typography, colors and layout (colors are BGR hex fallbacks) -----------
    font_size                  = 19,
    title_color                = 'FFFFFF',
    description_color          = 'D8D8D8',
    upcoming_color             = 'FFFFFF',
    upcoming_description_color = 'BFBFBF',
    tomorrow_prefix_color      = 'FFFFFF',
    clock                      = true,
    clock_color                = 'FFFFFF',
    clock_bold                 = true,
    progress_bar_color         = 'FFFFFF',
    background                 = true,
    background_opacity         = '40',
    background_color           = '000000',
    border_color               = '000000',
    background_for_info        = '25',
    background_for_light       = '0.2',
    no_epg_color               = 'FFFFFF',
    message_text_color         = 'FFFFFF',
}

M.translations = {
    ['en_US.UTF-8'] = {
        no_desctiption      = 'No description',
        failed_create_dir   = 'Failed to create cache directory',
        found_channel       = 'Found TV channel',
        found_stream        = 'Found stream',
        found_epg_source    = 'Found TV program source',
        found_cache         = 'Found cache',
        skip_download       = 'Skip download',
        unpack_tv_program   = 'Unpack TV program',
        parse_tv_program    = 'Parse TV program',
        failed_parse_tv_program = 'Failed to parse TV program',
        save_tv_to_cache    = 'Save TV program cache',
        load_tv_cache       = 'Load TV cache',
        load_tv_cache_index = 'Load TV cache index',
        generate_cache_index = 'Generate TV cache index',
        expired_cache       = 'Cache expired, refreshing',
        day_today           = 'Today',
        now_label           = 'NOW',
        live_label          = 'LIVE',
        remaining_prefix    = '',
        remaining_suffix    = 'left',
        tomorrow            = 'Tomorrow',
        skip                = 'Skip',
        download_tv_program = 'Download TV program',
        failed_get_data_from = 'Failed to get data from',
        cache_allready_loaded = 'Cache already loaded',
        cache_index_allready_loaded = 'Cache index already loaded',
        no_have_cache       = 'No cache for preload',
        no_have_tv_program  = 'No TV program for this channel',
        no_have_variable_linux   = "Missing 'HOME' environment variable (Linux)",
        no_have_variable_windows = "Missing 'LOCALAPPDATA' environment variable (Windows)",
        no_have_url_to_update_epg = 'The playlist does not have an EPG update link',
        hint_scroll         = 'scroll',
        hint_now            = 'now',
        hint_close          = 'close',
        hint_or             = 'or',
        hint_wheel          = 'Wheel',
        hint_channel        = 'channel',
        hint_play           = 'switch',
        hint_home           = 'back',
        help_title          = 'Key bindings',
        help_in_guide       = 'In the guide',
        help_guide          = 'Programme guide on/off',
        help_now            = 'Current programme',
        help_update         = 'Refresh EPG data',
        help_preload        = 'Load all EPG caches',
        help_help           = 'This help',
        help_close          = 'Close',
        help_page           = 'Previous / next page',
        help_jump           = 'Skip 5 pages',
        help_channel        = 'Browse other channels',
        help_play           = 'Switch to the shown channel',
        help_home           = 'Back to the playing channel',
        key_page_up         = 'PgUp',
        key_page_down       = 'PgDn',
    },
    ['de_DE.UTF-8'] = {
        no_desctiption      = 'Keine Beschreibung',
        failed_create_dir   = 'Cache-Verzeichnis konnte nicht erstellt werden',
        found_channel       = 'TV-Sender gefunden',
        found_stream        = 'Stream gefunden',
        found_epg_source    = 'EPG-Quelle gefunden',
        found_cache         = 'Cache gefunden',
        skip_download       = 'Download übersprungen',
        unpack_tv_program   = 'TV-Programm entpacken',
        parse_tv_program    = 'TV-Programm parsen',
        failed_parse_tv_program = 'TV-Programm konnte nicht geparst werden',
        save_tv_to_cache    = 'TV-Programm-Cache speichern',
        load_tv_cache       = 'TV-Cache laden',
        load_tv_cache_index = 'TV-Cache-Index laden',
        generate_cache_index = 'TV-Cache-Index erzeugen',
        expired_cache       = 'Cache abgelaufen, aktualisiere',
        day_today           = 'Heute',
        now_label           = 'JETZT',
        live_label          = 'LIVE',
        remaining_prefix    = 'noch',
        remaining_suffix    = '',
        tomorrow            = 'Morgen',
        skip                = 'Übersprungen',
        download_tv_program = 'TV-Programm herunterladen',
        failed_get_data_from = 'Daten konnten nicht geladen werden von',
        cache_allready_loaded = 'Cache bereits geladen',
        cache_index_allready_loaded = 'Cache-Index bereits geladen',
        no_have_cache       = 'Kein Cache zum Vorladen',
        no_have_tv_program  = 'Keine TV-Programme für diesen Sender',
        no_have_variable_linux   = "Umgebungsvariable 'HOME' fehlt (Linux)",
        no_have_variable_windows = "Umgebungsvariable 'LOCALAPPDATA' fehlt (Windows)",
        no_have_url_to_update_epg = 'Die Playlist enthält keinen EPG-Aktualisierungslink',
        hint_scroll         = 'blättern',
        hint_now            = 'jetzt',
        hint_close          = 'schließen',
        hint_or             = 'oder',
        hint_wheel          = 'Mausrad',
        hint_channel        = 'Sender',
        hint_play           = 'umschalten',
        hint_home           = 'zurück',
        help_title          = 'Tastenbelegung',
        help_in_guide       = 'In der Programmübersicht',
        help_guide          = 'Programmübersicht ein/aus',
        help_now            = 'Laufende Sendung',
        help_update         = 'EPG-Daten aktualisieren',
        help_preload        = 'Alle EPG-Caches laden',
        help_help           = 'Diese Hilfe',
        help_close          = 'Schließen',
        help_page           = 'Seite zurück / vor',
        help_jump           = '5 Seiten springen',
        help_channel        = 'Andere Sender ansehen',
        help_play           = 'Auf angezeigten Sender umschalten',
        help_home           = 'Zurück zum laufenden Sender',
        key_page_up         = 'Bild↑',
        key_page_down       = 'Bild↓',
    },
}

local function pick_messages(language)
    local lang = language
    if type(lang) ~= 'string' or lang == '' or lang == 'auto' then
        local env = (os.getenv('LC_ALL') or os.getenv('LC_MESSAGES')
                     or os.getenv('LANG') or ''):lower()
        lang = env:match('^de') and 'de' or 'en'
    end
    lang = tostring(lang):lower()
    if lang:match('^de') then
        return M.translations['de_DE.UTF-8']
    end
    return M.translations['en_US.UTF-8']
end

function M.load(mp_msg)
    local config = {}
    for name, value in pairs(M.defaults) do
        config[name] = value
    end

    -- Merge user configuration from config.lua (the shipped defaults reference).
    local overrides = {}
    local success, user_config = pcall(require, 'config')
    if success and type(user_config) == 'table' then
        for name, value in pairs(user_config) do
            if config[name] ~= nil then
                config[name] = value
                overrides[name] = value
            end
        end
    else
        mp_msg.warn('mpv-epg: Ignore config.lua -> ', user_config or '')
    end

    -- Layer script-opts on top: ~~/script-opts/mpv-epg.conf and
    -- --script-opts=mpv-epg-<key>=<value>. That file lives outside the
    -- script directory, so it survives `git pull` updates.
    local ok_options, options_mod = pcall(require, 'mp.options')
    if ok_options and type(options_mod) == 'table'
        and type(options_mod.read_options) == 'function' then
        -- mp.options infers each option's type from the table it receives,
        -- so seed it with values normalized to the defaults' types. Without
        -- this, a boolean `false` hotkey from config.lua would make mpv
        -- parse `key_show_now=c` as a boolean and keep the key disabled.
        -- A script-opt equal to the current value is indistinguishable from
        -- unset (read_options does not report which keys were set).
        local snapshot, before = {}, {}
        for name, default in pairs(M.defaults) do
            local value = config[name]
            if type(default) == 'boolean' then
                value = (value == true or value == 'true'
                         or value == 'yes' or value == 1)
            elseif type(default) == 'number' then
                value = tonumber(value) or default
            elseif type(value) ~= 'string' then
                if value == false then
                    value = ''
                elseif value == nil then
                    value = default
                else
                    value = tostring(value)
                end
            end
            snapshot[name] = value
            before[name] = value
        end
        local ok_read = pcall(options_mod.read_options, snapshot, 'mpv-epg')
        if ok_read then
            for name in pairs(M.defaults) do
                if snapshot[name] ~= before[name] then
                    config[name] = snapshot[name]
                    overrides[name] = snapshot[name]
                end
            end
        else
            mp_msg.warn('mpv-epg: Ignore script-opts (read_options failed)')
        end
    end

    config.cache_file_head = 'mpv-epg-CACHE2'
    config._theme_overrides = overrides
    theme.apply(config, overrides)

    return config, pick_messages(config.language)
end

return M
