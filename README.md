# mpv-epg

TV programme guide overlay for IPTV M3U playlists in [mpv](https://mpv.io).

`mpv-epg` loads an M3U playlist or playlist URL, downloads its EPG data
(`url-tvg`) into a local cache and shows the current programme while you watch.
On channel switch or when a new stream starts, only the currently running
programme appears in a small corner overlay, so the video stays visible. The
full schedule including upcoming programmes is available on demand by key.

## Features

- Compact "now playing" overlay on channel switch (`auto_show_mode = 4`):
  current programme only, no full-screen background; position configurable
  (top/bottom, left/right).
- Full schedule with descriptions for today and tomorrow: press `h`, `y` or
  `n`.
- Dynamic accent colours derived from the system accent colour (XDG desktop
  portal or KDE `kdeglobals`), with live updates when the accent changes.
- Channel logos (`tvg-logo`): downloaded asynchronously into a cache directory
  and published via `cover-art-files` so `mpv-mpris` / KDE Connect show the
  current channel's artwork.
- Local EPG cache with an index file for large guides, slice loading per
  channel and optional in-memory mode.
- Time zone handling for XMLTV timestamps, playlist `tvg-shift` and manual
  shifts.

## Requirements

- `mpv` (tested with mpv 0.38–0.42 on Debian 12–14; Windows support is
  included but less tested)
- `curl` for downloads
- `gzip` or `7z` for unpacking `.gz` / `.zip` EPG sources
- `gdbus` (optional, Linux): used to read the XDG portal accent colour; without
  it the KDE `kdeglobals` accent or the fallback palette is used

```sh
apt install mpv curl gzip
```

## Installation

Install the complete directory inside `$HOME/.config/mpv/scripts/`:

```sh
git clone https://github.com/mydcc/mpv-epg.git "$HOME/.config/mpv/scripts/mpv-epg"
```

Update later with:

```sh
cd "$HOME/.config/mpv/scripts/mpv-epg" && git pull
```

The script needs all Lua files in that directory (`main.lua` plus the modules,
`conf.lua` and `vendor/slaxml.lua`); do not copy `main.lua` alone.

## Usage

```sh
mpv --hwdec iptv.m3u
mpv --hwdec https://example.com/iptv.m3u
```

`--hwdec` is recommended for hardware video decoding.

## Controls

| Key   | Action |
|-------|--------|
| `h`   | Show the full schedule (auto-closes after `auto_close_duration`, default 5 s) |
| `y`   | Toggle the full schedule on/off (stays visible until toggled or `esc`) |
| `n`   | Scroll to upcoming programmes; from the compact overlay it opens the full schedule |
| `u`   | Force an EPG update for the current playlist |
| `g`   | Preload all EPG caches and look up the current channel in any of them |
| `esc` | Close the overlay |

Keys are configurable in `conf.lua`.

## Playlist format

For EPG lookup the M3U playlist should provide a `url-tvg` entry pointing to an
XMLTV file or a `.gz`/`.zip` archive, and channels should have a `tvg-id`:

```m3u
#EXTM3U url-tvg="http://example.com/epg.xml.gz, https://example.com/epg.xml" tvg-shift="+3"
#EXTINF:-1 tvg-id="channel_id" group-title="Group name",Channel name
http://example.com/tvstream
```

If `tvg-id` is missing, `mpv-epg` falls back to matching the channel name
(`display-name`) or stream URL against the EPG data. `x-tvg-url` is not parsed;
use `url-tvg`.

## EPG cache

The cache is stored in:

- Linux: `$HOME/.cache/mpv-epg/`
- Windows: under mpv's home directory, `~~home/mpv-epg/`

By default a small index file is loaded and only the selected channel's slice
is read from the cache file (`all_cache_in_memory = false`). For small guides
you can set `all_cache_in_memory = true` to load everything into RAM. If an old
cache file has no index file, the index is generated automatically once.

The cache is reused across starts. If programmes are missing, update it manually
with `u`. Automatic expiry can be enabled in `conf.lua`:

```lua
auto_cache_refresh = true,
cache_refresh_days = 2,
```

## Configuration

Edit `conf.lua` in the script directory. All keys are optional; defaults live in
`config.lua`. The file is Lua, so changes apply after restarting mpv.

### Compact overlay

`auto_show_mode = 4` (default) shows only the current programme without a
full-screen background:

```lua
auto_show_mode = 4,
compact_position = 'top_left', -- top_left, top_right, bottom_left, bottom_right
compact_margin = 24,
compact_title_size = '30',
compact_info_size = '18',
auto_close_program = true,
auto_close_duration = 5,
```

Set `auto_close_program = false` to keep the compact overlay visible. Other
auto modes: `1` manual detail, `2` full detail, `3` light mode.

### Dynamic accent colours

Colours are resolved at runtime by `theme.lua`. Source priority:

1. `theme_accent` in `conf.lua` — fixed accent as `'#RRGGBB'` or `'R,G,B'`
2. `MPV_EPG_ACCENT` environment variable (name configurable via `theme_env`)
3. XDG desktop portal `org.freedesktop.appearance accent-color` (used by
   OpenTubeX and other desktop apps; Linux, requires `gdbus`)
4. KDE `kdeglobals`: `[General] AccentColor`, then
   `[Colors:Selection] BackgroundNormal`
5. Neutral VLC-style fallback: white/gray text on black, translucent dark
   background

The accent colour is converted from RGB to ASS BGR. Accent text roles (title,
compact title, clock, progress bar, tomorrow prefix, "no EPG" message, info
banner) are lightened to a readable luminance; the background gets a dark tint
of the accent. Descriptions/info text stay light gray, upcoming titles white,
and outlines black.

Relevant keys in `conf.lua`:

```lua
theme = 'auto',                  -- 'auto' or 'fallback'
theme_accent = '',               -- optional fixed accent '#RRGGBB' or 'R,G,B'
theme_env = 'MPV_EPG_ACCENT',    -- env var for auto mode
theme_kdeglobals = '',           -- optional path to kdeglobals, '' = auto
theme_refresh_interval = 2,      -- seconds between accent checks, 0 = off
theme_portal_interval = 15,      -- portal recheck when no kdeglobals is present
```

While mpv runs, `theme.lua` watches the accent source. When KDE changes the
accent (for example because the wallpaper changed), the local `kdeglobals`
change is picked up within `theme_refresh_interval` (default 2 s). On desktops
without `kdeglobals`, the portal is rechecked every `theme_portal_interval`
seconds. A visible overlay is repainted with the new colours immediately; a
hidden overlay uses them on its next appearance.

To force neutral colours set `theme = 'fallback'`. Individual colours can still
be overridden in `conf.lua`; uncomment the corresponding key (for example
`title_color = 'FFAA00'`). Explicit colour keys override the automatic palette.
Values are ASS colours in BGR hex (`BBGGRR`), while `theme_accent` and the
sources use RGB (`#RRGGBB`).

The KDE/portal adapters are Linux-specific. On Windows and macOS use
`theme_accent` or `MPV_EPG_ACCENT`; without them the neutral fallback is used.

### Channel logos (mpv-mpris / KDE Connect)

`mpv-epg` reads `tvg-logo` from the current M3U playlist and publishes the
matching local file as `cover-art-files`, which `mpv-mpris` exposes to KDE and
KDE Connect as the current artwork. Logos are cached by channel ID (falling
back to `tvg-name` or channel name):

- Cache directory: `$XDG_CACHE_HOME/mpv-logos` or `~/.cache/mpv-logos`
  (existing logo caches from the standalone helper are reused)
- Missing logos are downloaded asynchronously with `curl` (using `curl_path`)
  and stored as `<id>.<ext>`; playback is not blocked
- The logo is set early on playlist start, on every channel switch and on
  `file-loaded`; entries without `tvg-logo` clear the artwork

```lua
logo_enabled = true,   -- set false to disable logo lookup/download
logo_cache_dir = '',   -- optional custom directory, '' = default above
```

The standalone `mpris-logo.lua` helper is no longer needed when this is active;
do not run both at the same time. `mpv-mpris` still has to be installed for the
artwork to reach KDE/KDE Connect.

### Windows

Use a portable mpv build and place the `mpv-epg` directory in
`portable-config\scripts\mpv-epg`. Install `curl` and `gzip` (or 7-Zip), then
set the paths in `conf.lua`:

```lua
curl_path = 'C:\\Program Files\\curl\\bin\\curl.exe',
zip_path = 'C:\\Program Files\\gzip\\bin\\gzip.exe',
zip_software = 1, -- 1 = gzip, 2 = 7-Zip
```

On Windows configure accents with `theme_accent` or the `MPV_EPG_ACCENT`
environment variable.

## Development and tests

`main.lua` contains the mpv wiring (events, key bindings, timers) and uses:

- `config.lua` — defaults, messages, config loading
- `theme.lua` — accent colour sources and palette derivation
- `util.lua` — time and string helpers
- `net.lua` — curl, archive extraction, playlist source helpers
- `m3u.lua` — M3U parsing for channel IDs and EPG URLs
- `xmltv.lua` — XMLTV parser
- `cache.lua` — cache save/load, index generation and slices
- `program.lua` — programme lookup and overlay text formatting
- `osd.lua` — overlay, progress bar, clock and info messages
- `logos.lua` — `tvg-logo` lookup, async download/cache and `cover-art-files`
- `vendor/slaxml.lua` — vendored SLAXML parser

Run the test suite with LuaJIT:

```sh
luajit tests/run.lua
```

The suite covers config/message handling, time helpers, M3U/XMLTV parsing,
cache roundtrips, programme formatting, OSD helpers, theme sources/watcher,
channel logo lookup/download and the `main.lua` wiring with stubbed mpv APIs.
CI runs the same command on every push and pull request
(`.github/workflows/tests.yml`).

For A/V sync probing there is `tests/avsync_probe.lua`: it samples mpv's
`avsync`, drop counters and position while switching playlist entries. Example:

```sh
MPV_PROBE_OUT=/tmp/probe.csv MPV_SWITCH_INTERVAL=3 MPV_PROBE_DURATION=12 \
mpv --no-config --vo=null --ao=null \
  --script=tests/avsync_probe.lua --script=main.lua playlist.m3u
```
