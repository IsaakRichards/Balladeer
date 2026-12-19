"""Resolve a videoId to a direct audio URL.

Order: the InnerTube player clients in clients.json (no JS deciphering needed), then
yt-dlp if the phone has it (python module or binary). clients.json can be refreshed from
the project repo, so a YouTube-side change can be fixed without a new build.
"""
import json
import os
import shutil
import subprocess
import threading
import time
import urllib.parse

from . import innertube

HERE = os.path.dirname(os.path.abspath(__file__))
BUILTIN_CLIENTS = os.path.join(HERE, "clients.json")
REMOTE_CLIENTS = "https://raw.githubusercontent.com/IsaakRichards/Balladeer/main/python/balladeer/clients.json"

QUALITY_ITAGS = {
    # m4a/AAC first: every Sailfish GStreamer stack decodes it.
    "high": [140, 251, 250, 139, 249],
    "opus": [251, 140, 250, 249, 139],
    "low": [139, 249, 250, 140, 251],
}


class StreamError(Exception):
    pass


class Resolver(object):
    def __init__(self, it, config_dir, settings):
        self.it = it
        self.settings = settings
        self.local_clients = os.path.join(config_dir, "clients.json")
        self.cache = {}
        self.lock = threading.Lock()
        self.last_errors = []

    # ------------------------------------------------------------- client config
    def clients(self):
        for path in (self.local_clients, BUILTIN_CLIENTS):
            try:
                with open(path) as f:
                    data = json.load(f)
                if data.get("clients"):
                    return [c for c in data["clients"] if c.get("enabled", True)]
            except (IOError, OSError, ValueError):
                continue
        return []

    def refresh_clients(self, force=False):
        """Pull clients.json from the repo at most once a day. Returns True if updated."""
        try:
            age = time.time() - os.path.getmtime(self.local_clients)
        except OSError:
            age = 1e9
        if not force and age < 86400:
            return False
        try:
            raw, _ = innertube.http(REMOTE_CLIENTS, raw=True, timeout=10)
            data = json.loads(raw.decode("utf-8"))
            if not data.get("clients"):
                return False
            local = {}
            try:
                with open(BUILTIN_CLIENTS) as f:
                    local = json.load(f)
            except Exception:
                pass
            if data.get("revision", 0) < local.get("revision", 0):
                return False  # never downgrade below what shipped
            tmp = self.local_clients + ".tmp"
            with open(tmp, "w") as f:
                json.dump(data, f, indent=1)
            os.replace(tmp, self.local_clients)
            return True
        except Exception:
            # Keep the old file; touch it so we don't retry on every song.
            try:
                if os.path.exists(self.local_clients):
                    os.utime(self.local_clients, None)
            except OSError:
                pass
            return False

    # ------------------------------------------------------------------ resolve
    def resolve(self, video_id, force=False):
        with self.lock:
            hit = self.cache.get(video_id)
        if hit and not force and hit["expires"] - time.time() > 600:
            return hit
        errors = []
        info = None
        for client in self.clients():
            try:
                info = self._player(video_id, client)
                break
            except Exception as e:
                errors.append("%s: %s" % (client.get("name"), e))
        if info is None and self.settings.get("ytdlpFallback", True):
            try:
                info = self._ytdlp(video_id)
            except Exception as e:
                errors.append("yt-dlp: %s" % e)
        self.last_errors = errors
        if info is None:
            raise StreamError("; ".join(errors) or "no stream client configured")
        with self.lock:
            self.cache[video_id] = info
        return info

    def forget(self, video_id):
        with self.lock:
            self.cache.pop(video_id, None)

    def _itag_order(self):
        return QUALITY_ITAGS.get(self.settings.get("quality", "high"), QUALITY_ITAGS["high"])

    def _player(self, video_id, c):
        client = {
            "clientName": c["clientName"],
            "clientVersion": c["clientVersion"],
            "hl": self.it.hl,
            "gl": self.it.gl,
        }
        for k in ("deviceMake", "deviceModel", "osName", "osVersion", "androidSdkVersion", "userAgent"):
            if c.get(k):
                client[k] = c[k]
        vd = self.it.visitor_data or ""
        if not vd:
            try:
                vd = self.it.ensure_visitor()
            except Exception:
                vd = ""
        if vd:
            client["visitorData"] = vd
        body = {
            "context": {"client": client, "user": {}},
            "videoId": video_id,
            "contentCheckOk": True,
            "racyCheckOk": True,
        }
        body.update(c.get("extraBody") or {})
        host = c.get("host", "www.youtube.com")
        headers = {
            "User-Agent": c.get("userAgent") or innertube.WEB_UA,
            "X-YouTube-Client-Name": str(c.get("clientId", "")),
            "X-YouTube-Client-Version": c["clientVersion"],
            "Origin": "https://" + host,
        }
        if vd:
            headers["X-Goog-Visitor-Id"] = vd
        url = "https://%s/youtubei/v1/player?prettyPrint=false" % host
        data = innertube.http(url, body, headers)
        ps = data.get("playabilityStatus") or {}
        if ps.get("status") != "OK":
            raise StreamError(ps.get("reason") or ps.get("status") or "not playable")
        formats = [f for f in (data.get("streamingData") or {}).get("adaptiveFormats") or []
                   if f.get("mimeType", "").startswith("audio/") and f.get("url")]
        if not formats:
            raise StreamError("no direct audio formats (ciphered or SABR-only)")
        by_itag = dict((f.get("itag"), f) for f in formats)
        pick = None
        for itag in self._itag_order():
            if itag in by_itag:
                pick = by_itag[itag]
                break
        if pick is None:
            pick = max(formats, key=lambda f: f.get("bitrate", 0))
        details = data.get("videoDetails") or {}
        return self._info(pick["url"], pick.get("mimeType", "audio/mp4"), pick.get("itag"),
                          int(pick.get("contentLength") or 0),
                          (nav_loudness(data)), c.get("userAgent") or innertube.WEB_UA,
                          int(details.get("lengthSeconds") or 0), c.get("name"),
                          c.get("chunked", True), pick.get("bitrate", 0))

    @staticmethod
    def _info(url, mime, itag, length, loudness, ua, duration, client, chunked, bitrate):
        q = urllib.parse.parse_qs(urllib.parse.urlsplit(url).query)
        try:
            expires = int(q.get("expire", ["0"])[0])
        except ValueError:
            expires = 0
        if not expires:
            expires = int(time.time()) + 5 * 3600
        return {
            "url": url, "mime": mime.split(";")[0], "itag": itag, "contentLength": length,
            "loudnessDb": loudness, "userAgent": ua, "duration": duration, "client": client,
            "expires": expires, "chunked": chunked, "bitrate": bitrate,
        }

    # ------------------------------------------------------------------ yt-dlp
    def _ytdlp(self, video_id):
        fmt = {"high": "140/bestaudio[ext=m4a]/bestaudio", "opus": "251/bestaudio",
               "low": "139/worstaudio"}.get(self.settings.get("quality", "high"), "140/bestaudio")
        target = "https://music.youtube.com/watch?v=" + video_id
        info = None
        try:
            import yt_dlp  # noqa: installed by the user (pip install --user yt-dlp)
            with yt_dlp.YoutubeDL({"quiet": True, "no_warnings": True, "format": fmt,
                                   "noplaylist": True, "skip_download": True}) as ydl:
                info = ydl.extract_info(target, download=False)
        except ImportError:
            exe = shutil.which("yt-dlp") or next(
                (p for p in (os.path.expanduser("~/.local/bin/yt-dlp"), "/usr/local/bin/yt-dlp")
                 if os.path.exists(p)), None)
            if not exe:
                raise StreamError("not installed")
            out = subprocess.run([exe, "-q", "--no-warnings", "--no-playlist", "-f", fmt, "-j", target],
                                 stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=60)
            if out.returncode != 0:
                lines = out.stderr.decode("utf-8", "replace").strip().splitlines()
                raise StreamError(lines[-1] if lines else "failed")
            info = json.loads(out.stdout.decode("utf-8"))
        chosen = info
        if info.get("requested_formats"):
            chosen = info["requested_formats"][0]
        url = chosen.get("url")
        if not url:
            raise StreamError("no url in yt-dlp output")
        ua = (chosen.get("http_headers") or {}).get("User-Agent") or innertube.WEB_UA
        ext = chosen.get("ext") or "m4a"
        mime = "audio/webm" if ext in ("webm", "opus") else "audio/mp4"
        return self._info(url, mime, chosen.get("format_id"), int(chosen.get("filesize") or 0), None, ua,
                          int(info.get("duration") or 0), "yt-dlp", True, int((chosen.get("abr") or 0) * 1000))


def nav_loudness(data):
    v = ((data.get("playerConfig") or {}).get("audioConfig") or {}).get("loudnessDb")
    try:
        return float(v) if v is not None else None
    except (TypeError, ValueError):
        return None
