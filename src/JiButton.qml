import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

// Ji's plain button: Enter presses it as Space does (keyboard standard, rule 3).
Button {
    id: control
    Keys.onReturnPressed: { if (checkable) toggle(); clicked() }
    Keys.onEnterPressed: { if (checkable) toggle(); clicked() }
}
