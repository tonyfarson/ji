import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

// Picks a palette slot from the current theme. The swatches are the theme's
// own colors, so the choice is a name ("green"), never a color value.
Flow {
    id: root
    property string slot: ""
    property bool allowNone: false
    property bool allowFolder: false
    property string noneTip: qsTr("From its first tag")
    signal chosen(string slot)
    spacing: 6

    // Arrow keys pick the next or previous color, like a row of radio buttons.
    readonly property var choices: (root.allowNone ? [""] : []).concat(root.allowFolder ? ["folder"] : []).concat(theme.colorSlots)
    activeFocusOnTab: true
    Keys.onPressed: event => {
        const step = event.key === Qt.Key_Right || event.key === Qt.Key_Down ? 1
                   : event.key === Qt.Key_Left || event.key === Qt.Key_Up ? -1 : 0
        if (!step) return
        const i = Math.max(0, root.choices.indexOf(root.slot))
        const next = root.choices[(i + step + root.choices.length) % root.choices.length]
        root.slot = next
        root.chosen(next)
        event.accepted = true
    }

    Repeater {
        model: root.choices
        Rectangle {
            readonly property bool none: modelData === ""
            readonly property bool isFolder: modelData === "folder"
            readonly property color c: none || isFolder ? theme.muted : win.slotColor(modelData)
            width: 26; height: 26
            radius: 13
            color: none || isFolder ? "transparent" : c
            border.width: root.slot === modelData ? (root.activeFocus ? 4 : 3) : 1
            border.color: root.slot === modelData ? (root.activeFocus ? theme.accent : theme.strongForeground) : win.tint(theme.foreground, 0.3)
            // The keyboard's ring, as on every control (K14): around the
            // chosen swatch while the row has the keyboard.
            Rectangle {
                anchors.fill: parent
                anchors.margins: -4
                radius: width / 2
                color: "transparent"
                border.width: 2
                border.color: theme.accent
                visible: root.activeFocus && root.slot === modelData
            }
            IconButton {
                visible: parent.isFolder
                anchors.centerIn: parent
                implicitWidth: 22; implicitHeight: 22; padding: 3
                iconName: "folder"
                tint: theme.foreground
                enabled: false
            }
            Label {
                visible: parent.none
                anchors.centerIn: parent
                text: "–"
                color: theme.muted
            }
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: { root.slot = modelData; root.chosen(modelData) }
                ToolTip.visible: containsMouse
                ToolTip.text: parent.none ? root.noneTip : parent.isFolder ? qsTr("Its folder's color") : modelData.replace("_", " ")
            }
        }
    }
}
