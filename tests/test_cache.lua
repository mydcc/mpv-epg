local h = require 'tests.helper'
local t0 = h.checks
local cache = require 'cache'

local tmp = '/tmp/opencode/mpv-epg-cache-test-' .. tostring(math.random(100000, 999999))
os.execute('mkdir -p ' .. tmp)

local utils = {
   join_path = function(a, b) return a .. '/' .. b end,
   file_info = function(path)
      local f = io.open(path)
      if not f then return nil end
      f:close()
      return {mtime = os.time()}
   end,
}

local config = {
   epg_tmp_dir = tmp,
   cache_file_head = 'mpv-epg-CACHE',
   auto_cache_refresh = false,
   cache_refresh_days = 2,
}
local msgs = {
   expired_cache = 'Cache expired, refreshing',
   found_cache = 'Found cache',
   skip_download = 'Skip download',
}

local notices = {}
local notify = function(msg) notices[#notices + 1] = msg end
local errors = {}
local log = {
   info = function() end,
   error = function(...) errors[#errors + 1] = table.concat({...}, ' ') end,
}

local cache_file = tmp .. '/epg-cache'
local cache_table = {
   ch1 = {
      {title = 'Show A', start = '20240101120000', stop = '20240101130000',
       zone = 1, desc = 'First description', name = {'Channel One', 'ch1'}},
      {title = 'Show B', start = '20240101130000', stop = '20240101140000',
       zone = 1, desc = 'Second description', name = {'Channel One', 'ch1'}},
   },
   ch2 = {
      {title = 'Show C', start = '20240101140000', stop = '20240101150000',
       zone = -5, desc = 'Other description', name = {'Channel Two', 'ch2'}},
   },
}

local path = cache.url_to_cache_path(config, utils, 'http://example.com/epg.xml.gz')
h.eq(path, tmp .. '/httpexamplecomepgxmlgz', 'url_to_cache_path flattens URL')

local saved, index = cache.save(config, cache_table, cache_file, 'http://example.com/epg.xml')
h.eq(saved, true, 'cache.save succeeds')
h.ok(index ~= nil, 'cache.save returns in-memory index')
h.ok(index['ch1'] ~= nil and index['ch1'].from and index['ch1'].to, 'index has ch1 range')
h.ok(index['Channel One'] ~= nil, 'index contains display-name alias')
h.ok(index['ch2'] ~= nil, 'index has ch2 range')
h.ok(index['ch2'].from < index['ch2'].to, 'ch2 range is ordered')

local loaded_index = cache.load_index(cache_file .. '_index')
h.ok(loaded_index ~= nil, 'index file readable')
h.eq(loaded_index['ch1'].from, index['ch1'].from, 'index persisted from offset')
h.eq(loaded_index['ch1'].to, index['ch1'].to, 'index persisted to offset')
h.ok(loaded_index['Channel One'] ~= nil, 'alias persisted in index file')
h.eq(loaded_index['ch2'].from, index['ch2'].from, 'ch2 persisted from offset')

local slice, slice_alias = cache.load(cache_file, index['ch1'].from, index['ch1'].to, log)
h.ok(slice ~= nil, 'slice load succeeds for ch1')
h.eq(#slice['ch1'], 2, 'slice contains both ch1 programmes')
h.eq(slice['ch1'][1].title, 'Show A', 'slice title A')
h.eq(slice['ch1'][1].start, '20240101120000', 'slice start')
h.eq(slice['ch1'][1].stop, '20240101130000', 'slice stop')
h.eq(slice['ch1'][1].zone, 1, 'slice zone')
h.eq(slice['ch1'][1].desc, 'First description', 'slice description')
h.eq(slice['ch1'][2].title, 'Show B', 'slice title B')
h.ok(slice['ch2'] == nil, 'slice does not include other channel')
h.ok(slice_alias['Channel One'] == slice['ch1'], 'slice alias points to channel programmes')

local ch2_slice = cache.load(cache_file, index['ch2'].from, index['ch2'].to, log)
h.eq(ch2_slice['ch2'][1].title, 'Show C', 'ch2 slice title')
h.eq(ch2_slice['ch2'][1].zone, -5, 'ch2 slice zone')
h.ok(ch2_slice['ch1'] == nil, 'ch2 slice excludes ch1')

local full, full_alias = cache.load(cache_file, nil, nil, log)
h.eq(#full['ch1'], 2, 'full load has ch1 programmes')
h.eq(#full['ch2'], 1, 'full load has ch2 programmes')
h.ok(full_alias['Channel Two'] == full['ch2'], 'full load alias ch2')

-- Regenerate index from cache file as for old installations
os.remove(cache_file .. '_index')
local generated, gen_index = cache.generate_index(cache_file)
h.eq(generated, true, 'generate_index succeeds')
h.ok(gen_index ~= nil, 'generate_index returns index')
local regen = cache.load_index(cache_file .. '_index')
h.ok(regen ~= nil and regen['ch1'] and regen['ch2'], 'regenerated index has channels')
local regen_slice = cache.load(cache_file, regen['ch1'].from, regen['ch1'].to, log)
h.eq(#regen_slice['ch1'], 2, 'slice load works after index regeneration')

-- Cache detection and age checks
h.eq(cache.check(config, utils, 'http://example.com/epg.xml', msgs, notify), false,
     'check returns false for missing file')
config.epg_tmp_dir = tmp .. '/missing'
local missing_file = cache.url_to_cache_path(config, utils, 'http://example.com/epg.xml')
h.eq(cache.check(config, utils, 'http://example.com/epg.xml', msgs, notify), false,
     'check returns false without cache file')
config.epg_tmp_dir = tmp
local found = cache.check(config, utils, 'http://example.com/epg.xml.gz', msgs, notify)
h.eq(found, false, 'check only matches files with cache header and URL path')
-- create a cache file for the checked URL path
local url = 'http://example.com/epg.xml'
local cached_file = cache.url_to_cache_path(config, utils, url)
local fh = io.open(cached_file, 'w')
fh:write('mpv-epg-CACHE=header\n')
fh:close()
config.auto_cache_refresh = false
h.eq(cache.check(config, utils, url, msgs, notify), true, 'valid cache detected')
config.auto_cache_refresh = true
h.eq(cache.check(config, utils, url, msgs, notify), true, 'fresh cache accepted with refresh enabled')
local old_utils = utils.file_info
utils.file_info = function(p) return {mtime = os.time() - 3 * 24 * 60 * 60} end
local expired = cache.check(config, utils, url, msgs, notify)
h.eq(expired, false, 'expired cache rejected')
h.ok(#notices > 0 and notices[#notices]:find('Cache expired', 1, true) ~= nil,
     'expired cache notice emitted')
utils.file_info = old_utils
config.auto_cache_refresh = false

-- Bad range errors are reported, not silently ignored
local bad = cache.load(cache_file, 100, 100, log)
h.eq(bad, nil, 'zero-sized range rejected')
h.ok(#errors > 0, 'bad range logged')
local missing_source = cache.load(tmp .. '/does-not-exist', 0, 10, log)
h.eq(missing_source, nil, 'missing cache file returns nil')

-- Save without required args fails cleanly
h.eq(cache.save(config, nil, cache_file, 'x'), false, 'save without cache table fails')
h.eq(cache.save(config, cache_table, nil, 'x'), false, 'save without output path fails')
h.eq(cache.save(config, cache_table, cache_file, nil), false, 'save without source url fails')

os.execute('rm -rf ' .. tmp)
h.report('test_cache', t0)
