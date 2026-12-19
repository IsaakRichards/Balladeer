"""Live end-to-end check against YouTube Music. Informational in CI (runner IPs get
bot-checked now and then); run it on any PC to see whether streaming still works:

    python3 tests/live_smoke.py
"""
import os
import sys
import tempfile
import urllib.request

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "python"))
from balladeer import api  # noqa: E402

ok = True


def step(name, fn):
    global ok
    try:
        msg = fn()
        print("PASS %-10s %s" % (name, msg))
    except Exception as e:
        ok = False
        print("FAIL %-10s %s" % (name, e))


d = tempfile.mkdtemp()
app = api.App(os.path.join(d, "c"), os.path.join(d, "d"))
state = {}


def home():
    h = app.home()
    return "%d shelves, first: %r" % (len(h["shelves"]), h["shelves"][0]["title"] if h["shelves"] else None)


def search():
    r = app.search("Daft Punk Get Lucky", "songs")
    song = r["shelves"][0]["items"][0]
    state["song"] = song
    return "%s / %s / album=%s" % (song["title"], song.get("subtitle"), (song.get("album") or {}).get("id"))


def album():
    s = state["song"]
    p = app.page({"type": "album", "browseId": s["album"]["id"]})
    return "%s: %d tracks, playlistId=%s" % (p["title"], len(p["tracks"]), p.get("playlistId"))


def artist():
    s = state["song"]
    a = [x for x in s["artists"] if x.get("id")][0]
    p = app.page({"type": "artist", "browseId": a["id"]})
    return "%s: %d shelves" % (p["title"], len(p["shelves"]))


def radio():
    r = app.radio(state["song"]["videoId"])
    return "%d items, continuation=%s" % (len(r["items"]), bool(r["continuation"]))


def stream():
    prep = app.prepare(state["song"])
    req = urllib.request.Request(prep["url"], headers={"Range": "bytes=0-65535"})
    data = urllib.request.urlopen(req, timeout=30).read()
    return "client=%s itag=%s got %d bytes" % (prep["client"], prep["itag"], len(data))


def lyr():
    ly = app.lyrics(state["song"])
    return "synced=%s lines=%d source=%s" % (ly["synced"], len(ly["lines"]), ly["source"])


for name, fn in (("home", home), ("search", search), ("album", album), ("artist", artist),
                 ("radio", radio), ("stream", stream), ("lyrics", lyr)):
    step(name, fn)
print("resolver errors:", app.resolver.last_errors)
sys.exit(0 if ok else 1)
