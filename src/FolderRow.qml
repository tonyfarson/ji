import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// A folder in the sidebar tree: open/close chevron, the folder in its
// color, the name, how many hosts are inside, and a ⋯ menu.
Item {
    id: row
    property var folder: ({})
    property bool open: true
    property int count: 0
    signal toggled()                 // the chevron: open or close
    signal opened()                  // a click on the folder: its dashboard
    signal menuRequested(Item item, real x, real y)
    signal dragMoved(real sceneX, real sceneY)
    signal dragEnded(real sceneX, real sceneY)
    property bool dropTarget: false
    property bool dragging: false
    property point pressPoint

    implicitHeight: 34
    readonly property color folderColor: {
        const slot = backend.folderColor(folder.path || "")
        return slot ? win.slotColor(slot) : theme.muted
    }

    Rectangle {
        anchors.fill: parent
        anchors.leftMargin: 6
        anchors.rightMargin: 6
        radius: Math.min(6, theme.radius)
        color: row.dropTarget ? win.tint(theme.accent, 0.25) : mouse.containsMouse ? win.tint(theme.selection, 0.5) : "transparent"
        border.width: row.dropTarget ? 1 : 0
        border.color: theme.accent
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 8 + (row.folder.depth || 0) * 14
        anchors.rightMargin: 8
        spacing: 4
        IconButton {
            implicitWidth: 22; implicitHeight: 22; padding: 3
            iconName: "chevron"
            tip: row.open ? qsTr("Collapse") : qsTr("Expand")
            rotation: row.open ? 90 : 0
            Behavior on rotation { NumberAnimation { duration: 100 } }
            onClicked: row.toggled()
        }
        IconButton {
            implicitWidth: 24; implicitHeight: 24; padding: 3
            iconName: "folder"
            tint: row.folderColor
            enabled: false
        }
        Label {
            Layout.fillWidth: true
            text: row.folder.name || ""
            elide: Text.ElideRight
            color: theme.strongForeground
            font.weight: Font.DemiBold
            font.pixelSize: 13
        }
        Label {
            text: row.count
            color: theme.muted
            font.pixelSize: 11
            visible: !more.visible
        }
        IconButton {
            id: more
            implicitWidth: 26; implicitHeight: 26; padding: 4
            iconName: "more"
            visible: mouse.containsMouse || hovered
            tip: qsTr("Folder")
            onClicked: row.menuRequested(more, 0, more.height)
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        z: -1
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        preventStealing: true
        onPressed: event => { row.pressPoint = Qt.point(event.x, event.y); row.dragging = false }
        onPositionChanged: event => {
            if (!pressed) return
            if (!row.dragging && Math.hypot(event.x - row.pressPoint.x, event.y - row.pressPoint.y) > 8) row.dragging = true
            if (row.dragging) { const p = mapToItem(null, event.x, event.y); row.dragMoved(p.x, p.y) }
        }
        onReleased: event => {
            if (row.dragging) { const p = mapToItem(null, event.x, event.y); row.dragging = false; row.dragEnded(p.x, p.y) }
        }
        onClicked: event => event.button === Qt.RightButton ? row.menuRequested(row, event.x, event.y) : row.opened()
    }
}
