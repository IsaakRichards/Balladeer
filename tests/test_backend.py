"""Offline tests for the Python backend. Run: python3 -m pytest tests"""
import json
import os
import sys
import tempfile
import threading
import urllib.request
from http.server import BaseHTTPRequestHandler, HTTPServer

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "python"))

from balladeer import api, library, lyrics, parse, proxy  # noqa: E402

ARTIST_EP = {"browseEndpoint": {"browseId": "UCartist", "browseEndpointContextSupportedConfigs": {
    "browseEndpointContextMusicConfig": {"pageType": "MUSIC_PAGE_TYPE_ARTIST"}}}}
ALBUM_EP = {"browseEndpoint": {"browseId": "MPREb_album", "browseEndpointContextSupportedConfigs": {
    "browseEndpointContextMusicConfig": {"pageType": "MUSIC_PAGE_TYPE_ALBUM"}}}}
THUMB = {"musicThumbnailRenderer": {"thumbnail": {"thumbnails": [
    {"url": "https://lh3.googleusercontent.com/abc=w60-h60-l90-rj", "width": 60, "height": 60},
    {"url": "https://lh3.googleusercontent.com/abc=w120-h120-l90-rj", "width": 120, "height": 120}]}}}


def song_row(vid="vid12345678", title="Song A"):
    return {"musicResponsiveListItemRenderer": {
        "thumbnail": THUMB,
        "flexColumns": [
            {"musicResponsiveListItemFlexColumnRenderer": {"text": {"runs": [
                {"text": title, "navigationEndpoint": {"watchEndpoint": {
                    "videoId": vid, "watchEndpointMusicSupportedConfigs": {"watchEndpointMusicConfig": {
                        "musicVideoType": "MUSIC_VIDEO_TYPE_ATV"}}}}}]}}},
            {"musicResponsiveListItemFlexColumnRenderer": {"text": {"runs": [
                {"text": "Song"}, {"text": " \u2022 "}, {"text": "Artist X", "navigationEndpoint": ARTIST_EP},
                {"text": " \u2022 "}, {"text": "Album Y", "navigationEndpoint": ALBUM_EP},
                {"text": " \u2022 "}, {"text": "3:25"}]}}},
        ],
        "playlistItemData": {"videoId": vid},
        "menu": {"menuRenderer": {"items": [{"menuNavigationItemRenderer": {
            "icon": {"iconType": "MIX"},
            "navigationEndpoint": {"watchEndpoint": {"videoId": vid, "playlistId": "RDAMVM" + vid}}}}]}},
    }}


def album_card():
    return {"musicTwoRowItemRenderer": {
        "title": {"runs": [{"text": "Album Y"}]},
        "subtitle": {"runs": [{"text": "Album"}, {"text": " \u2022 "},
                              {"text": "Artist X", "navigationEndpoint": ARTIST_EP}, {"text": " \u2022 "}, {"text": "2021"}]},
        "navigationEndpoint": ALBUM_EP,
        "thumbnailRenderer": THUMB,
    }}


def test_search_parsing():
    data = {"contents": {"tabbedSearchResultsRenderer": {"tabs": [{"tabRenderer": {"content": {
        "sectionListRenderer": {"contents": [
            {"musicShelfRenderer": {"title": {"runs": [{"text": "Songs"}]}, "contents": [song_row(), song_row("vid2xxxxxxx", "B")]}},
            {"musicCarouselShelfRenderer": {"header": {"musicCarouselShelfBasicHeaderRenderer": {
                "title": {"runs": [{"text": "Albums"}]}}}, "contents": [album_card()]}},
        ]}}}}]}}}
    res = parse.parse_search(data)
    assert [s["title"] for s in res["shelves"]] == ["Songs", "Albums"]
    s = res["shelves"][0]["items"][0]
    assert s["type"] == "song" and s["videoId"] == "vid12345678"
    assert s["artists"] == [{"name": "Artist X", "id": "UCartist"}]
    assert s["album"] == {"name": "Album Y", "id": "MPREb_album"}
    assert s["duration"] == 205
    assert s["label"] == "Song"
    assert s["subtitle"] == u"Artist X \u2022 Album Y"
    assert s["radioId"] == "RDAMVMvid12345678"
    assert s["thumb"].endswith("=w120-h120-l90-rj")
    a = res["shelves"][1]["items"][0]
    assert a["type"] == "album" and a["browseId"] == "MPREb_album" and a["year"] == "2021"


def test_album_page():
    header = {"musicResponsiveHeaderRenderer": {
        "title": {"runs": [{"text": "Album Y"}]},
        "subtitle": {"runs": [{"text": "Album"}, {"text": " \u2022 "}, {"text": "2021"}]},
        "straplineTextOne": {"runs": [{"text": "Artist X", "navigationEndpoint": ARTIST_EP}]},
        "thumbnail": THUMB,
        "buttons": [{"musicPlayButtonRenderer": {"playNavigationEndpoint": {
            "watchEndpoint": {"videoId": "v", "playlistId": "OLAK5uy_x"}}}}],
    }}
    row = song_row()
    del row["musicResponsiveListItemRenderer"]["flexColumns"][1]
    data = {"contents": {"twoColumnBrowseResultsRenderer": {
        "tabs": [{"tabRenderer": {"content": {"sectionListRenderer": {"contents": [header]}}}}],
        "secondaryContents": {"sectionListRenderer": {"contents": [
            {"musicShelfRenderer": {"contents": [row]}}]}}}}}
    page = parse.parse_collection(data, "album")
    assert page["title"] == "Album Y" and page["playlistId"] == "OLAK5uy_x"
    assert page["artists"][0]["name"] == "Artist X" and page["year"] == "2021"
    t = page["tracks"][0]
    assert t["artists"][0]["name"] == "Artist X" and t["album"]["name"] == "Album Y"


def test_next_and_continuation():
    data = {"contents": {"singleColumnMusicWatchNextResultsRenderer": {"tabbedRenderer": {
        "watchNextTabbedResultsRenderer": {"tabs": [
            {"tabRenderer": {"content": {"musicQueueRenderer": {"content": {"playlistPanelRenderer": {
                "playlistId": "RDAMVMx",
                "contents": [{"playlistPanelVideoRenderer": {
                    "videoId": "abcdefghijk", "title": {"runs": [{"text": "T"}]},
                    "longBylineText": {"runs": [{"text": "Artist X", "navigationEndpoint": ARTIST_EP},
                                                {"text": " \u2022 "}, {"text": "2019"}]},
                    "lengthText": {"runs": [{"text": "4:01"}]},
                    "thumbnail": {"thumbnails": [{"url": "https://i.ytimg.com/vi/x/hq.jpg", "width": 480}]},
                    "navigationEndpoint": {"watchEndpoint": {"videoId": "abcdefghijk"}}}}],
                "continuations": [{"nextRadioContinuationData": {"continuation": "TOKEN"}}]}}}}}},
            {"tabRenderer": {"endpoint": {"browseEndpoint": {"browseId": "MPLYt_lyr"}}}},
        ]}}}}}
    n = parse.parse_next(data)
    assert n["items"][0]["duration"] == 241 and n["continuation"] == "TOKEN" and n["lyricsId"] == "MPLYt_lyr"
    c = parse.parse_continuation({"onResponseReceivedActions": [{"appendContinuationItemsAction": {
        "continuationItems": [song_row(), {"continuationItemRenderer": {"continuationEndpoint": {
            "continuationCommand": {"token": "NEXT"}}}}]}}]})
    assert len(c["items"]) == 1 and c["continuation"] == "NEXT"


def test_lrc():
    lines = lyrics.parse_lrc("[00:01.50]hello\n[00:10.00][00:20.00]twice\nnoise")
    assert [l["time"] for l in lines] == [1500, 10000, 20000]
    assert lines[2]["text"] == "twice"


def test_library_roundtrip():
    d = tempfile.mkdtemp()
    lib = library.Library(os.path.join(d, "l.sqlite"))
    t = {"videoId": "abc", "title": "T", "artists": [{"name": "A", "id": None}], "duration": 3}
    lib.set_like(t, True)
    assert lib.is_liked("abc") and lib.liked()[0]["artists"][0]["name"] == "A"
    pid = lib.create_playlist("Drive")
    lib.add_to_playlist(pid, [t, t])
    assert lib.playlists()[0]["count"] == 2
    lib.add_history(t)
    lib.add_history(t)
    assert len(lib.history()) == 1 and lib.most_played()[0]["videoId"] == "abc"
    assert lib.save({"type": "album", "browseId": "MPREb", "title": "X"}, True)
    assert lib.saved("album")[0]["browseId"] == "MPREb"


# --------------------------------------------------------------- proxy vs fake googlevideo

BLOB = bytes(bytearray(i % 251 for i in range(5 * 1024 * 1024 + 123)))
SEEN = []


class FakeGV(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def do_GET(self):
        q = self.path.split("range=")[-1]
        a, b = [int(x) for x in q.split("-")]
        SEEN.append((a, b))
        assert b - a + 1 <= proxy.CHUNK
        body = BLOB[a:b + 1]
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


class FakeResolver(object):
    def __init__(self, url):
        self.url = url

    def resolve(self, vid, force=False):
        return {"url": self.url + "/videoplayback?expire=9999999999&id=" + vid, "mime": "audio/mp4",
                "contentLength": len(BLOB), "userAgent": "x", "chunked": True, "client": "fake"}

    def forget(self, vid):
        pass


class FakeLibrary(object):
    def download_path(self, vid):
        return None


class FakeApp(object):
    def __init__(self, url):
        self.resolver = FakeResolver(url)
        self.library = FakeLibrary()

    def emit(self, *a):
        pass


def test_proxy_ranges():
    gv = HTTPServer(("127.0.0.1", 0), FakeGV)
    threading.Thread(target=gv.serve_forever, daemon=True).start()
    app = FakeApp("http://127.0.0.1:%d" % gv.server_address[1])
    srv, port = proxy.start(app)
    base = "http://127.0.0.1:%d/play/abcdefghijk" % port
    whole = urllib.request.urlopen(base).read()
    assert whole == BLOB
    req = urllib.request.Request(base, headers={"Range": "bytes=3000000-"})
    resp = urllib.request.urlopen(req)
    assert resp.status == 206
    assert resp.headers["Content-Range"] == "bytes 3000000-%d/%d" % (len(BLOB) - 1, len(BLOB))
    assert resp.read() == BLOB[3000000:]
    req = urllib.request.Request(base, headers={"Range": "bytes=10-19"})
    assert urllib.request.urlopen(req).read() == BLOB[10:20]
    srv.shutdown()
    gv.shutdown()


def test_safe_name_and_settings():
    assert api.safe_name('AC/DC: "Back"?') == "AC_DC_ _Back__"
    d = tempfile.mkdtemp()
    a = api.App(os.path.join(d, "c"), os.path.join(d, "d"))
    a.set_setting("quality", "opus")
    assert json.load(open(os.path.join(d, "c", "settings.json")))["quality"] == "opus"
    a.server.shutdown()
