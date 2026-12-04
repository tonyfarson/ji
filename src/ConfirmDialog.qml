import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Asks before anything that can't be undone, and before throwing away
// unsaved edits. ask() takes the title, the text (rich text is allowed, so a
// word can stand out in the accent), the button that goes ahead (named for
// what it does, never OK), and what to run when it does.
// Keyboard standard, rule 10: it opens on Cancel, so going ahead takes a
// deliberate Tab (or Right) and Enter; Enter presses the selected button;
// Left and Right move between them; Esc cancels.
Dialog {
    id: dialog
    property string body: ""
    property string yesText: qsTr("Delete")
    property string noText: qsTr("Cancel")
    property var action: null
    parent: Overlay.overlay
    x: Math.round((parent.width - width) / 2)
    y: Math.round((parent.height - height) / 2)
    width: Math.min(460, parent.width - 64)
    modal: true
    function ask(title, body, yesText, action, noText) {
        dialog.title = title
        dialog.body = body
        dialog.yesText = yesText || qsTr("Delete")
        dialog.noText = noText || qsTr("Cancel")
        dialog.action = action
        open()
    }
    onOpened: noButton.forceActiveFocus()
    Label {
        width: parent ? parent.width : implicitWidth
        wrapMode: Text.Wrap
        textFormat: Text.StyledText
        text: dialog.body
        color: theme.foreground
    }
    footer: DialogButtonBox {
        JiButton {
            id: noButton
            text: dialog.noText
            flat: true
            DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
            KeyNavigation.right: yesButton
            KeyNavigation.tab: yesButton
        }
        JiButton {
            id: yesButton
            text: dialog.yesText
            highlighted: true
            DialogButtonBox.buttonRole: DialogButtonBox.AcceptRole
            KeyNavigation.left: noButton
            KeyNavigation.tab: noButton
        }
    }
    onAccepted: { const a = action; action = null; if (a) a() }
    onRejected: action = null
}
