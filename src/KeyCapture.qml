import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import "keymap.js" as Keymap

// Click it, or press Enter or Space on it (K13), then press the key
// combination to use. Esc cancels. F keys are refused: Ji uses none (K4).
Button {
    id: control
    property string sequence
    property bool capturing: false
    property bool refused: false
    signal captured(string sequence)
    flat: true
    font.family: "monospace"
    text: capturing ? qsTr("Press keys…") : refused ? qsTr("No F keys") : Keymap.display(sequence || "—")
    onClicked: { capturing = true; refused = false; forceActiveFocus() }
    onActiveFocusChanged: if (!activeFocus) capturing = false
    Timer { id: refusedTimer; interval: 2500; onTriggered: control.refused = false }
    ToolTip.visible: refused
    ToolTip.text: qsTr("Ji uses no F keys: many keyboards share them with other functions.")

    Keys.onPressed: event => {
        if (!capturing) {
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { clicked(); event.accepted = true }
            return
        }
        event.accepted = true
        if (event.key === Qt.Key_Escape && event.modifiers === Qt.NoModifier) { capturing = false; return }
        const seq = Keymap.eventSeq(event)
        if (!seq) return
        capturing = false
        if (Keymap.isFKey(seq)) { refused = true; refusedTimer.restart(); return }
        control.captured(seq)
    }
}
