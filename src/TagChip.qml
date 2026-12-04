import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

// A tag, drawn in its theme palette slot.
Rectangle {
    id: chip
    property string name
    property string slot: "accent"
    property bool selected: false
    property bool removable: false
    signal clicked()
    signal removeClicked()
    // A chip that is a button (the sidebar's filters): Tab reaches it and
    // Enter or Space presses it (K19).
    property bool focusable: false
    activeFocusOnTab: focusable
    Keys.onSpacePressed: if (focusable) clicked()
    Keys.onReturnPressed: if (focusable) clicked()
    Keys.onEnterPressed: if (focusable) clicked()
    // Dragging: the chip follows the pointer; where it lands is the owner's to decide.
    property bool draggable: false
    property bool dragging: false
    signal dropped(real sceneX, real sceneY)
    transform: Translate { id: shift }
    z: dragging ? 10 : 0
    opacity: dragging ? 0.8 : 1

    readonly property color slotColor: win.slotColor(slot)
    implicitWidth: label.implicitWidth + (removable ? 30 : 18)
    implicitHeight: 24
    radius: Math.min(12, Math.max(4, theme.radius))
    color: win.tint(slotColor, selected ? 0.5 : 0.24)
    border.width: activeFocus ? 2 : 1
    border.color: activeFocus ? theme.accent : selected ? slotColor : win.tint(slotColor, 0.6)

    Label {
        id: label
        x: 9
        anchors.verticalCenter: parent.verticalCenter
        text: chip.name
        font.pixelSize: 11
        color: theme.strongForeground
    }
    Label {
        visible: chip.removable
        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        text: "×"
        color: theme.foreground
        MouseArea { anchors.fill: parent; anchors.margins: -4; onClicked: chip.removeClicked() }
    }
    MouseArea {
        anchors.fill: parent
        anchors.rightMargin: chip.removable ? 20 : 0
        cursorShape: chip.dragging ? Qt.ClosedHandCursor : chip.draggable ? Qt.OpenHandCursor : Qt.PointingHandCursor
        preventStealing: chip.draggable
        property point start
        onPressed: event => start = Qt.point(event.x, event.y)
        onPositionChanged: event => {
            if (!chip.draggable || !pressed) return
            const dx = event.x - start.x, dy = event.y - start.y
            if (!chip.dragging && Math.hypot(dx, dy) > 6) chip.dragging = true
            if (chip.dragging) { shift.x = dx; shift.y = dy }
        }
        onReleased: event => {
            if (!chip.dragging) return
            const p = mapToItem(null, event.x, event.y)
            chip.dragging = false
            shift.x = 0; shift.y = 0
            chip.dropped(p.x, p.y)
        }
        onCanceled: { chip.dragging = false; shift.x = 0; shift.y = 0 }
        onClicked: if (!chip.dragging) chip.clicked()
    }
}
