import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

// Ji's one-line text field (keyboard standard, rule 5): Esc leaves it and
// keeps the text; coming back with Tab selects the text, so typing replaces
// it and Right keeps it; Ctrl+A selects it all.
TextField {
    id: field
    // Where Esc sends the keyboard: this item, else the nearest holder that
    // asks for it (a panel), else nowhere in particular.
    property Item escapeTo: null
    // Search boxes: a click into the box (not yet active) selects its text,
    // as Tab does, so typing replaces it (Tony, 2026-12-03).
    property bool selectOnClick: false
    property bool clickedIn: false
    onPressed: clickedIn = !activeFocus
    onReleased: { if (selectOnClick && clickedIn && text !== "") Qt.callLater(selectAll); clickedIn = false }
    signal escaped()
    function holder() {
        if (escapeTo) return escapeTo
        for (let p = parent; p; p = p.parent) if (p.fieldEscapeTarget === true) return p
        return null
    }
    Keys.onEscapePressed: event => {
        event.accepted = true
        field.escaped()
        const h = field.holder()
        if (h) h.forceActiveFocus(); else field.focus = false
    }
    Keys.onPressed: event => {
        if (event.matches(StandardKey.SelectAll)) { field.selectAll(); event.accepted = true }
    }
    onActiveFocusChanged: if (activeFocus && (focusReason === Qt.TabFocusReason || focusReason === Qt.BacktabFocusReason)) selectAll()
}
