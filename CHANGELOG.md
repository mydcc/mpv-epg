# Changelog

## Unreleased

- Non-blocking EPG loading and stale-while-revalidate refresh: playlist metadata is read once per playlist (no re-read/re-download on channel switch); cached EPG is shown immediately; missing or stale caches are downloaded, unpacked and parsed asynchronously in the background; cache and index are replaced atomically only after a successful update. `auto_cache_refresh` now defaults to `true`.
- Manual `F5` reloads M3U metadata and forces a background update while keeping the old guide visible; remote M3U playlists are fetched asynchronously.
- Hotkeys: `h` guide, `y` toggle guide, `c` compact now-playing, `n`/`k` scroll forward/back (open the guide from compact mode), `F5` refresh EPG, `F6` preload caches, `F1` key help, `esc` close. This avoids mpv's built-in `i`, `p`, `u` and `g` bindings; scrolling keeps the original list so back-scrolling works.
- Fixed `y` toggle state drifting after `esc`, channel switch or auto-close; the toggle now follows actual overlay visibility.
- Merged configuration into a single `config.lua` (removed `conf.lua`): grouped sections, concise Lua 5.1 style, Schema A hotkeys and commented color overrides. Built-in defaults, messages and config loading now live in `settings.lua`.
- Added `epg_manager.lua`, `updater.lua` and `settings.lua`; expanded tests (cache status/atomic save, updater, manager, hotkeys, async refresh, single config loader).

## v0.2.0 - 2026-12-24

- New compact "now playing" overlay on channel switch / new stream start (`auto_show_mode = 4`): shows only the current programme in a configurable corner instead of the full-screen guide.
- New config keys: `compact_position` (`top_left`, `top_right`, `bottom_left`, `bottom_right`), `compact_margin`, `compact_title_size`, `compact_info_size`.
- Full schedule remains available on demand: `h` shows the full schedule (auto-closes), `y` toggles it, `n` opens the full schedule from compact mode and scrolls upcoming programmes.
- Dynamic colour theme (`theme.lua`). Accent source priority: `theme_accent` → `MPV_EPG_ACCENT` environment variable (`theme_env`) → XDG portal `org.freedesktop.appearance accent-color` → KDE `kdeglobals` (`AccentColor`, then selection background) → neutral VLC-style white/gray-on-black fallback. `theme = 'fallback'` forces neutral colours.
- Accent changes are detected while mpv runs (KDE file poll every `theme_refresh_interval`, portal recheck for desktops without `kdeglobals`) and repaint a visible overlay automatically.
- All previously hard-coded outline and info-banner colours now use palette keys `border_color` and `message_text_color`; explicit colour keys in `conf.lua` override the automatic palette.
- Channel logos integrated into mpv-epg: `tvg-logo` from the M3U playlist is downloaded asynchronously via `curl` (using `curl_path`) into the logo cache (`$XDG_CACHE_HOME/mpv-logos` or `~/.cache/mpv-logos`) and published through `cover-art-files` for `mpv-mpris` / KDE Connect. New keys: `logo_enabled`, `logo_cache_dir`. The standalone `mpris-logo.lua` helper is no longer required.
- Refactored `main.lua` into modules: `config.lua`, `theme.lua`, `util.lua`, `net.lua`, `m3u.lua`, `xmltv.lua`, `cache.lua`, `program.lua`, `osd.lua`, `logos.lua`, `vendor/slaxml.lua`.
- Added LuaJIT unit/integration tests (`tests/run.lua`), an A/V sync probe (`tests/avsync_probe.lua`) and GitHub Actions workflow `.github/workflows/tests.yml`.
- Cache loader now supports negative programme timezone values and avoids temporary files for slice loading.
- Rewritten `README.md` with installation, controls, compact overlay, dynamic colour configuration, Windows notes and development instructions.

## v0.1.0 - 2026-12-24

- Initial release of mpv-epg, an EPG overlay for mpv for M3U playlists (`url-tvg`/`x-tvg-url`, `tvg-id`).
- English-only user messages.
- EPG cache is stored in `~/.cache/mpv-epg`.
