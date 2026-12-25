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
   cache_file_head = 'mpv-epg-CACHE2',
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
h.ok(path:match('/example%.com%-%x+$') ~= nil, 'cache name is host and hash: ' .. path)
h.ok(path ~= cache.url_to_cache_path(config, utils, 'http://example.com/other.xml.gz'),
     'different URLs get different names')
local secret = 'http://bob:pw@host.example:8080/x.php?username=bob&password=' .. string.rep('s', 300)
local secret_path = cache.url_to_cache_path(config, utils, secret)
local base = secret_path:match('[^/]+$')
h.ok(#base < 80, 'long URL gives a short file name')
h.ok(not base:find('bob') and not base:find('ssss') and not base:find('[?&=@:]'),
     'no credentials in the file name: ' .. base)

-- A cache stored under the former URL-derived name is taken over
local old_url = 'http://user:pw@old.example/guide.xml'
local old_name = tmp .. '/httpuserpw@oldexampleguidexml'
local of = assert(io.open(old_name, 'w'))
of:write('mpv-epg-CACHE=' .. old_url .. '\n')
of:write('chOld "Old Channel" 20240101120000 20240101130000 1 "Old Show" "Old desc"\n')
of:close()
local oi = assert(io.open(old_name .. '_index', 'w'))
oi:write('garbage index\n')
oi:close()
local new_name, old_state = cache.status(config, utils, old_url)
h.eq(old_state, 'fresh', 'former cache stays usable')
h.ok(io.open(new_name) ~= nil and io.open(new_name .. '_index') ~= nil, 'cache and index converted')
h.eq(io.open(old_name), nil, 'former file name is gone')
local old_head = io.open(new_name):read('*l')
h.ok(old_head:sub(1, 14) == 'mpv-epg-CACHE2' and not old_head:find('pw', 1, true),
     'converted cache has new header without credentials')
local converted, converted_alias = cache.load(new_name, nil, nil, log)
h.ok(converted ~= nil and converted['chOld'] ~= nil, 'converted cache loads offline')
if converted and converted['chOld'] then
   h.eq(converted['chOld'][1].title, 'Old Show', 'converted programme title survives')
   h.eq(converted['chOld'][1].start, '20240101120000', 'converted programme start survives')
   h.ok(converted_alias['Old Channel'] == converted['chOld'], 'converted alias survives')
end
local converted_index = cache.load_index(new_name .. '_index')
h.ok(converted_index ~= nil and converted_index['chOld'] ~= nil, 'converted index regenerated')

local half = tmp .. '/half'
cache.save(config, {c = {{title = 't', desc = 'd', zone = 5.5, start = '20240101120000',
   stop = '20240101130000', name = {'n'}}}}, half, 'http://u:pw@h.example/e.xml?password=x')
h.eq(cache.load(half, nil, nil, {error = print}).c[1].zone, 5.5, 'half-hour zone survives the cache')
h.ok(cache.generate_index(half), 'index generated for half-hour zone')
h.ok(cache.load_index(half .. '_index').c ~= nil, 'half-hour entry is indexed')
local head = io.open(half):read('*l')
h.ok(not head:find('pw') and not head:find('password'), 'cache header holds no credentials: ' .. head)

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

-- Cache status inspection and atomic save
config.auto_cache_refresh = true
local _, st_missing = cache.status(config, utils, 'http://example.com/none.xml')
h.eq(st_missing, 'missing', 'status reports missing cache')
local invalid_url = 'http://example.com/invalid.xml'
local invalid_file = cache.url_to_cache_path(config, utils, invalid_url)
local inv = io.open(invalid_file, 'w')
inv:write('NOT-A-CACHE-HEADER\n')
inv:close()
local _, st_invalid = cache.status(config, utils, invalid_url)
h.eq(st_invalid, 'invalid', 'status reports invalid cache header')

local atomic_url = 'http://example.com/atomic.xml'
local atomic_file = cache.url_to_cache_path(config, utils, atomic_url)
local saved_atomic, atomic_index = cache.save_atomic(config, cache_table, atomic_file, atomic_url)
h.eq(saved_atomic, true, 'save_atomic succeeds')
h.ok(atomic_index ~= nil and atomic_index['ch1'] ~= nil, 'save_atomic returns index')
h.ok(io.open(atomic_file, 'rb') ~= nil, 'save_atomic wrote cache file')
h.ok(io.open(atomic_file .. '_index', 'rb') ~= nil, 'save_atomic wrote index file')
h.eq(io.open(atomic_file .. '.tmp', 'rb'), nil, 'save_atomic leaves no cache temp file')
h.eq(io.open(atomic_file .. '.tmp_index', 'rb'), nil, 'save_atomic leaves no index temp file')
local atomic_loaded = cache.load_index(atomic_file .. '_index')
h.eq(atomic_loaded['ch1'].from, atomic_index['ch1'].from, 'atomic index readable')
local _, st_fresh = cache.status(config, utils, atomic_url)
h.eq(st_fresh, 'fresh', 'status reports fresh cache')
utils.file_info = function(p) return {mtime = os.time() - 3 * 24 * 60 * 60} end
local _, st_stale = cache.status(config, utils, atomic_url)
h.eq(st_stale, 'stale', 'status reports stale cache with old mtime')
h.eq(cache.is_usable(config, utils, atomic_url), true, 'stale cache is still usable')
config.auto_cache_refresh = false
local _, st_not_expiring = cache.status(config, utils, atomic_url)
h.eq(st_not_expiring, 'fresh', 'auto_cache_refresh=false treats old cache as fresh')
utils.file_info = old_utils
config.auto_cache_refresh = true
local old_content_f = io.open(atomic_file, 'rb')
local old_content = old_content_f:read('*a')
old_content_f:close()
h.eq(cache.save_atomic(config, cache_table, atomic_file, nil), false,
     'save_atomic fails without source url')
local after_f = io.open(atomic_file, 'rb')
local after_content = after_f:read('*a')
after_f:close()
h.eq(after_content, old_content, 'failed save_atomic leaves old cache untouched')

-- Spaces, commas and quotes survive the cache
local odd = tmp .. '/odd'
h.ok(cache.save(config, {['Das Erste HD'] = {{title = 'Teil " "zwei', desc = 'a\tb "c"', zone = 1,
   start = '20240101120000', stop = '20240101130000', name = {'News, 24', 'Das "Erste"'}}}},
   odd, 'http://h.example/e.xml'), 'odd cache saved')
local function check_odd(data, what)
   local e = data and data['Das Erste HD'] and data['Das Erste HD'][1] or {}
   h.eq(e.title, 'Teil " "zwei', what .. ': title with quotes')
   h.eq(e.desc, 'a b "c"', what .. ': description, tab becomes space')
   h.eq(e.name and e.name[2], 'Das "Erste"', what .. ': alias with quotes')
end
local full = cache.load(odd, nil, nil, {error = print})
check_odd(full, 'full load')
local saved_index = cache.load_index(odd .. '_index')
local generated, generated_index = cache.generate_index(odd)
h.ok(saved_index ~= nil and generated, 'both indexes exist')
for what, idx in pairs({saved = saved_index or {}, generated = generated_index or {}}) do
   for _, key in ipairs({'Das Erste HD', 'News, 24'}) do
      h.ok(idx[key] ~= nil, what .. ' index has ' .. key)
      if idx[key] then
         check_odd((cache.load(odd, idx[key].from, idx[key].to, {error = print})), what .. ' slice ' .. key)
      end
   end
end

-- A former-name file without a cache header is left alone, not adopted
local bogus_url = 'http://bogus.example/x.xml'
local bogus_name = tmp .. '/httpbogusexamplexxml'
local bf = assert(io.open(bogus_name, 'w'))
bf:write('NOT A CACHE\n')
bf:close()
local bogus_new, bogus_state = cache.status(config, utils, bogus_url)
h.eq(bogus_state, 'invalid', 'former-name file without header is invalid')
h.ok(io.open(bogus_name) ~= nil, 'unrecognized former file is not moved')
h.eq(io.open(bogus_new), nil, 'no adopted cache written for unrecognized file')

-- Programmes with missing fields are skipped/coerced, never crash the save
local sparse = tmp .. '/sparse'
local sparse_ok = cache.save(config, {chS = {
   {title = 'NoStart', stop = '20240101130000', zone = 1, desc = 'x', name = {'S'}},
   {title = 'Good', start = '20240101120000', stop = '20240101130000', zone = 1,
    desc = 'x', name = {'S'}},
   {start = '20240101140000', stop = '20240101150000'},
}}, sparse, 'http://h.example/s.xml')
h.eq(sparse_ok, true, 'save with incomplete programmes succeeds')
local sparse_loaded = cache.load(sparse, nil, nil, log)
h.ok(sparse_loaded ~= nil and sparse_loaded['chS'] ~= nil, 'sparse cache loads')
if sparse_loaded and sparse_loaded['chS'] then
   h.eq(#sparse_loaded['chS'], 2, 'programme without start skipped, others kept')
   h.eq(sparse_loaded['chS'][1].title, 'Good', 'complete programme kept')
   h.eq(sparse_loaded['chS'][2].title, '', 'missing title becomes empty')
   h.eq(sparse_loaded['chS'][2].zone, 0, 'missing zone becomes 0')
end

-- Control characters in channel/alias cannot forge index entries
local nasty = tmp .. '/nasty'
h.ok(cache.save(config, {['FAKE\nCHAN'] = {{title = 't', desc = 'd', zone = 1,
   start = '20240101120000', stop = '20240101130000',
   name = {'Good', 'EVIL, 0, 999'}}}}, nasty, 'http://h.example/n.xml'), 'nasty cache saved')
local nasty_index = cache.load_index(nasty .. '_index')
h.ok(nasty_index ~= nil and nasty_index['FAKE CHAN'] ~= nil, 'index key cleaned of newline')
h.eq(nasty_index and nasty_index['FAKE'], nil, 'no forged index entry from newline')
h.ok(nasty_index ~= nil and nasty_index['EVIL, 0, 999'] ~= nil,
     'comma alias stays one index entry')
local nasty_loaded = cache.load(nasty, nil, nil, log)
h.ok(nasty_loaded ~= nil and nasty_loaded['FAKE CHAN'] ~= nil, 'data channel cleaned of newline')

-- Former line format is still readable directly (preload before any status)
local former = tmp .. '/former'
local ff = assert(io.open(former, 'w'))
ff:write('mpv-epg-CACHE=http://h.example/f.xml\n')
ff:write('chF "Former" 20240101120000 20240101130000 2 "Former Show" "Former desc"\n')
ff:close()
local former_loaded, former_alias = cache.load(former, nil, nil, log)
h.ok(former_loaded ~= nil and former_loaded['chF'] ~= nil, 'former line format loads')
if former_loaded and former_loaded['chF'] then
   h.eq(former_loaded['chF'][1].title, 'Former Show', 'former title parsed')
   h.ok(former_alias['Former'] == former_loaded['chF'], 'former alias parsed')
end
h.ok(cache.generate_index(former), 'former format index generated')
local former_index = cache.load_index(former .. '_index')
h.ok(former_index ~= nil and former_index['chF'] ~= nil, 'former channel indexed')

os.execute('rm -rf ' .. tmp)

h.report('test_cache', t0)
