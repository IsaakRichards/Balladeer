# Balladeer

YouTube Music for **Sailfish OS**, a port of [OpenTune](https://f-droid.org/en/packages/com.Arturo254.opentune/)
(Android, GPLv3) built for the **Commodore Callback 8020**: small screen, keypad, no account.

| OpenTune feature | Balladeer |
|---|---|
| Ad-free, background playback | Yes. Plays through GStreamer, and keeps playing from the cover and lock screen |
| Home feed + mood chips, Explore, Charts, New releases | Yes |
| Search with filters and suggestions | Yes (All / Songs / Videos / Albums / Artists / Playlists), with recent searches |
| Albums, artists, playlists | Yes, including long playlists that load in pages |
| Autoplay / radio | Yes. One song starts an endless radio; there are also artist radio and album shuffle |
| Queue editing | Play next, add, move, remove, shuffle upcoming, save as playlist |
| Synced lyrics | Yes, from LRCLIB, with YouTube Music's own lyrics as a fallback. Tap a line to jump to it |
| Library | Liked songs, history, most played, your own playlists, saved albums/playlists/artists. Stored locally |
| Offline mode / downloads | Yes, to `~/Music/Balladeer/` with cover art. Downloaded songs play from disk |
| Audio normalization | Yes, using YouTube's loudness value. It only ever turns tracks down |
| Tempo control | Playback speed 0.75–1.5× (pitch follows) |
| Sleep timer | Yes, including "end of this song" |
| Login | **No.** The app doesn't sign in. Likes and playlists stay on the phone |
| Android Auto | Not applicable. MPRIS covers car Bluetooth, headsets and the lock screen |

## Install

Download the newest `harbour-balladeer-…aarch64.rpm` from **Releases**, copy it to the Callback, then run:

```
devel-su pkcon install-local harbour-balladeer-*.aarch64.rpm
```

The RPM needs PyOtherSide and Python 3. Both are in Jolla's repositories, and `pkcon` pulls them in if they're missing.

## Keypad

This app uses the same d-pad layer as the FinTune 8020 edition (`src/dpad8020.*`) and shares its
key file `~/.config/fintube8020/keys.ini`. If you have already taught FinTune your keys, Balladeer
knows them too.

| Key | Does |
|---|---|
| D-pad | Moves the highlight. Lists scroll to follow it |
| Select / hold Select | Tap / item menu (play next, queue, radio, like, download, go to album/artist…) |
| `*` | The page's pull-down menu |
| `#` / hold `#` | Key help / re-learn keys |
| `5` `4` `6` | Play-pause, previous, next, from any page |
| `2` `8` `1` | Page up, page down, top |

Home shelves show as short vertical lists instead of OpenTune's horizontal carousels. On a
2.8" screen you can walk those with the d-pad.

## How streaming works

1. **Browsing** (home, search, pages, radio) uses YouTube Music's `WEB_REMIX` InnerTube API
   without sign-in, the same way OpenTune does.
2. **Audio**: the player API is asked for audio formats with **no-JavaScript clients**
   (`visionos`, then `tv_samsung`). These clients return plain URLs, so no signature
   deciphering or PO token is needed. The client list lives in
   [`python/balladeer/clients.json`](python/balladeer/clients.json). The app downloads that
   file from this repo once a day. When YouTube breaks a client, edit the file here and bump
   `revision`, and phones pick up the fix without a rebuild.
3. If every client fails and `yt-dlp` is installed (`pip3 install --user yt-dlp`), the app uses it as a last resort.
4. GStreamer plays from a **loopback proxy** (`127.0.0.1`). The proxy fetches googlevideo in
   2 MB ranges, re-resolves expired URLs in the middle of a song, and serves downloads from disk.

**Settings → Test streaming** shows which client works right now.

## Layout

```
src/            main.cpp + the dpad8020 keypad layer (C++, Qt 5.6)
qml/            Silica UI: pages/, components/ (Player, Backend, MiniPlayer, MPRIS), cover/
python/balladeer/
  innertube.py  YouTube Music API client (stdlib only)
  parse.py      renderer → flat dicts; walks responses instead of fixed paths
  streams.py    player clients + yt-dlp fallback
  proxy.py      loopback range proxy
  library.py    SQLite: likes, history, playlists, saved items, downloads
  lyrics.py     LRCLIB + YouTube Music lyrics
  api.py        PyOtherSide entry point; threaded request/reply
tests/          offline tests (pytest) + live_smoke.py (real YouTube Music)
```

`python3 -m pytest tests` runs offline. `python3 tests/live_smoke.py` runs on any PC and tests
home, search, album, artist, radio, a real stream and lyrics.

## Builds

Every push to `main` runs the tests, builds aarch64 and armv7hl RPMs in the Sailfish SDK
(`coderus/sailfishos-platform-sdk`), and publishes a release.

## License

GPL-3.0-or-later, the same license as OpenTune.
