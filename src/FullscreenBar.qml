import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// In fullscreen, the only chrome: tabs and session controls in a slim bar
// that drops down when the pointer touches the top edge, or on Super+B.
Item {
    id: root
    property var model
    property string currentSid
    property bool homeActive: false
    // In a popped-out session's own window: no tabs, and Pop in instead of Pop out.
    property bool showTabs: true
    property bool poppedOut: false
    property bool windowFullscreen: true    // a popped-out window may not be: then the button goes fullscreen
    // The current session, for the RDP controls (shown only for RDP).
    property var session: null
    readonly property bool rdp: session !== null && session.isDesktop === true   // RDP or VNC
    // Shown by the pointer at the top edge (`peek`), its pin, or from outside
    // (`forceShown`: Super+B, or the floating sidebar in use).
    property bool forceShown: false
    readonly property bool peek: edge.containsMouse || barHover.hovered || holdTimer.running
    // No pin (Tony, 2026-12-02): the bar always floats and always hides again.
    readonly property bool shown: peek || forceShown
    function focusFirst() { const t = root.showTabs ? strip.currentTab() : null; if (t) t.forceActiveFocus(); else controls()[0].forceActiveFocus() }
    // Left and Right walk the tabs, then the buttons.
    function controls() {
        const out = root.showTabs ? [strip.homeItem].concat(strip.tabItems()) : []
        for (const b of [cadButton, scaleButton, keysButton, popButton, exitButton, unplugButton])
            if (b.visible) out.push(b)
        return out
    }
    function step(dir) {
        const c = controls()
        let i = c.findIndex(x => x.activeFocus)
        i = i < 0 ? 0 : Math.max(0, Math.min(c.length - 1, i + dir))
        c[i].forceActiveFocus()
    }
    // A text button that takes the keyboard only from Tab or the arrows,
    // never from a click (the session keeps it), with the accent ring.
    component RingButton: Button {
        id: rb
        flat: true
        focusPolicy: Qt.TabFocus
        Keys.onReturnPressed: { if (checkable) toggle(); clicked() }
        Keys.onEnterPressed: { if (checkable) toggle(); clicked() }
        Rectangle {
            anchors.fill: parent
            anchors.margins: 4
            radius: Math.min(8, theme.radius)
            color: "transparent"
            border.width: 2
            border.color: theme.accent
            visible: rb.activeFocus
        }
    }
    signal activated(string sid)
    signal closeRequested(string sid)
    signal exitRequested()
    signal homeRequested()
    signal popOutRequested()
    signal popInRequested()
    signal menuRequested(string sid, Item item, real x, real y)
    signal moveRequested(string sid, int to)

    height: shown ? bar.height : 0

    MouseArea {
        id: edge
        anchors.top: parent.top
        width: parent.width
        height: 4
        hoverEnabled: true
        onContainsMouseChanged: if (containsMouse) holdTimer.restart()
    }
    Timer { id: holdTimer; interval: 700 }

    Rectangle {
        id: bar
        width: parent.width
        height: 46
        y: root.shown ? 0 : -height
        Behavior on y { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
        color: theme.sidebar
        HoverHandler { id: barHover }
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Left) root.step(-1)
            else if (event.key === Qt.Key_Right) root.step(1)
            else return
            event.accepted = true
        }
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: theme.selection }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            spacing: 4
            TabStrip {
                id: strip
                visible: root.showTabs
                Layout.fillWidth: true
                model: root.model
                currentSid: root.currentSid
                homeActive: root.homeActive
                onHomeRequested: root.homeRequested()
                onActivated: sid => root.activated(sid)
                onCloseRequested: sid => root.closeRequested(sid)
                onMenuRequested: (sid, item, x, y) => root.menuRequested(sid, item, x, y)
                onMoveRequested: (sid, to) => root.moveRequested(sid, to)
            }
            Item { visible: !root.showTabs; Layout.fillWidth: true }
            // RDP: Ctrl+Alt+Del, how the desktop is scaled, and whether every key goes to it.
            RingButton {
                id: cadButton
                visible: root.rdp
                text: qsTr("Ctrl+Alt+Del")
                onClicked: root.session.sendCtrlAltDel()
            }
            RingButton {
                id: scaleButton
                visible: root.rdp
                text: !root.rdp ? "" : root.session.scaling === "stretch" ? qsTr("Stretch")
                      : root.session.scaling === "actual" ? qsTr("1:1") : qsTr("Fit")
                ToolTip.visible: hovered || activeFocus
                ToolTip.text: qsTr("Scaling: Fit, Stretch or 1:1 (click to change)")
                onClicked: root.session.cycleScaling()
            }
            RingButton {
                id: keysButton
                visible: root.rdp
                // Shows its state for RDP and VNC alike (K21): not a checkable
                // button, whose own state would drift from the session's.
                readonly property bool on: root.rdp && root.session.grabKeys === true
                flat: !on
                highlighted: on
                text: on ? qsTr("Keys to remote: on") : qsTr("Keys to remote")
                ToolTip.visible: hovered || activeFocus
                ToolTip.text: qsTr("Send every key to the remote desktop, Ji's shortcuts too (Super keys stay with Omarchy; %1 always comes back to Ji). Click again to give them back.").arg(win.keyText("sidebar"))
                onClicked: root.session.grabKeys = !root.session.grabKeys
            }
            IconButton {
                id: popButton
                visible: root.poppedOut || !root.homeActive
                iconName: root.poppedOut ? "popin" : "popout"
                tip: root.poppedOut ? qsTr("Pop in") : qsTr("Pop out")
                onClicked: root.poppedOut ? root.popInRequested() : root.popOutRequested()
            }
            IconButton {
                id: exitButton
                iconName: root.windowFullscreen ? "fullscreen-exit" : "fullscreen"
                tip: root.windowFullscreen ? qsTr("Leave fullscreen (Super+F)") : qsTr("Fullscreen (Super+F)")
                onClicked: root.exitRequested()
            }
            IconButton {
                id: unplugButton
                visible: !root.homeActive
                iconName: "unplug"
                tip: qsTr("Close… (%1)").arg(win.keyText("close"))
                onClicked: root.closeRequested(root.currentSid)
            }
        }
    }
}
