"""Offline selector regression test. Requires yt-dlp and LuaJIT."""
import subprocess

from yt_dlp import YoutubeDL


def track(name, lang=None, mux=False, **extra):
    return dict(format_id=name, language=lang, url='https://example.org/' + name,
                ext='mp4', vcodec='avc1' if mux else 'none', acodec='aac',
                protocol='m3u8_native' if mux else 'https', **extra)


def main():
    spec = subprocess.check_output(
        ['luajit', 'tests/youtube_auto_audio_spec.lua', '--selector'], text=True).strip()
    video = dict(track('video', mux=True), acodec='none', protocol='https')
    en = track('en', 'en-US')
    vi = track('vi', 'vi')
    dub = track('dub', 'ja', format_note='Japanese dubbed')
    # yt-dlp passes formats in ascending order of quality.
    cases = [
        ([video, track('orig', 'fr', language_preference=10), en, dub], 'video+orig'),
        ([video, track('orig', 'fr', format_note='French (Original)'), vi], 'video+orig'),
        ([video, track('low', 'en'), en, vi, dub], 'video+en'),
        ([video, vi, track('desc', 'en-desc'), dub], 'video+vi'),
        ([track('viHLS', 'vi', True), track('enHLS', 'en', True), dub], 'enHLS'),
        ([track('origHLS', 'de', True, language_preference=10), video, en], 'origHLS'),
        ([video, track('unknown'), dub], 'video+unknown'),
        ([track('live', mux=True)], 'live'),
        ([video, dub], 'video+dub'),
    ]
    with YoutubeDL({'quiet': True}) as ydl:
        selector = ydl.build_format_selector(spec)
        for formats, expected in cases:
            result = ydl._select_formats(formats, selector)
            actual = [f['format_id'] for f in result]
            assert actual == [expected], (actual, expected)
        def select(preset, prefer, formats, expected):
            expression = subprocess.check_output(
                ['luajit', 'tests/youtube_auto_audio_spec.lua', '--selector', preset, prefer],
                text=True).strip()
            result = ydl._select_formats(formats, ydl.build_format_selector(expression))
            actual = [f['format_id'] for f in result]
            assert actual == [expected], (preset, prefer, actual, expected)

        hls = dict(track('hls', 'en', True), height=1080)
        av1 = dict(video, format_id='av1', height=2160, vcodec='av01.0.12M.08')
        vp9 = dict(video, format_id='vp9', height=2160, vcodec='vp9')
        avc = dict(video, format_id='avc', height=1080)
        select('', '42', [avc, en, hls], 'hls')
        select('', '42', [avc, en], 'avc+en')
        select('', '42', [avc, track('fr', 'fr', language_preference=10), hls], 'avc+fr')
        select('battery', '', [avc, vp9, en], 'avc+en')
        select('4k', '', [avc, vp9, av1, en], 'vp9+en')
        select('4k', '', [av1, en], 'av1+en')
        select('live', '', [avc, hls, en], 'hls')
    print(len(cases) + 7, 'audio and transport format cases passed')


if __name__ == '__main__':
    main()
