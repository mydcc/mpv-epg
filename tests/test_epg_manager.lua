local h = require 'tests.helper'
local t0 = h.checks
local epg_manager_mod = require 'epg_manager'
local m3u = require 'm3u'
local net = require 'net'

local timeouts = {}
local updates = {}
local fetches = {}
local changes = 0
local preload_calls = 0

local playlist = table.concat({
   '#EXTM3U url-tvg="http://example.com/epg.xml" tvg-shift="+2"',
   '#EXTINF:-1 tvg-id="ch1" tvg-name="One",Channel One',
   'http://stream.example/1',
}, '\n')

local cache = {
   statuses = {},
   indexes = {},
   loaded = {},
   generated = {},
   load_index_calls = 0,
   load_calls = 0,
   generate_calls = 0,
}
function cache.status(config, utils, url)
   return 'file-' .. url, cache.statuses[url] or 'fresh'
end
function cache.load_index(filename)
   cache.load_index_calls = cache.load_index_calls + 1
   return cache.indexes[filename]
end
function cache.load(filename)
   cache.load_calls = cache.load_calls + 1
   return cache.loaded[filename]
end
function cache.generate_index(filename)
   cache.generate_calls = cache.generate_calls + 1
   return cache.generated[filename] ~= nil, cache.generated[filename]
end

local fake_updater_instance = {
   update = function(self, url, force)
      updates[#updates + 1] = {url = url, force = force}
   end,
   fetch_text = function(self, url, cb)
      fetches[#fetches + 1] = {url = url, cb = cb}
   end,
}
local updater_mod = {
   new = function(deps)
      return fake_updater_instance
   end,
}

local loads = 0
local local_playlist_data = playlist
local net_mod = {
   is_m3u_data = net.is_m3u_data,
   load_file_to_data = function(path)
      loads = loads + 1
      return local_playlist_data
   end,
}

local manager = epg_manager_mod.new({
   mp = {
      add_timeout = function(seconds, cb)
         timeouts[#timeouts + 1] = {seconds = seconds, cb = cb}
      end,
   },
   utils = {},
   config = {ignore_noepg_m3u = true, all_cache_in_memory = false},
   msg_text = {found_channel = 'Found', found_stream = 'Stream', found_epg_source = 'Source'},
   net = net_mod,
   m3u = m3u,
   cache = cache,
   xmltv = {},
   updater = updater_mod,
   SLAXML = {},
   mp_msg = {info = function() end, warn = function() end},
   log = {info = function() end, error = function() end},
   on_epg_changed = function() changes = changes + 1 end,
   on_preload_all = function() preload_calls = preload_calls + 1 end,
})

-- Local playlist parse and cached metadata ------------------------------------
local sync = manager:ensure_playlist('/tmp/pl.m3u', false)
h.eq(sync, true, 'local playlist loads synchronously')
h.eq(loads, 1, 'local playlist read once')
h.eq(manager:path(), '/tmp/pl.m3u', 'playlist path stored')
h.eq(manager:ready(), true, 'playlist ready flag')
h.eq(manager:is_m3u(), true, 'playlist detected as M3U')
h.eq(manager:data(), playlist, 'playlist data cached')
h.eq(manager.epg_ids['Channel One'], 'ch1', 'channel id mapping built')
h.eq(#manager.epg_urls, 1, 'EPG URL parsed')
h.eq(manager.epg_urls[1], 'http://example.com/epg.xml', 'EPG URL value')
h.eq(manager.has_epg_url, true, 'has EPG URL flag')
h.eq(manager:time_shift(), 2, 'tvg-shift parsed')
local variants = manager:search_variants('Channel One', 'http://stream.example/1')
h.eq(variants[1], 'ch1', 'search variant by tvg-id')
h.eq(variants[2], 'Channel One', 'search variant by title')
h.eq(variants[3], nil, 'keys found by title and stream URL are listed once')
-- Media title unknown to the playlist: the stream URL still finds the channel
local by_url = {}
for i, v in ipairs(manager:search_variants('Some Stream Metadata', 'http://stream.example/1')) do
   by_url[i] = v
end
h.eq(by_url[2], 'ch1', 'URL fallback resolves the tvg-id')
h.eq(by_url[3], 'Channel One', 'URL fallback resolves the channel name')
h.eq(loads, 1, 'repeat ensure with same path does not reload')
sync = manager:ensure_playlist('/tmp/pl.m3u', false)
h.eq(sync, true, 'cached playlist remains ready')
h.eq(loads, 1, 'cached playlist not read again')

-- Cache preparation: stale-while-revalidate behavior --------------------------
local url = 'http://example.com/epg.xml'
local filename = 'file-' .. url
cache.statuses[url] = 'stale'
cache.indexes[filename .. '_index'] = {ch1 = {from = 0, to = 10}}
updates = {}
manager:setup_epg_for_playlist(false)
h.ok(manager.caches_index[filename] ~= nil, 'stale cache index loaded immediately')
h.eq(#updates, 1, 'stale cache schedules background update')
h.eq(updates[1].url, url, 'update url matches EPG url')
h.eq(updates[1].force, false, 'stale refresh not forced')

cache.statuses[url] = 'fresh'
updates = {}
cache.indexes[filename .. '_index'] = {ch1 = {from = 0, to = 11}}
manager:setup_epg_for_playlist(false)
h.eq(#updates, 0, 'fresh cache does not trigger update')

cache.statuses[url] = 'missing'
updates = {}
manager:setup_epg_for_playlist(false)
h.eq(#updates, 1, 'missing cache triggers background update')

updates = {}
manager:setup_epg_for_playlist(true)
h.eq(#updates, 1, 'forced setup triggers update')
h.eq(updates[1].force, true, 'forced setup passes force flag')

-- Missing index generation is deferred ----------------------------------------
cache.indexes[filename .. '_index'] = nil
cache.statuses[url] = 'fresh'
cache.generated[filename] = {ch1 = {from = 0, to = 9}}
local changes_before = changes
manager.caches_index[filename] = nil
manager:setup_epg_for_playlist(false)
h.eq(#timeouts, 1, 'missing index schedules deferred generation')
h.eq(cache.generate_calls, 0, 'index generation not done inline')
timeouts[1].cb()
h.eq(cache.generate_calls, 1, 'timeout runs index generation')
h.ok(manager.caches_index[filename] ~= nil, 'generated index stored')
h.eq(changes, changes_before + 1, 'index generation notifies overlay refresh')

-- on_updated updates state and notifies only for current playlist URLs --------
local index2 = {ch1 = {from = 0, to = 20}}
local changes2 = changes
manager:on_updated(true, filename, url, {ch1 = {}}, {'alias'}, index2)
h.eq(manager.caches_index[filename], index2, 'updated index installed')
h.eq(changes, changes2 + 1, 'update for active EPG URL notifies')
local changes3 = changes
manager:on_updated(true, 'other-file', 'http://example.com/other.xml', {}, nil, {})
h.eq(changes, changes3, 'update for foreign URL does not notify')
manager:on_updated(false, filename, url, {}, nil, nil)
h.eq(changes, changes3, 'failed update does not notify')

-- In-memory mode stores cache and loaded data --------------------------------
manager.config.all_cache_in_memory = true
local mem_loaded = {ch1 = {{title = 'Mem'}}}
cache.loaded['mem-file'] = mem_loaded
cache.statuses[url] = 'stale'
updates = {}
manager.caches_index = {}
manager:load_cache_into_state('mem-file')
h.ok(manager.caches['mem-file'] ~= nil, 'in-memory cache loaded')
h.eq(manager.caches['mem-file']['ch1'][1].title, 'Mem', 'in-memory cache content')
manager:on_updated(true, 'mem-file', url, mem_loaded, {'alias'}, {})
h.eq(manager.caches['mem-file'], mem_loaded, 'updated in-memory cache stored')
h.ok(manager.caches_alias['mem-file'] ~= nil, 'updated in-memory alias stored')
manager.config.all_cache_in_memory = false

-- Remote playlist fetch is asynchronous and token-guarded ---------------------
loads = 0
local remote_path = 'http://example.com/remote.m3u'
local callback_count = 0
local sync_remote = manager:ensure_playlist(remote_path, false, function() callback_count = callback_count + 1 end)
h.eq(sync_remote, false, 'remote playlist does not block')
h.eq(#fetches, 1, 'remote playlist fetch started')
h.eq(fetches[1].url, remote_path, 'fetch uses remote playlist path')
local old_cb = fetches[1].cb
-- supersede with another remote playlist before first fetch returns
local remote2 = 'http://example.com/remote2.m3u'
manager:ensure_playlist(remote2, false, function() callback_count = callback_count + 1 end)
h.eq(#fetches, 2, 'second remote fetch started')
old_cb(true, playlist)
h.eq(callback_count, 0, 'stale playlist response ignored')
h.eq(manager:path(), remote2, 'stale response does not replace path')
fetches[2].cb(true, playlist)
h.eq(callback_count, 1, 'current playlist callback invoked')
h.eq(manager:is_m3u(), true, 'remote playlist parsed')
h.eq(manager:ready(), true, 'remote playlist ready')

manager:ensure_playlist('http://example.com/fail.m3u', false, function() callback_count = callback_count + 1 end)
fetches[#fetches].cb(false, nil)
h.eq(callback_count, 2, 'failed playlist fetch still invokes callback')
h.eq(manager:is_m3u(), false, 'failed playlist is not M3U')

-- Preload fallback when no EPG URL and ignore_noepg_m3u is false --------------
local no_epg_data = '#EXTM3U\n#EXTINF:-1,Chan\nhttp://stream/x'
manager.config.ignore_noepg_m3u = false
manager:apply_playlist_data(no_epg_data)
manager.has_epg_url = false
preload_calls = 0
manager:setup_epg_for_playlist(false)
h.eq(preload_calls, 1, 'no EPG URL triggers preload fallback')
manager:rebuild_ids()
h.eq(manager.epg_ids['Chan'], 'Chan', 'rebuild_ids refreshes lookup tables')
manager:set_data('custom')
h.eq(manager:data(), 'custom', 'set_data updates playlist data')

h.report('test_epg_manager', t0)
