import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

// The list of sections on the left of a settings page: Settings, the host
// and folder editors (uniform layout, Tony 2026-12-03). One Tab stop; Up and
// Down (or K and J) move through it, Home and End to the ends (K12).
ListView {
    id: nav
    property var titles: []          // every section's title, by index
    property var shown: []           // the indices that match the search
    property int current: 0
    signal picked(int index)
    implicitWidth: 170
    model: shown
    clip: true
    spacing: 2
    activeFocusOnTab: true
    Keys.onPressed: event => {
        const k = event.key
        const plain = !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
        const i = nav.shown.indexOf(nav.current)
        let to = -1
        if (k === Qt.Key_Down || (k === Qt.Key_J && plain)) to = Math.min(nav.shown.length - 1, i + 1)
        else if (k === Qt.Key_Up || (k === Qt.Key_K && plain)) to = Math.max(0, i - 1)
        else if (k === Qt.Key_Home) to = 0
        else if (k === Qt.Key_End) to = nav.shown.length - 1
        else return
        if (to >= 0) nav.picked(nav.shown[to])
        event.accepted = true
    }
    delegate: ItemDelegate {
        id: navItem
        required property int modelData
        width: nav.width
        focusPolicy: Qt.NoFocus
        text: nav.titles[modelData] || ""
        highlighted: nav.current === modelData
        onClicked: nav.picked(modelData)
        Rectangle {
            anchors.fill: parent
            anchors.margins: 2
            radius: Math.min(6, theme.radius)
            color: "transparent"
            border.width: 2
            border.color: theme.accent
            visible: nav.activeFocus && navItem.highlighted
        }
    }
    Label {
        visible: nav.shown.length === 0
        width: nav.width
        wrapMode: Text.Wrap
        color: theme.muted
        text: qsTr("Nothing matches.")
    }
}
