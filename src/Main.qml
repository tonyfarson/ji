import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import "tilelayout.js" as TileLayout
import "keymap.js" as Keymap

ApplicationWindow {
    id: win
    width: 1120
    height: 720
    minimumWidth: 640
    minimumHeight: 440
    visible: true
    title: currentSession ? currentSession.title + " · Ji" : "Ji"
    color: theme.background

    Material.theme: theme.dark ? Material.Dark : Material.Light
    Material.accent: theme.accent
    Material.primary: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground
    Material.roundedScale: theme.radius

    // The main frame shows the start page, one host's details, or a session.
    property string view: "start"
    // The start page shows Home ("") or one folder's dashboard (its path).
    property string homeFolder: ""
    property string selectedId: ""
    property string currentSid: ""
    property int nextSid: 1
    property bool helpVisible: false
    property bool connectAfterPassword: false
    readonly property bool fullscreen: visibility === Window.FullScreen
    // App fullscreen, session fullscreen and pop-out are three things (Tony,
    // 2026-12-01, replacing 0.4's "windowed or fullscreen decides the layout").
    // App fullscreen (Super+F on this window) keeps the normal layout. Session
    // fullscreen (the session's fullscreen button) is the floating layout: on
    // any tab (Home or a session) the sidebar rail and the top bar float over
    // the page, show and hide only when the user says so, and keep the
    // keyboard until hidden. Over a session Ji's own keys stand down.
    property bool sessionFs: false
    property bool appFsBeforeSessionFs: false
    readonly property bool fsLayout: sessionFs
    readonly property bool sessionFullscreen: sessionFs && view === "session"
    // Super+F (or anything else) taking the window out of fullscreen ends session fullscreen too.
    onFullscreenChanged: if (!fullscreen && sessionFs) { sessionFs = false; appFsBeforeSessionFs = false }
    function enterSessionFs() {
        if (sessionFs) return
        appFsBeforeSessionFs = fullscreen
        sessionFs = true
        if (!fullscreen) showFullScreen()
    }
    // Back to where the app was: windowed, or app fullscreen.
    function exitSessionFs() {
        if (!sessionFs) return
        sessionFs = false
        if (!appFsBeforeSessionFs) showNormal()
    }
    // Shown by the pointer at the top edge, or by Super+B, which also puts the
    // keyboard on the menu button; they never resize the page. Esc, Super+B or
    // a click on the page hides them (Tony, 2026-12-01).
    property bool fsKeys: false
    property bool fsPeeked: false            // shown by the top edge: stays until Esc, Super+B or a click away
    function inside(item, ancestor) {
        for (let i = item; i; i = i.parent) if (i === ancestor) return true
        return false
    }
    readonly property bool fsKeyboard: fsLayout && (inside(activeFocusItem, fsBar) || sidebar.keyboardIn)
    readonly property bool fsOverlay: fsLayout && (fsKeys || fsPeeked || fsKeyboard || fsBar.peek || sidebar.hovered
                                                            || sidebar.holdOpen || sidebar.searchOpen || sidebar.slid || sidebar.menuOpen)
    onFsKeyboardChanged: if (!fsKeyboard && !sidebar.menuOpen) fsKeys = false
    onFsLayoutChanged: { fsKeys = false; fsPeeked = false }
    readonly property bool fsControlsUp: fsLayout && (fsKeys || fsPeeked || fsKeyboard)
    Connections {
        target: fsBar
        function onPeekChanged() { if (fsBar.peek && win.fsLayout) win.fsPeeked = true }
    }
    function toggleFsControls() {
        if (fsKeys || fsKeyboard) { hideFsControls(); return }
        fsKeys = true
        Qt.callLater(sidebar.focusMenuButton)
    }
    function hideFsControls() {
        fsKeys = false
        fsPeeked = false
        sidebar.closeSearch()
        focusMain()
    }
    readonly property var selectedHost: {
        backend.hosts
        return selectedId ? backend.host(selectedId) : ({})
    }
    readonly property var currentSession: {
        sessions.count
        for (let i = 0; i < sessions.count; ++i)
            if (sessions.get(i).sid === currentSid) return sessions.get(i)
        return null
    }
    readonly property var openHostIds: {
        sessions.count; sessionRevision
        const ids = []
        for (let i = 0; i < sessions.count; ++i)
            if (!sessions.get(i).ended) ids.push(sessions.get(i).hostId)
        return ids
    }
    property int sessionRevision: 0
    // What the status bar says about the screen in view, refreshed every
    // 30 seconds for a session's connected time.
    property real statusNow: Date.now()
    Timer { interval: 30000; repeat: true; running: win.view === "session"; onTriggered: win.statusNow = Date.now() }
    function statusTarget(h) {
        if (!h || !h.address) return ""
        const port = h.port && h.port !== backend.defaultPort(h.protocol) ? ":" + h.port : ""
        return (h.protocol || "").toUpperCase() + "  ·  " + (h.user ? h.user + "@" : "") + h.address + port
    }
    readonly property string statusText: {
        backend.hosts; sessionRevision; statusNow
        if (view === "session" && currentSession) {
            const h = JSON.parse(currentSession.hostJson)
            if (currentSession.ended) return statusTarget(h) + "  ·  " + qsTr("ended")
            const minutes = Math.max(0, Math.floor((Date.now() - (currentSession.started || Date.now())) / 60000))
            const t = terminalFor(currentSid)
            return statusTarget(h) + "  ·  " + (minutes < 1 ? qsTr("connected just now") : qsTr("connected %n min", "", minutes))
                   + (t && t.notEncrypted ? "  ·  " + qsTr("not encrypted") : "")
        }
        if (view === "details" && selectedHost.id)
            return statusTarget(selectedHost) + "  ·  " + (openHostIds.indexOf(selectedHost.id) >= 0 ? qsTr("connected") : qsTr("not connected"))
        const all = backend.hosts.filter(h => !homeFolder || h.folder === homeFolder || (h.folder || "").indexOf(homeFolder + "/") === 0)
        const favs = all.filter(h => h.favorite).length
        return (homeFolder ? homeFolder + "  ·  " : "") + qsTr("%n host(s)", "", all.length) + (favs ? "  ·  " + qsTr("%n favorite(s)", "", favs) : "")
    }
    // Sessions with a tab here (popped-out ones have none).
    readonly property int tabbedCount: {
        sessions.count; sessionRevision
        let n = 0
        for (let i = 0; i < sessions.count; ++i) if (!sessions.get(i).popped) n++
        return n
    }

    // Quick RDP and VNC connections: the password typed for each session, by
    // sid, in memory only; it goes when the session's tab closes.
    property var oncePasswords: ({})
    ListModel { id: sessions }   // sid, hostId, title, hostJson, ended, historyId, popped
    // Dashboards opened in tabs (0.8, Tony 2026-12-02): kind ("host" or "folder"), key (id or path).
    ListModel { id: pages }
    readonly property string currentPage: {
        pages.count
        const key = view === "details" ? "host:" + selectedId : view === "start" && homeFolder ? "folder:" + homeFolder : ""
        for (let i = 0; i < pages.count; ++i) if (pages.get(i).kind + ":" + pages.get(i).key === key) return key
        return ""
    }
    function openPageTab(kind, key) {
        let found = false
        for (let i = 0; i < pages.count; ++i) if (pages.get(i).kind === kind && pages.get(i).key === key) found = true
        if (!found) pages.append({ kind: kind, key: key })
        showPage(kind, key)
    }
    function showPage(kind, key) {
        if (kind === "host") pickHost(key)
        else openFolder(key)
    }
    function closePage(index) {
        if (index < 0 || index >= pages.count) return
        const p = pages.get(index)
        const was = currentPage === p.kind + ":" + p.key
        pages.remove(index)
        if (was) goHome()
    }
    // A dashboard tab goes when its host or folder does.
    function prunePages() {
        for (let i = pages.count - 1; i >= 0; --i) {
            const p = pages.get(i)
            const gone = p.kind === "host" ? !backend.host(p.key).id : !backend.folders.some(f => f.path === p.key)
            if (gone) pages.remove(i)
        }
    }

    // Tabs or tiles, chosen with the button in the tab bar.
    readonly property bool tiled: backend.settings.layout === "tiles"

    // ---- Arranging (0.6, Tony, 2026-12-01) ----
    // Tiles split and dwindle as in Hyprland; every line between tiles drags.
    // By default tabs and tiles share one order (Settings can turn that off).
    property var tileTree: null
    property int layoutRevision: 0       // any change: shape, order or sizes
    property int treeRevision: 0         // the shape only: tiles added or taken away
    readonly property bool sharedOrder: backend.settings.sharedOrder !== false
    onSharedOrderChanged: if (sharedOrder) syncTilesToTabs()
    readonly property var tileRects: { layoutRevision; return TileLayout.rects(tileTree, { x: 0, y: 0, w: 1, h: 1 }) }
    readonly property var tileDividers: { layoutRevision; return TileLayout.dividers(tileTree, { x: 0, y: 0, w: 1, h: 1 }) }
    readonly property var tileCorners: TileLayout.corners(tileDividers)
    // The drag handles are made once per shape, so a drag isn't cut off when
    // the sizes change under it; each finds its live place by its split.
    readonly property var dividerModel: { treeRevision; return TileLayout.dividers(tileTree, { x: 0, y: 0, w: 1, h: 1 }) }
    // Handles carry only ids: the live line and its split are looked up here.
    readonly property var dividerIds: dividerModel.map(d => d.id)
    readonly property var cornerModel: TileLayout.corners(dividerModel).map(c => ({ v: c.v.id, h: c.h.id }))
    function liveDivider(id) {
        for (const d of tileDividers) if (d.id === id) return d
        return null
    }
    function setSplitRatio(id, ratio) {
        const n = TileLayout.findSplit(tileTree, id)
        if (!n) return
        n.ratio = ratio
        layoutRevision++
    }
    property string dragSid: ""          // a tile being dragged by its title
    property point dragPoint
    function tileAt(p) {
        const fx = p.x / Math.max(1, sessionArea.width), fy = p.y / Math.max(1, sessionArea.height)
        for (const sid of Object.keys(tileRects)) {
            const r = tileRects[sid]
            if (fx >= r.x && fx < r.x + r.w && fy >= r.y && fy < r.y + r.h) return sid
        }
        return ""
    }
    // Where a dragged tile would land: the middle of a tile swaps with it, a
    // band along one of its edges puts the dragged tile on that side of it.
    function dropAt(p) {
        const sid = tileAt(p)
        if (!sid) return null
        const r = tileRects[sid]
        const fx = (p.x / Math.max(1, sessionArea.width) - r.x) / r.w
        const fy = (p.y / Math.max(1, sessionArea.height) - r.y) / r.h
        const edges = { left: fx, right: 1 - fx, top: fy, bottom: 1 - fy }
        let side = "center", best = 0.28
        for (const k of Object.keys(edges)) if (edges[k] < best) { best = edges[k]; side = k }
        return { sid: sid, side: side }
    }
    // The part of the screen a drop would take, in 0..1.
    function dropRect(d) {
        const r = tileRects[d.sid]
        if (d.side === "left") return { x: r.x, y: r.y, w: r.w / 2, h: r.h }
        if (d.side === "right") return { x: r.x + r.w / 2, y: r.y, w: r.w / 2, h: r.h }
        if (d.side === "top") return { x: r.x, y: r.y, w: r.w, h: r.h / 2 }
        if (d.side === "bottom") return { x: r.x, y: r.y + r.h / 2, w: r.w, h: r.h / 2 }
        return r
    }
    function moveTile(sid, target, side) {
        tileTree = TileLayout.moveBeside(tileTree, sid, target, side)
        treeRevision++
        layoutRevision++
        if (sharedOrder) syncTabsToTiles()
    }
    // Shared order after a move: the tabs follow the tiles.
    function syncTabsToTiles() {
        const order = TileLayout.leaves(tileTree)
        for (let i = 0; i < order.length; ++i) {
            const from = indexOfSid(order[i])
            if (from >= 0 && from !== i) sessions.move(from, i, 1)
        }
        sessionRevision++
    }
    function sessionOrder() {
        const out = []
        for (let i = 0; i < sessions.count; ++i) out.push(sessions.get(i).sid)
        return out
    }
    function syncTilesToTabs() {
        if (!tileTree) return
        TileLayout.setOrder(tileTree, sessionOrder())
        layoutRevision++
    }
    // Where a new session's tile goes: split the current tile (dwindle) or
    // the last one, along its longer side. Returns its place in the tile order.
    function addTile(sid) {
        const order = TileLayout.leaves(tileTree)
        const target = backend.settings.newTile === "end" || order.indexOf(currentSid) < 0
                       ? order[order.length - 1] : currentSid
        const r = tileRects[target]
        const dir = r && r.w * sessionArea.width < r.h * sessionArea.height ? "v" : "h"
        tileTree = TileLayout.insert(tileTree, target, sid, dir)
        treeRevision++
        layoutRevision++
        return TileLayout.leaves(tileTree).indexOf(sid)
    }
    function removeTile(sid) {
        tileTree = TileLayout.remove(tileTree, sid)
        treeRevision++
        layoutRevision++
    }
    function moveTab(sid, to) {
        const from = indexOfSid(sid)
        if (from < 0) return
        to = Math.max(0, Math.min(sessions.count - 1, to))
        if (to === from) return
        sessions.move(from, to, 1)
        sessionRevision++
        if (sharedOrder) syncTilesToTabs()
    }
    function swapTiles(a, b) {
        if (a === b || !TileLayout.swap(tileTree, a, b)) return
        layoutRevision++
        if (!sharedOrder) return
        const i = indexOfSid(a), j = indexOfSid(b)
        const lo = Math.min(i, j), hi = Math.max(i, j)
        sessions.move(hi, lo, 1)
        sessions.move(lo + 1, hi, 1)
        sessionRevision++
    }
    // The tile next to the current one in a direction: the nearest one that
    // lines up with it.
    function neighborTile(dir) {
        const c = tileRects[currentSid]
        if (!c) return ""
        const eps = 0.002
        let best = "", bestGap = 2, bestOverlap = 0
        for (const sid of Object.keys(tileRects)) {
            if (sid === currentSid) continue
            const r = tileRects[sid]
            let gap, overlap
            if (dir === "left" || dir === "right") {
                gap = dir === "left" ? c.x - (r.x + r.w) : r.x - (c.x + c.w)
                overlap = Math.min(c.y + c.h, r.y + r.h) - Math.max(c.y, r.y)
            } else {
                gap = dir === "up" ? c.y - (r.y + r.h) : r.y - (c.y + c.h)
                overlap = Math.min(c.x + c.w, r.x + r.w) - Math.max(c.x, r.x)
            }
            if (gap < -eps || overlap <= eps) continue
            if (gap < bestGap - eps || (Math.abs(gap - bestGap) <= eps && overlap > bestOverlap)) {
                best = sid; bestGap = gap; bestOverlap = overlap
            }
        }
        return best
    }
    // Keys: in tiles, swap with the neighbor; in tabs, Left and Right move the tab.
    function arrange(dir) {
        if (tiled) { const n = neighborTile(dir); if (n) swapTiles(currentSid, n); return }
        if (dir === "left") moveTab(currentSid, indexOfSid(currentSid) - 1)
        else if (dir === "right") moveTab(currentSid, indexOfSid(currentSid) + 1)
    }
    // Moves the line next to the current tile in a direction.
    function resizeTile(dir) {
        const p = TileLayout.path(tileTree, currentSid)
        if (!p) return
        const want = dir === "left" || dir === "right" ? "h" : "v"
        for (let i = p.length - 1; i >= 0; --i) {
            const n = p[i].node
            if (n.dir !== want) continue
            const step = dir === "left" || dir === "up" ? -0.05 : 0.05
            n.ratio = Math.max(0.1, Math.min(0.9, n.ratio + step))
            layoutRevision++
            return
        }
    }
    // Connect opens a host in a tab, or popped out: the host's own choice, else
    // the app's (Settings; 0.7's "Open SSH hosts" setting still counts for SSH).
    function opensPoppedOut(h) {
        if (!h || (h.protocol !== "ssh" && h.protocol !== "rdp" && h.protocol !== "vnc")) return false
        const app = backend.settings.openIn || (h.protocol === "ssh" ? backend.settings.sshOpenIn : "") || "tab"
        return (h.openIn || app) === "window"
    }
    // Pop out goes to a Ji window (default) or an external app (Settings, Tony 2026-12-02).
    readonly property bool popOutExternal: backend.settings.popOutTo === "external"
    function popOutHost(h) {
        if (!h || !h.address) return
        if (popOutExternal || h.protocol === "spice") backend.connectExternal(h)
        else openHost(h, { popOut: true })
    }

    function tint(c, a) {
        const q = Qt.lighter(c, 1.0)
        return Qt.rgba(q.r, q.g, q.b, a)
    }
    function slotColor(slot) {
        theme.revision
        return theme.color(slot)
    }
    // The two letters for a host, shared by the collapsed sidebar and the Home tiles.
    function hostInitials(h) {
        return ((h && h.name) || "?").slice(0, 2)
    }
    // A host's color everywhere in the app (sidebar badge, Home tile, tab,
    // dashboard). Layered (0.8, Tony 2026-12-02): the host's own "Color from",
    // else the nearest folder's choice for its hosts, else the app's; the
    // nearest wins. Choices: type (its connection type's tag), folder (its
    // folder's color), firsttag (its primary tag), env (its first environment
    // tag), pick (a picked color). Any that finds nothing falls back to type.
    // The app's choice, with 0.7's names read too ("protocol", "host").
    readonly property string appColorFrom: {
        const m = backend.settings.hostColorFrom || "type"
        return m === "protocol" ? "type" : m === "host" ? "firsttag" : m
    }
    // Where a host in this folder gets its color when the host doesn't say:
    // { from, slot, source } with source the folder that decides, or "" for the app.
    function inheritedColorFrom(folder) {
        backend.folders
        let p = folder || ""
        while (p) {
            const f = backend.folders.find(x => x.path === p)
            if (f && f.hostColorFrom) return { from: f.hostColorFrom, slot: f.hostColor || "", source: p }
            p = p.indexOf("/") >= 0 ? p.slice(0, p.lastIndexOf("/")) : ""
        }
        return { from: appColorFrom, slot: "", source: "" }
    }
    function hostColorChoice(h) {
        if (!h) return { from: "type", slot: "" }
        if (h.colorFrom) return { from: h.colorFrom, slot: h.color || "" }
        // 0.7 hosts: their own color counted when the app said "host".
        if (backend.settings.hostColorFrom === "host" && h.color)
            return h.color === "folder" ? { from: "folder", slot: "" } : { from: "pick", slot: h.color }
        return inheritedColorFrom(h.folder)
    }
    function hostColor(h) {
        backend.tags; backend.folders
        const c = hostColorChoice(h)
        const tags = (h && h.tags) || []
        let slot = ""
        if (c.from === "pick") slot = c.slot
        else if (c.from === "folder") slot = backend.folderColor((h && h.folder) || "")
        else if (c.from === "firsttag") { const t = tags.find(x => x !== h.protocol); if (t) slot = backend.tagColor(t) }
        else if (c.from === "env") {
            const env = backend.settings.envTags || []
            const t = tags.find(x => env.indexOf(x) >= 0)
            if (t) slot = backend.tagColor(t)
        }
        return slotColor(slot || backend.tagColor((h && h.protocol) || "ssh"))
    }
    // The words for a "Color from" choice, shared by Settings and both editors.
    function colorFromName(from) {
        return from === "folder" ? qsTr("Folder color") : from === "firsttag" ? qsTr("First tag")
             : from === "env" ? qsTr("Environment tag") : from === "pick" ? qsTr("Picked color") : qsTr("Connection type")
    }

    // ---- Sessions ----

    function indexOfSid(sid) {
        for (let i = 0; i < sessions.count; ++i)
            if (sessions.get(i).sid === sid) return i
        return -1
    }
    function showSession(sid) {
        // With the floating controls up, the keyboard stays on them.
        const keep = fsControlsUp
        currentSid = sid
        view = "session"
        if (!keep) Qt.callLater(() => { const t = terminalFor(sid); if (t) t.focusTerminal() })
    }
    function terminalFor(sid) {
        for (let i = 0; i < terminals.count; ++i) {
            const item = terminals.itemAt(i)
            if (item && item.sid === sid) return item.terminal
        }
        return null
    }

    // Connect to a host: SSH, RDP and VNC open as a tab inside Ji; Spice
    // opens in Remote Viewer.
    function openHost(h, opts) {
        if (!h || !h.address) return
        opts = opts || {}
        if (h.protocol !== "ssh" && h.protocol !== "rdp" && h.protocol !== "vnc") {
            backend.connectExternal(h)
            return
        }
        if (!opts.popOut && !opts.newTab && !opts.fullscreen && !opts.tab && opensPoppedOut(h)) {
            if (popOutExternal) { backend.connectExternal(h); return }
            opts = Object.assign({}, opts, { popOut: true })
        }
        if (h.protocol === "ssh" && backend.sshClientMissing()) return
        if (h.id && !opts.newTab) {
            for (let i = 0; i < sessions.count; ++i) {
                const s = sessions.get(i)
                if (s.hostId === h.id && !s.ended) {
                    if (s.popped || opts.popOut) { popOut(s.sid); if (opts.fullscreen) fullscreenSession(s.sid); return }
                    showSession(s.sid)
                    if (opts.fullscreen) enterSessionFs()
                    return
                }
            }
        }
        const sid = "s" + nextSid++
        if (opts.password) oncePasswords[sid] = opts.password
        else if (opts.replaceSid && oncePasswords[opts.replaceSid]) oncePasswords[sid] = oncePasswords[opts.replaceSid]
        if (opts.replaceSid) delete oncePasswords[opts.replaceSid]
        const historyId = h.id ? backend.historyStart(h.id, h.name, h.protocol) : ""
        // Reconnect keeps the old session's tab and tile; otherwise a new tile.
        let at = sessions.count
        if (opts.replaceSid && TileLayout.rename(tileTree, opts.replaceSid, sid)) {
            at = indexOfSid(opts.replaceSid)
            layoutRevision++
        } else {
            const place = addTile(sid)
            if (sharedOrder) at = place
        }
        if (at < 0) at = sessions.count
        sessions.insert(at, { sid: sid, hostId: h.id || "", title: h.name, hostJson: JSON.stringify(h), ended: false, historyId: historyId, popped: false, started: Date.now() })
        if (h.id) backend.markUsed(h.id)
        showSession(sid)
        if (opts.popOut) Qt.callLater(popOut, sid)
        else if (opts.fullscreen) enterSessionFs()
    }
    // ssh-copy-id in a tab of its own: the password is typed there.
    function copyKeyTo(h, key) {
        if (!h || h.protocol !== "ssh") return
        // No id: it is not a connection, so no history and no "open" mark.
        const job = Object.assign({}, h, { id: "", copyKey: key, name: qsTr("Key to %1").arg(h.name) })
        openHost(job, { newTab: true })
    }
    function requestClose(sid) {
        const i = indexOfSid(sid)
        if (i < 0) return
        const s = sessions.get(i)
        if (s.ended) { removeSession(sid); return }
        closeDialog.sid = sid
        closeDialog.hostName = s.title
        closeDialog.protocol = JSON.parse(s.hostJson).protocol
        closeDialog.open()
    }
    // Sessions being logged out: their tab goes away as soon as ssh ends,
    // with no "connection closed" screen in between.
    property var closingSids: []
    // Closing a session moves to a neighboring one; only closing the last
    // session ends on the start page (Tony, 2026-11-30, replacing 0.3's rule).
    function finishClose(sid, how) {
        if (how === "logout") {
            const t = terminalFor(sid)
            if (t) {
                closingSids = closingSids.concat([sid])
                t.sendText("exit\n")
                if (currentSid === sid) showNeighborOf(sid)
                return
            }
        }
        removeSession(sid)
    }
    // The session next to `sid` (right, else left) that isn't closing, or the start page.
    function showNeighborOf(sid) {
        const i = indexOfSid(sid)
        for (const k of [i + 1, i - 1, i + 2, i - 2]) {
            if (k < 0 || k >= sessions.count) continue
            const other = sessions.get(k).sid
            if (closingSids.indexOf(other) < 0) { showSession(other); return }
        }
        currentSid = ""
        goHome()
    }
    function removeSession(sid) {
        const i = indexOfSid(sid)
        if (i < 0) return
        // A quick connection (no saved host): offer to save it when it closes.
        const quickHost = sessions.get(i).hostId ? null : JSON.parse(sessions.get(i).hostJson)
        const quickPassword = oncePasswords[sid] || ""
        delete oncePasswords[sid]
        if (quickHost && !quickHost.copyKey && quickHost.address)
            Qt.callLater(offerToSave, quickHost, quickPassword)
        if (!sessions.get(i).ended && sessions.get(i).historyId) backend.historyFinish(sessions.get(i).historyId, "closed")
        sessions.remove(i)
        removeTile(sid)
        sessionRevision++
        if (currentSid === sid) {
            if (sessions.count) showSession(sessions.get(Math.min(i, sessions.count - 1)).sid)
            else { currentSid = ""; goHome() }
        }
    }
    // A normal end (exit, logout, the shell quit) closes the tab; a failed or
    // dropped connection keeps the tab with Reconnect.
    function sessionFinished(sid, code) {
        if (code === 255 && closingSids.indexOf(sid) < 0) {
            const k = indexOfSid(sid)
            if (k >= 0 && sessions.get(k).historyId)
                backend.historyFinish(sessions.get(k).historyId, "failed", qsTr("connection failed or dropped"))
            const i = indexOfSid(sid)
            if (i >= 0) { sessions.setProperty(i, "ended", true); sessionRevision++ }
            return
        }
        sessionEnded(sid)
        if (indexOfSid(sid) >= 0) removeSession(sid)
    }
    function sessionEnded(sid) {
        const k = indexOfSid(sid)
        if (k >= 0 && sessions.get(k).historyId) backend.historyFinish(sessions.get(k).historyId, "closed")
        if (closingSids.indexOf(sid) >= 0) {
            closingSids = closingSids.filter(x => x !== sid)
            removeSession(sid)
            return
        }
        const i = indexOfSid(sid)
        if (i >= 0) { sessions.setProperty(i, "ended", true); sessionRevision++ }
    }
    function reconnect(terminal) {
        for (let i = 0; i < terminals.count; ++i) {
            const item = terminals.itemAt(i)
            if (item && item.terminal === terminal) {
                const s = sessions.get(i)
                const old = s.sid
                const h = JSON.parse(s.hostJson)
                openHost(h, { newTab: true, replaceSid: old })
                removeSession(old)
                return
            }
        }
    }
    function closeSessionOf(terminal) {
        for (let i = 0; i < terminals.count; ++i) {
            const item = terminals.itemAt(i)
            if (item && item.terminal === terminal) { removeSession(item.sid); return }
        }
    }
    // Popped-out sessions have no tab, so the walk skips them.
    function cycleTab(step) {
        if (!sessions.count) return
        let i = indexOfSid(currentSid)
        for (let n = 0; n < sessions.count; ++n) {
            i = (i + step + sessions.count) % sessions.count
            if (!sessions.get(i).popped) { showSession(sessions.get(i).sid); return }
        }
    }
    function toggleFullscreen() {
        if (sessionFs) exitSessionFs()
        else if (view === "session") enterSessionFs()
    }
    // ---- Pop out ----
    // A session can leave the main window for a window of its own and come
    // back; its tab stays, marked. The connection stays up either way.
    function tileFor(sid) {
        for (let i = 0; i < terminals.count; ++i) {
            const item = terminals.itemAt(i)
            if (item && item.sid === sid) return item
        }
        return null
    }
    // Pop out takes Ji out of fullscreen first, so the new window tiles beside
    // it instead of hiding behind it. A popped session's tab goes away until it
    // pops back in, as a tab dragged out of a browser does (Tony, 2026-12-02);
    // its badge on the sidebar brings its window to the front.
    function popOut(sid) {
        const i = indexOfSid(sid)
        const t = tileFor(sid)
        if (i < 0 || !t) return
        if (sessionFs) exitSessionFs()
        if (fullscreen) showNormal()
        if (!sessions.get(i).popped) { sessions.setProperty(i, "popped", true); sessionRevision++ }
        t.showPopout()
        if (currentSid === sid) showNextInWindow(sid)
    }
    // The next session still in the main window, else Home.
    function showNextInWindow(sid) {
        const i = indexOfSid(sid)
        for (const k of [i + 1, i - 1, i + 2, i - 2, i + 3, i - 3]) {
            if (k < 0 || k >= sessions.count) continue
            const s = sessions.get(k)
            if (!s.popped && closingSids.indexOf(s.sid) < 0) { showSession(s.sid); return }
        }
        for (let k = 0; k < sessions.count; ++k)
            if (!sessions.get(k).popped) { showSession(sessions.get(k).sid); return }
        currentSid = ""
        goHome()
    }
    function popIn(sid) {
        const i = indexOfSid(sid)
        if (i < 0 || !sessions.get(i).popped) return
        sessions.setProperty(i, "popped", false)
        sessionRevision++
        showSession(sid)
        requestActivate()
    }
    // Fullscreen for one session: in its own window when popped out, else session fullscreen here.
    function fullscreenSession(sid) {
        const i = indexOfSid(sid)
        if (i < 0) return
        if (sessions.get(i).popped) { const t = tileFor(sid); if (t) t.popoutFullscreen(); return }
        showSession(sid)
        enterSessionFs()
    }

    // ---- Hosts ----

    // Nothing but Super+F or the fullscreen button leaves fullscreen (Tony,
    // 2026-12-01): Home and a host's details show in the normal layout, bigger.
    function pickHost(id) {
        selectedId = id
        view = "details"
    }
    function offerToSave(h, password) {
        const target = (h.user ? h.user + "@" : "") + h.address
        confirmDialog.ask(qsTr("Save %1 as a host?").arg(target),
                          qsTr("It opens in the new host page, with the password you typed, so it connects with a click next time."),
                          qsTr("Save as host"), () => newHost(Object.assign({}, h, { name: h.name || h.address, oncePassword: password })),
                          qsTr("Not now"))
    }
    // Quick connect to an RDP or VNC address from the search bar: ask for the
    // user and a password used once, then connect without saving anything.
    function quickConnect(h) {
        quickDialog.target = h
        quickDialog.open()
    }
    function newHost(prefill) {
        editor.host = prefill ? Object.assign({ tags: [] }, prefill) : { protocol: "ssh", port: 22, tags: [] }
        editorPanel.open()
    }
    // Duplicate: the editor opens on an unsaved copy; Save makes it, Cancel leaves nothing.
    function duplicateHost(id) {
        const h = backend.host(id)
        if (!h.id) return
        const copy = Object.assign({}, h, { name: qsTr("%1 copy").arg(h.name), lastUsed: "", favorite: false })
        delete copy.id
        newHost(copy)
    }
    function editHost(id) {
        const h = backend.host(id || selectedId)
        if (!h.id) return
        editor.host = h
        editorPanel.open()
    }
    function newFolder(parentPath, hostIdToMove) {
        folderEditor.forEditor = false
        folderEditor.oldPath = ""
        folderEditor.parentPath = parentPath || ""
        folderEditor.moveHostId = hostIdToMove || ""
        folderPanel.open()
    }
    // From the host editor: the new folder becomes the host's folder.
    function newFolderForEditor(parentPath) {
        folderEditor.oldPath = ""
        folderEditor.parentPath = parentPath || ""
        folderEditor.moveHostId = ""
        folderEditor.forEditor = true
        folderPanel.open()
    }
    function editFolder(path) {
        folderEditor.oldPath = path
        folderEditor.parentPath = ""
        folderEditor.moveHostId = ""
        folderPanel.open()
    }
    function confirmRemoveFolder(path) {
        confirmDialog.ask(qsTr("Delete %1?").arg(path.slice(path.lastIndexOf("/") + 1)),
                          qsTr("Its hosts and folders move up one level. No host is deleted."),
                          qsTr("Delete folder"), () => backend.removeFolder(path))
    }
    // Settings, at one of its sections ("" keeps the one last shown).
    // The manual, at one of its sections ("" for the top).
    function openManual(key) {
        settingsPanel.close()
        manualPage.openSection(key)
        manualPanel.open()
    }
    function openSettings(key) {
        if (key) settingsPage.openSection(key)
        settingsPanel.open()
    }
    function askPassword(id) {
        selectedId = id
        passwordDialog.open()
    }
    function confirmDelete(id) {
        confirmDialog.ask(qsTr("Delete %1?").arg(backend.host(id).name || ""),
                          qsTr("Its saved password goes too. This can't be undone."),
                          qsTr("Delete host"), () => {
                              backend.removeHost(id)
                              if (win.selectedId === id) { win.selectedId = ""; if (win.view === "details") win.view = "start" }
                          })
    }
    function goHome() {
        const keep = fsControlsUp
        homeFolder = ""
        view = "start"
        if (!keep) Qt.callLater(startPage.focusIdle)
    }
    // A removed folder's dashboard falls back to Home.
    Connections {
        target: backend
        function onChanged() {
            if (win.homeFolder && !backend.folders.some(f => f.path === win.homeFolder)) win.homeFolder = ""
            win.prunePages()
        }
    }
    // A folder's dashboard: the Home page, showing only that folder.
    function openFolder(path) {
        homeFolder = path
        view = "start"
        Qt.callLater(startPage.focusIdle)
    }

    // ---- Keys ----
    // The keyboard standard (0.9, Tony 2026-12-03; the Keyboard Standard note
    // in the project vault). Every action has one main key, changeable in
    // Settings, and maybe fixed conventional second keys. Ctrl keys work
    // everywhere except while a live session has the keyboard; single letters
    // work only outside text fields (a field keeps every key that types);
    // Super+B always reaches Ji. No F keys, ever. Ji has no quit key:
    // Menu > Quit or Omarchy's Super+W.
    // group: where the shortcut list shows it. legacy: the 0.8 setting that
    // held the key. mods: a set of modifiers used with the arrows.
    readonly property var keyActions: [
        { id: "sidebar", key: "Meta+B", legacy: "pinKey", group: "app", label: qsTr("Keyboard to the host list (again: back)") },
        { id: "release", key: "Meta+Alt+B", legacy: "releaseKey", group: "app", label: qsTr("Unpin the sidebar, keyboard back to the page") },
        { id: "search", key: "Ctrl+F", also: ["/"], group: "app", label: qsTr("Search") },
        { id: "help", key: "Ctrl+/", also: ["?"], group: "app", label: qsTr("Keyboard shortcuts (this list)") },
        { id: "home", key: "Ctrl+Shift+H", group: "app", label: qsTr("Home") },
        { id: "settings", key: "Ctrl+,", group: "app", label: qsTr("Settings") },
        { id: "newHost", key: "Ctrl+N", also: ["N"], group: "app", label: qsTr("New host") },
        { id: "newFolder", key: "Ctrl+Shift+N", group: "app", label: qsTr("New folder") },
        { id: "edit", key: "E", group: "host", label: qsTr("Edit the selected host or folder") },
        { id: "delete", key: "Delete", group: "host", label: qsTr("Delete the selected host or folder") },
        { id: "favorite", key: "F", also: ["*"], group: "host", label: qsTr("Star or unstar the selected host") },
        { id: "menu", key: "M", also: ["Menu"], group: "host", label: qsTr("Menu for the selected host or folder") },
        { id: "save", key: "Ctrl+S", group: "host", label: qsTr("Save while editing") },
        { id: "nextTab", key: "Ctrl+Tab", also: ["Ctrl+PgDown"], group: "session", label: qsTr("Next tab or tile") },
        { id: "prevTab", key: "Ctrl+Shift+Tab", also: ["Ctrl+PgUp"], group: "session", label: qsTr("Previous tab or tile") },   // gitleaks:allow (a shortcut, not a key)
        { id: "layout", key: "Ctrl+Shift+L", group: "session", label: qsTr("Tabs or tiles") },
        { id: "fullscreen", key: "Ctrl+Shift+F", group: "session", label: qsTr("Session fullscreen, in and out") },
        { id: "close", key: "Ctrl+Shift+W", group: "session", label: qsTr("Close the session, asking first") },
        { id: "closeNow", key: "Ctrl+Q", group: "session", label: qsTr("Close the session at once") },
        { id: "copy", key: "Ctrl+Shift+C", group: "session", label: qsTr("Copy (terminal)") },
        { id: "paste", key: "Ctrl+Shift+V", group: "session", label: qsTr("Paste (terminal)") },
        { id: "focusMods", mods: "Ctrl+Alt", group: "session", label: qsTr("With the arrows: keyboard to the next tile that way") },
        { id: "moveMods", mods: "Ctrl+Shift", legacy: "arrangeMods", group: "session", label: qsTr("With the arrows: move the tab, or swap the tile") },
        { id: "resizeMods", mods: "Ctrl+Shift+Alt", legacy: "resizeMods", group: "session", label: qsTr("With the arrows: resize the tile") }
    ]
    // Each action's keys from Settings, else its default: main, all, and
    // `mods` (with a modifier) and `plain` (a bare key, letters' rules).
    readonly property var keys: {
        const saved = backend.settings.keys || {}
        const out = {}
        for (const a of keyActions) {
            const main = saved[a.id] || (a.legacy ? backend.settings[a.legacy] : "") || a.key || a.mods
            const all = a.mods ? [main] : [main].concat(a.also || [])
            const plain = q => !/(^|\+)(Ctrl|Alt|Meta)\+/i.test(q)
            out[a.id] = { main: main, all: all, plain: all.filter(plain), mods: all.filter(q => !plain(q)) }
        }
        return out
    }
    // A new main key for an action ("" goes back to the default).
    function setKey(id, seq) {
        const k = Object.assign({}, backend.settings.keys || {})
        if (seq) k[id] = seq; else delete k[id]
        backend.setSetting("keys", k)
        const a = keyActions.find(x => x.id === id)
        if (a && a.legacy && backend.settings[a.legacy]) backend.setSetting(a.legacy, "")
    }
    function keyText(id) { return Keymap.display(keys[id] ? keys[id].main : "") }

    readonly property bool typing: activeFocusItem !== null && activeFocusItem.hasOwnProperty("cursorPosition")
    readonly property bool inSession: view === "session"
    // A live session (terminal or remote desktop) has the keyboard: every
    // key goes to it, but for Super+B and the Ctrl+Shift session set.
    readonly property bool sessionHasKeys: {
        for (let i = activeFocusItem; i; i = i.parent) if (i.sessionTile === true) return !i.ended
        return false
    }
    readonly property bool panelsOpen: editorPanel.visible || settingsPanel.visible || confirmDialog.visible || quickDialog.visible
                                       || passwordDialog.visible || closeDialog.visible || folderPanel.visible
                                       || hostMenu.visible || folderMenu.visible || sessionMenu.visible || sidebar.menuOpen
    // Keys with a modifier: anywhere but a session with the keyboard or a panel.
    readonly property bool appKeys: !panelsOpen && !sessionHasKeys
    // Bare keys (letters, Delete): also not while typing.
    readonly property bool letterKeys: appKeys && !typing
    // A page, not a control on it, has the keyboard (Home opens like that).
    readonly property bool idle: activeFocusItem === null || activeFocusItem === contentItem || activeFocusItem.idleFocus === true
    // The host or folder the keyboard is on: a sidebar row, a Home tile or
    // list row, or the host page (keyboard standard, opportunity 4).
    function keyTarget() {
        if (sidebar.listFocused) { const r = sidebar.cursorRow(); return r && r.kind !== "divider" ? r : null }
        if (view === "start" && startPage.hostsFocused) { const h = startPage.currentHost(); return h ? { kind: "host", host: h } : null }
        if (view === "details" && selectedHost.id && (idle || inside(activeFocusItem, details))) return { kind: "host", host: selectedHost }
        return null
    }
    readonly property var keyTargetNow: { activeFocusItem; view; sidebar.cursor; return keyTarget() }
    function hostKey(what) {
        const t = keyTarget()
        if (!t) return
        const folder = t.kind === "folder"
        if (what === "edit") { if (folder) editFolder(t.folder.path); else editHost(t.host.id) }
        else if (what === "delete") { if (folder) confirmRemoveFolder(t.folder.path); else confirmDelete(t.host.id) }
        else if (what === "favorite") { if (!folder) backend.toggleFavorite(t.host.id) }
        else if (what === "menu") {
            if (sidebar.listFocused) sidebar.cursorMenu()
            else if (view === "start") startPage.openCurrentMenu()
            else details.openMenu()
        }
    }
    function searchKey() { if (view === "start") startPage.focusSearch(); else sidebar.openSearch() }
    // Ctrl+Q: the session in focus goes at once, no question (Tony, 2026-12-03).
    function closeNow(sid) { if (indexOfSid(sid) >= 0) finishClose(sid, "disconnect") }
    // Ctrl+Alt+arrows: the keyboard to the next tile that way.
    function focusTile(dir) { const n = neighborTile(dir); if (n) showSession(n) }

    // The keyboard back to the page: the session, the host page, or Home with nothing picked.
    function focusMain() {
        if (view === "session") { const t = terminalFor(currentSid); if (t) t.focusTerminal() }
        else if (view === "details") details.focusConnect()
        else startPage.focusIdle()
    }

    // Anywhere, over a session too.
    Shortcut { sequences: win.keys.sidebar.all; enabled: !win.panelsOpen; context: Qt.WindowShortcut
        onActivated: {
            if (win.fsLayout) win.toggleFsControls()
            // A second press hands the keyboard back; an unpinned sidebar slides away.
            else if (sidebar.listFocused) { sidebar.slid = false; win.focusMain() }
            // Otherwise the keyboard goes to the host list (K3), the sidebar sliding out if need be.
            else sidebar.focusList()
        } }
    Shortcut { sequences: win.keys.release.all; enabled: !win.panelsOpen && !win.fsLayout; context: Qt.WindowShortcut
        onActivated: { if (sidebar.pinned) sidebar.togglePinned(); win.focusMain() } }
    Shortcut { sequences: win.keys.fullscreen.all; enabled: !win.panelsOpen && (win.inSession || win.sessionFs); context: Qt.WindowShortcut
        onActivated: win.toggleFullscreen() }
    // Tab and Shift+Tab swap the keyboard between the rail and the top bar.
    // A shortcut, so Qt's own Tab chain never sends it into the session.
    Shortcut { sequences: ["Tab", "Backtab", "Shift+Tab"]; enabled: win.fsKeyboard && !win.panelsOpen; context: Qt.WindowShortcut
        onActivated: sidebar.keyboardIn ? fsBar.focusFirst() : sidebar.focusMenuButton() }
    Shortcut { sequences: ["Escape"]; enabled: (win.fsKeyboard || win.fsPeeked || win.fsKeys) && !win.panelsOpen; context: Qt.WindowShortcut
        onActivated: win.hideFsControls() }

    // The app's own keys.
    Shortcut { sequences: win.keys.search.mods; enabled: win.appKeys && !win.sessionFullscreen; context: Qt.WindowShortcut; onActivated: win.searchKey() }
    Shortcut { sequences: win.keys.search.plain; enabled: win.letterKeys && !win.sessionFullscreen; context: Qt.WindowShortcut; onActivated: win.searchKey() }
    Shortcut { sequences: win.keys.help.mods; enabled: win.appKeys && !win.sessionFullscreen; context: Qt.WindowShortcut; onActivated: win.helpVisible = !win.helpVisible }
    Shortcut { sequences: win.keys.help.plain; enabled: win.letterKeys && !win.sessionFullscreen; context: Qt.WindowShortcut; onActivated: win.helpVisible = !win.helpVisible }
    Shortcut { sequences: win.keys.home.all; enabled: !win.panelsOpen && !win.sessionFullscreen; context: Qt.WindowShortcut; onActivated: win.goHome() }
    Shortcut { sequences: win.keys.settings.all; enabled: win.appKeys && !win.sessionFullscreen; context: Qt.WindowShortcut; onActivated: win.openSettings("") }
    Shortcut { sequences: win.keys.newHost.mods; enabled: win.appKeys && !win.sessionFullscreen; context: Qt.WindowShortcut; onActivated: win.newHost() }
    Shortcut { sequences: win.keys.newHost.plain; enabled: win.letterKeys && !win.sessionFullscreen; context: Qt.WindowShortcut; onActivated: win.newHost() }
    Shortcut { sequences: win.keys.newFolder.all; enabled: !win.panelsOpen && !win.sessionFullscreen; context: Qt.WindowShortcut; onActivated: win.newFolder("", "") }
    // On the selected host or folder, wherever it is.
    Shortcut { sequences: win.keys.edit.all; enabled: win.letterKeys && win.keyTargetNow !== null; context: Qt.WindowShortcut; onActivated: win.hostKey("edit") }
    Shortcut { sequences: win.keys.delete.all; enabled: win.letterKeys && win.keyTargetNow !== null; context: Qt.WindowShortcut; onActivated: win.hostKey("delete") }
    Shortcut { sequences: win.keys.favorite.all; enabled: win.letterKeys && win.keyTargetNow !== null; context: Qt.WindowShortcut; onActivated: win.hostKey("favorite") }
    Shortcut { sequences: win.keys.menu.all; enabled: win.letterKeys && win.keyTargetNow !== null; context: Qt.WindowShortcut; onActivated: win.hostKey("menu") }

    // Sessions.
    Shortcut { sequences: win.keys.layout.all; enabled: !win.panelsOpen && !win.sessionFullscreen; context: Qt.WindowShortcut
        onActivated: backend.setSetting("layout", win.tiled ? "tabs" : "tiles") }
    Shortcut { sequences: win.keys.nextTab.all; enabled: !win.panelsOpen && !win.sessionFullscreen; context: Qt.WindowShortcut; onActivated: win.cycleTab(1) }
    Shortcut { sequences: win.keys.prevTab.all; enabled: !win.panelsOpen && !win.sessionFullscreen; context: Qt.WindowShortcut; onActivated: win.cycleTab(-1) }
    Shortcut { sequences: win.keys.close.all; enabled: win.inSession && !win.panelsOpen && !win.sessionFullscreen; context: Qt.WindowShortcut; onActivated: win.requestClose(win.currentSid) }
    Shortcut { sequences: win.keys.closeNow.all; enabled: win.inSession && !win.panelsOpen && !win.sessionFullscreen; context: Qt.WindowShortcut; onActivated: win.closeNow(win.currentSid) }
    // Arranging: the keyboard to a tile, move the tab or swap the tile, resize the tile.
    readonly property string arrangeMods: keys.moveMods.main
    readonly property string resizeMods: keys.resizeMods.main
    readonly property string focusMods: keys.focusMods.main
    readonly property bool canArrange: inSession && !panelsOpen && !fsLayout && sessions.count > 1
    Shortcut { sequence: win.focusMods + "+Left"; enabled: win.canArrange && win.tiled; context: Qt.WindowShortcut; onActivated: win.focusTile("left") }
    Shortcut { sequence: win.focusMods + "+Right"; enabled: win.canArrange && win.tiled; context: Qt.WindowShortcut; onActivated: win.focusTile("right") }
    Shortcut { sequence: win.focusMods + "+Up"; enabled: win.canArrange && win.tiled; context: Qt.WindowShortcut; onActivated: win.focusTile("up") }
    Shortcut { sequence: win.focusMods + "+Down"; enabled: win.canArrange && win.tiled; context: Qt.WindowShortcut; onActivated: win.focusTile("down") }
    Shortcut { sequence: win.arrangeMods + "+Left"; enabled: win.canArrange; context: Qt.WindowShortcut; onActivated: win.arrange("left") }
    Shortcut { sequence: win.arrangeMods + "+Right"; enabled: win.canArrange; context: Qt.WindowShortcut; onActivated: win.arrange("right") }
    Shortcut { sequence: win.arrangeMods + "+Up"; enabled: win.canArrange && win.tiled; context: Qt.WindowShortcut; onActivated: win.arrange("up") }
    Shortcut { sequence: win.arrangeMods + "+Down"; enabled: win.canArrange && win.tiled; context: Qt.WindowShortcut; onActivated: win.arrange("down") }
    Shortcut { sequence: win.resizeMods + "+Left"; enabled: win.canArrange && win.tiled; context: Qt.WindowShortcut; onActivated: win.resizeTile("left") }
    Shortcut { sequence: win.resizeMods + "+Right"; enabled: win.canArrange && win.tiled; context: Qt.WindowShortcut; onActivated: win.resizeTile("right") }
    Shortcut { sequence: win.resizeMods + "+Up"; enabled: win.canArrange && win.tiled; context: Qt.WindowShortcut; onActivated: win.resizeTile("up") }
    Shortcut { sequence: win.resizeMods + "+Down"; enabled: win.canArrange && win.tiled; context: Qt.WindowShortcut; onActivated: win.resizeTile("down") }
    // Omarchy's Super+C, Super+V and Super+X arrive as Ctrl+C, Ctrl+V and
    // Ctrl+X (it sends Ctrl+Shift only to windows it tags as terminals). In a
    // session, Ctrl+C and Ctrl+X copy when text is selected and otherwise
    // reach the remote program; Ctrl+V pastes unless turned off in settings.
    // Fixed keys: Omarchy decides them.
    readonly property var currentTerminal: { sessions.count; return inSession ? terminalFor(currentSid) : null }
    Shortcut { sequence: "Ctrl+C"; enabled: win.inSession && !win.panelsOpen && win.currentTerminal !== null && !win.currentTerminal.isDesktop
        context: Qt.WindowShortcut; onActivated: win.currentTerminal.copyOrSend("\x03") }
    Shortcut { sequence: "Ctrl+X"; enabled: win.inSession && !win.panelsOpen && win.currentTerminal !== null && !win.currentTerminal.isDesktop
        context: Qt.WindowShortcut; onActivated: win.currentTerminal.copyOrSend("\x18") }
    Shortcut { sequence: "Ctrl+V"; enabled: win.inSession && !win.panelsOpen && win.currentTerminal !== null && !win.currentTerminal.isDesktop && backend.settings.ctrlVPastes !== false
        context: Qt.WindowShortcut; onActivated: win.currentTerminal.paste() }
    Shortcut { sequences: win.keys.copy.all; enabled: win.inSession && !win.panelsOpen && !(win.currentTerminal && win.currentTerminal.isDesktop); context: Qt.WindowShortcut; onActivated: { const t = win.terminalFor(win.currentSid); if (t) t.copy() } }
    Shortcut { sequences: win.keys.paste.all; enabled: win.inSession && !win.panelsOpen && !(win.currentTerminal && win.currentTerminal.isDesktop); context: Qt.WindowShortcut; onActivated: { const t = win.terminalFor(win.currentSid); if (t) t.paste() } }

    // Fixed navigation (keyboard standard, rules 1 to 4).
    // Home with nothing picked: an arrow (or J K H L) goes to the first tile.
    Shortcut { sequences: ["Down", "Up", "Left", "Right", "J", "K", "H", "L"]; enabled: win.letterKeys && win.idle && win.view === "start"; context: Qt.WindowShortcut
        onActivated: startPage.enterHosts() }
    // Home with nothing picked: the first Tab goes to the search box (K1).
    Shortcut { sequence: "Tab"; enabled: win.letterKeys && win.idle && win.view === "start"; context: Qt.WindowShortcut; onActivated: startPage.focusSearch() }
    // A host's page with nothing picked: Space or Enter connects; Up and Down go to the sidebar list.
    Shortcut { sequences: ["Space", "Return", "Enter"]; enabled: win.letterKeys && win.idle && win.view === "details"; context: Qt.WindowShortcut; onActivated: win.openHost(win.selectedHost, {}) }
    Shortcut { sequences: ["Down", "J"]; enabled: win.letterKeys && win.idle && win.view === "details"; context: Qt.WindowShortcut; onActivated: { sidebar.focusList(); sidebar.moveCursor(1) } }
    Shortcut { sequences: ["Up", "K"]; enabled: win.letterKeys && win.idle && win.view === "details"; context: Qt.WindowShortcut; onActivated: { sidebar.focusList(); sidebar.moveCursor(-1) } }
    // Esc backs out one level: the shortcut list, the tiles, then Home.
    // Fields and the sidebar list handle their own Esc.
    Shortcut { sequence: "Escape"; enabled: !win.inSession && !win.panelsOpen && !win.fsControlsUp && !win.typing && !sidebar.listFocused; context: Qt.WindowShortcut
        onActivated: win.helpVisible ? win.helpVisible = false : startPage.hostsFocused ? startPage.focusIdle() : win.goHome() }

    // ---- Layout ----

    Item {
        anchors.fill: parent
        LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
        LayoutMirroring.childrenInherit: true

        RowLayout {
            anchors.fill: parent
            spacing: 0

            // Holds the sidebar's place: the rail, or the full width when pinned.
            Item {
                Layout.fillHeight: true
                Layout.preferredWidth: win.fsLayout ? 0 : sidebar.pinned ? sidebar.fullWidth : sidebar.railWidth
                Behavior on Layout.preferredWidth { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
            }
            Rectangle { Layout.fillHeight: true; width: 1; color: theme.selection; visible: !win.fsLayout }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                // Tabs, when there are sessions (outside fullscreen).
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 46
                    // Always there, so Home is always one click away (Tony, 2026-12-02).
                    visible: !win.fsLayout
                    color: theme.sidebar
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 6
                        anchors.rightMargin: 6
                        TabStrip {
                            Layout.fillWidth: true
                            model: sessions
                            pages: pages
                            currentPage: win.currentPage
                            currentSid: win.currentSid
                            homeActive: win.view !== "session" && win.currentPage === ""
                            onPageActivated: (kind, key) => win.showPage(kind, key)
                            onPageCloseRequested: index => win.closePage(index)
                            onPageMenuRequested: (kind, key, item, x, y) => kind === "host"
                                                 ? hostMenu.openFor(backend.host(key), item, x, y)
                                                 : folderMenu.openFor(backend.folders.find(f => f.path === key) || { path: key }, item, x, y)
                            onActivated: sid => win.showSession(sid)
                            onCloseRequested: sid => win.requestClose(sid)
                            onHomeRequested: win.goHome()
                            onMenuRequested: (sid, item, x, y) => sessionMenu.openFor(sid, item, x, y)
                            onMoveRequested: (sid, to) => win.moveTab(sid, to)
                        }
                        IconButton {
                            visible: win.tabbedCount > 0
                            iconName: win.tiled ? "tabs" : "tiles"
                            tip: win.tiled ? qsTr("Show as tabs") : qsTr("Show side by side")
                            onClicked: backend.setSetting("layout", win.tiled ? "tabs" : "tiles")
                        }
                        IconButton {
                            visible: win.view === "session" && win.currentSession !== null && !win.currentSession.popped
                            iconName: "popout"
                            tip: qsTr("Pop out")
                            onClicked: win.popOut(win.currentSid)
                        }
                        IconButton {
                            visible: win.view === "session" && win.currentSession !== null && !win.currentSession.popped
                            iconName: "fullscreen"
                            tip: qsTr("Fullscreen (%1)").arg(win.keyText("fullscreen"))
                            onClicked: win.enterSessionFs()
                        }
                    }
                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: theme.selection }
                }


                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    // A click anywhere in the main frame takes the keyboard back
                    // from the sidebar, so an unpinned sidebar slides away.
                    TapHandler {
                        acceptedButtons: Qt.AllButtons
                        onPressedChanged: if (pressed && sidebar.keyboardIn) win.focusMain()
                    }

                    StartPage {
                        id: startPage
                        anchors.fill: parent
                        visible: win.view === "start"
                        onInfoRequested: id => win.pickHost(id)
                        openHostIds: win.openHostIds
                        folder: win.homeFolder
                        onMenuRequested: (host, item, x, y) => hostMenu.openFor(host, item, x, y)
                    }

                    HostDetails {
                        id: details
                        anchors.fill: parent
                        visible: win.view === "details"
                        host: win.selectedHost
                        onConnectRequested: win.openHost(win.selectedHost, {})
                        onFullscreenRequested: win.openHost(win.selectedHost, { fullscreen: true })
                        onWindowRequested: win.popOutHost(win.selectedHost)
                        onEditRequested: win.editHost()
                        onDeleteRequested: win.confirmDelete(win.selectedId)
                        onPasswordRequested: win.askPassword(win.selectedId)
                        onMenuRequested: (item, x, y) => hostMenu.openFor(win.selectedHost, item, x, y)
                        onAddRequested: win.newHost()
                    }

                    // Every session stays alive. As tabs only the current one shows;
                    // as tiles they share the frame in a grid, the current one outlined.
                    Item {
                        id: sessionArea
                        anchors.fill: parent
                    }
                    Repeater {
                        id: terminals
                        model: sessions
                        delegate: Item {
                            id: tile
                            readonly property string sid: model.sid
                            readonly property var terminal: term.item
                            readonly property bool isCurrent: model.sid === win.currentSid
                            readonly property bool popped: model.popped === true
                            // For win.sessionHasKeys: a live session view has the keyboard.
                            readonly property bool sessionTile: true
                            readonly property bool ended: model.ended === true
                            // Moves the session view into its window (or back). Only
                            // the view moves; the connection is never touched.
                            onPoppedChanged: {
                                if (popped) { term.parent = popWin.holder; showPopout() }
                                else { popWin.hide(); term.parent = tile; Qt.callLater(() => { if (term.item) term.item.focusTerminal() }) }
                            }
                            function showPopout() {
                                popWin.show()
                                popWin.raise()
                                popWin.requestActivate()
                                Qt.callLater(() => { if (term.item) term.item.focusTerminal() })
                            }
                            function popoutFullscreen() { popWin.showFullScreen(); popWin.requestActivate() }
                            PopoutWindow {
                                id: popWin
                                sid: model.sid
                                title: model.title + " · Ji"
                                session: term.item
                                onPopInRequested: win.popIn(model.sid)
                                // The close prompt lives in the main window: pop in first.
                                onCloseRequested: sid => { win.popIn(sid); win.requestClose(sid) }
                            }
                            // Fullscreen shows only the current session, without a tile title.
                            readonly property bool tiling: win.tiled && !win.fsLayout
                            readonly property var rect: win.tileRects[model.sid] || ({ x: 0, y: 0, w: 1, h: 1 })
                            x: tile.tiling ? Math.round(rect.x * sessionArea.width) : 0
                            y: tile.tiling ? Math.round(rect.y * sessionArea.height) : 0
                            width: tile.tiling ? Math.round((rect.x + rect.w) * sessionArea.width) - x : sessionArea.width
                            height: tile.tiling ? Math.round((rect.y + rect.h) * sessionArea.height) - y : sessionArea.height
                            visible: win.view === "session" && (tile.tiling || isCurrent)

                            // Tiles get a slim title with their own ×.
                            Rectangle {
                                id: tileHeader
                                visible: tile.tiling
                                width: parent.width
                                height: visible ? 28 : 0
                                color: tile.isCurrent ? win.tint(theme.accent, 0.25) : theme.sidebar
                                Label {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 10
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: model.title
                                    color: theme.strongForeground
                                    font.pixelSize: 12
                                }
                                IconButton {
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    implicitWidth: 26; implicitHeight: 26; padding: 4
                                    iconName: "close"
                                    tip: qsTr("Close… (%1)").arg(win.keyText("close"))
                                    onClicked: win.requestClose(model.sid)
                                }
                                // Click: make it current. Right-click: its menu. Drag the title onto
                                // another tile: its middle swaps the two, an edge moves this one there.
                                MouseArea {
                                    anchors.fill: parent; z: -1
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    cursorShape: win.dragSid === model.sid ? Qt.ClosedHandCursor : Qt.ArrowCursor
                                    property point start
                                    onPressed: event => start = Qt.point(event.x, event.y)
                                    onPositionChanged: event => {
                                        if (!(pressedButtons & Qt.LeftButton)) return
                                        const p = mapToItem(sessionArea, event.x, event.y)
                                        if (win.dragSid === "" && Math.abs(event.x - start.x) + Math.abs(event.y - start.y) > 10)
                                            win.dragSid = model.sid
                                        if (win.dragSid === model.sid) win.dragPoint = p
                                    }
                                    onReleased: event => {
                                        if (win.dragSid !== model.sid) return
                                        const drop = win.dropAt(win.dragPoint)
                                        win.dragSid = ""
                                        if (!drop || drop.sid === model.sid) return
                                        if (drop.side === "center") win.swapTiles(model.sid, drop.sid)
                                        else win.moveTile(model.sid, drop.sid, drop.side)
                                    }
                                    onClicked: event => {
                                        if (event.button === Qt.RightButton) sessionMenu.openFor(model.sid, tileHeader, event.x, event.y)
                                        else win.showSession(model.sid)
                                    }
                                }
                            }
                            Rectangle {
                                anchors.fill: parent
                                z: 5
                                visible: tile.tiling
                                color: "transparent"
                                border.width: tile.isCurrent ? 2 : 1
                                border.color: tile.isCurrent ? theme.accent : theme.selection
                            }
                            // A click anywhere in a tile makes it the current one, with the
                            // keyboard. The press is only noted here and goes on to the
                            // session (the terminal takes presses before any handler
                            // under it, so this sits on top).
                            MouseArea {
                                anchors.fill: parent
                                anchors.topMargin: tileHeader.height
                                z: 4
                                enabled: tile.tiling && !tile.popped && !tile.isCurrent
                                acceptedButtons: Qt.AllButtons
                                onPressed: mouse => { win.showSession(model.sid); mouse.accepted = false }
                            }
                            // Popped out: the tab or tile keeps its place and says where it went.
                            Column {
                                anchors.centerIn: parent
                                visible: tile.popped
                                spacing: 12
                                Label {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: qsTr("%1 is popped out.").arg(model.title)
                                    color: theme.foreground
                                }
                                JiButton {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: qsTr("Pop in")
                                    icon.source: "qrc:/icons/popin.svg"
                                    icon.color: theme.foreground
                                    onClicked: win.popIn(model.sid)
                                }
                            }
                            // Never a negative size: the terminal can't take one.
                            // SSH draws a terminal, RDP and VNC the remote desktop; all offer the same calls.
                            Loader {
                                id: term
                                y: tile.popped ? 0 : tileHeader.height
                                width: Math.max(1, parent ? parent.width : 1)
                                height: Math.max(1, (parent ? parent.height : 1) - (tile.popped ? 0 : tileHeader.height))
                                readonly property var hostData: JSON.parse(model.hostJson)
                                sourceComponent: hostData.protocol === "rdp" ? rdpSession : hostData.protocol === "vnc" ? vncSession : sshSession
                                Component {
                                    id: sshSession
                                    SshTerminal {
                                        host: term.hostData
                                        onActiveFocusChanged: if (activeFocus && win.tiled) win.currentSid = model.sid
                                        onFinishedWith: code => win.sessionFinished(model.sid, code)
                                        onConnectedUp: backend.historyConnected(model.historyId)
                                        onTitleChanged2: t => {}
                                    }
                                }
                                Component {
                                    id: rdpSession
                                    RdpSession {
                                        host: term.hostData
                                        oncePassword: win.oncePasswords[model.sid] || ""
                                        onActiveFocusChanged: if (activeFocus && win.tiled) win.currentSid = model.sid
                                        onFinishedWith: code => win.sessionFinished(model.sid, code)
                                        onConnectedUp: backend.historyConnected(model.historyId)
                                    }
                                }
                                Component {
                                    id: vncSession
                                    VncSession {
                                        host: term.hostData
                                        oncePassword: win.oncePasswords[model.sid] || ""
                                        onActiveFocusChanged: if (activeFocus && win.tiled) win.currentSid = model.sid
                                        onFinishedWith: code => win.sessionFinished(model.sid, code)
                                        onConnectedUp: backend.historyConnected(model.historyId)
                                    }
                                }
                            }
                        }
                    }

                    // The lines between tiles: drag to resize. Where two lines
                    // meet, the corner moves both.
                    Item {
                        id: splitHandles
                        anchors.fill: sessionArea
                        z: 6
                        visible: win.tiled && !win.fsLayout && win.view === "session" && sessions.count > 1
                        function ratioFor(d, p) {
                            const f = d.dir === "h" ? p.x / Math.max(1, width) : p.y / Math.max(1, height)
                            const start = d.dir === "h" ? d.area.x : d.area.y
                            const size = d.dir === "h" ? d.area.w : d.area.h
                            return Math.max(0.1, Math.min(0.9, (f - start) / size))
                        }
                        Repeater {
                            model: win.dividerIds
                            delegate: MouseArea {
                                required property var modelData
                                readonly property var d: win.liveDivider(modelData) || ({ dir: "h", pos: -1, from: 0, to: 0, area: { x: 0, y: 0, w: 1, h: 1 } })
                                readonly property bool upright: d.dir === "h"
                                x: upright ? d.pos * splitHandles.width - 4 : d.from * splitHandles.width
                                y: upright ? d.from * splitHandles.height : d.pos * splitHandles.height - 4
                                width: upright ? 8 : (d.to - d.from) * splitHandles.width
                                height: upright ? (d.to - d.from) * splitHandles.height : 8
                                hoverEnabled: true
                                cursorShape: upright ? Qt.SplitHCursor : Qt.SplitVCursor
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: parent.upright ? 2 : parent.width
                                    height: parent.upright ? parent.height : 2
                                    color: theme.accent
                                    visible: parent.containsMouse || parent.pressed
                                }
                                onPositionChanged: event => {
                                    if (!pressed) return
                                    win.setSplitRatio(modelData, splitHandles.ratioFor(d, mapToItem(splitHandles, event.x, event.y)))
                                }
                            }
                        }
                        Repeater {
                            model: win.cornerModel
                            delegate: MouseArea {
                                required property var modelData
                                readonly property var none: ({ dir: "h", pos: -1, from: 0, to: 0, area: { x: 0, y: 0, w: 1, h: 1 } })
                                readonly property var v: win.liveDivider(modelData.v) || none
                                readonly property var h: win.liveDivider(modelData.h) || none
                                x: v.pos * splitHandles.width - 8
                                y: h.pos * splitHandles.height - 8
                                width: 16; height: 16
                                hoverEnabled: true
                                cursorShape: Qt.SizeAllCursor
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: 8; height: 8; radius: 4
                                    color: theme.accent
                                    visible: parent.containsMouse || parent.pressed
                                }
                                onPositionChanged: event => {
                                    if (!pressed) return
                                    const p = mapToItem(splitHandles, event.x, event.y)
                                    win.setSplitRatio(modelData.v, splitHandles.ratioFor(v, p))
                                    win.setSplitRatio(modelData.h, splitHandles.ratioFor(h, p))
                                }
                            }
                        }
                    }

                    // While a tile is dragged by its title: where it would land.
                    Rectangle {
                        z: 7
                        readonly property var drop: win.dragSid ? win.dropAt(win.dragPoint) : null
                        readonly property var r: drop && drop.sid !== win.dragSid ? win.dropRect(drop) : null
                        visible: r !== null
                        x: r ? r.x * sessionArea.width : 0
                        y: r ? r.y * sessionArea.height : 0
                        width: r ? r.w * sessionArea.width : 0
                        height: r ? r.h * sessionArea.height : 0
                        color: win.tint(theme.accent, 0.18)
                        border.width: 2
                        border.color: theme.accent
                    }
                }

                // The status bar: every screen but a fullscreen session (Tony, 0.9).
                StatusBar {
                    Layout.fillWidth: true
                    visible: !win.fsLayout
                    openCount: win.openHostIds.length
                    shortcutKey: win.keys.help ? win.keys.help.main : "Ctrl+/"
                    onShortcutsRequested: win.helpVisible = true
                    message: win.statusText
                }

                // Anything that went wrong, or a client that is missing, is said here.
                Rectangle {
                    Layout.fillWidth: true
                    visible: backend.message !== "" || backend.storeError !== ""
                    implicitHeight: bar.implicitHeight + 16
                    color: theme.surface
                    RowLayout {
                        id: bar
                        anchors.fill: parent
                        anchors.margins: 8
                        anchors.leftMargin: 16
                        spacing: 12
                        Label {
                            Layout.fillWidth: true
                            text: backend.storeError !== "" ? backend.storeError : backend.message
                            color: backend.storeError !== "" || backend.messageIsError ? theme.color("red") : theme.foreground
                            wrapMode: Text.Wrap
                        }
                        JiField {
                            visible: backend.installCommand !== ""
                            text: backend.installCommand
                            readOnly: true
                            selectByMouse: true
                            font.family: "monospace"
                            implicitWidth: 260
                        }
                        IconButton {
                            visible: backend.storeError === ""
                            iconName: "close"
                            tip: qsTr("Dismiss")
                            onClicked: backend.clearMessage()
                        }
                    }
                }
            }
        }

        // In fullscreen the session takes the whole screen; this bar floats
        // over its top edge when the pointer reaches it (or on Super+B),
        // without changing the session's size.
        // The start page in fullscreen says how to bring the controls up.
        FullscreenHint {
            x: 6
            y: 6
            z: 4
            visible: win.fsLayout && win.view === "start" && !win.fsOverlay
        }

        // A click on the session while the floating controls show puts them
        // away (the click itself doesn't reach the remote machine).
        MouseArea {
            anchors.fill: parent
            z: 5
            visible: win.fsOverlay
            onPressed: win.hideFsControls()
        }

        FullscreenBar {
            id: fsBar
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            z: 50
            visible: win.fsLayout
            homeActive: win.view !== "session"
            forceShown: win.fsOverlay
            model: sessions
            currentSid: win.currentSid
            session: win.currentTerminal
            onActivated: sid => win.showSession(sid)
            onCloseRequested: sid => win.requestClose(sid)
            onExitRequested: win.exitSessionFs()
            onHomeRequested: win.goHome()
            onPopOutRequested: win.popOut(win.currentSid)
            onMenuRequested: (sid, item, x, y) => sessionMenu.openFor(sid, item, x, y)
            onMoveRequested: (sid, to) => win.moveTab(sid, to)
        }

        Sidebar {
            id: sidebar
            // Floating in a fullscreen session: a rail under the top bar, shown with it.
            floating: win.fsLayout
            visible: !win.fsLayout || win.fsOverlay
            y: win.fsLayout ? 46 : 0
            height: parent.height - y
            z: 10
            selectedId: win.selectedId
            openHostIds: win.openHostIds
            onPicked: id => win.pickHost(id)
            onOpened: id => win.openHost(backend.host(id), {})
            // Over a fullscreen session the floating sidebar shows only while hovered,
            // and the menu takes the hover: keep it up as if peeked, so only Esc or a
            // click away hides it (Tony, 2026-12-02).
            onMenuRequested: (host, item, x, y) => { sidebar.holdOpen = sidebar.expanded; if (win.fsLayout) win.fsPeeked = true; hostMenu.openFor(host, item, x, y) }
            onFolderMenuRequested: (folder, item, x, y) => { sidebar.holdOpen = true; if (win.fsLayout) win.fsPeeked = true; folderMenu.openFor(folder, item, x, y) }
            onNewFolderRequested: win.newFolder("", "")
            onFocusMainRequested: win.focusMain()
            onDeleteRequested: id => win.confirmDelete(id)
            onEditRequested: id => win.editHost(id)
            onFolderEditRequested: path => win.editFolder(path)
            onFolderOpened: path => win.openFolder(path)
            onFolderRemoveRequested: path => win.confirmRemoveFolder(path)
            onAddRequested: win.newHost()
            onSettingsRequested: win.openSettings("")
            onHelpRequested: win.openSettings("help")
            onManualRequested: win.openManual("")
            onAboutRequested: win.openSettings("about")
            onHomeRequested: win.goHome()
            onCollapseRequested: win.focusMain()
        }

        HelpOverlay {
            anchors.fill: parent
            z: 20
            visible: win.helpVisible
            onClosed: win.helpVisible = false
        }
    }

    SessionMenu { id: sessionMenu }
    ConfirmDialog { id: confirmDialog }
    // A click anywhere outside an open, unpinned sidebar closes it, on every
    // page (Home, a folder, a host, a session). It only watches the press and
    // lets it through to whatever was clicked.
    MouseArea {
        anchors.fill: parent
        z: 100000
        acceptedButtons: Qt.AllButtons
        onPressed: event => {
            event.accepted = false
            if (sidebar.pinned || sidebar.holdOpen || !sidebar.expanded) return
            const p = mapToItem(sidebar, event.x, event.y)
            if (sidebar.contains(p)) return
            if (sidebar.searchOpen) sidebar.closeSearch()
            sidebar.slid = false
            win.focusMain()
        }
    }

    HostMenu {
        id: hostMenu
        onClosed: sidebar.holdOpen = false
    }
    FolderMenu {
        id: folderMenu
        onClosed: sidebar.holdOpen = false
    }

    Panel {
        id: folderPanel
        width: Math.min(980, parent.width - 64)   // as Settings
        // As tall as the whole page, never past the window; the page scrolls (Tony, 2026-12-04).
        height: Math.min(parent.height - 64, folderEditor.implicitHeight)
        dirty: folderEditor.dirty
        onDiscardAsked: folderEditor.cancel()
        onOpened: folderEditor.active = true
        onClosed: folderEditor.active = false
        FolderEditor {
            id: folderEditor
            property string moveHostId: ""
            property bool forEditor: false
            anchors.fill: parent
            // A folder made from a host's "Move to folder" takes that host.
            onSaved: path => {
                // An open dashboard follows its folder when it is renamed or moved.
                if (oldPath && (win.homeFolder === oldPath || win.homeFolder.indexOf(oldPath + "/") === 0))
                    win.homeFolder = path + win.homeFolder.slice(oldPath.length)
                if (oldPath && oldPath !== path)
                    for (let i = 0; i < pages.count; ++i) {
                        const k = pages.get(i).key
                        if (pages.get(i).kind === "folder" && (k === oldPath || k.indexOf(oldPath + "/") === 0))
                            pages.setProperty(i, "key", path + k.slice(oldPath.length))
                    }
                if (moveHostId) backend.moveHost(moveHostId, path)
                if (forEditor) editor.setFolder(path)
                forEditor = false
            }
            onDone: folderPanel.close()
        }
    }

    Panel {
        id: editorPanel
        width: Math.min(980, parent.width - 64)   // as Settings
        // As tall as the whole page, never past the window; the page scrolls (Tony, 2026-12-04).
        height: Math.min(parent.height - 64, editor.implicitHeight)
        dirty: editor.dirty
        onDiscardAsked: editor.cancel()
        onOpened: editor.active = true
        onClosed: editor.active = false
        HostEditor {
            id: editor
            anchors.fill: parent
            onSaved: id => { editorPanel.close(); win.pickHost(id) }
            onCanceled: editorPanel.close()
        }
    }

    Panel {
        id: settingsPanel
        width: Math.min(980, parent.width - 64)
        // One scrolling page (Tony, 2026-12-04): as tall as the window allows.
        height: parent.height - 64
        onOpened: settingsPage.focusIdle()
        SettingsPage {
            id: settingsPage
            anchors.fill: parent
            onDone: settingsPanel.close()
            onHelpRequested: { settingsPanel.close(); win.helpVisible = true }
            onManualRequested: key => win.openManual(key)
        }
    }

    Panel {
        id: manualPanel
        width: Math.min(1040, parent.width - 64)
        height: parent.height - 64
        ManualPage {
            id: manualPage
            anchors.fill: parent
            onDone: manualPanel.close()
            onShortcutsRequested: { manualPanel.close(); win.helpVisible = true }
        }
    }

    CloseDialog {
        id: closeDialog
        onChosen: (sid, how) => win.finishClose(sid, how)
    }

    // Notes like "Opening…" clear themselves; problems stay until dismissed.
    Timer {
        id: messageTimer
        interval: 4000
        onTriggered: if (!backend.messageIsError) backend.clearMessage()
    }
    Connections {
        target: backend
        function onMessageChanged() { if (backend.message !== "" && !backend.messageIsError) messageTimer.restart() }
        function onPasswordNeeded(id) {
            win.selectedId = id
            win.view = "details"
            win.connectAfterPassword = true
            passwordDialog.open()
        }
    }

    Dialog {
        id: passwordDialog
        anchors.centerIn: parent
        modal: true
        width: 380
        title: qsTr("Password for %1").arg(win.selectedHost.name || "")
        standardButtons: Dialog.Cancel | Dialog.Save
        onOpened: { passwordField.text = ""; passwordField.forceActiveFocus() }
        onAccepted: {
            const saved = backend.storePassword(win.selectedId, passwordField.text)
            passwordField.text = ""
            if (saved && win.connectAfterPassword) backend.connectHost(win.selectedId)
            win.connectAfterPassword = false
        }
        onRejected: { passwordField.text = ""; win.connectAfterPassword = false }
        ColumnLayout {
            anchors.fill: parent
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: theme.muted
                text: qsTr("Kept in the desktop keyring, never in Ji's own files.")
            }
            JiField {
                id: passwordField
                Layout.fillWidth: true
                echoMode: TextInput.Password
                placeholderText: qsTr("Password")
                onAccepted: passwordDialog.accept()
            }
        }
    }

    Dialog {
        id: quickDialog
        property var target: ({})
        anchors.centerIn: parent
        modal: true
        width: Math.min(parent.width - 64, 520)
        title: qsTr("Quick connect to %1").arg((target.address || "") + (target.port ? ":" + target.port : ""))
        standardButtons: Dialog.Cancel | Dialog.Ok
        Component.onCompleted: standardButton(Dialog.Ok).text = qsTr("Connect")
        onOpened: {
            quickUser.text = target.user || ""
            quickPassword.text = ""
            if (quickUser.text) quickPassword.forceActiveFocus(); else quickUser.forceActiveFocus()
        }
        onAccepted: {
            const h = Object.assign({}, target, { user: quickUser.text.trim() })
            const password = quickPassword.text
            quickPassword.text = ""
            win.openHost(h, { password: password, tab: true })   // in Ji: an outside app would need a saved password
        }
        onRejected: quickPassword.text = ""
        ColumnLayout {
            anchors.fill: parent
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: theme.muted
                text: quickDialog.target.protocol === "vnc"
                      ? qsTr("Used for this connection only, never saved. Leave the password empty if the server asks for none.")
                      : qsTr("Used for this connection only, never saved.")
            }
            JiField {
                id: quickUser
                Layout.fillWidth: true
                placeholderText: quickDialog.target.protocol === "vnc" ? qsTr("User (most VNC servers need none)") : qsTr("User")
                onAccepted: quickPassword.forceActiveFocus()
            }
            JiField {
                id: quickPassword
                Layout.fillWidth: true
                echoMode: TextInput.Password
                placeholderText: qsTr("Password")
                onAccepted: quickDialog.accept()
            }
        }
    }

    Component.onCompleted: {
        if (startView === "start") Qt.callLater(startPage.focusIdle)
        if (startView === "details" && backend.hosts.length) pickHost(backend.hosts[0].id)
        else if (startView === "edit" && backend.hosts.length) { pickHost(backend.hosts[0].id); editHost() }
        else if (startView === "new") newHost()
        else if (startView === "editfolder" && backend.folders.length) editFolder(backend.folders[0].path)
        else if (startView === "settings") settingsPanel.open()
        else if (startView.indexOf("settings:") === 0) openSettings(startView.slice(9))
        // Dev: dashboard tabs, a few or enough to collapse into mini tiles.
        else if (startView === "pages" || startView === "manypages") {
            const n = startView === "pages" ? 3 : 40
            backend.folders.slice(0, 2).forEach(f => openPageTab("folder", f.path))
            backend.hosts.slice(0, n).forEach(h => openPageTab("host", h.id))
        }
        else if (startView === "help") helpVisible = true
        else if (startView === "manual") openManual("")
        else if (startView === "session" && backend.hosts.length) openHost(backend.hosts[0], {})
        else if (startView === "fullscreen" && backend.hosts.length) openHost(backend.hosts[0], { fullscreen: true })
        else if (startView === "sidebar") sidebar.focusList()
        else if (startView === "bar") sidebar.focusBar()
        else if (startView === "tiles") backend.hosts.filter(h => h.protocol === "ssh").slice(0, 3).forEach(h => openHost(h, { newTab: true }))
    }
}
