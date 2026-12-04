import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

// The per-session menu: a right-click (or the Menu key) on a tab or a tile's title.
JiMenu {
    id: menuRoot
    property string sid: ""
    property bool popped: false
    property bool ended: false
    property var session: null
    readonly property bool desktop: session !== null && session.isDesktop === true
    width: 280

    function openFor(s, item, x, y) {
        sid = s
        const i = win.indexOfSid(s)
        popped = i >= 0 && sessions.get(i).popped === true
        ended = i >= 0 && sessions.get(i).ended === true
        session = win.terminalFor(s)
        popup(item, x, y)
    }

    MenuItem {
        text: qsTr("Fullscreen")
        icon.source: "qrc:/icons/fullscreen.svg"; icon.color: theme.foreground
        onTriggered: win.fullscreenSession(menuRoot.sid)
    }
    MenuItem {
        text: menuRoot.popped ? qsTr("Pop in") : qsTr("Pop out")
        icon.source: menuRoot.popped ? "qrc:/icons/popin.svg" : "qrc:/icons/popout.svg"; icon.color: theme.foreground
        onTriggered: menuRoot.popped ? win.popIn(menuRoot.sid) : win.popOut(menuRoot.sid)
    }
    MenuSeparator { visible: menuRoot.desktop && !menuRoot.ended; height: visible ? implicitHeight : 0 }
    MenuItem {
        text: qsTr("Send Ctrl+Alt+Del")
        visible: menuRoot.desktop && !menuRoot.ended; height: visible ? implicitHeight : 0
        onTriggered: menuRoot.session.sendCtrlAltDel()
    }
    MenuSeparator {}
    MenuItem {
        text: menuRoot.ended ? qsTr("Close") : qsTr("Close…")
        icon.source: menuRoot.ended ? "qrc:/icons/close.svg" : "qrc:/icons/unplug.svg"; icon.color: theme.foreground
        onTriggered: win.requestClose(menuRoot.sid)
    }
}
