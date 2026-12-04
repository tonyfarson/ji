import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import "keymap.js" as Keymap

// Every shortcut, shown with Ctrl+/ (or ?): two columns sorted by what it does,
// with a search box on top that filters by name or key, as Omarchy's own
// keybindings list (Super+K) does (Tony, 2026-12-03).
Rectangle {
    id: root
    signal closed()
    color: win.tint(theme.background, 0.85)

    // Built from the window's key list (Main.qml keyActions), so it always
    // shows the keys as set in Settings; then the fixed keys for moving
    // around (keyboard standard, rules 1 to 5).
    readonly property var allRows: win.keyActions.map(a => ({
        keys: a.mods ? Keymap.display(win.keys[a.id].main) + "+" + qsTr("arrows")
                     : win.keys[a.id].all.map(k => Keymap.display(k)).join(" / "),
        what: a.label
    })).concat([
        { keys: "Tab / Shift+Tab", what: qsTr("Next or previous control or area") },
        { keys: qsTr("arrows") + " / H J K L", what: qsTr("Move in a list, the tiles or a menu; open or close a folder") },
        { keys: "Enter", what: qsTr("Press the selected control; on a host, connect") },
        { keys: "Space", what: qsTr("Press the selected control; on a host, show its details") },
        { keys: "Esc", what: qsTr("Back out: close, leave a field (its text stays), then Home") },
        { keys: "Super+C / V / X", what: qsTr("Copy, paste, cut (in a terminal)") }
    ]).sort((a, b) => a.what.localeCompare(b.what))
    readonly property var shownRows: {
        const q = filter.text.trim().toLowerCase()
        return q ? allRows.filter(r => r.what.toLowerCase().indexOf(q) >= 0 || r.keys.toLowerCase().indexOf(q) >= 0) : allRows
    }

    onVisibleChanged: if (visible) { filter.text = ""; filter.forceActiveFocus() }

    MouseArea { anchors.fill: parent; onClicked: root.closed() }

    Rectangle {
        anchors.centerIn: parent
        width: Math.min(parent.width - 64, 1100)
        height: Math.min(parent.height - 64, 640)
        radius: theme.radius
        color: theme.surface
        border.width: 1
        border.color: theme.selection
        MouseArea { anchors.fill: parent }      // a click inside doesn't close it

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 24
            spacing: 12
            Label {
                text: qsTr("Keyboard shortcuts")
                font.pixelSize: 16
                font.weight: Font.DemiBold
                color: theme.strongForeground
            }
            JiField {
                id: filter
                Layout.fillWidth: true
                selectOnClick: true
                placeholderText: qsTr("Search shortcuts")
                // Esc clears the search first, then closes the list.
                Keys.onEscapePressed: event => { event.accepted = true; if (text) text = ""; else root.closed() }
                Keys.onDownPressed: scroller.ScrollBar.vertical.increase()
                Keys.onUpPressed: scroller.ScrollBar.vertical.decrease()
            }
            // Two columns, read down the first and then the second.
            ScrollView {
                id: scroller
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentWidth: availableWidth
                clip: true
                GridLayout {
                    width: scroller.availableWidth
                    columns: 2
                    flow: GridLayout.TopToBottom
                    rows: Math.max(1, Math.ceil(root.shownRows.length / 2))
                    columnSpacing: 40
                    rowSpacing: 8
                    uniformCellWidths: true
                    Repeater {
                        model: root.shownRows
                        delegate: RowLayout {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignTop
                            spacing: 16
                            Label {
                                Layout.fillWidth: true
                                text: modelData.what
                                wrapMode: Text.Wrap
                                color: theme.foreground
                            }
                            Label {
                                Layout.alignment: Qt.AlignTop
                                text: modelData.keys
                                font.family: "monospace"
                                color: theme.accent
                            }
                        }
                    }
                }
            }
            Label {
                visible: root.shownRows.length === 0
                text: qsTr("No shortcut matches.")
                color: theme.muted
            }
        }
    }
}
