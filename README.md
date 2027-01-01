# mpv-epg

TV programme guide overlay for IPTV M3U playlists in [mpv](https://mpv.io).

`mpv-epg` loads an M3U playlist or playlist URL, downloads its EPG data
(`url-tvg`) into a local cache and shows the current programme while you watch.
On channel switch or when a new stream starts, only the currently running
programme appears in a small corner overlay, so the video stays visible. The
full schedule including upcoming programmes is available on demand by key.

## Features

- Compact "now playing" overlay on channel switch (`auto_show_mode = 4`):
  text only without background panel or accent bar: large accent programme
  title left, always written out in full on one line, channel and time range
  right (`SAT.1 · 22:25–00:45`), plus a
  compact top OSD progress bar and clock; no description, percentage or
  remaining time. Corner (top/bottom, left/right) configurable.
- Channel browsing inside the guide: `←` / `→` show another channel's
  programme while the current one keeps playing, `ENTER` switches to it.
- Normal videos and streams outside M3U playlists: compact overlay (title,
  uploader/artist or host, position/duration or `LIVE`, current chapter) with
  a top progress bar including chapter ticks; `TAB` opens a detail view with
  truncated description and chapter list.
- Full guide with descriptions for today and tomorrow (titles written out in
  full; the guide also opens on channels without EPG data): one `JETZT` hero
  header (channel, date, time range, remaining time, large accent title,
  two-line description), paged programme rows with time column, title and
  two-line description, day separators, alternating bands, footer key hints
  and page indicator. Typography is enlarged and readable (at 1080p: guide
  title 51 px, upcoming title 36 px, body/day/footer 30 px). `TAB` toggles it,
  `c` shows the compact now-playing overlay on demand, and `F1` shows the
  active key bindings.
- Dynamic accent colours derived from the system accent colour (XDG desktop
  portal or KDE `kdeglobals`), with live updates when the accent changes.
- Channel logos (`tvg-logo`): downloaded asynchronously into a cache directory
  and published via `cover-art-files` so `mpv-mpris` / KDE Connect show the
  current channel's artwork.
- Local EPG cache with an index file for large guides, slice loading per
  channel and optional in-memory mode; stale caches refresh asynchronously in
  the background without blocking playback.
- Playlist and EPG data are treated as untrusted input: downloads are
  size-limited, `https` is never downgraded to `http` by a redirect, message
  and log text is sanitized, and credentials in feed addresses are redacted in
  logs, messages, file names and the cache header.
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
`config.lua` and `vendor/slaxml.lua`); do not copy `main.lua` alone. Running it
directly also works — with a path (`--script=/path/to/mpv-epg/main.lua`), with a
bare file name from the script directory (`mpv --script=main.lua ...`), or by
passing the script directory itself; the module files must stay side by side.

## Usage

```sh
mpv --hwdec iptv.m3u
mpv --hwdec https://example.com/iptv.m3u
```

`--hwdec` is recommended for hardware video decoding.

**Logs and credentials:** mpv-epg redacts feed addresses in its own messages,
file names and cache header. mpv itself, however, logs subprocess (`curl`)
calls including the full address when started verbosely (`-v`). Treat such
logs as secrets: remove playlist and EPG addresses (they often contain
usernames and passwords) before publishing them, for example in bug reports.

## Controls

| Key   | Action |
|-------|--------|
| `TAB` | Toggle the full guide on/off (stays open until `TAB` or `esc`) |
| `↑` / `↓` or mouse wheel `WHEEL_UP` / `WHEEL_DOWN` | Previous / next guide page – active only while the full guide is open |
| `PgUp` / `PgDn` | Skip five guide pages – guide only |
| `←` / `→` | Show the previous / next channel's programme without switching; channels without EPG data are skipped – guide only |
| `ENTER` | Switch to the shown channel – guide only |
| `HOME` | Back to the playing channel – guide only |
| `c`   | Show the compact now-playing overlay on demand (auto-closes) |
| `F5`  | Reload M3U metadata and force a background EPG update for the current playlist |
| `F6`  | Preload all EPG caches and look up the current channel in any of them |
| `F1`  | Show / hide the key binding panel |
| `esc` | Close the overlay |

The guide-only keys and the mouse wheel are bound through a modal mpv input
section that is enabled only while the full guide is visible. With the guide
closed, arrow keys keep mpv's seek behavior and the mouse wheel keeps volume
control. No
legacy `h`/`y`/`n`/`k` bindings are registered; all keys are configurable in
`config.lua` or `mpv-epg.conf`.

The `TAB` binding follows the actual overlay state: if the full guide is visible
it closes it, otherwise it opens it persistently. Closing via `esc` or a channel
switch does not leave a stale state behind.

## Playlist format

For EPG lookup the M3U playlist should provide a `url-tvg` entry pointing to an
XMLTV file or a `.gz`/`.zip` archive, and channels should have a `tvg-id`:

```m3u
#EXTM3U url-tvg="http://example.com/epg.xml.gz, https://example.com/epg.xml" tvg-shift="+3"
#EXTINF:-1 tvg-id="channel_id" group-title="Group name",Channel name
http://example.com/tvstream
```

If `tvg-id` is missing, `mpv-epg` falls back to matching the channel name
(`display-name`) or stream URL against the EPG data. Some providers name the
EPG address `x-tvg-url` instead of `url-tvg`; both are read (`url-tvg` first,
with an address listed in both used only once).

## EPG cache

The cache is stored in:

- Linux: `$HOME/.cache/mpv-epg/`
- Windows: under mpv's home directory, `~~home/mpv-epg/`

By default a small index file is loaded and only the selected channel's slice
is read from the cache file (`all_cache_in_memory = false`). For small guides
you can set `all_cache_in_memory = true` to load everything into RAM. If an old
cache file has no index file, the index is generated automatically once.

Caches written by earlier versions (former URL-derived file name and former
line format) are converted once on first use: the cache is rewritten in the
current tab-separated format under a host-and-hash file name with a redacted
header, and the former files are removed. The converted programmes are
available immediately, including offline; a former-name file without a
recognizable cache header is left untouched.

The M3U file is read once per playlist; switching channels reuses cached
playlist metadata and does not re-read or re-download the playlist. The cache
is reused across starts and shown immediately when present. If programmes are
missing, update it manually with `F5`; `F5` reloads the M3U metadata and triggers
a background refresh while the existing guide stays usable.

Automatic stale-while-revalidate refresh is enabled by default in `config.lua`:

```lua
auto_cache_refresh = true,
cache_refresh_days = 2,
```

Stale or missing caches are downloaded, unpacked and parsed asynchronously in
the background (network and archive commands do not block playback). A
successful update atomically replaces the cache and index files; a failed
update leaves the previous cache untouched. If no cache exists yet, the first
EPG overlay appears when the background update completes.

## Configuration

Put your personal settings in `mpv-epg.conf`:

- Linux: `~/.config/mpv/script-opts/mpv-epg.conf`
- Windows (portable mpv): `portable-config\script-opts\mpv-epg.conf`

It is a plain `key=value` file, one option per line, `#` starts a comment:

```conf
# mpv-epg.conf — lives outside the script directory, survives `git pull`
font_size=19
compact_position=top_right
auto_close_duration=8
# disable a hotkey by leaving the value empty:
key_update_epg=
```

Values can also be passed per run: `mpv --script-opts=mpv-epg-font_size=25 ...`.
Precedence (lowest to highest): built-in defaults in `settings.lua` →
`config.lua` → `mpv-epg.conf` → `--script-opts`. Numbers and booleans are
converted automatically (`font_size=25`, `auto_show_program=no`).

`config.lua` in the script directory stays as the shipped, fully commented
defaults reference (a plain Lua 5.1 table with grouped sections). Every key
documented in this README works in both files; edits in `config.lua` still
apply, but `git pull` can overwrite or conflict with them — move personal
changes to `mpv-epg.conf` before updating. Disable a hotkey with an empty
value in `mpv-epg.conf` or `false` in `config.lua`. Changes apply after
restarting mpv.

The display language follows the system locale by default (`language = 'auto'`);
set it to `'de'` or `'en'` explicitly to override that.

### Compact overlay

`auto_show_mode = 4` (default) shows the current programme as a text-only
overlay in the configured screen corner without background panel or accent
bar: large accent title on the left, channel and time range on the right
(`SAT.1 · 22:25–00:45`). The title is never wrapped or cut off: if it does not
fit beside channel and time, those move underneath it, and only a title wider
than the whole row is scaled down. Text and clock have a 2 px outline at 1080p. Title and info keep the original compact presentation
sizes and corner margin (at 1080p: 45 px title, 27 px info, 36 px margin). A
compact top OSD progress bar and clock are shown without the full-screen
dimming background. Descriptions, percentages and remaining time are omitted.

```lua
auto_show_mode = 4,
compact_position = 'top_left', -- top_left, top_right, bottom_left, bottom_right
auto_close_program = true,
auto_close_duration = 5,
```

Set `auto_close_program = false` to keep the compact overlay visible. Other
auto modes: `1` manual detail, `2` full detail, `3` light mode.

### Normal videos and streams

Items outside an M3U playlist (single files, direct stream URLs, YouTube via
`ytdl_hook`) get the video overlay instead of EPG data: `auto_show_mode`
applies (`4` compact, other modes the detail view), `c` shows compact,
`TAB` toggles the detail view with description and chapter list. Data comes
from mpv properties (`media-title`, `metadata` uploader/artist,
`duration`/`time-pos`, `chapter-list`, `ytdl_description`); a stream is shown
as `LIVE` when `ytdl_is_live` is set or no duration is known. M3U playlists
(`.m3u`/`.m3u8`) keep the EPG behaviour unchanged.

```lua
video_enabled           = true,
video_chapters          = true, -- chapter line, bar ticks and chapter list
video_description_lines = 6,    -- description lines in the detail view
```

### Typography and scaling

All typography and spacing share one scale derived from the window height and
the single `font_size` default in `config.lua` (19 = base text size at 1080p
height). At 1080p the guide uses 51 px title, 36 px upcoming titles and 30 px
for body, descriptions, time column, day separator and footer; the compact
overlay keeps 45 px title and 27 px info. Progress bar, margins and the single
shared clock (54 px in both views) scale together when the mpv window is
resized or `font_size` changes. There are no separate size keys for guide,
compact overlay, rows, footer or the no-EPG message.

```lua
font_size = 19, -- scales guide, compact overlay, spacing, progress bar and clock
```

`font_size` defaults to 19 and accepts 6–48; invalid values (zero, negative,
non-numeric, infinite/NaN) fall back to 19.

### Dynamic accent colours

Colours are resolved at runtime by `theme.lua`. Source priority:

1. `theme_accent` in `config.lua` — fixed accent as `'#RRGGBB'` or `'R,G,B'`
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

Relevant keys in `config.lua`:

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
be overridden in `config.lua`; uncomment the corresponding key (for example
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
set the paths in `config.lua`:

```lua
curl_path = 'C:\\Program Files\\curl\\bin\\curl.exe',
zip_path = 'C:\\Program Files\\gzip\\bin\\gzip.exe',
zip_software = 1, -- 1 = gzip, 2 = 7-Zip
```

User settings go in `portable-config\script-opts\mpv-epg.conf`. On Windows
configure accents with `theme_accent` or the `MPV_EPG_ACCENT` environment
variable.

## Development and tests

`main.lua` wires the modules to mpv and uses:

- `bootstrap.lua` — creates the EPG cache directory
- `views.lua` — overlay state, scrolling, browsing and repaint timers
- `sources.lua` — loading, refreshing and preloading playlist and EPG data
- `keys.lua` — key bindings and the modal key section of the guide
- `settings.lua` — built-in defaults, UI messages and config loading/merging
- `config.lua` — the single user-editable configuration table
- `theme.lua` — accent colour sources and palette derivation
- `util.lua` — time and string helpers
- `net.lua` — restricted curl requests, file loading and playlist source helpers
- `m3u.lua` — M3U parsing for channel IDs and EPG URLs
- `xmltv.lua` — XMLTV parser
- `cache.lua` — cache save/load, index generation and slices
- `program.lua` — extracts structured schedules from cached EPG data
- `browse.lua` — channel browsing inside the guide
- `video_info.lua` — builds compact/detail info for normal videos from mpv properties
- `guide.lua` — renders the paged full guide in ASS
- `guide_compact.lua`, `guide_video.lua`, `guide_help.lua` — compact overlay,
  video detail view and key panel
- `ass.lua` — text and ASS drawing helpers shared by the views
- `layout.lua` — shared scaling: font sizes, margins, line heights, OSD geometry
- `osd.lua` — overlay, progress bar, clock and info messages
- `logos.lua` — `tvg-logo` lookup, async download/cache and `cover-art-files`
- `epg_manager.lua` — playlist metadata, lookup tables, cache state and refresh scheduling
- `updater.lua` — async EPG download/extract/parse with atomic cache writes
- `vendor/slaxml.lua` — vendored SLAXML parser

Run the test suite with LuaJIT:

```sh
luajit tests/run.lua
```

The suite covers config/message handling, time helpers, M3U/XMLTV parsing,
cache roundtrips and atomic saves, schedule extraction, guide/compact rendering,
OSD helpers, theme sources/watcher, channel logo lookup/download, background
EPG updates and the `main.lua` wiring with stubbed mpv APIs. CI runs the same
command on every push and pull request (`.github/workflows/tests.yml`).

For A/V sync probing there is `tests/avsync_probe.lua`: it samples mpv's
`avsync`, drop counters and position while switching playlist entries. Example:

```sh
MPV_PROBE_OUT=/tmp/probe.csv MPV_SWITCH_INTERVAL=3 MPV_PROBE_DURATION=12 \
mpv --no-config --vo=null --ao=null \
  --script=tests/avsync_probe.lua --script=main.lua playlist.m3u
```
