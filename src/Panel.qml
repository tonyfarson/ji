import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

// A floating panel inside the window, for edits and settings, so a running
// session stays where it is underneath.
Popup {
    id: panel
    default property alias content: holder.data
    // Unsaved edits inside: Esc and a click outside ask before closing (Tony, 2026-12-02).
    property bool dirty: false
    signal discardAsked()
    parent: Overlay.overlay
    x: Math.round((parent.width - width) / 2)
    y: Math.round((parent.height - height) / 2)
    width: Math.min(720, parent.width - 64)
    height: Math.min(parent.height - 64, 760)
    modal: true
    focus: true
    padding: 0
    // Esc and a click outside both close it, like every other pop-up (Tony, 2026-11-30).
    closePolicy: dirty ? Popup.NoAutoClose : Popup.CloseOnEscape | Popup.CloseOnPressOutside
    background: Rectangle {
        color: theme.background
        radius: theme.radius
        border.width: 1
        border.color: theme.selection
    }
    Overlay.modal: Rectangle {
        color: win.tint(theme.background, 0.6)
        MouseArea { anchors.fill: parent; enabled: panel.dirty; onPressed: panel.discardAsked() }
    }
    Item {
        id: holder
        anchors.fill: parent
        // Esc in a field comes here (JiField): the next Esc closes the panel,
        // or asks first when there are unsaved edits.
        readonly property bool fieldEscapeTarget: true
        Keys.onEscapePressed: event => { if (panel.dirty) { panel.discardAsked(); event.accepted = true } else event.accepted = false }
    }
}
