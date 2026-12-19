"""Turn YouTube Music InnerTube responses into small, flat dicts for QML.

The parsers walk the response looking for the renderers that matter instead of following
one fixed path, so a reshuffled page layout usually still parses.

Item shape (every field optional except type/title):
    {type: song|video|album|artist|playlist|episode, title, subtitle, videoId, browseId,
     playlistId, artists: [{name, id}], album: {name, id}, duration (s), thumb, year}
"""
import re

SEP = u" \u2022 "
_DURATION = re.compile(r"^\d{1,2}(:\d{2}){1,2}$")
_YEAR = re.compile(r"^(19|20)\d{2}$")

PAGE_TYPES = {
    "MUSIC_PAGE_TYPE_ALBUM": "album",
    "MUSIC_PAGE_TYPE_AUDIOBOOK": "album",
    "MUSIC_PAGE_TYPE_ARTIST": "artist",
    "MUSIC_PAGE_TYPE_USER_CHANNEL": "artist",
    "MUSIC_PAGE_TYPE_LIBRARY_ARTIST": "artist",
    "MUSIC_PAGE_TYPE_PLAYLIST": "playlist",
    "MUSIC_PAGE_TYPE_PODCAST_SHOW_DETAIL_PAGE": "playlist",
    "MUSIC_PAGE_TYPE_NON_MUSIC_AUDIO_TRACK_PAGE": "episode",
}
TYPE_LABELS = set(["song", "video", "album", "single", "ep", "artist", "playlist", "episode",
                   "podcast", "profile", "station"])


def nav(obj, *path):
    for key in path:
        try:
            obj = obj[key]
        except (KeyError, IndexError, TypeError):
            return None
    return obj


def text(node):
    """Joined text of a {runs:[...]} or {simpleText:...} node."""
    if not node:
        return ""
    if isinstance(node, str):
        return node
    if "simpleText" in node:
        return node["simpleText"]
    return "".join(r.get("text", "") for r in node.get("runs") or [])


def duration_seconds(s):
    if not s or not _DURATION.match(s.strip()):
        return 0
    total = 0
    for part in s.strip().split(":"):
        total = total * 60 + int(part)
    return total


def best_thumb(thumbs, size=226):
    """Pick a thumbnail URL and ask Google's image server for roughly `size` px."""
    if not thumbs:
        return ""
    thumbs = sorted(thumbs, key=lambda t: t.get("width", 0))
    pick = thumbs[-1]
    for t in thumbs:
        if t.get("width", 0) >= size:
            pick = t
            break
    url = pick.get("url", "")
    if url.startswith("//"):
        url = "https:" + url
    if "googleusercontent.com" in url or "ggpht.com" in url:
        url = re.sub(r"=w\d+-h\d+[^/]*$", "", url)
        url = re.sub(r"=s\d+[^/]*$", "", url)
        url += "=w%d-h%d-l90-rj" % (size, size)
    return url


def thumbs_of(node):
    for path in (("thumbnail", "musicThumbnailRenderer", "thumbnail", "thumbnails"),
                 ("thumbnailRenderer", "musicThumbnailRenderer", "thumbnail", "thumbnails"),
                 ("thumbnail", "croppedSquareThumbnailRenderer", "thumbnail", "thumbnails"),
                 ("thumbnailRenderer", "croppedSquareThumbnailRenderer", "thumbnail", "thumbnails"),
                 ("thumbnail", "thumbnails"),
                 ("foregroundThumbnail", "musicThumbnailRenderer", "thumbnail", "thumbnails")):
        t = nav(node, *path)
        if t:
            return t
    return None


def browse_target(endpoint):
    b = nav(endpoint, "browseEndpoint")
    if not b:
        return None, None
    pt = nav(b, "browseEndpointContextSupportedConfigs", "browseEndpointContextMusicConfig", "pageType")
    return b.get("browseId"), PAGE_TYPES.get(pt)


def read_runs(runs, item):
    """Fill artists/album/duration/year from subtitle runs; return the display subtitle."""
    shown = []
    artists = item.setdefault("artists", [])
    for r in runs or []:
        t = r.get("text", "")
        if not t or t.strip() in (u"\u2022", "&", ",", ""):
            continue
        bid, kind = browse_target(r.get("navigationEndpoint"))
        if kind == "artist":
            artists.append({"name": t, "id": bid})
        elif kind == "album":
            item["album"] = {"name": t, "id": bid}
        elif _DURATION.match(t.strip()):
            item["duration"] = duration_seconds(t)
            continue
        elif _YEAR.match(t.strip()):
            item["year"] = t.strip()
        shown.append(t)
    # Leading type label ("Song", "Album") in mixed search results.
    if shown and shown[0].strip().lower() in TYPE_LABELS and len(shown) > 1:
        item["label"] = shown[0]
        shown = shown[1:]
    if not artists and shown and item.get("type") in ("song", "video") and not item.get("album"):
        # Unlinked artist names (common in home shelves).
        artists.append({"name": shown[0], "id": None})
    return SEP.join(shown)


def _video_kind(watch):
    vt = nav(watch, "watchEndpointMusicSupportedConfigs", "watchEndpointMusicConfig", "musicVideoType")
    if vt in ("MUSIC_VIDEO_TYPE_OMV", "MUSIC_VIDEO_TYPE_UGC", "MUSIC_VIDEO_TYPE_OFFICIAL_SOURCE_MUSIC"):
        return "video"
    if vt == "MUSIC_VIDEO_TYPE_PODCAST_EPISODE":
        return "episode"
    return "song"


def _menu_ids(node, item):
    for entry in nav(node, "menu", "menuRenderer", "items") or []:
        mn = entry.get("menuNavigationItemRenderer") or {}
        icon = nav(mn, "icon", "iconType")
        ep = mn.get("navigationEndpoint") or {}
        pid = nav(ep, "watchPlaylistEndpoint", "playlistId") or nav(ep, "watchEndpoint", "playlistId")
        if icon == "MIX" and pid:
            item["radioId"] = pid
        elif icon == "MUSIC_SHUFFLE" and pid:
            item["shuffleId"] = pid
        if not item.get("album"):
            bid, kind = browse_target(ep)
            if kind == "album" and icon in ("ALBUM", None):
                item["album"] = {"name": "", "id": bid}


def parse_two_row(node):
    """musicTwoRowItemRenderer: carousel cards (albums, playlists, artists, songs)."""
    item = {"title": text(node.get("title"))}
    ep = node.get("navigationEndpoint") or {}
    bid, kind = browse_target(ep)
    watch = ep.get("watchEndpoint")
    if bid:
        item["type"] = kind or "playlist"
        item["browseId"] = bid
    elif watch and watch.get("videoId"):
        item["type"] = _video_kind(watch)
        item["videoId"] = watch["videoId"]
        if watch.get("playlistId"):
            item["playlistId"] = watch["playlistId"]
    elif nav(ep, "watchPlaylistEndpoint", "playlistId"):
        item["type"] = "playlist"
        item["playlistId"] = nav(ep, "watchPlaylistEndpoint", "playlistId")
    else:
        return None
    item["subtitle"] = read_runs(nav(node, "subtitle", "runs"), item)
    play = nav(node, "thumbnailOverlay", "musicItemThumbnailOverlayRenderer", "content",
               "musicPlayButtonRenderer", "playNavigationEndpoint")
    pid = nav(play, "watchPlaylistEndpoint", "playlistId") or nav(play, "watchEndpoint", "playlistId")
    if pid and not item.get("playlistId"):
        item["playlistId"] = pid
    item["thumb"] = best_thumb(thumbs_of(node))
    _menu_ids(node, item)
    return item


def parse_responsive(node):
    """musicResponsiveListItemRenderer: list rows (songs, search results, tracklists)."""
    cols = [nav(c, "musicResponsiveListItemFlexColumnRenderer", "text") or {}
            for c in node.get("flexColumns") or []]
    if not cols:
        return None
    item = {"title": text(cols[0])}
    title_ep = nav(cols[0], "runs", 0, "navigationEndpoint") or {}
    bid, kind = browse_target(node.get("navigationEndpoint") or title_ep)
    video_id = nav(node, "playlistItemData", "videoId")
    watch = (title_ep.get("watchEndpoint")
             or nav(node, "overlay", "musicItemThumbnailOverlayRenderer", "content",
                    "musicPlayButtonRenderer", "playNavigationEndpoint", "watchEndpoint"))
    if not video_id and watch:
        video_id = watch.get("videoId")
    if bid and kind and kind != "episode":
        item["type"] = kind
        item["browseId"] = bid
    elif video_id:
        item["type"] = _video_kind(watch or {})
        item["videoId"] = video_id
    elif bid:
        item["type"] = kind or "playlist"
        item["browseId"] = bid
    else:
        return None  # greyed-out/unavailable rows
    runs = []
    for c in cols[1:]:
        if runs and c.get("runs"):
            runs.append({"text": SEP})
        runs.extend(c.get("runs") or [])
    item["subtitle"] = read_runs(runs, item)
    for fc in node.get("fixedColumns") or []:
        t = text(nav(fc, "musicResponsiveListItemFixedColumnRenderer", "text"))
        if _DURATION.match(t.strip()):
            item["duration"] = duration_seconds(t)
    idx = nav(node, "index")
    if idx:
        item["index"] = text(idx)
    item["thumb"] = best_thumb(thumbs_of(node), 120)
    _menu_ids(node, item)
    if item.get("type") in ("song", "video") and not item.get("artists"):
        item["artists"] = []
    return item


def parse_panel_video(node):
    """playlistPanelVideoRenderer: entries of the up-next / radio queue."""
    vid = node.get("videoId")
    if not vid:
        return None
    item = {"type": "song", "videoId": vid, "title": text(node.get("title"))}
    item["subtitle"] = read_runs(nav(node, "longBylineText", "runs") or nav(node, "shortBylineText", "runs"), item)
    item["duration"] = duration_seconds(text(node.get("lengthText")))
    item["thumb"] = best_thumb(nav(node, "thumbnail", "thumbnails"), 120)
    watch = nav(node, "navigationEndpoint", "watchEndpoint") or {}
    item["type"] = _video_kind(watch)
    _menu_ids(node, item)
    return item


ITEM_PARSERS = {
    "musicTwoRowItemRenderer": parse_two_row,
    "musicResponsiveListItemRenderer": parse_responsive,
    "playlistPanelVideoRenderer": parse_panel_video,
}

SHELF_KEYS = ("musicCarouselShelfRenderer", "musicShelfRenderer", "musicPlaylistShelfRenderer",
              "gridRenderer", "musicImmersiveCarouselShelfRenderer", "playlistPanelRenderer")


def items_of(contents):
    out = []
    for entry in contents or []:
        if not isinstance(entry, dict):
            continue
        for key, fn in ITEM_PARSERS.items():
            if key in entry:
                try:
                    it = fn(entry[key])
                except Exception:
                    it = None
                if it:
                    out.append(it)
        wrapped = entry.get("playlistPanelVideoWrapperRenderer")
        if wrapped:
            inner = nav(wrapped, "primaryRenderer", "playlistPanelVideoRenderer")
            it = parse_panel_video(inner) if inner else None
            if it:
                out.append(it)
    return out


def continuation_of(node):
    tok = (nav(node, "continuations", 0, "nextContinuationData", "continuation")
           or nav(node, "continuations", 0, "nextRadioContinuationData", "continuation"))
    if tok:
        return tok
    for entry in reversed(node.get("contents") or node.get("items") or []):
        c = nav(entry, "continuationItemRenderer", "continuationEndpoint", "continuationCommand", "token")
        if c:
            return c
    return None


def shelf_title(key, node):
    return (text(nav(node, "header", "musicCarouselShelfBasicHeaderRenderer", "title"))
            or text(nav(node, "header", "musicImmersiveCarouselShelfBasicHeaderRenderer", "title"))
            or text(nav(node, "header", "gridHeaderRenderer", "title"))
            or text(node.get("title")) or "")


def shelf_more(node):
    ep = (nav(node, "header", "musicCarouselShelfBasicHeaderRenderer", "moreContentButton",
              "buttonRenderer", "navigationEndpoint")
          or nav(node, "bottomEndpoint"))
    bid = nav(ep, "browseEndpoint", "browseId")
    if bid:
        return {"browseId": bid, "params": nav(ep, "browseEndpoint", "params") or ""}
    q = nav(ep, "searchEndpoint")
    if q:
        return {"query": q.get("query"), "params": q.get("params")}
    return None


def walk_shelves(root):
    """Yield every shelf in document order, as {title, items, continuation, more}."""
    shelves = []

    def visit(o):
        if isinstance(o, dict):
            for key in SHELF_KEYS:
                if key in o and isinstance(o[key], dict):
                    node = o[key]
                    items = items_of(node.get("contents") or node.get("items"))
                    if items:
                        shelves.append({
                            "title": shelf_title(key, node),
                            "kind": key,
                            "items": items,
                            "continuation": continuation_of(node),
                            "more": shelf_more(node),
                        })
                    return
            if "musicCardShelfRenderer" in o:
                card = o["musicCardShelfRenderer"]
                top = card_item(card)
                rest = items_of(card.get("contents"))
                shelves.append({"title": text(nav(card, "header", "musicCardShelfHeaderBasicRenderer", "title")) or "Top result",
                                "kind": "card", "items": ([top] if top else []) + rest,
                                "continuation": None, "more": None})
                return
            for v in o.values():
                visit(v)
        elif isinstance(o, list):
            for v in o:
                visit(v)

    visit(root)
    return shelves


def card_item(card):
    item = {"title": text(card.get("title"))}
    ep = nav(card, "title", "runs", 0, "navigationEndpoint") or card.get("onTap") or {}
    bid, kind = browse_target(ep)
    watch = ep.get("watchEndpoint")
    if bid:
        item["type"] = kind or "playlist"
        item["browseId"] = bid
    elif watch:
        item["type"] = _video_kind(watch)
        item["videoId"] = watch.get("videoId")
    else:
        return None
    item["subtitle"] = read_runs(nav(card, "subtitle", "runs"), item)
    item["thumb"] = best_thumb(thumbs_of(card))
    _menu_ids(card, item)
    return item


def section_continuation(data):
    return (nav(data, "contents", "singleColumnBrowseResultsRenderer", "tabs", 0, "tabRenderer",
                "content", "sectionListRenderer", "continuations", 0, "nextContinuationData", "continuation")
            or nav(data, "contents", "twoColumnBrowseResultsRenderer", "secondaryContents",
                   "sectionListRenderer", "continuations", 0, "nextContinuationData", "continuation"))


def parse_continuation(data):
    """Continuation responses: either continuationContents.* or onResponseReceivedActions."""
    shelves = []
    cc = data.get("continuationContents") or {}
    for key, node in cc.items():
        if key == "sectionListContinuation":
            shelves.extend(walk_shelves(node.get("contents")))
            tok = nav(node, "continuations", 0, "nextContinuationData", "continuation")
            return {"shelves": shelves, "continuation": tok, "items": []}
        items = items_of(node.get("contents") or node.get("items"))
        return {"items": items, "continuation": continuation_of(node), "shelves": []}
    for act in data.get("onResponseReceivedActions") or []:
        items_node = nav(act, "appendContinuationItemsAction", "continuationItems") or []
        items = items_of(items_node)
        tok = None
        for entry in items_node:
            tok = nav(entry, "continuationItemRenderer", "continuationEndpoint",
                      "continuationCommand", "token") or tok
        return {"items": items, "continuation": tok, "shelves": []}
    return {"items": [], "continuation": None, "shelves": []}


# ------------------------------------------------------------------------- pages

def parse_home(data):
    return {"shelves": walk_shelves(data.get("contents")), "continuation": section_continuation(data),
            "chips": parse_chips(data)}


def parse_chips(data):
    out = []

    def visit(o):
        if isinstance(o, dict):
            if "chipCloudChipRenderer" in o:
                c = o["chipCloudChipRenderer"]
                params = nav(c, "navigationEndpoint", "browseEndpoint", "params")
                if params:
                    out.append({"title": text(c.get("text")), "params": params})
                return
            for v in o.values():
                visit(v)
        elif isinstance(o, list):
            for v in o:
                visit(v)
    visit(nav(data, "contents", "singleColumnBrowseResultsRenderer", "tabs", 0, "tabRenderer",
              "content", "sectionListRenderer", "header"))
    return out


def parse_search(data):
    tabs = nav(data, "contents", "tabbedSearchResultsRenderer", "tabs") or []
    root = nav(tabs, 0, "tabRenderer", "content") if tabs else data.get("contents")
    shelves = walk_shelves(root)
    did_you_mean = None

    def visit(o):
        if isinstance(o, dict):
            for k in ("didYouMeanRenderer", "showingResultsForRenderer"):
                if k in o:
                    return text(o[k].get("correctedQuery") or o[k].get("correctedQueryEndpoint"))
            for v in o.values():
                r = visit(v)
                if r:
                    return r
        elif isinstance(o, list):
            for v in o:
                r = visit(v)
                if r:
                    return r
        return None
    did_you_mean = visit(root)
    return {"shelves": shelves, "didYouMean": did_you_mean or ""}


def parse_suggestions(data):
    out = []
    for sec in data.get("contents") or []:
        for c in nav(sec, "searchSuggestionsSectionRenderer", "contents") or []:
            s = c.get("searchSuggestionRenderer")
            if s:
                out.append(text(s.get("suggestion")))
    return out


def _header(data):
    """Find the page header node, wherever this page type keeps it."""
    def visit(o):
        if isinstance(o, dict):
            for k in ("musicResponsiveHeaderRenderer", "musicImmersiveHeaderRenderer",
                      "musicVisualHeaderRenderer", "musicDetailHeaderRenderer",
                      "musicEditablePlaylistDetailHeaderRenderer"):
                if k in o:
                    node = o[k]
                    if k == "musicEditablePlaylistDetailHeaderRenderer":
                        inner = nav(node, "header", "musicResponsiveHeaderRenderer") or \
                            nav(node, "header", "musicDetailHeaderRenderer")
                        if inner:
                            return k, inner
                    return k, node
            for key, v in o.items():
                if key in ("musicShelfRenderer", "musicCarouselShelfRenderer", "musicPlaylistShelfRenderer"):
                    continue
                r = visit(v)
                if r:
                    return r
        elif isinstance(o, list):
            for v in o:
                r = visit(v)
                if r:
                    return r
        return None
    return visit(data.get("header")) or visit(data.get("contents")) or (None, {})


def parse_collection(data, kind):
    """Album or playlist page: header + track list (+ related shelves for albums)."""
    _, h = _header(data)
    page = {"kind": kind, "title": text(h.get("title"))}
    page["thumb"] = best_thumb(thumbs_of(h) or nav(h, "thumbnail", "musicThumbnailRenderer", "thumbnail", "thumbnails"), 544)
    sub = {}
    page["subtitle"] = read_runs(nav(h, "subtitle", "runs"), sub)
    strap = nav(h, "straplineTextOne", "runs")
    if strap:
        read_runs(strap, sub)
        page["author"] = text(h.get("straplineTextOne"))
    page["artists"] = sub.get("artists", [])
    page["year"] = sub.get("year", "")
    page["secondSubtitle"] = text(h.get("secondSubtitle"))
    page["description"] = text(nav(h, "description", "musicDescriptionShelfRenderer", "description")) \
        or text(h.get("description"))
    for b in h.get("buttons") or []:
        play = nav(b, "musicPlayButtonRenderer", "playNavigationEndpoint")
        pid = nav(play, "watchPlaylistEndpoint", "playlistId") or nav(play, "watchEndpoint", "playlistId")
        if pid:
            page["playlistId"] = pid
        for entry in nav(b, "menuRenderer", "items") or []:
            mn = entry.get("menuNavigationItemRenderer") or {}
            icon = nav(mn, "icon", "iconType")
            ep = mn.get("navigationEndpoint") or {}
            p = nav(ep, "watchPlaylistEndpoint", "playlistId")
            if icon == "MIX" and p:
                page["radioId"] = p
            elif icon == "MUSIC_SHUFFLE" and p:
                page["shuffleId"] = p
    shelves = walk_shelves(data.get("contents"))
    tracks = []
    related = []
    cont = None
    for s in shelves:
        if s["kind"] in ("musicShelfRenderer", "musicPlaylistShelfRenderer") and not tracks:
            tracks = s["items"]
            cont = s["continuation"]
        else:
            related.append(s)
    if not cont:
        cont = section_continuation(data)
    if kind == "album":
        for t in tracks:
            if not t.get("artists") and page["artists"]:
                t["artists"] = list(page["artists"])
                if not t.get("subtitle"):
                    t["subtitle"] = ", ".join(a["name"] for a in page["artists"])
            t["album"] = {"name": page["title"], "id": None}
            if not t.get("thumb"):
                t["thumb"] = best_thumb(thumbs_of(h), 120)
    page["tracks"] = tracks
    page["related"] = related
    page["continuation"] = cont
    page["trackCount"] = len(tracks)
    return page


def parse_artist(data):
    _, h = _header(data)
    page = {"kind": "artist", "title": text(h.get("title"))}
    page["thumb"] = best_thumb(thumbs_of(h) or nav(h, "thumbnail", "musicThumbnailRenderer", "thumbnail", "thumbnails"), 544)
    page["description"] = text(h.get("description"))
    page["subscribers"] = text(nav(h, "subscriptionButton", "subscribeButtonRenderer", "subscriberCountText"))
    for key in ("playButton", "startRadioButton"):
        ep = nav(h, key, "buttonRenderer", "navigationEndpoint")
        pid = nav(ep, "watchPlaylistEndpoint", "playlistId") or nav(ep, "watchEndpoint", "playlistId")
        if pid:
            page["radioId" if key == "startRadioButton" else "shuffleId"] = pid
    page["shelves"] = walk_shelves(data.get("contents"))
    return page


def parse_next(data):
    """Up-next / radio queue + lyrics/related tab ids."""
    panel = None

    def visit(o):
        if isinstance(o, dict):
            if "playlistPanelRenderer" in o:
                return o["playlistPanelRenderer"]
            for v in o.values():
                r = visit(v)
                if r:
                    return r
        elif isinstance(o, list):
            for v in o:
                r = visit(v)
                if r:
                    return r
        return None
    panel = visit(data.get("contents")) or nav(data, "continuationContents", "playlistPanelContinuation") or {}
    out = {"items": items_of(panel.get("contents")), "continuation": continuation_of(panel),
           "playlistId": panel.get("playlistId")}
    tabs = nav(data, "contents", "singleColumnMusicWatchNextResultsRenderer", "tabbedRenderer",
               "watchNextTabbedResultsRenderer", "tabs") or []
    for t in tabs:
        tr = t.get("tabRenderer") or {}
        bid = nav(tr, "endpoint", "browseEndpoint", "browseId") or ""
        if bid.startswith("MPLYt"):
            out["lyricsId"] = bid
        elif bid.startswith("MPTRt"):
            out["relatedId"] = bid
    return out


def parse_lyrics(data):
    def visit(o):
        if isinstance(o, dict):
            if "musicDescriptionShelfRenderer" in o:
                n = o["musicDescriptionShelfRenderer"]
                return {"text": text(n.get("description")), "source": text(n.get("footer"))}
            for v in o.values():
                r = visit(v)
                if r:
                    return r
        elif isinstance(o, list):
            for v in o:
                r = visit(v)
                if r:
                    return r
        return None
    return visit(data.get("contents")) or {"text": "", "source": ""}
