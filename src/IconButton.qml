import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

// A small flat button with a line icon tinted from the theme.
ToolButton {
    id: control
    property string iconName
    property string tip
    property color tint: theme.foreground
    icon.source: iconName ? "qrc:/icons/" + iconName + ".svg" : ""
    icon.color: tint
    icon.width: 18
    icon.height: 18
    implicitWidth: 36
    implicitHeight: 36
    padding: 6
    // A mouse click doesn't take the keyboard (Tab still reaches it), so
    // clicking a sidebar button doesn't hold the sidebar open.
    focusPolicy: Qt.TabFocus
    // Keyboard: Enter works like Space, and focus shows as an accent ring.
    Keys.onReturnPressed: clicked()
    Keys.onEnterPressed: clicked()
    Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        radius: Math.min(8, theme.radius)
        color: "transparent"
        border.width: 2
        border.color: theme.accent
        visible: control.activeFocus
    }
    ToolTip.visible: (hovered || activeFocus) && tip !== ""
    ToolTip.delay: 500
    ToolTip.text: tip
}
