"""Local library: likes, saved albums/playlists/artists, history, own playlists, downloads.

Everything lives on the phone in one SQLite file; no account involved.
"""
import json
import os
import sqlite3
import threading
import time

SCHEMA = """
CREATE TABLE IF NOT EXISTS tracks (
    videoId TEXT PRIMARY KEY, title TEXT, subtitle TEXT, artists TEXT, album TEXT,
    duration INTEGER, thumb TEXT, type TEXT);
CREATE TABLE IF NOT EXISTS likes (videoId TEXT PRIMARY KEY, ts REAL);
CREATE TABLE IF NOT EXISTS history (id INTEGER PRIMARY KEY AUTOINCREMENT, videoId TEXT, ts REAL);
CREATE INDEX IF NOT EXISTS history_ts ON history(ts);
CREATE TABLE IF NOT EXISTS saved (
    kind TEXT, id TEXT, title TEXT, subtitle TEXT, thumb TEXT, playlistId TEXT, ts REAL,
    PRIMARY KEY (kind, id));
CREATE TABLE IF NOT EXISTS playlists (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, ts REAL);
CREATE TABLE IF NOT EXISTS playlist_items (playlist INTEGER, pos INTEGER, videoId TEXT);
CREATE TABLE IF NOT EXISTS downloads (videoId TEXT PRIMARY KEY, path TEXT, size INTEGER, ts REAL);
CREATE TABLE IF NOT EXISTS searches (query TEXT PRIMARY KEY, ts REAL);
"""


class Library(object):
    def __init__(self, path):
        self.lock = threading.RLock()
        self.db = sqlite3.connect(path, check_same_thread=False)
        self.db.row_factory = sqlite3.Row
        self.db.executescript(SCHEMA)
        self.db.commit()

    def _x(self, sql, args=()):
        with self.lock:
            cur = self.db.execute(sql, args)
            self.db.commit()
            return cur

    def _q(self, sql, args=()):
        with self.lock:
            return [dict(r) for r in self.db.execute(sql, args).fetchall()]

    # ------------------------------------------------------------------ tracks
    def remember(self, t):
        if not t or not t.get("videoId"):
            return
        self._x("INSERT OR REPLACE INTO tracks VALUES (?,?,?,?,?,?,?,?)", (
            t["videoId"], t.get("title", ""), t.get("subtitle", ""),
            json.dumps(t.get("artists") or []), json.dumps(t.get("album") or None),
            int(t.get("duration") or 0), t.get("thumb", ""), t.get("type", "song")))

    @staticmethod
    def _track(row):
        t = dict(row)
        t["artists"] = json.loads(t.get("artists") or "[]")
        t["album"] = json.loads(t.get("album") or "null")
        return t

    def tracks_by(self, sql, args=()):
        return [self._track(r) for r in self._q(sql, args)]

    # ------------------------------------------------------------------- likes
    def set_like(self, track, liked):
        if liked:
            self.remember(track)
            self._x("INSERT OR REPLACE INTO likes VALUES (?,?)", (track["videoId"], time.time()))
        else:
            self._x("DELETE FROM likes WHERE videoId=?", (track["videoId"],))
        return liked

    def is_liked(self, vid):
        return bool(self._q("SELECT 1 FROM likes WHERE videoId=?", (vid,)))

    def liked(self):
        return self.tracks_by("SELECT t.* FROM likes l JOIN tracks t USING(videoId) ORDER BY l.ts DESC")

    # ----------------------------------------------------------------- history
    def add_history(self, track):
        self.remember(track)
        self._x("INSERT INTO history (videoId, ts) VALUES (?,?)", (track["videoId"], time.time()))
        self._x("DELETE FROM history WHERE id NOT IN (SELECT id FROM history ORDER BY ts DESC LIMIT 1000)")

    def history(self, limit=200):
        return self.tracks_by(
            "SELECT t.* FROM (SELECT videoId, MAX(ts) AS ts FROM history GROUP BY videoId) h "
            "JOIN tracks t USING(videoId) ORDER BY h.ts DESC LIMIT ?", (limit,))

    def most_played(self, limit=50):
        return self.tracks_by(
            "SELECT t.* FROM (SELECT videoId, COUNT(*) AS n FROM history GROUP BY videoId) h "
            "JOIN tracks t USING(videoId) ORDER BY h.n DESC LIMIT ?", (limit,))

    def clear_history(self):
        self._x("DELETE FROM history")

    # ------------------------------------------------------------------- saved
    def save(self, item, on):
        kind = item.get("type") or item.get("kind")
        key = item.get("browseId") or item.get("playlistId")
        if not key:
            return False
        if on:
            self._x("INSERT OR REPLACE INTO saved VALUES (?,?,?,?,?,?,?)", (
                kind, key, item.get("title", ""), item.get("subtitle", ""), item.get("thumb", ""),
                item.get("playlistId", ""), time.time()))
        else:
            self._x("DELETE FROM saved WHERE kind=? AND id=?", (kind, key))
        return on

    def is_saved(self, kind, key):
        return bool(self._q("SELECT 1 FROM saved WHERE kind=? AND id=?", (kind, key)))

    def saved(self, kind):
        rows = self._q("SELECT * FROM saved WHERE kind=? ORDER BY ts DESC", (kind,))
        for r in rows:
            r["type"] = r.pop("kind")
            r["browseId"] = r.pop("id")
        return rows

    # --------------------------------------------------------- own playlists
    def playlists(self):
        return self._q("SELECT p.id, p.name, COUNT(i.videoId) AS count FROM playlists p "
                       "LEFT JOIN playlist_items i ON i.playlist=p.id GROUP BY p.id ORDER BY p.ts DESC")

    def create_playlist(self, name):
        return self._x("INSERT INTO playlists (name, ts) VALUES (?,?)", (name, time.time())).lastrowid

    def rename_playlist(self, pid, name):
        self._x("UPDATE playlists SET name=? WHERE id=?", (name, pid))

    def delete_playlist(self, pid):
        self._x("DELETE FROM playlist_items WHERE playlist=?", (pid,))
        self._x("DELETE FROM playlists WHERE id=?", (pid,))

    def add_to_playlist(self, pid, tracks):
        with self.lock:
            row = self.db.execute("SELECT COALESCE(MAX(pos), -1) FROM playlist_items WHERE playlist=?",
                                  (pid,)).fetchone()
            pos = row[0] + 1
        for t in tracks:
            self.remember(t)
            self._x("INSERT INTO playlist_items VALUES (?,?,?)", (pid, pos, t["videoId"]))
            pos += 1
        return pos

    def remove_from_playlist(self, pid, pos):
        self._x("DELETE FROM playlist_items WHERE playlist=? AND pos=?", (pid, pos))

    def playlist_tracks(self, pid):
        rows = self._q("SELECT i.pos, t.* FROM playlist_items i JOIN tracks t USING(videoId) "
                       "WHERE i.playlist=? ORDER BY i.pos", (pid,))
        return [self._track(r) for r in rows]

    # --------------------------------------------------------------- downloads
    def add_download(self, track, path, size):
        self.remember(track)
        self._x("INSERT OR REPLACE INTO downloads VALUES (?,?,?,?)", (track["videoId"], path, size, time.time()))

    def download_path(self, vid):
        rows = self._q("SELECT path FROM downloads WHERE videoId=?", (vid,))
        return rows[0]["path"] if rows else None

    def downloads(self):
        rows = self._q("SELECT d.path, d.size, t.* FROM downloads d JOIN tracks t USING(videoId) ORDER BY d.ts DESC")
        return [self._track(r) for r in rows]

    def remove_download(self, vid):
        p = self.download_path(vid)
        if p:
            for f in (p, os.path.splitext(p)[0] + ".jpg"):
                try:
                    os.remove(f)
                except OSError:
                    pass
        self._x("DELETE FROM downloads WHERE videoId=?", (vid,))

    def downloaded_ids(self):
        return [r["videoId"] for r in self._q("SELECT videoId FROM downloads")]

    # ---------------------------------------------------------------- searches
    def add_search(self, q):
        self._x("INSERT OR REPLACE INTO searches VALUES (?,?)", (q, time.time()))
        self._x("DELETE FROM searches WHERE query NOT IN (SELECT query FROM searches ORDER BY ts DESC LIMIT 30)")

    def searches(self):
        return [r["query"] for r in self._q("SELECT query FROM searches ORDER BY ts DESC")]

    def clear_searches(self):
        self._x("DELETE FROM searches")
