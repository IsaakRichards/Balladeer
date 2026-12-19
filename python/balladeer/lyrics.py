"""Lyrics: synced from LRCLIB when it has them, else YouTube Music's own (unsynced)."""
import re
import urllib.parse

from . import innertube, parse

LRCLIB = "https://lrclib.net/api/"
_LRC_LINE = re.compile(r"\[(\d+):(\d+(?:\.\d+)?)\]")


def parse_lrc(lrc):
    lines = []
    for raw in (lrc or "").splitlines():
        stamps = list(_LRC_LINE.finditer(raw))
        if not stamps:
            continue
        words = raw[stamps[-1].end():].strip()
        for m in stamps:
            ms = int((int(m.group(1)) * 60 + float(m.group(2))) * 1000)
            lines.append({"time": ms, "text": words})
    lines.sort(key=lambda l: l["time"])
    return lines


def _lrclib(track):
    artist = ", ".join(a["name"] for a in track.get("artists") or [] if a.get("name")) \
        or (track.get("subtitle") or "").split(parse.SEP)[0]
    title = track.get("title", "")
    headers = {"User-Agent": "Balladeer (https://github.com/IsaakRichards/Balladeer)"}
    q = {"track_name": title, "artist_name": artist}
    album = (track.get("album") or {}).get("name")
    if album:
        q["album_name"] = album
    if track.get("duration"):
        q["duration"] = str(int(track["duration"]))
    try:
        hit = innertube.http(LRCLIB + "get?" + urllib.parse.urlencode(q), headers=headers, timeout=10)
        if hit and (hit.get("syncedLyrics") or hit.get("plainLyrics")):
            return hit
    except innertube.ApiError:
        pass
    try:
        found = innertube.http(LRCLIB + "search?" + urllib.parse.urlencode(
            {"track_name": title, "artist_name": artist}), headers=headers, timeout=10)
    except innertube.ApiError:
        return None
    best = None
    for h in found or []:
        if track.get("duration") and h.get("duration") and abs(h["duration"] - track["duration"]) > 4:
            continue
        if h.get("syncedLyrics"):
            return h
        best = best or (h if h.get("plainLyrics") else None)
    return best


def fetch(it, track):
    hit = None
    try:
        hit = _lrclib(track)
    except Exception:
        hit = None
    if hit and hit.get("syncedLyrics"):
        return {"synced": True, "lines": parse_lrc(hit["syncedLyrics"]), "text": hit.get("plainLyrics") or "",
                "source": "LRCLIB"}
    try:
        nxt = parse.parse_next(it.next(video_id=track["videoId"]))
        if nxt.get("lyricsId"):
            ly = parse.parse_lyrics(it.browse(nxt["lyricsId"]))
            if ly.get("text"):
                return {"synced": False, "lines": [], "text": ly["text"], "source": ly.get("source") or "YouTube Music"}
    except innertube.ApiError:
        pass
    if hit and hit.get("plainLyrics"):
        return {"synced": False, "lines": [], "text": hit["plainLyrics"], "source": "LRCLIB"}
    return {"synced": False, "lines": [], "text": "", "source": ""}
