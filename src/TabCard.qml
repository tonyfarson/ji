import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

// A mini tile opened into a full tab while the pointer rests on it (Tony,
// 2026-12-02): its name and its ×, floating over its neighbors so the row
// never shifts under the pointer.
Rectangle {
    id: card
    property string title
    property color dot: theme.muted
    property bool current: false
    property bool folder: false
    // A hover handler sees the pointer anywhere on the card, over its icons too.
    readonly property bool hovered: cardHover.hovered
    HoverHandler { id: cardHover }
    signal clicked()
    signal closeClicked()
    signal menuClicked(real x, real y)
    implicitWidth: Math.min(244, cardLabel.implicitWidth + 64)
    height: 34
    radius: Math.min(6, theme.radius)
    color: theme.surface
    border.width: 1
    border.color: current ? theme.accent : theme.selection
    MouseArea {
        id: cardMouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        onClicked: event => {
            if (event.button === Qt.MiddleButton) card.closeClicked()
            else if (event.button === Qt.RightButton) card.menuClicked(event.x, event.y)
            else card.clicked()
        }
    }
    IconButton {
        visible: card.folder
        x: 4
        anchors.verticalCenter: parent.verticalCenter
        implicitWidth: 22; implicitHeight: 22; padding: 3
        iconName: "folder"
        tint: card.dot
        enabled: false
        hoverEnabled: false
    }
    Rectangle {
        visible: !card.folder
        x: 10
        anchors.verticalCenter: parent.verticalCenter
        width: 8; height: 8; radius: 4
        color: card.dot
    }
    Label {
        id: cardLabel
        x: 26
        width: parent.width - 26 - 30
        anchors.verticalCenter: parent.verticalCenter
        text: card.title
        elide: Text.ElideRight
        color: theme.strongForeground
    }
    IconButton {
        id: closeButton
        anchors.right: parent.right
        anchors.rightMargin: 2
        anchors.verticalCenter: parent.verticalCenter
        implicitWidth: 28; implicitHeight: 28
        iconName: "close"
        tip: qsTr("Close")
        onClicked: card.closeClicked()
    }
}
