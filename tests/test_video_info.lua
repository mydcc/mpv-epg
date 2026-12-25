local h = require 'tests.helper'
local t0 = h.checks
local video_info = require 'video_info'

-- Time formatting -------------------------------------------------------------
h.eq(video_info.format_time(0), '0:00', 'format_time zero')
h.eq(video_info.format_time(754), '12:34', 'format_time minutes')
h.eq(video_info.format_time(3725), '1:02:05', 'format_time hours')
h.eq(video_info.format_time(59.9), '0:59', 'format_time floors seconds')
h.eq(video_info.format_time(nil), nil, 'format_time nil')
h.eq(video_info.format_time(-1), nil, 'format_time negative')

-- YouTube-like VOD -------------------------------------------------------------
local vod = video_info.build({
   media_title = 'Some Video',
   metadata = {
      uploader = 'Some Channel',
      ytdl_description = 'Video description here',
      description = 'ignored description',
   },
   duration = 2712,
   position = 754,
   path = 'https://www.youtube.com/watch?v=abc',
   chapters = {
      {start_time = 600, title = 'Middle'},
      {time = 0, title = 'Intro'},
   },
})
h.eq(vod.title, 'Some Video', 'vod title from media-title')
h.eq(vod.source, 'Some Channel', 'vod source from uploader')
h.eq(vod.description, 'Video description here', 'ytdl_description wins')
h.eq(vod.is_live, false, 'vod is not live')
h.eq(vod.info_text, '12:34 / 45:12', 'vod info shows position/duration')
h.ok(vod.percent > 27 and vod.percent < 28, 'vod percent computed')
h.eq(#vod.chapters, 2, 'chapters normalized')
h.eq(vod.chapters[1].time, 0, 'chapters sorted by time')
h.eq(vod.chapters[1].time_str, '0:00', 'chapter time_str formatted')
h.eq(vod.chapter_index, 2, 'current chapter at position')
h.eq(vod.chapter_title, 'Middle', 'current chapter title')

-- Live stream ------------------------------------------------------------------
local live = video_info.build({
   media_title = 'Live Now',
   metadata = {uploader = 'Streamer', ytdl_is_live = 'yes'},
   position = 125,
   path = 'https://www.twitch.tv/someone',
})
h.eq(live.is_live, true, 'ytdl_is_live marks live')
h.eq(live.info_text, 'LIVE', 'live info text')
h.eq(live.percent, 0, 'live percent stays zero')
h.eq(live.source, 'Streamer', 'live source from uploader')

-- No duration at all counts as live until the demuxer reports one -------------
local pending = video_info.build({
   media_title = 'Pending',
   metadata = {},
   path = 'http://example.com/stream',
   live_label = 'LIVE',
})
h.eq(pending.is_live, true, 'missing duration counts as live')
h.eq(pending.source, 'example.com', 'source falls back to URL host')

-- Local file -------------------------------------------------------------------
local local_file = video_info.build({
   media_title = '',
   metadata = {artist = 'The Artist', comment = 'Local comment'},
   duration = 100,
   position = 150,
   path = '/media/My Video.mp4',
})
h.eq(local_file.title, 'My Video', 'title falls back to file name')
h.eq(local_file.source, 'The Artist', 'source from artist tag')
h.eq(local_file.description, 'Local comment', 'description from comment tag')
h.eq(local_file.percent, 100, 'percent clamped at 100')
h.eq(local_file.info_text, '2:30 / 1:40', 'local info shows position/duration')

-- Percent-pos fallback and chapter edges --------------------------------------
local pp = video_info.build({
   media_title = 'PP',
   metadata = {},
   duration = 600,
   position = nil,
   percent_pos = 42.5,
   path = 'file.mp4',
   chapters = {{time = 0, title = 'Start'}},
})
h.eq(pp.percent, 42.5, 'percent_pos used without position')
h.eq(pp.chapter_index, 1, 'first chapter at unknown position')

-- Uppercase demuxer tags (local files) ---------------------------------------
local upper = video_info.build({
   media_title = 'Upper',
   metadata = {ARTIST = 'Upper Artist', COMMENT = 'Upper Comment'},
   duration = 60,
   position = 30,
   path = '/media/upper.mkv',
})
h.eq(upper.source, 'Upper Artist', 'uppercase ARTIST tag used as source')
h.eq(upper.description, 'Upper Comment', 'uppercase COMMENT tag used')

local none = video_info.build({})
h.eq(none.title, '', 'empty build has empty title')
h.eq(none.source, nil, 'empty build has no source')

h.report('test_video_info', t0)
