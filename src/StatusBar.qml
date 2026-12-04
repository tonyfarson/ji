import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// The status bar at the bottom of every screen but a fullscreen session
// (Tony's feature list, 0.9): what the screen shows on the left, the open
// sessions and the shortcut list on the right. Theme colors only.
Rectangle {
    id: bar
    property string message: ""
    property int openCount: 0
    property string shortcutKey: "Ctrl+/"
    signal shortcutsRequested()
    implicitHeight: 26
    color: theme.background
    Rectangle { anchors.top: parent.top; width: parent.width; height: 1; color: theme.selection }
    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        spacing: 16
        Label {
            Layout.fillWidth: true
            text: bar.message
            elide: Text.ElideRight
            color: theme.muted
            font.pixelSize: 12
        }
        Label {
            text: bar.openCount ? qsTr("%n session(s) open", "", bar.openCount) : qsTr("No sessions open")
            color: bar.openCount ? theme.foreground : theme.muted
            font.pixelSize: 12
        }
        Label {
            text: qsTr("%1 shortcuts").arg(bar.shortcutKey)
            color: theme.muted
            font.pixelSize: 12
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: bar.shortcutsRequested() }
        }
    }
}
