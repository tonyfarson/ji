import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// One machine in the sidebar: a badge in the host's color, its name and
// address, a dot per tag and a ⋯ menu. Collapsed, only the badge shows.
Item {
    id: row
    property var host: ({})
    property bool collapsed: false
    property bool showInitials: false  // initials in the badge even when expanded (Home list view)
    property bool selected: false
    property bool open: false        // has a live session
    property int depth: 0            // folder nesting
    property string folderLabel: ""  // shown while searching
    signal clicked()
    signal doubleClicked()
    signal menuRequested(Item item, real x, real y)
    signal favoriteToggled()
    // Dragging a host onto a folder moves it there (the sidebar handles the drop).
    signal dragMoved(real sceneX, real sceneY)
    signal dragEnded(real sceneX, real sceneY)
    property bool dragging: false
    property point pressPoint

    implicitHeight: collapsed ? 48 : 52
    readonly property color hostColor: win.hostColor(host)

    Rectangle {
        anchors.fill: parent
        anchors.leftMargin: 6
        anchors.rightMargin: 6
        radius: Math.min(6, theme.radius)
        color: row.selected ? theme.selection : mouse.containsMouse ? win.tint(theme.selection, 0.5) : "transparent"
    }

    Rectangle {
        id: badge
        x: row.collapsed ? (row.width - width) / 2 : 14 + row.depth * 14
        anchors.verticalCenter: parent.verticalCenter
        width: 32
        height: 32
        // Styled like a Home tile and the Ji mark: rounded corners, a bold
        // border in the mark's color, the host's color in the fill only.
        radius: height * 0.16
        color: win.tint(row.hostColor, row.selected ? 0.45 : 0.3)
        border.width: 2
        border.color: theme.foreground
        Label {
            anchors.centerIn: parent
            text: row.collapsed || row.showInitials ? win.hostInitials(row.host) : (row.host.protocol || "").toUpperCase()
            font.pixelSize: row.collapsed || row.showInitials ? 12 : 9
            font.weight: Font.DemiBold
            color: theme.strongForeground
        }
        // A live session shows as a dot in the accent on the badge's corner.
        Rectangle {
            visible: row.open
            width: 9; height: 9; radius: 4.5
            x: parent.width - 6; y: -3
            color: theme.accent
            border.width: 2
            border.color: theme.sidebar
        }
    }

    ColumnLayout {
        visible: !row.collapsed
        anchors.left: badge.right
        anchors.leftMargin: 10
        anchors.right: moreButton.left
        anchors.rightMargin: 2
        anchors.verticalCenter: parent.verticalCenter
        spacing: 1

        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            Label {
                Layout.fillWidth: true
                text: row.host.name || ""
                elide: Text.ElideRight
                color: theme.strongForeground
                font.weight: row.selected ? Font.DemiBold : Font.Normal
            }
            Repeater {
                model: (row.host.tags || []).slice(0, 4)
                Rectangle {
                    width: 7; height: 7; radius: 3.5
                    color: win.slotColor(backend.tagColor(modelData))
                }
            }
        }
        Label {
            Layout.fillWidth: true
            text: (row.folderLabel ? row.folderLabel + "  ·  " : "") + (row.host.user ? row.host.user + "@" : "") + (row.host.address || "")
            elide: Text.ElideMiddle
            color: theme.foreground
            opacity: 0.65
            font.pixelSize: 11
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        preventStealing: true
        onCanceled: row.dragging = false
        onPressed: event => { row.pressPoint = Qt.point(event.x, event.y); row.dragging = false }
        onPositionChanged: event => {
            if (!pressed || row.collapsed) return
            if (!row.dragging && Math.hypot(event.x - row.pressPoint.x, event.y - row.pressPoint.y) > 8) row.dragging = true
            if (row.dragging) { const p = mapToItem(null, event.x, event.y); row.dragMoved(p.x, p.y) }
        }
        onReleased: event => {
            if (row.dragging) { const p = mapToItem(null, event.x, event.y); row.dragging = false; row.dragEnded(p.x, p.y) }
        }
        onClicked: event => {
            if (event.button === Qt.RightButton) row.menuRequested(row, event.x, event.y)
            else row.clicked()
        }
        onDoubleClicked: event => { if (event.button === Qt.LeftButton) row.doubleClicked() }
    }

    // The star: always shown on favorites, on hover for the rest.
    IconButton {
        id: starButton
        visible: !row.collapsed
        opacity: row.host.favorite || row.selected || mouse.containsMouse || hovered || moreButton.hovered ? 1 : 0
        // The star sits at the right edge; the ⋯ menu shows to its left on hover.
        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        implicitWidth: 28
        implicitHeight: 28
        padding: 5
        iconName: row.host.favorite ? "starred" : "star"
        tint: row.host.favorite ? theme.accent : theme.muted
        tip: row.host.favorite ? qsTr("Remove from favorites (F)") : qsTr("Add to favorites (F)")
        onClicked: row.favoriteToggled()
    }

    IconButton {
        id: moreButton
        visible: !row.collapsed
        opacity: mouse.containsMouse || hovered || row.selected || starButton.hovered ? 1 : 0
        anchors.right: starButton.left
        anchors.verticalCenter: parent.verticalCenter
        implicitWidth: 30
        implicitHeight: 30
        iconName: "more"
        tip: qsTr("More")
        onClicked: row.menuRequested(moreButton, 0, moreButton.height)
    }

    ToolTip.visible: row.collapsed && mouse.containsMouse
    ToolTip.text: (host.name || "") + "  ·  " + (host.protocol || "").toUpperCase()
}
