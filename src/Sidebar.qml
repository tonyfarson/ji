import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// The list of machines, and Ji's home. Collapsed it is a rail of badges.
// A click on the rail's blank space or its arrow slides it out over the main
// frame; a click in the main frame or the arrow again slides it away (Tony,
// 2026-11-30: no more opening on hover). Pinning keeps it open and pushes the
// main frame aside; the arrow on a pinned sidebar unpins and collapses it.
Rectangle {
    id: root
    property string selectedId: ""
    property var openHostIds: []
    // In a fullscreen session the sidebar floats over the session as a rail
    // and never pins (Tony, 2026-12-01). Down walks it, Tab hands the keyboard
    // to the fullscreen bar and back (a shortcut in Main.qml).
    property bool floating: false
    readonly property bool menuOpen: mainMenu.visible || addMenu.visible
    property bool slid: false                // floating and slid out by its arrow
    readonly property bool hovered: railHover.hovered
    readonly property bool pinned: !floating && backend.settings.sidebarPinned !== false
    property bool holdOpen: false            // a menu is open from it
    // The keyboard has it: Super+B slides it out and puts focus on the pin.
    // Sliding out gives it the keyboard, so anything that takes the keyboard
    // back (a click in the main frame, a session) slides it away again.
    readonly property bool keyboardIn: menuButton.activeFocus || homeButton.activeFocus || searchButton.activeFocus
                                       || addButton.activeFocus || pinButton.activeFocus || slideButton.activeFocus
                                       || list.activeFocus || searchField.activeFocus
                                       || win.inside(win.activeFocusItem, filterFlow)
    readonly property bool expanded: pinned || holdOpen || searchOpen || (floating ? slid : keyboardIn)
    property bool searchOpen: false
    property string search: ""
    property string typeFilter: ""           // "ssh", "rdp", "vnc", "spice" or "" for all

    readonly property int railWidth: 56
    readonly property int fullWidth: 300

    signal picked(string id)
    signal opened(string id)
    signal menuRequested(var host, Item item, real x, real y)
    signal folderMenuRequested(var folder, Item item, real x, real y)
    signal newFolderRequested()
    signal addRequested()
    signal settingsRequested()
    signal helpRequested()
    signal manualRequested()
    signal aboutRequested()
    signal homeRequested()
    signal collapseRequested()               // hand the keyboard back to the main frame

    width: expanded ? fullWidth : railWidth
    Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
    color: theme.sidebar
    clip: true

    // Unpinned and slid out, it lies over the main frame: give it an edge.
    Rectangle {
        anchors.right: parent.right
        width: 1
        height: parent.height
        color: theme.selection
        visible: !root.pinned && root.expanded
    }

    function slideOut() { if (floating) slid = true; list.forceActiveFocus() }
    onFloatingChanged: slid = false
    // A click outside the slid-out sidebar takes the keyboard away from it:
    // an open search closes with it, unless the sidebar is pinned.
    onKeyboardInChanged: {
        if (!keyboardIn && !pinned && searchOpen && !holdOpen) closeSearch()
        if (!keyboardIn && !holdOpen) slid = false
    }
    function slideIn() {
        slid = false
        if (pinned) togglePinned()
        closeSearch()
        collapseRequested()
    }


    function togglePinned() { backend.setSetting("sidebarPinned", !pinned) }
    function focusBar() { pinButton.forceActiveFocus() }
    function focusMenuButton() { menuButton.forceActiveFocus() }
    HoverHandler { id: railHover }
    // From the collapsed rail the menu opens on its own, without sliding the sidebar out.
    function openMainMenu() { mainMenu.fromOpen = expanded; holdOpen = expanded; mainMenu.open() }
    function openSearch() {
        searchOpen = true
        searchField.forceActiveFocus()
        searchField.selectAll()
    }
    // The spyglass always opens the sidebar's own search, the one button
    // besides the arrow that slides the sidebar out; the start page keeps its
    // own search too, so either can be used (Tony, 2026-11-30).
    function searchClicked() {
        if (searchOpen) closeSearch()
        else openSearch()
    }
    function closeSearch() { searchOpen = false; search = ""; searchField.text = "" }

    readonly property var shown: {
        const q = search.toLowerCase()
        return backend.hosts.filter(h => {
            if (typeFilter && h.protocol !== typeFilter) return false
            if (!q) return true
            return h.name.toLowerCase().indexOf(q) >= 0 || h.address.toLowerCase().indexOf(q) >= 0
                || h.protocol.indexOf(q) >= 0 || h.tags.some(t => t.toLowerCase().indexOf(q) >= 0)
        })
    }

    // Closed folders are remembered per hosts file.
    readonly property var closedFolders: backend.settings.closedFolders || []
    function toggleFolder(path) {
        const closed = closedFolders.slice()
        const i = closed.indexOf(path)
        if (i >= 0) closed.splice(i, 1); else closed.push(path)
        backend.setSetting("closedFolders", closed)
    }

    // The tree as a flat list of rows: each folder, then its subfolders and
    // hosts, skipping what sits in a closed folder. While searching, or with a
    // tag picked, the matches show flat with their folder under the name.
    readonly property bool flat: search !== "" || typeFilter !== ""
    readonly property var rows: {
        if (!expanded) {
            // The rail shows favorites, so it never fills up, then under a
            // line the hosts with an open session, for switching (Tony, 2026-12-01).
            // A favorite shows once, in the favorites, with its session dot (Tony, 2026-12-03).
            const favHosts = shown.filter(h => h.favorite)
            const favIds = favHosts.map(h => h.id)
            const favs = favHosts.sort((a, b) => a.name.localeCompare(b.name))
                              .map(h => ({ kind: "host", host: h, depth: 0, showFolder: false }))
            const open = backend.hosts.filter(h => openHostIds.indexOf(h.id) >= 0 && favIds.indexOf(h.id) < 0)
                              .sort((a, b) => a.name.localeCompare(b.name))
                              .map(h => ({ kind: "host", host: h, depth: 0, showFolder: false, session: true }))
            if (!open.length) return favs
            return favs.concat(favs.length ? [{ kind: "divider" }] : [], open)
        }
        if (flat) {
            const hosts = shown.slice().sort((a, b) => (a.folder + "/").localeCompare(b.folder + "/") || a.name.localeCompare(b.name))
            return hosts.map(h => ({ kind: "host", host: h, depth: 0, showFolder: flat }))
        }
        const folders = backend.folders
        const out = []
        const isHidden = path => closedFolders.some(c => path === c || path.startsWith(c + "/"))
        const countIn = path => backend.hosts.filter(h => h.folder === path || h.folder.startsWith(path + "/")).length
        function walk(parent, depth) {
            for (const f of folders) {
                const parentOf = f.path.indexOf("/") >= 0 ? f.path.slice(0, f.path.lastIndexOf("/")) : ""
                if (parentOf !== parent) continue
                out.push({ kind: "folder", folder: f, open: closedFolders.indexOf(f.path) < 0, count: countIn(f.path) })
                if (closedFolders.indexOf(f.path) < 0) walk(f.path, depth + 1)
            }
            for (const h of backend.hosts)
                if (h.folder === parent && !isHidden(h.folder)) out.push({ kind: "host", host: h, depth: depth, showFolder: false })
        }
        walk("", 0)
        return out
    }

    // ---- Drag and drop ----
    // What is being dragged ({kind, id or path, name}), where the pointer is,
    // and the folder it would land in ("" is the top level).
    property var drag: null
    property point dragPoint
    property string dropPath: ""
    function rowAt(sceneX, sceneY) {
        const p = list.mapFromItem(null, sceneX, sceneY)
        if (p.x < 0 || p.x > list.width || p.y < 0 || p.y > list.height) return undefined
        const item = list.itemAt(p.x + list.contentX, p.y + list.contentY)
        return item ? item.modelData : null
    }
    function targetFor(row) {
        if (!row || row.kind === "divider") return ""
        return row.kind === "folder" ? row.folder.path : (row.host.folder || "")
    }
    function dragMove(what, sceneX, sceneY) {
        drag = what
        dragPoint = mapFromItem(null, sceneX, sceneY)
        const row = rowAt(sceneX, sceneY)
        dropPath = row === undefined ? "\u0000" : targetFor(row)
    }
    function dragDrop(sceneX, sceneY) {
        const what = drag
        drag = null
        const row = rowAt(sceneX, sceneY)
        if (!what || row === undefined) return
        const target = targetFor(row)
        if (what.kind === "host") {
            if ((what.folder || "") !== target) backend.moveHost(what.id, target)
        } else {
            // A folder can't go into itself or one of its own subfolders.
            if (target === what.path || target.startsWith(what.path + "/")) return
            const name = what.path.slice(what.path.lastIndexOf("/") + 1)
            const parentNow = what.path.indexOf("/") >= 0 ? what.path.slice(0, what.path.lastIndexOf("/")) : ""
            if (parentNow === target) return
            const folder = backend.folders.find(f => f.path === what.path) || {}
            backend.saveFolder(target ? target + "/" + name : name, folder.color || "", what.path)
        }
    }

    // ---- Keyboard ----
    // A cursor over every row (folders too) while the list has the keyboard.
    property int cursor: 0
    readonly property bool listFocused: list.activeFocus
    signal focusMainRequested()
    signal deleteRequested(string id)
    signal editRequested(string id)
    signal folderEditRequested(string path)
    signal folderRemoveRequested(string path)
    signal folderOpened(string path)          // its dashboard
    function focusList() {
        const i = rows.findIndex(r => r.kind === "host" && r.host.id === selectedId)
        cursor = i >= 0 ? i : Math.min(cursor, Math.max(0, rows.length - 1))
        list.forceActiveFocus()
        list.positionViewAtIndex(cursor, ListView.Contain)
    }
    function moveCursor(step) {
        if (!rows.length) return
        cursor = Math.max(0, Math.min(rows.length - 1, cursor + step))
        if (rows[cursor].kind === "divider")      // the line is skipped
            cursor = Math.max(0, Math.min(rows.length - 1, cursor + (step < 0 ? -1 : 1)))
        list.positionViewAtIndex(cursor, ListView.Contain)
        const r = rows[cursor]
        // Floating over a session, the cursor only moves: picking a host would
        // leave the session (Enter still opens it).
        if (r.kind === "host" && !floating) picked(r.host.id)
    }
    function cursorRow() { return rows[cursor] }
    function firstRow() {
        cursor = 0
        list.positionViewAtBeginning()
        const r = rows[0]
        if (r && r.kind === "host" && !floating) picked(r.host.id)
    }
    function cursorMenu() {
        const r = cursorRow(); if (!r) return
        const item = list.itemAtIndex(cursor)
        if (r.kind === "host") menuRequested(r.host, item, 40, item ? item.height : 0)
        else folderMenuRequested(r.folder, item, 40, item ? item.height : 0)
    }

    function move(step) {
        if (!shown.length) return
        let i = shown.findIndex(h => h.id === selectedId)
        i = Math.max(0, Math.min(shown.length - 1, i < 0 ? 0 : i + step))
        picked(shown[i].id)
        list.positionViewAtIndex(i, ListView.Contain)
    }

    // What is being dragged, following the pointer, and where it would land.
    Rectangle {
        z: 30
        visible: root.drag !== null
        x: root.dragPoint.x + 12
        y: root.dragPoint.y - height / 2
        width: dragLabel.implicitWidth + 20
        height: 28
        radius: Math.min(6, theme.radius)
        color: theme.surface
        border.width: 1
        border.color: theme.accent
        Label {
            id: dragLabel
            anchors.centerIn: parent
            color: theme.strongForeground
            text: !root.drag ? "" : root.dropPath === "\u0000" ? root.drag.name
                  : qsTr("%1 → %2").arg(root.drag.name).arg(root.dropPath || qsTr("top level"))
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // The bar: menu, name, then search, add and pin. Collapsed, the same
        // buttons stack down the rail.
        // Tab and Shift+Tab walk the bar, then the list; Enter presses.
        GridLayout {
            id: bar
            Layout.fillWidth: true
            Layout.topMargin: 8
            Layout.leftMargin: root.expanded ? 8 : 10
            Layout.rightMargin: 8
            columns: root.expanded ? 7 : 1
            rowSpacing: 2
            columnSpacing: 0

            IconButton {
                id: menuButton
                KeyNavigation.tab: root.floating ? null : homeButton
                KeyNavigation.backtab: root.floating ? null : list
                KeyNavigation.down: root.floating ? homeButton : null
                iconName: "menu"
                tip: qsTr("Menu")
                onClicked: root.openMainMenu()
                JiMenu {
                    id: mainMenu
                    property bool fromOpen: false   // opened while the sidebar was out
                    property string after: ""       // "show" or "search", run when the menu has closed
                    y: menuButton.height
                    onClosed: {
                        root.holdOpen = false
                        const what = after
                        after = ""
                        if (what === "show") Qt.callLater(root.slideOut)
                        else if (what === "search") Qt.callLater(root.searchClicked)
                    }
                    MenuItem { text: qsTr("Home"); icon.source: "qrc:/icons/home.svg"; icon.color: theme.foreground; onTriggered: root.homeRequested() }
                    MenuItem { text: qsTr("Search"); icon.source: "qrc:/icons/search.svg"; icon.color: theme.foreground; onTriggered: mainMenu.after = "search" }
                    // Only when collapsed (the arrow hides it again). Run once the
                    // menu has fully closed, so its focus hand-back doesn't undo it.
                    MenuItem { text: qsTr("Show sidebar"); icon.source: "qrc:/icons/chevron.svg"; icon.color: theme.foreground
                               visible: !mainMenu.fromOpen; height: visible ? implicitHeight : 0
                               onTriggered: mainMenu.after = "show" }
                    MenuItem { text: qsTr("Settings"); icon.source: "qrc:/icons/settings.svg"; icon.color: theme.foreground; onTriggered: root.settingsRequested() }
                    MenuItem { text: qsTr("Help"); icon.source: "qrc:/icons/help.svg"; icon.color: theme.foreground; onTriggered: root.helpRequested() }
                    MenuItem { text: qsTr("Manual"); icon.source: "qrc:/icons/help.svg"; icon.color: theme.foreground; onTriggered: root.manualRequested() }
                    MenuItem { text: qsTr("About Ji"); icon.source: "qrc:/icons/info.svg"; icon.color: theme.foreground; onTriggered: root.aboutRequested() }
                    MenuSeparator {}
                    MenuItem { text: qsTr("Quit"); icon.source: "qrc:/icons/power.svg"; icon.color: theme.foreground; onTriggered: Qt.quit() }
                }
            }
            Label {
                visible: root.expanded
                Layout.fillWidth: true
                Layout.leftMargin: 4
                text: "Ji"
                font.pixelSize: 16
                font.weight: Font.DemiBold
                color: theme.strongForeground
                elide: Text.ElideRight
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.homeRequested() }
            }
            IconButton {
                id: homeButton
                KeyNavigation.tab: root.floating ? null : searchButton
                KeyNavigation.backtab: root.floating ? null : menuButton
                KeyNavigation.down: root.floating ? searchButton : null
                KeyNavigation.up: root.floating ? menuButton : null
                iconName: "home"
                tip: qsTr("Home (Ctrl+Shift+H)")
                onClicked: root.homeRequested()
            }
            IconButton {
                id: searchButton
                KeyNavigation.tab: root.floating ? null : addButton
                KeyNavigation.backtab: root.floating ? null : homeButton
                KeyNavigation.down: root.floating ? addButton : null
                KeyNavigation.up: root.floating ? homeButton : null
                iconName: "search"
                tint: root.searchOpen ? theme.accent : theme.foreground
                tip: qsTr("Search (Ctrl+F)")
                onClicked: root.searchClicked()
            }
            IconButton {
                id: addButton
                KeyNavigation.tab: root.floating ? null : pinButton
                KeyNavigation.backtab: root.floating ? null : searchButton
                KeyNavigation.down: root.floating ? slideButton : null
                KeyNavigation.up: root.floating ? searchButton : null
                iconName: "plus"
                tip: qsTr("New host or folder")
                // From the collapsed rail the menu opens on its own, without sliding the sidebar out.
                onClicked: { root.holdOpen = root.expanded; addMenu.open() }
                JiMenu {
                    id: addMenu
                    y: addButton.height
                    onClosed: root.holdOpen = false
                    MenuItem { text: qsTr("New host"); icon.source: "qrc:/icons/plus.svg"; icon.color: theme.foreground; onTriggered: root.addRequested() }
                    MenuItem { text: qsTr("New folder"); icon.source: "qrc:/icons/folder-plus.svg"; icon.color: theme.foreground; onTriggered: root.newFolderRequested() }
                }
            }
            IconButton {
                id: pinButton
                visible: !root.floating
                KeyNavigation.tab: slideButton
                KeyNavigation.backtab: addButton
                iconName: root.pinned ? "pinned" : "pin"
                tint: root.pinned ? theme.accent : theme.foreground
                tip: root.pinned ? qsTr("Unpin") : qsTr("Pin open")
                onClicked: root.togglePinned()
            }
            // Points the way the sidebar will move: out when collapsed, back when open.
            IconButton {
                id: slideButton
                KeyNavigation.backtab: root.floating ? null : pinButton
                Keys.onTabPressed: event => {
                    if (root.floating || (event.modifiers & Qt.ShiftModifier)) { event.accepted = false; return }
                    (searchField.visible ? searchField : filterChips.itemAt(0)).forceActiveFocus()
                }
                KeyNavigation.down: root.floating ? list : null
                KeyNavigation.up: root.floating ? addButton : null
                iconName: root.expanded ? "panel-close" : "panel-open"
                tip: root.expanded ? qsTr("Collapse the sidebar") : qsTr("Slide the sidebar out")
                // Floating, it only widens or narrows the rail; the keyboard
                // stays on it and the controls stay up (Tony, 2026-12-01).
                onClicked: {
                    if (root.floating) {
                        if (root.expanded) { root.slid = false; root.closeSearch() } else root.slid = true
                    } else if (root.expanded) root.slideIn()
                    else root.slideOut()
                }
            }
        }

        JiField {
            id: searchField
            selectOnClick: true
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            // Its own height: the label moves up as you type and needs the room.
            Layout.preferredHeight: visible ? implicitHeight : 0
            visible: root.searchOpen && root.expanded
            placeholderText: qsTr("Search hosts")
            Keys.onTabPressed: event => (event.modifiers & Qt.ShiftModifier ? slideButton : filterChips.itemAt(0)).forceActiveFocus()
            Keys.onBacktabPressed: slideButton.forceActiveFocus()
            Material.containerStyle: Material.Filled
            onTextChanged: root.search = text
            // Esc leaves the box and keeps the text and the matches; Down
            // goes to the first match, wherever the cursor was (K8, K9).
            escapeTo: list
            onEscaped: root.firstRow()
            Keys.onDownPressed: { root.firstRow(); list.forceActiveFocus() }
            Keys.onReturnPressed: if (root.shown.length) { root.opened(root.shown[0].id); root.closeSearch() }
        }

        Flow {
            id: filterFlow
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            Layout.topMargin: 8
            Layout.bottomMargin: 4
            // Filter by connection type, each in its built-in tag's color
            // (Tony, 2026-11-30: tags stay searchable, no longer filter buttons).
            visible: root.expanded
            spacing: 6
            Repeater {
                id: filterChips
                model: ["ssh", "rdp", "vnc", "spice"]
                TagChip {
                    // The sidebar's Tab order, written out (K19): buttons, search, filters, list.
                    function back() { (index === 0 ? (searchField.visible ? searchField : slideButton) : filterChips.itemAt(index - 1)).forceActiveFocus() }
                    Keys.onTabPressed: event => {
                        if (event.modifiers & Qt.ShiftModifier) back()
                        else (index === filterChips.count - 1 ? list : filterChips.itemAt(index + 1)).forceActiveFocus()
                    }
                    Keys.onBacktabPressed: back()
                    name: modelData.toUpperCase()
                    slot: { backend.tags; return backend.tagColor(modelData) }
                    selected: root.typeFilter === modelData
                    focusable: true
                    onClicked: root.typeFilter = root.typeFilter === modelData ? "" : modelData
                }
            }
        }

        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.topMargin: 4
            clip: true
            model: root.rows
            spacing: 2
            // Scrolling would take the pointer away from a drag in progress.
            interactive: root.drag === null
            activeFocusOnTab: true
            onActiveFocusChanged: if (activeFocus && root.cursor >= root.rows.length) root.cursor = 0
            Keys.onPressed: event => {
                const r = root.cursorRow()
                const k = event.key
                const plain = !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
                // Tab from the list wraps to the menu button; Shift+Tab goes back
                // through the filters and the search box (K19). Floating, Tab is
                // the window's (rail and top bar).
                if ((k === Qt.Key_Tab || k === Qt.Key_Backtab) && root.floating) return
                if (k === Qt.Key_Backtab || (k === Qt.Key_Tab && (event.modifiers & Qt.ShiftModifier))) filterChips.itemAt(filterChips.count - 1).forceActiveFocus()
                else if (k === Qt.Key_Tab) menuButton.forceActiveFocus()
                else if (k === Qt.Key_Down || (k === Qt.Key_J && plain)) root.moveCursor(1)
                else if ((k === Qt.Key_Up || (k === Qt.Key_K && plain)) && root.floating && root.cursor === 0) slideButton.forceActiveFocus()
                else if (k === Qt.Key_Up || (k === Qt.Key_K && plain)) root.moveCursor(-1)
                else if (k === Qt.Key_Home) root.moveCursor(-root.rows.length)
                else if (k === Qt.Key_End) root.moveCursor(root.rows.length)
                // Esc backs out: over a session, back to it; elsewhere, Home (K9).
                // E, Delete, F and M come from the window's key list (Main.qml).
                else if (k === Qt.Key_Escape) { if (win.view === "session") root.focusMainRequested(); else { root.slid = false; root.homeRequested() } }
                else if (!r || r.kind === "divider") return
                else if (k === Qt.Key_Return || k === Qt.Key_Enter) {
                    if (r.kind === "folder") root.folderOpened(r.folder.path); else { root.opened(r.host.id); if (root.searchOpen) root.closeSearch() }
                } else if (k === Qt.Key_Space) {
                    if (r.kind === "folder") root.toggleFolder(r.folder.path); else root.picked(r.host.id)
                } else if (k === Qt.Key_Right || (k === Qt.Key_L && plain)) {
                    if (r.kind === "folder" && !r.open) root.toggleFolder(r.folder.path)
                    else if (r.kind === "folder") root.moveCursor(1)
                } else if (k === Qt.Key_Left || (k === Qt.Key_H && plain)) {
                    if (r.kind === "folder" && r.open) root.toggleFolder(r.folder.path)
                    else {
                        // Up to the folder this row sits in.
                        const parent = r.kind === "host" ? r.host.folder
                                     : (r.folder.path.indexOf("/") >= 0 ? r.folder.path.slice(0, r.folder.path.lastIndexOf("/")) : "")
                        const i = root.rows.findIndex(x => x.kind === "folder" && x.folder.path === parent)
                        if (i >= 0) root.cursor = i
                    }
                }
                else return
                event.accepted = true
            }
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
            // One delegate for both kinds of row; only the matching one is made.
            delegate: Item {
                id: rowItem
                required property var modelData
                required property int index
                width: list.width
                height: modelData.kind === "folder" ? folderRow.implicitHeight : modelData.kind === "divider" ? 9 : hostRow.implicitHeight
                // The subtle line between favorites and open sessions.
                Rectangle {
                    visible: rowItem.modelData.kind === "divider"
                    anchors.centerIn: parent
                    width: parent.width - 20
                    height: 1
                    color: theme.selection
                }
                // The keyboard cursor, while the list has focus.
                Rectangle {
                    z: 3
                    anchors.fill: parent
                    anchors.leftMargin: 4
                    anchors.rightMargin: 4
                    color: "transparent"
                    radius: Math.min(6, theme.radius)
                    border.width: 2
                    border.color: theme.accent
                    visible: list.activeFocus && rowItem.index === root.cursor
                }
                FolderRow {
                    id: folderRow
                    visible: rowItem.modelData.kind === "folder"
                    width: parent.width
                    folder: rowItem.modelData.folder || ({})
                    open: rowItem.modelData.open === true
                    count: rowItem.modelData.count || 0
                    dropTarget: root.drag !== null && visible && root.dropPath === (rowItem.modelData.folder || {}).path
                    onDragMoved: (x, y) => root.dragMove({ kind: "folder", path: rowItem.modelData.folder.path, name: rowItem.modelData.folder.name }, x, y)
                    onDragEnded: (x, y) => root.dragDrop(x, y)
                    onToggled: root.toggleFolder(rowItem.modelData.folder.path)
                    onOpened: root.folderOpened(rowItem.modelData.folder.path)
                    onMenuRequested: (item, x, y) => root.folderMenuRequested(rowItem.modelData.folder, item, x, y)
                }
                HostRow {
                    id: hostRow
                    visible: rowItem.modelData.kind === "host"
                    width: parent.width
                    host: rowItem.modelData.host || ({})
                    depth: rowItem.modelData.depth || 0
                    folderLabel: rowItem.modelData.showFolder ? (rowItem.modelData.host.folder || "") : ""
                    onDragMoved: (x, y) => root.dragMove({ kind: "host", id: rowItem.modelData.host.id, folder: rowItem.modelData.host.folder, name: rowItem.modelData.host.name }, x, y)
                    onDragEnded: (x, y) => root.dragDrop(x, y)
                    collapsed: !root.expanded
                    selected: visible && rowItem.modelData.host.id === root.selectedId
                    open: visible && root.openHostIds.indexOf(rowItem.modelData.host.id) >= 0
                    // An open session's badge switches to that session.
                    onClicked: { rowItem.modelData.session ? root.opened(rowItem.modelData.host.id) : root.picked(rowItem.modelData.host.id); if (root.searchOpen) root.closeSearch() }
                    onDoubleClicked: root.opened(rowItem.modelData.host.id)
                    onMenuRequested: (item, x, y) => root.menuRequested(rowItem.modelData.host, item, x, y)
                    onFavoriteToggled: backend.toggleFavorite(rowItem.modelData.host.id)
                }
            }

            Label {
                anchors.centerIn: parent
                width: parent.width - 32
                visible: root.expanded && root.shown.length === 0
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                color: theme.muted
                text: backend.hosts.length === 0 ? qsTr("No hosts yet. Add one with +.")
                                                 : qsTr("Nothing matches.")
            }
            // The rail with no favorites: a hint that stars put hosts here.
            IconButton {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 8
                visible: !root.expanded && root.rows.length === 0 && backend.hosts.length > 0
                iconName: "star"
                tint: theme.muted
                tip: qsTr("Star hosts to keep them here")
                onClicked: root.focusList()
            }
        }
    }

    // A click on the collapsed rail's blank space slides it out. This layer
    // lies over the rail and lets every press on a button or a host through,
    // so they work as before (the host list would otherwise swallow the click).
    MouseArea {
        anchors.fill: parent
        z: 100
        enabled: !root.expanded
        acceptedButtons: Qt.LeftButton
        function blankAt(x, y) {
            const b = bar.mapFromItem(root, x, y)
            if (bar.contains(b) && bar.childAt(b.x, b.y)) return false
            const l = list.mapFromItem(root, x, y)
            if (list.contains(l) && list.itemAt(l.x + list.contentX, l.y + list.contentY)) return false
            return true
        }
        onPressed: mouse => mouse.accepted = blankAt(mouse.x, mouse.y)
        onClicked: root.slideOut()
    }
}
