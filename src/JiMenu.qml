import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

// Ji's menu: opened by a key it starts on its first item, so Enter works at
// once; opened by the pointer nothing is picked (keyboard standard, rule 9).
Menu {
    id: menu
    function selectFirst() {
        for (let i = 0; i < count; ++i) {
            const it = itemAt(i)
            if (it && it.visible && it.enabled && it.height > 0 && it.text !== undefined) { currentIndex = i; return }
        }
    }
    onOpened: if (keyboard.byKey) Qt.callLater(selectFirst)
}
