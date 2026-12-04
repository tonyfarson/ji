import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// The session tabs: a home button, then one tab per session with its ×.
// Used above the sessions, and again inside the fullscreen bar.
RowLayout {
    id: strip
    property var model
    property string currentSid
    property bool homeActive: false
    property bool showHome: true
    // Dashboards opened in tabs (0.8): { kind: "host" or "folder", key }, before the sessions.
    property var pages: null
    property string currentPage: ""        // "kind:key" of the dashboard showing, if it has a tab
    signal pageActivated(string kind, string key)
    signal pageCloseRequested(int index)
    signal pageMenuRequested(string kind, string key, Item item, real x, real y)
    // Out of room: every tab becomes a mini tile (0.8, Tony 2026-12-02).
    readonly property real naturalTotal: {
        let n = 0
        for (let i = 0; i < tabRepeater.count; ++i) { const t = tabRepeater.itemAt(i); if (t) n += t.naturalWidth + 2 }
        for (let i = 0; i < pageRepeater.count; ++i) { const t = pageRepeater.itemAt(i); if (t) n += t.naturalWidth + 2 }
        return n
    }
    readonly property bool compact: naturalTotal > tabArea.width
    signal activated(string sid)
    signal closeRequested(string sid)
    signal homeRequested()
    // Right-click on a tab: the session menu, at the pointer.
    signal menuRequested(string sid, Item item, real x, real y)
    // A tab dragged to a new place: its index in the list after the move.
    signal moveRequested(string sid, int to)
    property string dragSid: ""
    property real dragX: 0                // pointer, in the tab row
    // Where a dragged tab would land: how many other tabs sit left of the pointer.
    function dropIndex() {
        let n = 0
        for (let i = 0; i < tabRepeater.count; ++i) {
            const t = tabRepeater.itemAt(i)
            if (t.sid !== dragSid && t.x + t.width / 2 < dragX) n++
        }
        return n
    }
    function dropMarkerX() {
        const to = dropIndex()
        let seen = 0
        for (let i = 0; i < tabRepeater.count; ++i) {
            const t = tabRepeater.itemAt(i)
            if (t.sid === dragSid) continue
            if (seen === to) return t.x - 2
            seen++
        }
        const last = tabRepeater.count ? tabRepeater.itemAt(tabRepeater.count - 1) : null
        return last ? last.x + last.width : 0
    }
    spacing: 2
    // The tabs themselves, for keyboard walking (the fullscreen bar uses them).
    function tabItems() {
        const out = []
        for (let i = 0; i < tabRepeater.count; ++i) out.push(tabRepeater.itemAt(i))
        return out
    }
    function currentTab() {
        for (let i = 0; i < tabRepeater.count; ++i)
            if (tabRepeater.itemAt(i).current) return tabRepeater.itemAt(i)
        return tabRepeater.count ? tabRepeater.itemAt(0) : null
    }

    readonly property Item homeItem: homeButton
    IconButton {
        id: homeButton
        visible: strip.showHome
        iconName: "home"
        tint: strip.homeActive ? theme.accent : theme.foreground
        tip: qsTr("Home")
        onClicked: strip.homeRequested()
    }

    Flickable {
        id: tabArea
        Layout.fillWidth: true
        Layout.preferredHeight: 36
        contentWidth: tabs.implicitWidth
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Row {
            id: tabs
            spacing: 2
            Repeater {
                id: pageRepeater
                model: strip.pages
                delegate: Rectangle {
                    id: page
                    readonly property var info: {
                        backend.hosts; backend.folders
                        if (model.kind === "host") { const h = backend.host(model.key); return { title: h.name || model.key, color: win.hostColor(h), letters: win.hostInitials(h) } }
                        const slot = backend.folderColor(model.key)
                        return { title: model.key.split("/").pop(), color: slot ? win.slotColor(slot) : theme.muted, letters: "" }
                    }
                    readonly property bool current: strip.currentPage === model.kind + ":" + model.key
                    readonly property real naturalWidth: Math.min(244, pageLabel.implicitWidth + 64)
                    // Compact: resting the pointer opens it into a card (name and ×) over its neighbors.
                    property bool opened: false
                    HoverHandler { id: pageHover }
                    readonly property bool anyHover: pageHover.hovered || pageCard.hovered
                    onAnyHoverChanged: if (anyHover && strip.compact) pageOpen.restart(); else { pageOpen.stop(); opened = false }
                    Timer { id: pageOpen; interval: 300; onTriggered: page.opened = true }
                    z: opened ? 10 : 0
                    // Opened by hover, it takes its full width and pushes the tabs after it right (trial, Tony 2026-12-02).
                    width: strip.compact ? (opened ? pageCard.width : 34) : naturalWidth
                    Behavior on width { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                    height: 34
                    radius: Math.min(6, theme.radius)
                    color: strip.compact ? "transparent" : current ? theme.surface : pageMouse.containsMouse ? win.tint(theme.surface, 0.6) : "transparent"
                    border.width: !strip.compact && current ? 1 : 0
                    border.color: theme.selection
                    MouseArea {
                        id: pageMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                        onClicked: event => {
                            if (event.button === Qt.MiddleButton) strip.pageCloseRequested(index)
                            else if (event.button === Qt.RightButton) strip.pageMenuRequested(model.kind, model.key, page, event.x, event.y)
                            else strip.pageActivated(model.kind, model.key)
                        }
                    }
                    // A dashboard tab: a small tile icon, its name, its ×.
                    IconButton {
                        visible: !strip.compact
                        x: 4
                        anchors.verticalCenter: parent.verticalCenter
                        implicitWidth: 22; implicitHeight: 22; padding: 3
                        iconName: model.kind === "folder" ? "folder" : "tiles"
                        tint: page.info.color
                        enabled: false
                    }
                    Label {
                        id: pageLabel
                        visible: !strip.compact
                        x: 28
                        width: parent.width - 28 - 30
                        anchors.verticalCenter: parent.verticalCenter
                        text: page.info.title
                        elide: Text.ElideRight
                        color: page.current ? theme.strongForeground : theme.foreground
                    }
                    IconButton {
                        visible: !strip.compact
                        anchors.right: parent.right
                        anchors.rightMargin: 2
                        anchors.verticalCenter: parent.verticalCenter
                        implicitWidth: 28; implicitHeight: 28
                        iconName: "close"
                        tip: qsTr("Close")
                        onClicked: strip.pageCloseRequested(index)
                    }
                    MiniTile {
                        visible: strip.compact && !page.opened
                        anchors.centerIn: parent
                        fill: page.info.color
                        letters: page.info.letters
                        folder: model.kind === "folder"
                        current: page.current
                    }
                    TabCard {
                        id: pageCard
                        visible: strip.compact && page.opened
                        width: implicitWidth
                        title: page.info.title
                        dot: page.info.color
                        folder: model.kind === "folder"
                        current: page.current
                        onClicked: strip.pageActivated(model.kind, model.key)
                        onCloseClicked: strip.pageCloseRequested(index)
                        onMenuClicked: (x, y) => strip.pageMenuRequested(model.kind, model.key, pageCard, x, y)
                    }
                }
            }
            Repeater {
                id: tabRepeater
                model: strip.model
                delegate: Rectangle {
                    id: tab
                    readonly property string sid: model.sid
                    opacity: strip.dragSid === model.sid ? 0.5 : 1
                    readonly property bool current: model.sid === strip.currentSid && !strip.homeActive
                    // Popped out: no tab until it pops back in (Tony, 2026-12-02).
                    visible: model.popped !== true
                    readonly property real naturalWidth: visible ? Math.min(244, label.implicitWidth + 64) : 0
                    property bool opened: false
                    HoverHandler { id: tabHover }
                    readonly property bool anyHover: tabHover.hovered || tabCard.hovered
                    onAnyHoverChanged: if (anyHover && strip.compact && strip.dragSid === "") tabOpen.restart(); else { tabOpen.stop(); opened = false }
                    Timer { id: tabOpen; interval: 300; onTriggered: tab.opened = true }
                    z: opened ? 10 : 0
                    width: strip.compact ? (opened ? tabCard.width : 34) : naturalWidth
                    Behavior on width { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                    height: 34
                    radius: Math.min(6, theme.radius)
                    color: strip.compact ? "transparent" : current ? theme.surface : tabMouse.containsMouse ? win.tint(theme.surface, 0.6) : "transparent"
                    border.width: activeFocus ? 2 : current && !strip.compact ? 1 : 0
                    border.color: activeFocus ? theme.accent : theme.selection
                    // With the keyboard on it: Enter opens it, Delete closes it.
                    Keys.onReturnPressed: strip.activated(model.sid)
                    Keys.onEnterPressed: strip.activated(model.sid)
                    Keys.onSpacePressed: strip.activated(model.sid)
                    Keys.onDeletePressed: strip.closeRequested(model.sid)
                    Keys.onMenuPressed: strip.menuRequested(model.sid, tab, 0, height)
                    MouseArea {
                        id: tabMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                        cursorShape: strip.dragSid === model.sid ? Qt.ClosedHandCursor : Qt.ArrowCursor
                        property real startX
                        property bool dragged: false
                        onPressed: event => { startX = event.x; dragged = false }
                        onPositionChanged: event => {
                            if (!(pressedButtons & Qt.LeftButton)) return
                            if (!dragged && Math.abs(event.x - startX) > 10) { dragged = true; strip.dragSid = model.sid }
                            if (dragged) strip.dragX = mapToItem(tabs, event.x, event.y).x
                        }
                        onReleased: event => {
                            if (!dragged) return
                            const to = strip.dropIndex()
                            strip.dragSid = ""
                            strip.moveRequested(model.sid, to)
                        }
                        onCanceled: { dragged = false; strip.dragSid = "" }
                        onClicked: event => {
                            if (dragged) { dragged = false; return }
                            if (event.button === Qt.MiddleButton) strip.closeRequested(model.sid)
                            else if (event.button === Qt.RightButton) strip.menuRequested(model.sid, tab, event.x, event.y)
                            else strip.activated(model.sid)
                        }
                    }
                    MiniTile {
                        visible: strip.compact && !tab.opened
                        anchors.centerIn: parent
                        readonly property var hostData: JSON.parse(model.hostJson)
                        fill: model.ended ? theme.muted : win.hostColor(hostData)
                        letters: win.hostInitials(hostData)
                        current: tab.current
                        dim: model.ended === true
                    }
                    TabCard {
                        id: tabCard
                        visible: strip.compact && tab.opened
                        width: implicitWidth
                        title: model.title + (model.ended ? "  ·  " + qsTr("ended") : "")
                        dot: model.ended ? theme.muted : win.hostColor(JSON.parse(model.hostJson))
                        current: tab.current
                        onClicked: strip.activated(model.sid)
                        onCloseClicked: strip.closeRequested(model.sid)
                        onMenuClicked: (x, y) => strip.menuRequested(model.sid, tabCard, x, y)
                    }
                    Rectangle {
                        visible: !strip.compact
                        x: 10
                        anchors.verticalCenter: parent.verticalCenter
                        width: 8; height: 8; radius: 4
                        color: model.ended ? theme.muted : win.hostColor(JSON.parse(model.hostJson))
                    }
                    // Popped out into its own window: the tab stays, marked; a click pops it in.
                    IconButton {
                        visible: model.popped === true && !strip.compact
                        anchors.right: parent.right
                        anchors.rightMargin: 30
                        anchors.verticalCenter: parent.verticalCenter
                        implicitWidth: 24; implicitHeight: 24; padding: 4
                        iconName: "popin"
                        tip: qsTr("Popped out: click to pop in")
                        onClicked: win.popIn(model.sid)
                    }
                    Label {
                        id: label
                        visible: !strip.compact
                        x: 26
                        width: parent.width - 26 - (model.popped === true ? 54 : 30)
                        anchors.verticalCenter: parent.verticalCenter
                        text: model.title
                        elide: Text.ElideRight
                        color: parent.current ? theme.strongForeground : theme.foreground
                        opacity: model.ended ? 0.6 : 1
                    }
                    IconButton {
                        visible: !strip.compact
                        anchors.right: parent.right
                        anchors.rightMargin: 2
                        anchors.verticalCenter: parent.verticalCenter
                        implicitWidth: 28
                        implicitHeight: 28
                        iconName: "close"
                        tip: qsTr("Close… (Ctrl+Shift+W)")
                        onClicked: strip.closeRequested(model.sid)
                    }
                }
            }
        }
        // Where a dragged tab will land.
        Rectangle {
            visible: strip.dragSid !== ""
            x: strip.dragSid !== "" ? strip.dropMarkerX() : 0
            y: 2
            width: 3
            height: 30
            radius: 1
            color: theme.accent
            z: 2
        }
    }
}
