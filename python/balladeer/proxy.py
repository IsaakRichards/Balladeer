"""Loopback HTTP server that GStreamer plays from.

    http://127.0.0.1:<port>/play/<videoId>

Why a proxy instead of handing GStreamer the googlevideo URL:
  * googlevideo cuts off big single requests from these clients, so we fetch in chunks;
  * stream URLs expire after a few hours: a 403 mid-song re-resolves and carries on;
  * downloaded songs are served from disk through the same URL, so the player never cares;
  * the right User-Agent goes with every request.
"""
import os
import re
import socket
import threading
import urllib.error
import urllib.request

try:
    from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
except ImportError:  # Python < 3.7
    from http.server import BaseHTTPRequestHandler, HTTPServer
    from socketserver import ThreadingMixIn

    class ThreadingHTTPServer(ThreadingMixIn, HTTPServer):
        daemon_threads = True

from . import innertube

CHUNK = 1024 * 1024 * 2      # bytes per upstream request
BLOCK = 64 * 1024            # bytes per socket write
_RANGE = re.compile(r"bytes=(\d*)-(\d*)")


class Upstream(object):
    """Ranged reads from a resolved stream, re-resolving once on expiry."""

    def __init__(self, resolver, video_id):
        self.resolver = resolver
        self.video_id = video_id
        self.info = resolver.resolve(video_id)

    def length(self):
        if not self.info.get("contentLength"):
            _, headers = self._get(0, 0)
            total = (headers.get("Content-Range") or "").rpartition("/")[2]
            self.info["contentLength"] = int(total) if total.isdigit() else 0
        return self.info["contentLength"]

    def _get(self, start, end, retry=True):
        url = self.info["url"]
        headers = {"User-Agent": self.info.get("userAgent") or innertube.WEB_UA,
                   "Range": "bytes=%d-%d" % (start, end), "Accept-Encoding": "identity"}
        if self.info.get("chunked", True):
            url += "&range=%d-%d" % (start, end)
        req = urllib.request.Request(url, headers=headers)
        try:
            resp = urllib.request.urlopen(req, timeout=20, context=innertube.SSL_CTX)
            return resp, resp.headers
        except urllib.error.HTTPError as e:
            if retry and e.code in (403, 410):
                self.resolver.forget(self.video_id)
                self.info = self.resolver.resolve(self.video_id, force=True)
                return self._get(start, end, retry=False)
            raise

    def stream(self, start, end, write):
        pos = start
        while pos <= end:
            stop = min(pos + CHUNK - 1, end)
            resp, _ = self._get(pos, stop)
            try:
                while True:
                    buf = resp.read(BLOCK)
                    if not buf:
                        break
                    write(buf)
                    pos += len(buf)
            finally:
                resp.close()
            if pos <= stop:  # short read: server gave less than asked; loop continues from pos
                continue


class Handler(BaseHTTPRequestHandler):
    server_version = "Balladeer"
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        pass

    def do_HEAD(self):
        self._serve(head=True)

    def do_GET(self):
        self._serve(head=False)

    def _serve(self, head):
        m = re.match(r"^/play/([A-Za-z0-9_-]{6,20})", self.path)
        if not m:
            self.send_error(404)
            return
        vid = m.group(1)
        app = self.server.app
        try:
            local = app.library.download_path(vid)
            if local and os.path.exists(local):
                self._serve_file(local, head)
                return
            up = Upstream(app.resolver, vid)
            total = up.length()
            mime = up.info.get("mime") or "audio/mp4"
        except Exception as e:
            app.emit("streamError", vid, str(e))
            self.send_error(502, str(e)[:200])
            return
        start, end, partial = self._range(total)
        if start is None:
            self.send_response(416)
            self.send_header("Content-Range", "bytes */%d" % total)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        self.send_response(206 if partial else 200)
        self.send_header("Content-Type", mime)
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Length", str(end - start + 1))
        if partial:
            self.send_header("Content-Range", "bytes %d-%d/%d" % (start, end, total))
        self.end_headers()
        if head:
            return
        try:
            up.stream(start, end, self.wfile.write)
        except (socket.error, ConnectionError, BrokenPipeError):
            pass  # player seeked or stopped
        except Exception as e:
            app.emit("streamError", vid, str(e))

    def _range(self, total):
        h = self.headers.get("Range")
        if not h or total <= 0:
            return 0, max(total - 1, 0), False
        m = _RANGE.match(h.strip())
        if not m:
            return 0, total - 1, False
        a, b = m.group(1), m.group(2)
        if a == "":
            n = int(b or 0)
            start, end = max(total - n, 0), total - 1
        else:
            start = int(a)
            end = int(b) if b else total - 1
        end = min(end, total - 1)
        if start > end:
            return None, None, True
        return start, end, True

    def _serve_file(self, path, head):
        total = os.path.getsize(path)
        start, end, partial = self._range(total)
        if start is None:
            self.send_error(416)
            return
        self.send_response(206 if partial else 200)
        self.send_header("Content-Type", "audio/webm" if path.endswith((".webm", ".opus")) else "audio/mp4")
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Length", str(end - start + 1))
        if partial:
            self.send_header("Content-Range", "bytes %d-%d/%d" % (start, end, total))
        self.end_headers()
        if head:
            return
        try:
            with open(path, "rb") as f:
                f.seek(start)
                left = end - start + 1
                while left > 0:
                    buf = f.read(min(BLOCK, left))
                    if not buf:
                        break
                    self.wfile.write(buf)
                    left -= len(buf)
        except (socket.error, ConnectionError, BrokenPipeError):
            pass


def start(app):
    srv = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    srv.daemon_threads = True
    srv.app = app
    t = threading.Thread(target=srv.serve_forever, name="balladeer-proxy")
    t.daemon = True
    t.start()
    return srv, srv.server_address[1]
