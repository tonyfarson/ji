import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// A session that failed or dropped: what happened, and the ways on. One
// piece for SSH, RDP and VNC (keyboard standard, opportunity 5). Tab walks
// its buttons and then the rest of the window; Esc closes the tab.
Rectangle {
    id: root
    property string hostName: ""
    property string hostId: ""
    property string reason: ""
    signal reconnect()
    signal closeTab()
    function focusFirst() { reconnectButton.forceActiveFocus() }
    color: win.tint(theme.background, 0.8)
    Keys.onEscapePressed: root.closeTab()
    ColumnLayout {
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 560)
        spacing: 14
        Label {
            Layout.alignment: Qt.AlignHCenter
            text: qsTr("Connection to %1 failed or dropped").arg(root.hostName)
            font.pixelSize: 18
            color: theme.strongForeground
        }
        Label {
            Layout.alignment: Qt.AlignHCenter
            Layout.fillWidth: true
            visible: root.reason !== ""
            text: root.reason
            color: theme.foreground
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
        }
        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: 8
            AccentButton {
                id: reconnectButton
                text: qsTr("Reconnect")
                onClicked: root.reconnect()
                KeyNavigation.right: editButton.visible ? editButton : closeButton
            }
            JiButton {
                id: editButton
                visible: root.hostId !== ""
                text: qsTr("Edit connection")
                flat: true
                onClicked: win.editHost(root.hostId)
                KeyNavigation.left: reconnectButton
                KeyNavigation.right: closeButton
            }
            JiButton {
                id: closeButton
                text: qsTr("Close tab (Esc)")
                flat: true
                onClicked: root.closeTab()
                KeyNavigation.left: editButton.visible ? editButton : reconnectButton
            }
        }
    }
}
