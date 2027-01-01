# Changelog

## Unreleased

- User configuration now lives in `script-opts/mpv-epg.conf` (plain `key=value`, survives `git pull` updates of the script directory; runtime overrides via `--script-opts=mpv-epg-<key>=<value>`). `config.lua` stays as the shipped, fully commented defaults reference; hotkeys can be disabled with an empty value.
- Internal: `main.lua` and `guide.lua` are split into one module per task; behaviour unchanged.
- Fixed playlist and cache parsing: commas in quoted attributes no longer corrupt the channel name; channel ids with spaces and titles with quotes survive the cache. Caches in the former format (former file name and line format) are converted once on first use — the rewritten header no longer contains the raw address — and stay usable offline; a former-name file without a recognizable cache header is left untouched.
- Added `x-tvg-url` support alongside `url-tvg` for providers that use the alternative attribute name; an address listed in both is used once.
- Addresses from playlists are passed to `curl` as plain `http`/`https` addresses only (`file://` only for local playlists). Downloads are size-limited (EPG 512 MiB, playlists 64 MiB, logos 16 MiB), and an `https` address is never redirected down to plain `http`. Logs and messages redact credentials even in malformed address spellings (leading whitespace/tabs, protocol-relative or backslash forms).
- Fixed malformed programmes breaking EPG updates: a programme without numeric start/stop times is skipped instead of crashing the cache save and wedging that source until restart. A queued forced re-run keeps the `curl` protocol policy of the queued request.
- Message overlay and log lines are sanitized: text from playlists, EPG data and cache file names can no longer inject ASS markup, escape sequences or forged log lines into the OSD or terminal. Control characters are also cleaned from cache index entries.
- Fixed loading with a bare script file name (`mpv --script=main.lua` from the script directory) and with Windows backslash paths; on Windows a cache directory that cannot be created is now reported instead of crashing the script.

## 0.2.1 - 2026-12-25

- Fixed programme times during summer time: everything was shown one hour early. Half-hour and quarter-hour time zones are no longer truncated (existing caches correct themselves at the next refresh or with `F5`).
- EPG cache files are named after the host and a hash instead of the whole address, so long addresses work and credentials no longer appear in file names; existing caches are renamed on first use. Logs, messages and the cache header show only scheme and host.
- Channel logos: a remote playlist is fetched in the background and no longer delays the start of playback.

## 0.2.0 - 2026-12-25

- Restored `LICENSE.md` (MIT) with the notices of earlier authors and SLAXML.
- Channel browsing inside the guide: `←`/`→` show other channels' programmes without switching, `ENTER` switches, `HOME` returns to the playing channel, `PgUp`/`PgDn` skip five pages. New config keys `key_channel_prev`, `key_channel_next`, `key_channel_play`, `key_guide_home`, `key_jump_prev`, `key_jump_next`.
- Compact overlay: the title is always written out in full on one line (width measured by libass); channel and time range move underneath when needed. Outline of text and clock is now 2 px at 1080p.
- Full guide: programme titles are no longer cut off; the guide also opens on a channel without EPG data so other channels stay reachable.
- Fixed channel lookup: the stream URL now finds the channel when the media title is unknown, also with CRLF playlists.
- `F1` shows a localized key binding panel that stays open until `F1` or `esc`, replacing the five-second one-line message.
- Normal videos and streams (items outside an M3U playlist, e.g. YouTube via `ytdl_hook`): compact overlay with title, source, position/duration or `LIVE` and current chapter, top progress bar with chapter ticks, and a `TAB` detail view with truncated description and chapter list. New config keys `video_enabled`, `video_chapters`, `video_description_lines`; EPG behaviour for M3U playlists is unchanged.
- Non-blocking EPG loading and stale-while-revalidate refresh: playlist metadata is read once per playlist (no re-read/re-download on channel switch); cached EPG is shown immediately; missing or stale caches are downloaded, unpacked and parsed asynchronously in the background; cache and index are replaced atomically only after a successful update. `auto_cache_refresh` now defaults to `true`.
- Manual `F5` reloads M3U metadata and forces a background update while keeping the old guide visible; remote M3U playlists are fetched asynchronously.
- Hotkeys (Schema 1, modal): `TAB` toggles the full guide, `c` shows compact now-playing, `↑`/`↓` and mouse wheel page while the guide is open (enabled through a temporary mpv input section; closed guide keeps normal mpv seek/volume), `F5` refreshes EPG, `F6` preloads caches, `F1` shows key help, `esc` closes. Legacy `h`/`y`/`n`/`k` bindings removed.
- Fixed guide toggle state drifting after `esc`, channel switch or auto-close; the toggle follows actual overlay visibility with no stale state.
- Merged configuration into a single `config.lua` (removed `conf.lua`): grouped sections, concise Lua 5.1 style, Schema A hotkeys and commented color overrides. Built-in defaults, messages and config loading now live in `settings.lua`.
- Added `epg_manager.lua`, `updater.lua` and `settings.lua`; expanded tests (cache status/atomic save, updater, manager, hotkeys, async refresh, single config loader).
- Compact now-playing overlay (`guide.lua`, `layout.lua`): original text-only style without background panel or accent bar, with title on the left, channel and time range on the right (`Sender · 22:25–00:45`), plus compact top OSD progress bar and clock; no description, percentage or remaining time. Title and info use the original compact presentation sizes and corner margin (at 1080p: 45 px title, 27 px info, 36 px corner margin), scaled by window height and `font_size`. New `language = 'auto' | 'de' | 'en'` messages.
- Improved full EPG overview with enlarged typography (`guide.lua`, `layout.lua`, `main.lua`, `osd.lua`): `JETZT` hero header with channel/date/time/remaining meta line, large accent title and two-line description; paginated rows with time column, programme title and two-line description; day separators, alternating bands, footer key hints and page indicator. At 1080p guide title is 51 px, upcoming title 36 px, and body/time/day/footer are harmonized at 30 px; all scale with window height and `font_size`. Full mode adds the darkness background to the shared top progress bar and shared clock (54 px, same size and position as compact); the clock uses the shared style without a separate box.
- Compact overlay fixes: normal-length titles fit one line at 45 px; `font_size` validated and clamped to 6–48; overlays use window OSD resolution so text and OSD pixels match; height-only resizes refresh overlay content; compact clock stays slightly larger than compact title (1.2×) and is shared with the full guide.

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
