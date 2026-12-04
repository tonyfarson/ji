import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Ji.Rdp

// One RDP session, drawn inside Ji by the FreeRDP library. Offers the
// same calls as SshTerminal, so tabs, tiles and fullscreen treat both alike.
Item {
    id: root
    property var host: ({})
    property string oncePassword: ""   // a quick connection's typed password, never saved
    property bool ended: false
    property string reason: ""
    readonly property bool isDesktop: true   // RDP or VNC: a remote desktop, not a terminal
    // For the fullscreen bar: Ctrl+Alt+Del, scaling, and keys to the remote.
    readonly property alias scaling: view.scaling
    property alias grabKeys: view.grabKeys
    function sendCtrlAltDel() { view.sendCtrlAltDel() }
    function cycleScaling() { view.cycleScaling() }
    // 0 when the session ended normally, 255 when it failed or dropped.
    signal finishedWith(int code)
    signal connectedUp()
    Connections { target: view; function onConnectedChanged() { if (view.connected) root.connectedUp() } }
    signal titleChanged2(string title)

    function focusTerminal() { if (ended) failed.focusFirst(); else view.forceActiveFocus() }
    // SSH-only calls: for RDP the clipboard is shared with the remote desktop.
    function sendText(text) {}
    function copy() {}
    function copyOrSend(controlCode) {}
    function paste() {}

    Rectangle { anchors.fill: parent; color: theme.background }

    // At 1:1 a desktop larger than the session scrolls; the bars are the only
    // way to move it, so every click and wheel turn still reaches the remote.
    Flickable {
        id: flick
        anchors.fill: parent
        interactive: false
        clip: true
        readonly property bool actual: view.scaling === "actual"
        contentWidth: actual ? Math.max(width, view.frameSizeInItem.width) : width
        contentHeight: actual ? Math.max(height, view.frameSizeInItem.height) : height
        ScrollBar.horizontal: ScrollBar { policy: flick.actual && flick.contentWidth > flick.width ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff }
        ScrollBar.vertical: ScrollBar { policy: flick.actual && flick.contentHeight > flick.height ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff }

    RdpView {
        id: view
        passKeys: win.keys.sidebar.all
        width: flick.contentWidth
        height: flick.contentHeight
        viewportSize: Qt.size(flick.width, flick.height)
        scaling: root.host.rdpScaling || "fit"
        focus: true
        onFinished: (code, why) => {
            if (code === 255) {
                root.reason = why
                root.ended = true
                Qt.callLater(() => failed.focusFirst())
            }
            root.finishedWith(code)
        }
    }
    }

    Component.onCompleted: Qt.callLater(() => {
        const args = backend.rdpEmbedArguments(root.host)
        if (args.length === 0) { root.reason = backend.message; root.ended = true; root.finishedWith(255); return }
        if (root.oncePassword) view.setOncePassword(root.oncePassword)
        view.start(args, root.host.address, root.host.user || "", {
            resolution: root.host.rdpResolution || "window",
            width: root.host.rdpWidth || 0,
            height: root.host.rdpHeight || 0,
            textScale: root.host.rdpTextScale || 100
        })
        view.forceActiveFocus()
    })

    Label {
        anchors.centerIn: parent
        visible: !view.connected && !root.ended
        text: qsTr("Connecting to %1…").arg(root.host.name || "")
        color: theme.muted
        font.pixelSize: 16
    }

    // When the connection fails or drops: why, and the ways on (one piece for every type).
    FailedScreen {
        id: failed
        anchors.fill: parent
        visible: root.ended
        hostName: root.host.name || ""
        hostId: root.host.id || ""
        reason: root.reason
        onReconnect: win.reconnect(root)
        onCloseTab: win.closeSessionOf(root)
    }
}
