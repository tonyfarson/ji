import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

// The main action on a page, filled with the theme's accent.
Button {
    id: control
    font.weight: Font.DemiBold
    leftPadding: 22
    Keys.onReturnPressed: clicked()
    Keys.onEnterPressed: clicked()
    rightPadding: 22
    contentItem: Label {
        text: control.text
        font: control.font
        color: theme.accentForeground
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        opacity: control.enabled ? 1 : 0.5
    }
    background: Rectangle {
        implicitWidth: 96
        implicitHeight: 40
        radius: Math.min(6, theme.radius)
        color: control.down ? Qt.darker(theme.accent, 1.15)
             : control.hovered ? Qt.lighter(theme.accent, 1.1) : theme.accent
        opacity: control.enabled ? 1 : 0.5
        border.width: control.visualFocus ? 2 : 0
        border.color: theme.strongForeground
    }
}
