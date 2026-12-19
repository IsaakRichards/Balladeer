"""Minimal YouTube Music InnerTube client (stdlib only, Python 3.7+).

Mirrors what OpenTune does on Android: browse/search/next go through the WEB_REMIX
client on music.youtube.com, without any sign-in.
"""
import gzip
import json
import os
import ssl
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

WEB_REMIX_VERSION = "1." + time.strftime("%Y%m%d", time.gmtime(time.time() - 3 * 86400)) + ".01.00"
WEB_UA = ("Mozilla/5.0 (X11; Linux x86_64; rv:128.0) Gecko/20100101 Firefox/128.0")
MUSIC_ORIGIN = "https://music.youtube.com"
API_KEY = "AIzaSyC9XL3ZjWddXya6X74dJoCTL-WEYFDNX30"

# Search filter params (same values YouTube Music's own chips send).
SEARCH_PARAMS = {
    "songs": "EgWKAQIIAWoMEA4QChADEAQQCRAF",
    "videos": "EgWKAQIQAWoMEA4QChADEAQQCRAF",
    "albums": "EgWKAQIYAWoMEA4QChADEAQQCRAF",
    "artists": "EgWKAQIgAWoMEA4QChADEAQQCRAF",
    "playlists": "Eg-KAQwIABAAGAAgACgBMABqChAEEAMQCRAFEAo%3D",
}

_CA_BUNDLES = (
    "/etc/ssl/certs/ca-bundle.crt",
    "/etc/pki/tls/certs/ca-bundle.crt",
    "/etc/ssl/certs/ca-certificates.crt",
    "/etc/ssl/cert.pem",
)


class ApiError(Exception):
    pass


def ssl_context():
    ctx = ssl.create_default_context()
    if not ctx.get_ca_certs():
        for path in _CA_BUNDLES:
            if os.path.exists(path):
                ctx.load_verify_locations(path)
                break
    return ctx


SSL_CTX = ssl_context()


def http(url, data=None, headers=None, method=None, timeout=20, raw=False):
    """Plain HTTP helper. Returns parsed JSON, or (bytes, headers) when raw=True."""
    hdrs = {"User-Agent": WEB_UA, "Accept-Encoding": "gzip"}
    if headers:
        hdrs.update(headers)
    body = None
    if data is not None:
        body = data if isinstance(data, bytes) else json.dumps(data).encode("utf-8")
        hdrs.setdefault("Content-Type", "application/json")
    req = urllib.request.Request(url, data=body, headers=hdrs, method=method)
    try:
        with urllib.request.urlopen(req, timeout=timeout, context=SSL_CTX) as resp:
            payload = resp.read()
            if resp.headers.get("Content-Encoding") == "gzip":
                payload = gzip.decompress(payload)
            if raw:
                return payload, resp.headers
            return json.loads(payload.decode("utf-8")) if payload else {}
    except urllib.error.HTTPError as e:
        detail = ""
        try:
            detail = e.read()[:300].decode("utf-8", "replace")
        except Exception:
            pass
        raise ApiError("HTTP %d from %s %s" % (e.code, urllib.parse.urlsplit(url).netloc, detail))
    except urllib.error.URLError as e:
        raise ApiError("Network error: %s" % (e.reason,))


class InnerTube(object):
    def __init__(self, hl="en", gl="US", state=None):
        self.hl = hl
        self.gl = gl
        self.visitor_data = (state or {}).get("visitorData") or ""
        self._lock = threading.Lock()
        self.on_visitor = None  # callback(visitorData) to persist it

    # ------------------------------------------------------------------ plumbing
    def context(self):
        client = {
            "clientName": "WEB_REMIX",
            "clientVersion": WEB_REMIX_VERSION,
            "hl": self.hl,
            "gl": self.gl,
        }
        if self.visitor_data:
            client["visitorData"] = self.visitor_data
        return {"client": client, "user": {}}

    def post(self, endpoint, body, query=None):
        payload = dict(body)
        payload["context"] = self.context()
        qs = {"prettyPrint": "false", "key": API_KEY}
        if query:
            qs.update(query)
        url = "%s/youtubei/v1/%s?%s" % (MUSIC_ORIGIN, endpoint, urllib.parse.urlencode(qs))
        headers = {
            "Origin": MUSIC_ORIGIN,
            "Referer": MUSIC_ORIGIN + "/",
            "X-YouTube-Client-Name": "67",
            "X-YouTube-Client-Version": WEB_REMIX_VERSION,
        }
        if self.visitor_data:
            headers["X-Goog-Visitor-Id"] = self.visitor_data
        data = http(url, payload, headers)
        vd = (data.get("responseContext") or {}).get("visitorData")
        if vd and vd != self.visitor_data:
            with self._lock:
                self.visitor_data = vd
            if self.on_visitor:
                try:
                    self.on_visitor(vd)
                except Exception:
                    pass
        return data

    def ensure_visitor(self):
        if not self.visitor_data:
            self.post("browse", {"browseId": "FEmusic_home"})
        return self.visitor_data

    # ------------------------------------------------------------------ endpoints
    def browse(self, browse_id, params=None):
        body = {"browseId": browse_id}
        if params:
            body["params"] = params
        return self.post("browse", body)

    def browse_continuation(self, token):
        # Old-style tokens go in the query string, new-style ones in the body; send both.
        return self.post("browse", {"continuation": token},
                         {"ctoken": token, "continuation": token, "type": "next"})

    def search(self, query, filt=None):
        body = {"query": query}
        if filt and filt in SEARCH_PARAMS:
            body["params"] = SEARCH_PARAMS[filt]
        return self.post("search", body)

    def search_continuation(self, token):
        return self.post("search", {"continuation": token},
                         {"ctoken": token, "continuation": token, "type": "next"})

    def suggestions(self, text):
        return self.post("music/get_search_suggestions", {"input": text})

    def next(self, video_id=None, playlist_id=None, params=None, continuation=None):
        body = {
            "enablePersistentPlaylistPanel": True,
            "isAudioOnly": True,
            "tunerSettingValue": "AUTOMIX_SETTING_NORMAL",
        }
        if video_id:
            body["videoId"] = video_id
        if playlist_id:
            body["playlistId"] = playlist_id
        if params:
            body["params"] = params
        if continuation:
            body["continuation"] = continuation
        return self.post("next", body)
