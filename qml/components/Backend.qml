import QtQuick 2.0
import io.thp.pyotherside 1.4

// Bridge to the Python backend (python/balladeer/api.py). Every call is asynchronous:
//   backend.req("search", ["query", "songs"], function (result) { ... }, optionalOnError)
Python {
    id: py

    property bool ready: false
    property int port: 0
    property var settings: ({})
    property var downloaded: ({})        // videoId -> true
    property var downloadProgress: ({})  // videoId -> 0..1 while downloading
    property int downloadsRevision: 0    // bumps whenever the two maps above change

    property var _callbacks: ({})
    property int _nextId: 1
    property var _pending: []

    signal initialised()
    signal failure(string message)
    signal streamError(string videoId, string message)
    signal downloadFinished(string videoId)
    signal downloadFailed(string videoId, string message)

    Component.onCompleted: {
        setHandler("reply", function (id, ok, data) {
            var cb = _callbacks[id]
            delete _callbacks[id]
            if (!cb) return
            if (ok) { if (cb.ok) cb.ok(data) }
            else if (cb.fail) cb.fail(data)
            else failure(data)
        })
        setHandler("download", function (vid, p) {
            downloadProgress[vid] = p
            downloadsRevision++
        })
        setHandler("downloadDone", function (vid, path) {
            delete downloadProgress[vid]
            downloaded[vid] = true
            downloadsRevision++
            downloadFinished(vid)
        })
        setHandler("downloadFailed", function (vid, msg) {
            delete downloadProgress[vid]
            downloadsRevision++
            downloadFailed(vid, msg)
        })
        setHandler("streamError", function (vid, msg) { streamError(vid, msg) })

        addImportPath(Qt.resolvedUrl("../../python"))
        importModule("balladeer.api", function () {
            call("balladeer.api.init", [], function (r) {
                port = r.port
                settings = r.settings
                var d = {}
                for (var i = 0; i < r.downloads.length; i++) d[r.downloads[i]] = true
                downloaded = d
                ready = true
                var queued = _pending
                _pending = []
                for (var j = 0; j < queued.length; j++) _send(queued[j])
                initialised()
            })
        })
    }

    onError: {
        console.log("Python error: " + traceback)
        failure(qsTr("Internal error — see journal"))
    }

    function req(method, args, ok, fail) {
        var id = _nextId++
        _callbacks[id] = { ok: ok, fail: fail }
        var msg = { id: id, method: method, args: args || [] }
        if (ready) _send(msg)
        else _pending.push(msg)
        return id
    }

    function _send(msg) {
        call("balladeer.api.request", [msg.id, msg.method, msg.args])
    }

    function setSetting(key, value) {
        var s = settings
        s[key] = value
        settings = s
        settingsChanged()
        req("set_setting", [key, value], function (r) { settings = r })
    }

    function download(tracks) {
        for (var i = 0; i < tracks.length; i++) {
            if (!downloaded[tracks[i].videoId]) downloadProgress[tracks[i].videoId] = 0
        }
        downloadsRevision++
        req("download", [tracks], function (n) {
            if (n > 0) app.toast(n === 1 ? qsTr("Downloading") : qsTr("Downloading %1 songs").arg(n))
        })
    }

    function forgetDownload(videoId) {
        delete downloaded[videoId]
        downloadsRevision++
        req("library_call", ["remove_download", videoId])
    }
}
