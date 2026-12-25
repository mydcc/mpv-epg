local h = require 'tests.helper'
local t0 = h.checks
local updater_mod = require 'updater'
local cache = require 'cache'
local xmltv = require 'xmltv'
local SLAXML = require 'vendor.slaxml'

local tmp = '/tmp/opencode/mpv-epg-updater-test-' .. tostring(math.random(100000, 999999))
os.execute('mkdir -p ' .. tmp)

local config = {
   epg_tmp_dir = tmp,
   cache_file_head = 'mpv-epg-CACHE2',
   auto_cache_refresh = true,
   cache_refresh_days = 2,
   curl_path = '/usr/bin/curl',
   zip_path = '/usr/bin/gzip',
   zip_software = 1,
}
local utils = {
   join_path = function(a, b) return a .. '/' .. b end,
   file_info = function(path)
      if path == tmp then return {size = 0, is_dir = true} end
      local f = io.open(path, 'rb')
      if not f then return nil end
      local size = f:seek('end') or 0
      f:close()
      return {size = size, is_dir = false}
   end,
}
local net = {
   load_file_to_data = function(path)
      local f = io.open(path, 'rb')
      if not f then return nil end
      local data = f:read('*a')
      f:close()
      return data
   end,
}
local msg_text = {no_desctiption = 'No description'}
local logs, warnings = {}, {}
local log = {
   info = function(...) logs[#logs + 1] = table.concat({...}, ' ') end,
   error = function(...) warnings[#warnings + 1] = table.concat({...}, ' ') end,
}
local mp_msg = {
   info = function(...) logs[#logs + 1] = table.concat({...}, ' ') end,
   warn = function(...) warnings[#warnings + 1] = table.concat({...}, ' ') end,
}

local calls = {}
local mp = {
   command_native_async = function(opts, cb)
      calls[#calls + 1] = {opts = opts, cb = cb}
      return true
   end,
}
local updates = {}
local updater = updater_mod.new({
   mp = mp,
   utils = utils,
   config = config,
   mp_msg = mp_msg,
   cache = cache,
   net = net,
   xmltv = xmltv,
   SLAXML = SLAXML,
   msg_text = msg_text,
   log = log,
   on_updated = function(success, filename, url, cache_data, cache_aliase, index)
      updates[#updates + 1] = {
         success = success, filename = filename, url = url,
         cache_data = cache_data, cache_aliase = cache_aliase, index = index,
      }
   end,
})

local now = os.time()
local function utc_stamp(ts)
   return os.date('!%Y%m%d%H%M%S', ts)
end
local function make_xml(channel_id, title)
   return string.format([[
<?xml version="1.0" encoding="UTF-8"?>
<tv>
  <channel id="%s"><display-name>%s</display-name></channel>
  <programme start="%s +0000" stop="%s +0000" channel="%s">
    <title>%s</title><desc>Desc for %s</desc>
  </programme>
</tv>]], channel_id, title, utc_stamp(now - 1800), utc_stamp(now + 1800),
      channel_id, title, title)
end
local xml = make_xml('ch1', 'Show One')
local function write_file(path, data)
   local f = assert(io.open(path, 'w'))
   f:write(data)
   f:close()
end
local function read_file(path)
   local f = io.open(path, 'rb')
   if not f then return nil end
   local data = f:read('*a')
   f:close()
   return data
end
local function arg_after(args, flag)
   for i, a in ipairs(args) do
      if a == flag then return args[i + 1] end
   end
   return nil
end

-- Plain XML async update ------------------------------------------------------
local url = 'http://example.com/plain.xml'
local filename = cache.url_to_cache_path(config, utils, url)
updater:update(url, false)
h.eq(#calls, 1, 'plain update starts async download')
h.eq(arg_after(calls[1].opts.args, '--max-filesize'), '536870912', 'EPG download size limited')
h.eq(calls[1].opts.args[1], '/usr/bin/curl', 'uses configured curl path')
h.eq(calls[1].opts.playback_only, false, 'subprocess not playback-only')
local tmp_xml = arg_after(calls[1].opts.args, '-o')
h.eq(tmp_xml, filename .. '.xml.tmp', 'plain download temp filename')
updater:update(url, false)
h.eq(#calls, 1, 'duplicate update while busy is ignored')
write_file(tmp_xml, xml)
calls[1].cb(true, {status = 0})
h.eq(#updates, 1, 'one update callback after success')
h.eq(updates[1].success, true, 'plain update succeeds')
h.eq(updates[1].url, url, 'callback url matches')
h.eq(updates[1].filename, filename, 'callback filename matches')
h.ok(updates[1].cache_data and updates[1].cache_data['ch1'] ~= nil, 'parsed cache passed to callback')
h.eq(updates[1].cache_data['ch1'][1].title, 'Show One', 'parsed title')
h.ok(updates[1].index ~= nil and updates[1].index['ch1'] ~= nil, 'new index passed to callback')
h.ok(io.open(filename, 'rb') ~= nil, 'cache file written')
h.ok(io.open(filename .. '_index', 'rb') ~= nil, 'cache index written')
h.eq(io.open(tmp_xml, 'rb'), nil, 'plain temp file removed')
h.eq(updater:is_busy(url), false, 'busy flag cleared after update')

-- Failed download keeps existing cache untouched -----------------------------
local url2 = 'http://example.com/epg.xml'
local filename2 = cache.url_to_cache_path(config, utils, url2)
h.eq(cache.save(config, {ch1 = {{title = 'Old', start = '20240101120000', stop = '20240101130000',
                                  zone = 1, desc = 'old', name = {'Old'}}}},
                 filename2, url2), true, 'pre-existing cache saved')
local old_bytes = read_file(filename2)
local before_fail_calls = #calls
updater:update(url2, false)
local f_call = calls[#calls]
h.ok(#calls > before_fail_calls, 'second update starts download')
local tmp2 = arg_after(f_call.opts.args, '-o')
write_file(tmp2, 'partial')
f_call.cb(true, {status = 22})
h.eq(updates[#updates].success, false, 'HTTP failure reports failure')
h.eq(read_file(filename2), old_bytes, 'old cache remains untouched on failed download')
h.eq(io.open(tmp2, 'rb'), nil, 'partial temp file removed on failure')

-- Archive update: download then extract asynchronously ------------------------
local url3 = 'http://example.com/epg.xml.gz'
local filename3 = cache.url_to_cache_path(config, utils, url3)
updater:update(url3, false)
local archive_call = calls[#calls]
local archive_tmp = arg_after(archive_call.opts.args, '-o')
h.eq(archive_tmp, filename3 .. '.archive.tmp', 'archive download temp filename')
write_file(archive_tmp, 'GZIPDATA')
archive_call.cb(true, {status = 0})
local extract_call = calls[#calls]
h.ok(extract_call ~= archive_call, 'archive extraction starts second async command')
h.eq(extract_call.opts.args[1], '/usr/bin/gzip', 'gzip used for zip_software=1')
h.eq(extract_call.opts.args[2], '-c', 'gzip stdout flag')
h.eq(extract_call.opts.args[3], '-d', 'gzip decompress flag')
h.eq(extract_call.opts.args[4], archive_tmp, 'gzip reads downloaded archive')
h.eq(extract_call.opts.capture_stdout, true, 'extraction captures stdout')
extract_call.cb(true, {status = 0, stdout = xml})
h.eq(updates[#updates].success, true, 'archive update succeeds')
h.eq(io.open(archive_tmp, 'rb'), nil, 'archive temp file removed after extraction')
h.ok(io.open(filename3, 'rb') ~= nil, 'archive cache written')

-- Extraction failure keeps old cache ------------------------------------------
local url4 = 'http://example.com/epg4.xml.zip'
local filename4 = cache.url_to_cache_path(config, utils, url4)
h.eq(cache.save(config, {ch1 = {{title = 'Old4', start = '20240101120000',
                                  stop = '20240101130000', zone = 1, desc = 'old',
                                  name = {'Old4'}}}},
                 filename4, url4), true, 'pre-existing zip cache saved')
local old4 = read_file(filename4)
updater:update(url4, false)
local archive4_call = calls[#calls]
local archive4_tmp = arg_after(archive4_call.opts.args, '-o')
write_file(archive4_tmp, 'ZIPDATA')
archive4_call.cb(true, {status = 0})
local extract4 = calls[#calls]
extract4.cb(false, {status = 2})
h.eq(updates[#updates].success, false, 'extraction failure reports failure')
h.eq(read_file(filename4), old4, 'old zip cache survives extraction failure')
h.eq(io.open(archive4_tmp, 'rb'), nil, 'archive temp removed after extraction failure')

-- Parse failure keeps old cache -----------------------------------------------
local url5 = 'http://example.com/epg5.xml'
local filename5 = cache.url_to_cache_path(config, utils, url5)
h.eq(cache.save(config, {ch1 = {{title = 'Old5', start = '20240101120000',
                                  stop = '20240101130000', zone = 1, desc = 'old',
                                  name = {'Old5'}}}},
                 filename5, url5), true, 'pre-existing parse-fail cache saved')
local old5 = read_file(filename5)
updater:update(url5, false)
local call5 = calls[#calls]
local tmp5 = arg_after(call5.opts.args, '-o')
write_file(tmp5, '<tv><unclosed>')
call5.cb(true, {status = 0})
h.eq(updates[#updates].success, false, 'parse failure reports failure')
h.eq(read_file(filename5), old5, 'old cache survives parse failure')
h.eq(io.open(tmp5, 'rb'), nil, 'parse failure temp removed')

-- Force while busy queues a second run after the first completes ---------------
local url6 = 'http://example.com/epg6.xml'
updater:update(url6, false)
local calls_before_pending = #calls
updater:update(url6, true)
h.eq(#calls, calls_before_pending, 'force while busy waits for current run')
local call6 = calls[#calls]
local tmp6 = arg_after(call6.opts.args, '-o')
write_file(tmp6, make_xml('ch6', 'Show Six'))
local updates_before_pending = #updates
call6.cb(true, {status = 0})
h.eq(#updates, updates_before_pending + 1, 'first run completes')
h.eq(#calls, calls_before_pending + 1, 'queued force run starts automatically')
local call6b = calls[#calls]
local tmp6b = arg_after(call6b.opts.args, '-o')
write_file(tmp6b, make_xml('ch6', 'Show Six Updated'))
call6b.cb(true, {status = 0})
h.eq(#updates, updates_before_pending + 2, 'queued force run completes')
h.eq(updates[#updates].cache_data['ch6'][1].title, 'Show Six Updated',
     'second run stores updated data')

-- fetch_text helper ------------------------------------------------------------
local fetch_result = nil
updater:fetch_text('http://example.com/playlist.m3u', function(ok, text)
   fetch_result = {ok = ok, text = text}
end)
local fetch_call = calls[#calls]
h.eq(fetch_call.opts.args[1], '/usr/bin/curl', 'fetch_text uses curl')
h.eq(fetch_call.opts.args[#fetch_call.opts.args], 'http://example.com/playlist.m3u',
     'fetch_text requests playlist URL')
h.eq(fetch_call.opts.capture_stdout, true, 'fetch_text captures stdout')
fetch_call.cb(true, {status = 0, stdout = '#EXTM3U\n'})
h.eq(fetch_result.ok, true, 'fetch_text success callback')
h.eq(fetch_result.text, '#EXTM3U\n', 'fetch_text returns stdout')
updater:fetch_text('http://example.com/bad.m3u', function(ok, text)
   fetch_result = {ok = ok, text = text}
end)
calls[#calls].cb(false, {status = 7})
h.eq(fetch_result.ok, false, 'fetch_text failure callback')
h.eq(fetch_result.text, nil, 'fetch_text failure has no text')

-- Spawn error reports failure and clears busy state ----------------------------
local broken_calls = 0
local updater_broken = updater_mod.new({
   mp = {command_native_async = function() error('spawn failed') end},
   utils = utils, config = config, mp_msg = mp_msg, cache = cache, net = net,
   xmltv = xmltv, SLAXML = SLAXML, msg_text = msg_text, log = log,
   on_updated = function(success)
      broken_calls = broken_calls + 1
      h.eq(success, false, 'spawn error reports failure')
   end,
})
local broken_url = 'http://example.com/broken.xml'
updater_broken:update(broken_url, false)
h.eq(broken_calls, 1, 'spawn error still invokes callback')
h.eq(updater_broken:is_busy(broken_url), false, 'spawn error clears busy flag')
local has_spawn_warn = false
for _, line in ipairs(warnings) do
   if line:find('could not start download', 1, true) then has_spawn_warn = true end
end
h.eq(has_spawn_warn, true, 'spawn error warning logged')

-- A queued forced re-run keeps the proto policy of the queued request:
-- a later busy no-op from another playlist context must not widen it.
local url7 = 'http://example.com/epg7.xml'
updater:update(url7, false, false)
local call7 = calls[#calls]
updater:update(url7, true, false)
updater:update(url7, false, true)
local tmp7 = arg_after(call7.opts.args, '-o')
write_file(tmp7, make_xml('ch7', 'Show Seven'))
call7.cb(true, {status = 0})
local call7b = calls[#calls]
h.eq(arg_after(call7b.opts.args, '--proto'), '=http,https',
     'queued re-run keeps its own proto policy')
h.eq(arg_after(call7b.opts.args, '--proto-redir'), '=http,https',
     'queued re-run redirect policy unchanged')
local tmp7b = arg_after(call7b.opts.args, '-o')
write_file(tmp7b, make_xml('ch7', 'Show Seven Again'))
call7b.cb(true, {status = 0})
h.eq(updater:is_busy(url7), false, 'queued re-run finishes')

-- fetch_text is size limited too
h.eq(arg_after(fetch_call.opts.args, '--max-filesize'), '67108864', 'playlist fetch size limited')
h.eq(fetch_call.opts.capture_size, 64 * 1024 * 1024, 'playlist fetch capture limited')

-- A programme with invalid times must not wedge the updater
local url8 = 'http://example.com/epg8.xml'
updater:update(url8, false)
local call8 = calls[#calls]
local tmp8 = arg_after(call8.opts.args, '-o')
write_file(tmp8, [[
<tv>
  <programme start="bad" stop="20240101130000 +0000" channel="ch8">
    <title>Broken</title>
  </programme>
</tv>]])
local ok8, err8 = pcall(call8.cb, true, {status = 0})
h.ok(ok8, 'invalid programme does not crash update callback: ' .. tostring(err8))
h.eq(updates[#updates].success, true, 'invalid programme update completes')
h.eq(updater:is_busy(url8), false, 'busy cleared after invalid programme')
local calls_before8 = #calls
updater:update(url8, false)
h.eq(#calls, calls_before8 + 1, 'next update starts after invalid programme')
local call8b = calls[#calls]
write_file(arg_after(call8b.opts.args, '-o'), make_xml('ch8', 'Show Eight'))
call8b.cb(true, {status = 0})

-- Even a failing cache write must clear the busy state
local real_save_atomic = cache.save_atomic
cache.save_atomic = function() error('boom') end
local url9 = 'http://example.com/epg9.xml'
updater:update(url9, false)
local call9 = calls[#calls]
write_file(arg_after(call9.opts.args, '-o'), make_xml('ch9', 'Show Nine'))
local ok9, err9 = pcall(call9.cb, true, {status = 0})
cache.save_atomic = real_save_atomic
h.ok(ok9, 'cache write error does not crash update callback: ' .. tostring(err9))
h.eq(updates[#updates].success, false, 'cache write error reports failure')
h.eq(updater:is_busy(url9), false, 'busy cleared after cache write error')

os.execute('rm -rf ' .. tmp)

h.report('test_updater', t0)
