import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Closing a live session asks how: just disconnect, or log out first.
// Log out is for SSH only; there is no Shut down (decided 2026-12-01).
Popup {
    id: dialog
    property var sessionItem: null
    property string sid: ""
    property string hostName: ""
    property string protocol: ""
    signal chosen(string sid, string how)
    onOpened: disconnectChoice.forceActiveFocus()

    parent: Overlay.overlay
    x: Math.round((parent.width - width) / 2)
    y: Math.round((parent.height - height) / 2)
    modal: true
    focus: true
    padding: 24
    background: Rectangle {
        color: theme.surface
        radius: theme.radius
        border.width: 1
        border.color: theme.selection
    }
    Overlay.modal: Rectangle { color: win.tint(theme.background, 0.6) }

    component Choice: AbstractButton {
        id: choice
        property string iconName
        property color tint: theme.foreground
        implicitWidth: 120
        implicitHeight: 104
        focusPolicy: Qt.StrongFocus
        Keys.onReturnPressed: clicked()
        Keys.onEnterPressed: clicked()
        Keys.onRightPressed: nextItemInFocusChain(true).forceActiveFocus()
        Keys.onLeftPressed: nextItemInFocusChain(false).forceActiveFocus()
        contentItem: ColumnLayout {
            spacing: 8
            IconButton {
                Layout.alignment: Qt.AlignHCenter
                iconName: choice.iconName
                tint: choice.tint
                icon.width: 30
                icon.height: 30
                implicitWidth: 48
                implicitHeight: 48
                enabled: false
            }
            Label {
                Layout.alignment: Qt.AlignHCenter
                text: choice.text
                color: theme.strongForeground
            }
        }
        background: Rectangle {
            radius: Math.min(8, theme.radius)
            color: choice.down ? theme.selection : choice.hovered || choice.activeFocus ? win.tint(theme.selection, 0.6) : "transparent"
            border.width: choice.activeFocus ? 2 : 1
            border.color: choice.activeFocus ? theme.accent : theme.selection
        }
    }

    ColumnLayout {
        spacing: 16
        Label {
            text: qsTr("Close %1?").arg(dialog.hostName)
            font.pixelSize: 18
            font.weight: Font.DemiBold
            color: theme.strongForeground
        }
        RowLayout {
            spacing: 10
            Choice {
                id: disconnectChoice
                text: qsTr("Disconnect")
                iconName: "unplug"
                tint: theme.accent
                focus: true
                onClicked: { dialog.chosen(dialog.sid, "disconnect"); dialog.close() }
            }
            Choice {
                visible: dialog.protocol === "ssh"
                text: qsTr("Log out")
                iconName: "logout"
                onClicked: { dialog.chosen(dialog.sid, "logout"); dialog.close() }
            }
            Choice {
                text: qsTr("Cancel")
                iconName: "close"
                tint: theme.muted
                onClicked: dialog.close()
            }
        }
    }
}
