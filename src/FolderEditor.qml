import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// New folder, or edit one: its name, where it sits (any other folder or the
// top; it takes its hosts and subfolders along), its color and its tags.
Item {
    id: root
    property string oldPath: ""
    property string parentPath: ""
    property string slot: ""
    property var tags: []
    property string hostColorFrom: ""    // where its hosts take their color ("" inherits)
    property string hostColorSlot: ""
    property string inside: ""          // the folder it sits in, "" for the top
    property bool active: false
    // The sections, as in Settings and the host editor (Tony, 2026-12-03).
    readonly property var sections: [
        { title: qsTr("Folder"), words: "name inside move parent top level" },
        { title: qsTr("Color"), words: "color colour hosts inherit picked" },
        { title: qsTr("Tags"), words: "tags tag primary" }
    ]
    readonly property var shownSections: {
        const q = folderSearch.text.trim().toLowerCase()
        const out = []
        sections.forEach((s, i) => {
            if (!q || (s.title + " " + s.words).toLowerCase().indexOf(q) >= 0) out.push(i)
        })
        return out
    }
    // A new search shows the page from its first matching section.
    onShownSectionsChanged: Qt.callLater(pageView.toTop)
    signal done()
    signal saved(string path)

    function snapshot() { return JSON.stringify([nameField.text, inside, slot, tags, tagField.text, hostColorFrom, hostColorSlot]) }
    property string loadedState: ""
    readonly property bool dirty: active && loadedState !== "" && snapshot() !== loadedState
    function cancel() {
        if (!dirty) { root.done(); return }
        confirmDialog.ask(qsTr("Discard changes?"), qsTr("Your changes to this folder aren't saved."),
                          qsTr("Discard"), () => root.done(), qsTr("Keep editing"))
    }
    function load() {
        const f = oldPath ? (backend.folders.find(x => x.path === oldPath) || {}) : {}
        nameField.text = oldPath ? oldPath.slice(oldPath.lastIndexOf("/") + 1) : ""
        slot = f.color || ""
        tags = (f.tags || []).slice()
        hostColorFrom = f.hostColorFrom || ""
        hostColorSlot = f.hostColor || ""
        inside = oldPath ? (oldPath.indexOf("/") >= 0 ? oldPath.slice(0, oldPath.lastIndexOf("/")) : "") : parentPath
        tagField.text = ""
        folderSearch.text = ""
        Qt.callLater(pageView.toTop)
        nameField.forceActiveFocus()
        loadedState = snapshot()
    }
    onActiveChanged: if (active) load(); else loadedState = ""

    // Where it may go: the top, or any folder but itself and its own subfolders.
    readonly property var places: [""].concat(backend.folders.map(f => f.path)
        .filter(p => !oldPath || (p !== oldPath && p.indexOf(oldPath + "/") !== 0)))
    readonly property string newPath: {
        const name = nameField.text.trim().replace(/\//g, "-")
        return name ? (inside ? inside + "/" + name : name) : ""
    }
    readonly property bool taken: newPath !== "" && newPath !== oldPath && backend.folders.some(f => f.path === newPath)

    function addTag(t) {
        t = t.trim()
        if (t && tags.indexOf(t) < 0) tags = tags.concat([t])
        tagField.text = ""
    }
    function save() {
        if (!newPath || taken) return
        if (tagField.text.trim()) addTag(tagField.text)
        if (backend.saveFolder(newPath, slot, oldPath)) {
            backend.setFolderTags(newPath, tags)
            backend.setFolderHostColor(newPath, hostColorFrom, hostColorSlot)
            root.saved(newPath)
            root.done()
        }
    }

    Shortcut { sequence: "Ctrl+S"; enabled: root.active && root.newPath !== "" && !root.taken; context: Qt.ApplicationShortcut; onActivated: root.save() }

    // The panel's height: title row, the whole page, the Save bar (the window caps it; the page scrolls).
    implicitHeight: frame.implicitHeight + 24 + 8 + footer.height

    ColumnLayout {
        id: frame
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: footer.top
        anchors.margins: 24
        anchors.bottomMargin: 8
        spacing: 16

        // Title and the search box on one line, as Settings has.
        RowLayout {
            Layout.fillWidth: true
            spacing: 12
            Label {
                text: root.oldPath ? qsTr("Edit folder") : root.parentPath ? qsTr("New folder in %1").arg(root.parentPath) : qsTr("New folder")
                font.pixelSize: 22
                font.weight: Font.DemiBold
                color: theme.strongForeground
            }
            JiField {
                id: folderSearch
                Layout.fillWidth: true
                selectOnClick: true
                placeholderText: qsTr("Search this folder's settings")
                Keys.onEscapePressed: event => { if (text) { text = ""; event.accepted = true } else event.accepted = false }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 12
            SectionList {
                Layout.preferredWidth: 170
                Layout.fillHeight: true
                titles: root.sections.map(s => s.title)
                shown: root.shownSections
                current: pageView.current
                onPicked: i => pageView.jumpTo(i)
            }
            Rectangle { Layout.fillHeight: true; width: 1; color: theme.selection }

    SectionPage {
        id: pageView
        Layout.fillWidth: true
        Layout.fillHeight: true
            EditorSection { title: qsTr("Folder"); sectionIndex: 0; visible: root.shownSections.indexOf(0) >= 0; words: "name inside move parent top level"
            JiField {
                id: nameField
                Layout.fillWidth: true
                placeholderText: qsTr("Folder name")
                onAccepted: root.save()
            }

            Label { text: qsTr("Inside"); color: theme.muted; font.pixelSize: 12 }
            ComboBox {
                id: insideBox
                Layout.fillWidth: true
                model: root.places.map(p => p ? p.split("/").join("  /  ") : qsTr("Top level"))
                currentIndex: Math.max(0, root.places.indexOf(root.inside))
                onActivated: root.inside = root.places[currentIndex]
            }
            Label {
                visible: root.taken
                color: theme.color("red")
                text: qsTr("There is already a folder called that there.")
            }
            Label {
                visible: root.oldPath !== ""
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: theme.muted
                text: qsTr("Moving a folder takes its hosts and subfolders with it.")
            }
            }

            EditorSection { title: qsTr("Color"); sectionIndex: 1; visible: root.shownSections.indexOf(1) >= 0; words: "color colour hosts inherit picked"
            Label { text: qsTr("The folder's color"); color: theme.muted; font.pixelSize: 12 }
            SlotPicker {
                Layout.fillWidth: true
                allowNone: true
                noneTip: qsTr("No color of its own (its parent's, if any)")
                slot: root.slot
                onChosen: s => root.slot = s
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: theme.muted
                text: qsTr("Hosts set to take their folder's color use this one, or the nearest parent folder's.")
            }

            Label { text: qsTr("Default color for its hosts"); color: theme.muted; font.pixelSize: 12 }
            ColorFromPicker {
                Layout.fillWidth: true
                choices: ["type", "folder", "firsttag"]
                from: root.hostColorFrom
                slot: root.hostColorSlot
                inherited: win.inheritedColorFrom(root.inside)
                onEdited: (f, s) => { root.hostColorFrom = f; root.hostColorSlot = s }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: theme.muted
                text: qsTr("Only for hosts (here and in subfolders) set to Inherit. A host's own choice always wins: host, then folder, then Settings.")
            }
            }

            EditorSection { title: qsTr("Tags"); sectionIndex: 2; visible: root.shownSections.indexOf(2) >= 0; words: "tags tag primary"
            // Drag a chip to reorder; the first tag is the folder's primary tag.
            Flow {
                id: chipFlow
                Layout.fillWidth: true
                spacing: 6
                visible: root.tags.length > 0
                Repeater {
                    id: chipRepeater
                    model: root.tags
                    TagChip {
                        name: modelData
                        slot: backend.tagColor(modelData)
                        removable: true
                        draggable: root.tags.length > 1
                        onRemoveClicked: root.tags = root.tags.filter(t => t !== modelData)
                        onDropped: (x, y) => {
                            const p = chipFlow.mapFromItem(null, x, y)
                            let to = root.tags.length
                            for (let i = 0; i < chipRepeater.count; ++i) {
                                const c = chipRepeater.itemAt(i)
                                if (p.y < c.y + c.height && (p.y < c.y || p.x < c.x + c.width / 2)) { to = i; break }
                            }
                            const list = root.tags.filter(t => t !== modelData)
                            if (to > index) to -= 1
                            list.splice(Math.max(0, to), 0, modelData)
                            root.tags = list
                        }
                    }
                }
            }
            JiField {
                id: tagField
                Layout.fillWidth: true
                placeholderText: qsTr("Add a tag and press Enter")
                onAccepted: root.addTag(text)
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Backspace && text === "" && root.tags.length) {
                        root.tags = root.tags.slice(0, -1)
                        event.accepted = true
                    }
                }
            }
            // Known tags not on the folder yet, one click to add.
            Flow {
                Layout.fillWidth: true
                spacing: 6
                Repeater {
                    model: backend.tags.filter(t => t.builtin !== true && root.tags.indexOf(t.name) < 0)
                    TagChip {
                        name: "+ " + modelData.name
                        slot: modelData.color
                        opacity: 0.7
                        onClicked: root.addTag(modelData.name)
                    }
                }
            }

            }
    }
        }
    }

    // Save and Cancel stay in view at the bottom, never scrolled away (Tony, 2026-12-03).
    Rectangle {
        id: footer
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: footerRow.implicitHeight + 28
        color: "transparent"
        Rectangle { anchors.top: parent.top; width: parent.width; height: 1; color: theme.selection }
        RowLayout {
            id: footerRow
            x: 24
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8
            AccentButton {
                text: qsTr("Save"); enabled: root.newPath !== "" && !root.taken; onClicked: root.save()
                ToolTip.visible: hovered
                ToolTip.text: qsTr("Ctrl+S saves and closes")
            }
            JiButton { text: qsTr("Cancel"); flat: true; onClicked: root.cancel() }
        }
    }
}
