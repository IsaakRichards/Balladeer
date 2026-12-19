"""PyOtherSide entry point. QML calls request(id, method, args); replies arrive as
pyotherside.send('reply', id, ok, data). Long work runs on worker threads so a slow
network call never blocks the UI or other requests.
"""
import json
import os
import re
import threading
import time
import traceback

from . import innertube, library, lyrics, parse, proxy, streams

try:
    import pyotherside
except ImportError:  # tests / desktop
    pyotherside = None

DEFAULT_SETTINGS = {
    "quality": "high",          # high (AAC 128k) | opus | low
    "normalize": True,
    "autoRadio": True,          # keep playing similar songs when the queue runs out
    "ytdlpFallback": True,
    "updateClients": True,      # fetch clients.json from the repo daily
    "hl": "en",
    "gl": "US",
    "downloadDir": os.path.expanduser("~/Music/Balladeer"),
    "speed": 1.0,
    "historyEnabled": True,
}

APP = None


class App(object):
    def __init__(self, config_dir, data_dir):
        for d in (config_dir, data_dir):
            if not os.path.isdir(d):
                os.makedirs(d)
        self.config_dir = config_dir
        self.data_dir = data_dir
        self.settings_path = os.path.join(config_dir, "settings.json")
        self.state_path = os.path.join(config_dir, "state.json")
        self.settings = dict(DEFAULT_SETTINGS)
        self.settings.update(self._load(self.settings_path))
        self.state = self._load(self.state_path)
        self.it = innertube.InnerTube(self.settings["hl"], self.settings["gl"], self.state)
        self.it.on_visitor = self._save_visitor
        self.library = library.Library(os.path.join(data_dir, "library.sqlite"))
        self.resolver = streams.Resolver(self.it, config_dir, self.settings)
        self.server, self.port = proxy.start(self)
        self.downloading = {}
        self.dl_lock = threading.Lock()
        if self.settings.get("updateClients"):
            threading.Thread(target=self.resolver.refresh_clients, daemon=True).start()

    # ------------------------------------------------------------- plumbing
    @staticmethod
    def _load(path):
        try:
            with open(path) as f:
                return json.load(f)
        except (IOError, OSError, ValueError):
            return {}

    def _dump(self, path, data):
        tmp = path + ".tmp"
        with open(tmp, "w") as f:
            json.dump(data, f, indent=1)
        os.replace(tmp, path)

    def _save_visitor(self, vd):
        self.state["visitorData"] = vd
        self._dump(self.state_path, self.state)

    def emit(self, event, *args):
        if pyotherside:
            pyotherside.send(event, *args)

    # ---------------------------------------------------------------- browse
    def home(self, params=None):
        data = self.it.browse("FEmusic_home", params)
        return parse.parse_home(data)

    def more(self, token, kind="browse"):
        data = self.it.search_continuation(token) if kind == "search" else self.it.browse_continuation(token)
        return parse.parse_continuation(data)

    def explore(self, browse_id, params=None):
        """Generic shelf page: moods & genres, charts, new releases, 'more' buttons."""
        data = self.it.browse(browse_id, params)
        title = ""
        _, h = parse._header(data)
        title = parse.text(h.get("title")) if h else ""
        cats = []

        def visit(o):
            if isinstance(o, dict):
                if "musicNavigationButtonRenderer" in o:
                    b = o["musicNavigationButtonRenderer"]
                    ep = parse.nav(b, "clickCommand", "browseEndpoint") or {}
                    cats.append({"title": parse.text(b.get("buttonText")), "browseId": ep.get("browseId"),
                                 "params": ep.get("params", "")})
                    return
                for v in o.values():
                    visit(v)
            elif isinstance(o, list):
                for v in o:
                    visit(v)
        visit(data.get("contents"))
        return {"title": title, "shelves": parse.walk_shelves(data.get("contents")),
                "categories": cats, "continuation": parse.section_continuation(data)}

    def search(self, query, filt=None):
        if query.strip():
            self.library.add_search(query.strip())
        return parse.parse_search(self.it.search(query, filt or None))

    def suggestions(self, text):
        if not text.strip():
            return {"suggestions": [], "recent": self.library.searches()}
        return {"suggestions": parse.parse_suggestions(self.it.suggestions(text)), "recent": []}

    def page(self, item):
        kind = item.get("type")
        bid = item.get("browseId")
        if not bid and item.get("playlistId"):
            bid = "VL" + item["playlistId"]
        if not bid:
            raise innertube.ApiError("nothing to open")
        data = self.it.browse(bid)
        if kind == "artist" or bid.startswith("UC"):
            page = parse.parse_artist(data)
            page["saved"] = self.library.is_saved("artist", bid)
        else:
            if kind not in ("album", "playlist"):
                kind = "album" if bid.startswith("MPREb") else "playlist"
            page = parse.parse_collection(data, kind)
            if kind == "playlist" and not page.get("playlistId") and bid.startswith("VL"):
                page["playlistId"] = bid[2:]
            page["saved"] = self.library.is_saved(kind, bid)
        page["browseId"] = bid
        page["type"] = page["kind"]
        return page

    def up_next(self, video_id=None, playlist_id=None, params=None, continuation=None):
        data = self.it.next(video_id, playlist_id, params, continuation)
        return parse.parse_next(data)

    def radio(self, video_id=None, playlist_id=None):
        """Endless radio seeded by a song (RDAMVM<id>) or an album/playlist/artist mix."""
        if video_id and not playlist_id:
            playlist_id = "RDAMVM" + video_id
        return self.up_next(video_id, playlist_id)

    # -------------------------------------------------------------- playback
    def prepare(self, track):
        """Called just before playing: returns the loopback URL + gain, or raises."""
        vid = track["videoId"]
        if self.settings.get("historyEnabled", True):
            self.library.add_history(track)
        local = self.library.download_path(vid)
        info = {"loudnessDb": None, "client": "offline", "itag": None}
        if not (local and os.path.exists(local)):
            info = self.resolver.resolve(vid)
        gain = 1.0
        if self.settings.get("normalize") and info.get("loudnessDb") is not None:
            # YouTube reports how loud the track is versus its reference; only ever turn down.
            gain = min(1.0, 10 ** (-max(info["loudnessDb"], 0.0) / 20.0))
        return {"url": "http://127.0.0.1:%d/play/%s" % (self.port, vid), "gain": gain,
                "client": info.get("client"), "itag": info.get("itag"),
                "liked": self.library.is_liked(vid), "offline": info.get("client") == "offline"}

    def lyrics(self, track):
        return lyrics.fetch(self.it, track)

    def diagnose(self, video_id="dQw4w9WgXcQ"):
        out = {"visitor": bool(self.it.visitor_data), "clients": [c["name"] for c in self.resolver.clients()]}
        try:
            info = self.resolver.resolve(video_id, force=True)
            out.update(ok=True, client=info["client"], itag=info["itag"], mime=info["mime"])
        except Exception as e:
            out.update(ok=False, error=str(e))
        out["errors"] = self.resolver.last_errors
        return out

    def update_clients(self):
        return {"updated": self.resolver.refresh_clients(force=True),
                "clients": [c["name"] for c in self.resolver.clients()]}

    # --------------------------------------------------------------- library
    def like(self, track, on):
        return self.library.set_like(track, on)

    def save_item(self, item, on):
        return self.library.save(item, on)

    def library_view(self):
        lib = self.library
        return {
            "liked": lib.liked(), "history": lib.history(50), "albums": lib.saved("album"),
            "playlists": lib.saved("playlist"), "artists": lib.saved("artist"),
            "mine": lib.playlists(), "downloads": lib.downloads(), "mostPlayed": lib.most_played(25),
        }

    def library_call(self, name, *args):
        allowed = ("liked", "history", "most_played", "clear_history", "saved", "playlists",
                   "create_playlist", "rename_playlist", "delete_playlist", "add_to_playlist",
                   "remove_from_playlist", "playlist_tracks", "downloads", "remove_download",
                   "downloaded_ids", "searches", "clear_searches", "remember")
        if name not in allowed:
            raise ValueError("unknown library call " + name)
        return getattr(self.library, name)(*args)

    # ------------------------------------------------------------- downloads
    def download(self, tracks):
        queued = 0
        for t in tracks:
            vid = t.get("videoId")
            if not vid or self.library.download_path(vid):
                continue
            with self.dl_lock:
                if vid in self.downloading:
                    continue
                self.downloading[vid] = 0
            self.library.remember(t)
            threading.Thread(target=self._download_one, args=(t,), daemon=True).start()
            queued += 1
        return queued

    _dl_slots = threading.Semaphore(2)

    def _download_one(self, t):
        vid = t["videoId"]
        part = None
        with self._dl_slots:
            try:
                up = proxy.Upstream(self.resolver, vid)
                total = up.length()
                ext = ".webm" if "webm" in (up.info.get("mime") or "") else ".m4a"
                folder = self.settings.get("downloadDir") or DEFAULT_SETTINGS["downloadDir"]
                if not os.path.isdir(folder):
                    os.makedirs(folder)
                artist = ", ".join(a["name"] for a in t.get("artists") or [] if a.get("name"))
                base = safe_name(("%s - %s" % (artist, t.get("title", vid))) if artist else t.get("title", vid))
                path = os.path.join(folder, base + " [" + vid + "]" + ext)
                part = path + ".part"
                state = {"done": 0, "last": 0}
                with open(part, "wb") as f:
                    def write(buf):
                        f.write(buf)
                        state["done"] += len(buf)
                        now = time.time()
                        if now - state["last"] > 0.5:
                            state["last"] = now
                            self.emit("download", vid, state["done"] / float(total or 1))
                    up.stream(0, total - 1, write)
                os.replace(part, path)
                if t.get("thumb"):
                    try:
                        thumb = re.sub(r"=w\d+-h\d+.*$", "=w544-h544-l90-rj", t["thumb"])
                        raw, _ = innertube.http(thumb, raw=True, timeout=15)
                        with open(os.path.splitext(path)[0] + ".jpg", "wb") as f:
                            f.write(raw)
                    except Exception:
                        pass
                self.library.add_download(t, path, os.path.getsize(path))
                self.emit("download", vid, 1.0)
                self.emit("downloadDone", vid, path)
            except Exception as e:
                if part:
                    try:
                        os.remove(part)
                    except OSError:
                        pass
                self.emit("downloadFailed", vid, str(e))
            finally:
                with self.dl_lock:
                    self.downloading.pop(vid, None)

    # --------------------------------------------------------------- settings
    def get_settings(self):
        return self.settings

    def set_setting(self, key, value):
        if key not in DEFAULT_SETTINGS:
            raise ValueError("unknown setting " + key)
        self.settings[key] = value
        self._dump(self.settings_path, self.settings)
        if key in ("hl", "gl"):
            self.it.hl, self.it.gl = self.settings["hl"], self.settings["gl"]
        if key == "quality":
            self.resolver.cache.clear()
        return self.settings


def safe_name(s):
    s = re.sub(r'[\\/:*?"<>|\x00-\x1f]', "_", s).strip(" .")
    return s[:150] or "track"


# --------------------------------------------------------------------- QML API

def init(config_dir=None, data_dir=None):
    global APP
    config_dir = config_dir or os.path.expanduser("~/.config/org.isaakrichards/harbour-balladeer")
    data_dir = data_dir or os.path.expanduser("~/.local/share/org.isaakrichards/harbour-balladeer")
    if APP is None:
        APP = App(config_dir, data_dir)
    return {"port": APP.port, "settings": APP.settings, "downloads": APP.library.downloaded_ids()}


METHODS = ("home", "more", "explore", "search", "suggestions", "page", "up_next", "radio", "prepare",
           "lyrics", "diagnose", "update_clients", "like", "save_item", "library_view", "library_call",
           "download", "get_settings", "set_setting")


def request(req_id, method, args):
    def run():
        try:
            if method not in METHODS:
                raise ValueError("unknown method " + method)
            result = getattr(APP, method)(*(args or []))
            APP.emit("reply", req_id, True, result)
        except Exception as e:
            traceback.print_exc()
            APP.emit("reply", req_id, False, friendly(e))
    t = threading.Thread(target=run, name="req-%s" % method)
    t.daemon = True
    t.start()


def friendly(e):
    msg = str(e) or e.__class__.__name__
    if "Network error" in msg:
        return "No connection — " + msg.split(":", 1)[-1].strip()
    return msg
