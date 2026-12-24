# Changelog

## Unreleased

- Channel switch now shows a compact "now playing" overlay (current programme only, no full-screen background) by default (`auto_show_mode = 4`).
- New config keys: `compact_position` (`top_left`, `top_right`, `bottom_left`, `bottom_right`), `compact_margin`, `compact_title_size`, `compact_title_color`, `compact_info_size`, `compact_info_color`.
- Press `h` for the full schedule (auto-closes), `y` to toggle the full schedule, `n` for upcoming programmes/scroll (from compact mode `n` opens the full schedule).
- Refactored `main.lua` into modules: `config.lua`, `util.lua`, `net.lua`, `m3u.lua`, `xmltv.lua`, `cache.lua`, `program.lua`, `osd.lua`, `vendor/slaxml.lua`.
- Added LuaJIT unit tests (`tests/run.lua`) and GitHub Actions workflow.
- Dynamic colour theme (`theme.lua`): accent colour is read from XDG portal `org.freedesktop.appearance accent-color`, then KDE `kdeglobals` (`AccentColor` / selection background), then env `MPV_EPG_ACCENT`, or fixed `theme_accent`; otherwise a neutral VLC-style white/gray-on-black fallback is used.
- System accent changes are detected while mpv runs (KDE file poll every `theme_refresh_interval`, portal recheck every `theme_portal_interval`) and repaint the visible overlay.
- All previously hard-coded outline/message colours now use palette keys `border_color` and `message_text_color`; explicit colour keys in `conf.lua` override the automatic palette.
- Cache loader now supports negative programme timezone values and avoids temporary files for slice loading.

## v0.1.0 - 2026-12-24

- Initial release of mpv-epg, an EPG overlay for mpv for M3U playlists (`url-tvg`/`x-tvg-url`, `tvg-id`).
- English-only user messages.
- EPG cache is stored in `~/.cache/mpv-epg`.
