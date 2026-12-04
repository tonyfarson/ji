import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

// A tab as a mini tile, when the tabs run out of room (0.8, Tony 2026-12-02):
// the collapsed sidebar's badge, the host's color and two letters; a folder
// shows a folder icon in its color instead. Pausing over it names it.
Rectangle {
    id: mini
    property color fill: theme.muted
    property string letters: ""
    property bool folder: false
    property bool current: false
    property bool dim: false
    property string tip: ""
    property bool hovered: false
    width: 30
    height: 30
    radius: height * 0.16
    color: win.tint(fill, current ? 0.45 : 0.3)
    border.width: current ? 3 : 2
    border.color: current ? theme.accent : theme.foreground
    opacity: dim ? 0.6 : 1
    Label {
        anchors.centerIn: parent
        visible: !mini.folder
        text: mini.letters
        font.pixelSize: 12
        font.weight: Font.DemiBold
        color: theme.strongForeground
    }
    IconButton {
        anchors.centerIn: parent
        visible: mini.folder
        implicitWidth: 22; implicitHeight: 22; padding: 2
        iconName: "folder"
        tint: theme.strongForeground
        enabled: false
        // Only a picture: the tab under it must still see the pointer, or folders wouldn't open on hover.
        hoverEnabled: false
    }
    ToolTip.visible: hovered && tip !== ""
    ToolTip.delay: 500
    ToolTip.text: tip
}
