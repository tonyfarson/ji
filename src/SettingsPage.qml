import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import "keymap.js" as Keymap

// Every setting, in sections with a search box (0.8, Tony 2026-12-02), plus
// the Help and About Ji pages the ☰ Menu opens.
Item {
    id: root
    signal done()
    signal helpRequested()
    signal manualRequested(string key)

    // The sections, in order; `words` is what the search box matches besides the title.
    readonly property var sections: [
        { key: "tags", title: qsTr("Tags"), words: "tag color colour primary order connection types" },
        { key: "appearance", title: qsTr("Appearance"), words: "host color colour tiles flip hover environment speed delay" },
        { key: "sessions", title: qsTr("Sessions"), words: "connect tab pop out popped external app custom window paste ctrl+v remote desktop rdp freerdp options wait" },
        { key: "tabs", title: qsTr("Tabs and tiles"), words: "tab tile order split arrange resize keys" },
        { key: "keyboard", title: qsTr("Keyboard"), words: "keys shortcuts sidebar super+b arrange move resize tile focus change rebind" },
        { key: "data", title: qsTr("Data"), words: "connections folder sync share import export history keep clear ssh config rdp files" },
        { key: "help", title: qsTr("Help"), words: "help how manual shortcuts" },
        { key: "about", title: qsTr("About Ji"), words: "about version license credits" }
    ]
    readonly property var shown: {
        const q = searchField.text.trim().toLowerCase()
        const out = []
        sections.forEach((s, i) => { if (!q || (s.title + " " + s.words).toLowerCase().indexOf(q) >= 0) out.push(i) })
        return out
    }
    // A new search shows the page from its first matching section.
    onShownChanged: Qt.callLater(pageView.toTop)
    // A new key for an action (K24): one that Ji or Hyprland already uses
    // asks first, on Cancel. "" goes back to the default.
    function keysOf(action, main) {
        if (action.mods) return ["Left", "Right", "Up", "Down"].map(a => main + "+" + a)
        return [main].concat(action.also || [])
    }
    function askKey(action, seq) {
        const main = seq || action.key || action.mods
        const mine = keysOf(action, main)
        const clash = []
        for (const other of win.keyActions) {
            if (other.id === action.id) continue
            const theirs = keysOf(other, win.keys[other.id].main)
            if (theirs.some(t => mine.some(m => Keymap.same(t, m)))) clash.push(qsTr("Ji: %1").arg(other.label))
        }
        const hypr = keyboard.hyprlandBinds()
        const taken = mine.filter(m => hypr.some(h => Keymap.same(h, m)))
        if (taken.length) clash.push(qsTr("Hyprland: %1").arg(taken.map(t => Keymap.display(t)).join(", ")))
        if (!clash.length) { win.setKey(action.id, seq); return }
        confirmDialog.ask(qsTr("Use %1?").arg(Keymap.display(main)),
                          qsTr("It is already used by<br>%1<br><br>Use it for “%2” anyway?").arg(clash.join("<br>")).arg(action.label),
                          qsTr("Use it"), () => win.setKey(action.id, seq))
    }
    // Settings opens like Home (K14): nothing picked, the first Tab to the search box.
    function focusIdle() { root.forceActiveFocus() }
    function openSection(key) {
        searchField.text = ""
        const i = sections.findIndex(s => s.key === key)
        Qt.callLater(() => pageView.jumpTo(i >= 0 ? i : 0))
    }

    // One section of the page: a column of its settings (SectionPage).
    component Section: ColumnLayout {
        property int sectionIndex: -1
        Layout.fillWidth: true
        spacing: 12
    }
    // A link in the theme's accent, reachable by Tab and opened with Enter or Space.
    component Link: Label {
        id: link
        property string url
        color: theme.accent
        font.underline: linkMouse.containsMouse || activeFocus
        activeFocusOnTab: true
        Keys.onReturnPressed: Qt.openUrlExternally(url)
        Keys.onSpacePressed: Qt.openUrlExternally(url)
        MouseArea {
            id: linkMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: Qt.openUrlExternally(link.url)
        }
    }
    component Paragraph: Label {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        color: theme.foreground
    }

    Connections {
        target: portal
        function onPicked(purpose, path) {
            if (purpose === "import") backend.importFrom(path)
            else if (purpose === "export") backend.exportTo(path, false)
            else if (purpose === "export-all") backend.exportTo(path, true)
            else if (purpose === "export-ssh") backend.exportSshConfig(path)
            else if (purpose === "export-rdp") backend.exportRdpFiles(path)
            else if (purpose === "connections") {
                const info = backend.inspectFolder(path)
                if (info.same) return
                moveDialog.folder = path
                moveDialog.info = info
                moveDialog.open()
            }
        }
        function onFailed(message) { backend.note(message) }
    }

    // One tag's editor, opened from the tag list: name, color, delete. The order
    // is set on each host or folder, not here (Tony, 2026-12-04).
    Dialog {
        id: tagEditor
        property string name: ""
        readonly property var tag: backend.tags.find(t => t.name === name) || ({})
        readonly property bool builtin: tag.builtin === true
        function openFor(n) { name = n; nameEdit.text = n; open() }
        // A new name takes effect when the editor closes or Enter is pressed.
        function rename() {
            const t = nameEdit.text.trim()
            if (!builtin && t && t !== name && backend.saveTag(t, tag.color, name)) name = t
        }
        parent: Overlay.overlay
        x: Math.round((parent.width - width) / 2)
        y: Math.round((parent.height - height) / 2)
        width: Math.min(560, parent.width - 64)
        modal: true
        title: builtin ? qsTr("Connection type: %1").arg(name) : qsTr("Tag: %1").arg(name)
        onOpened: builtin ? tagPicker.forceActiveFocus() : nameEdit.forceActiveFocus()
        onAboutToHide: rename()
        ColumnLayout {
            anchors.fill: parent
            spacing: 12
            JiField {
                id: nameEdit
                Layout.fillWidth: true
                visible: !tagEditor.builtin
                placeholderText: qsTr("Tag name")
                onAccepted: tagEditor.rename()
            }
            Label {
                visible: tagEditor.builtin
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: theme.muted
                text: qsTr("A connection type keeps its name; only its color changes.")
            }
            SlotPicker {
                id: tagPicker
                Layout.fillWidth: true
                slot: tagEditor.tag.color || ""
                onChosen: s => backend.saveTag(tagEditor.name, s, tagEditor.name)
            }
            RowLayout {
                visible: !tagEditor.builtin
                Layout.fillWidth: true
                spacing: 8
                Item { Layout.fillWidth: true }
                JiButton {
                    text: qsTr("Delete tag…")
                    flat: true
                    onClicked: {
                        const name = tagEditor.name
                        tagEditor.close()
                        // "ALL HOSTS" stands out in the theme's accent (Tony, 2026-12-02).
                        const all = "<b><font color=\"" + theme.accent + "\">" + qsTr("ALL HOSTS") + "</font></b>"
                        confirmDialog.ask(qsTr("Delete the tag %1?").arg(name),
                                          qsTr("It comes off %1 and every folder that carries it. This can't be undone.").arg(all),
                                          qsTr("Delete tag"), () => backend.removeTag(name))
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }
                JiButton { text: qsTr("Done"); onClicked: tagEditor.close() }
            }
        }
    }

    // Export asks what goes in the file first.
    Dialog {
        id: exportDialog
        parent: Overlay.overlay
        x: Math.round((parent.width - width) / 2)
        y: Math.round((parent.height - height) / 2)
        width: Math.min(520, parent.width - 64)
        modal: true
        title: qsTr("Export to which format?")
        onOpened: onlyButton.forceActiveFocus()
        ColumnLayout {
            anchors.fill: parent
            spacing: 12
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: theme.muted
                text: qsTr("Passwords are never exported; they stay in this machine's keyring.")
            }
            Label { text: qsTr("Ji's own file"); color: theme.strongForeground }
            RowLayout {
                spacing: 8
                AccentButton {
                    id: onlyButton
                    text: qsTr("Connections only")
                    KeyNavigation.tab: allButton
                    onClicked: { exportDialog.close(); portal.saveFile("export", qsTr("Export Ji's connections"), "ji-connections.json") }
                }
                JiButton {
                    id: allButton
                    text: qsTr("Connections and settings")
                    KeyNavigation.tab: sshButton
                    onClicked: { exportDialog.close(); portal.saveFile("export-all", qsTr("Export Ji's connections and settings"), "ji-connections.json") }
                }
            }
            Label { text: qsTr("Standard files, for other apps"); color: theme.strongForeground }
            RowLayout {
                spacing: 8
                JiButton {
                    id: sshButton
                    text: qsTr("SSH config (SSH hosts)")
                    KeyNavigation.tab: rdpButton
                    onClicked: { exportDialog.close(); portal.saveFile("export-ssh", qsTr("Export the SSH hosts as an SSH config"), "ji-ssh-config") }
                }
                JiButton {
                    id: rdpButton
                    text: qsTr(".rdp files (RDP hosts)")
                    KeyNavigation.tab: cancelExport
                    ToolTip.visible: hovered || activeFocus
                    ToolTip.text: qsTr("One .rdp file per RDP host, into a folder you pick")
                    onClicked: { exportDialog.close(); portal.pickFolder("export-rdp", qsTr("Folder for the .rdp files")) }
                }
            }
            JiButton {
                id: cancelExport
                Layout.alignment: Qt.AlignRight
                text: qsTr("Cancel")
                flat: true
                KeyNavigation.tab: onlyButton
                onClicked: exportDialog.close()
            }
        }
    }

    // A new connections folder: take the current hosts there, or use what is there.
    Dialog {
        id: moveDialog
        property string folder: ""
        property var info: ({})
        parent: Overlay.overlay
        x: Math.round((parent.width - width) / 2)
        y: Math.round((parent.height - height) / 2)
        width: Math.min(560, parent.width - 64)
        modal: true
        title: qsTr("Use %1 for connections?").arg(folder)
        ColumnLayout {
            anchors.fill: parent
            spacing: 12
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: theme.foreground
                text: moveDialog.info.hasFile
                      ? qsTr("That folder already has Ji connections (%n hosts).", "", moveDialog.info.count || 0)
                      : qsTr("Move your %n hosts there? Ji then keeps them only there.", "", backend.hosts.length)
            }
            RowLayout {
                spacing: 8
                AccentButton {
                    visible: !moveDialog.info.hasFile
                    text: qsTr("Move them there")
                    onClicked: { backend.setConnectionsFolder(moveDialog.folder, "move"); moveDialog.close() }
                }
                AccentButton {
                    visible: moveDialog.info.hasFile === true
                    text: qsTr("Use the ones there")
                    onClicked: { backend.setConnectionsFolder(moveDialog.folder, "use"); moveDialog.close() }
                }
                JiButton {
                    visible: !moveDialog.info.hasFile
                    text: qsTr("Start empty there")
                    flat: true
                    onClicked: { backend.setConnectionsFolder(moveDialog.folder, "empty"); moveDialog.close() }
                }
                JiButton { text: qsTr("Cancel"); flat: true; onClicked: moveDialog.close() }
            }
        }
    }


    ColumnLayout {
        anchors.fill: parent
        anchors.topMargin: 20
        anchors.leftMargin: 20
        anchors.rightMargin: 20
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 12
            Label {
                text: qsTr("Settings")
                font.pixelSize: 22
                font.weight: Font.DemiBold
                color: theme.strongForeground
            }
            JiField {
                id: searchField
                Layout.fillWidth: true
                selectOnClick: true
                placeholderText: qsTr("Search settings")
                leftPadding: 40
                IconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    x: 4
                    iconName: "search"
                    tint: theme.muted
                    enabled: false
                }
                Keys.onEscapePressed: event => { if (text) { text = ""; event.accepted = true } else event.accepted = false }
            }
            JiButton { text: qsTr("Done"); flat: true; onClicked: root.done() }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 12

            // Bookmarks: a click scrolls the page to that section (Tony, 2026-12-04).
            SectionList {
                id: nav
                Layout.preferredWidth: 170
                Layout.fillHeight: true
                titles: root.sections.map(x => x.title)
                shown: root.shown
                current: pageView.current
                onPicked: i => pageView.jumpTo(i)
            }
            Rectangle { Layout.fillHeight: true; width: 1; color: theme.selection }

            SectionPage {
                id: pageView
                Layout.fillWidth: true
                Layout.fillHeight: true

                Section {
                    sectionIndex: 0; visible: root.shown.indexOf(0) >= 0
            RowLayout {
                Layout.topMargin: 8
                spacing: 4
                Label { text: qsTr("Tags"); font.pixelSize: 16; font.weight: Font.DemiBold; color: theme.strongForeground }
                IconButton {
                    implicitWidth: 28
                    implicitHeight: 28
                    padding: 6
                    iconName: "info"
                    tint: theme.muted
                    tip: qsTr("A host's first tag is its primary tag: it gives the host its color when it has none of its own, and it sorts and groups the Home tab under \"First tag\". Set the order on each host or folder by dragging its tags.")
                }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: theme.muted
                text: qsTr("Tag colors come from the current Omarchy theme, so they change when the theme does. Click a tag to change its name or its color.")
            }

            // The connection types, then your own tags: a dot in the tag's color
            // beside its name, in three columns. A click opens the tag's editor
            // (Tony, 2026-12-04: the long list with a palette under every tag kept growing).
            // The width of the longest tag name, for the columns below.
            Item {
                id: tagNameWidth
                visible: false
                readonly property real longest: Math.ceil(Math.max(0, ...backend.tags.map(t => metrics.advanceWidth(t.name))))
                FontMetrics { id: metrics; font: tagFontProbe.font }
                Label { id: tagFontProbe }
            }
            Repeater {
                model: [true, false]
                ColumnLayout {
                    id: tagGroup
                    required property bool modelData
                    readonly property var list: backend.tags.filter(t => (t.builtin === true) === modelData)
                    Layout.fillWidth: true
                    visible: list.length > 0
                    spacing: 4
                    Label {
                        text: tagGroup.modelData ? qsTr("Connection types") : qsTr("Your tags")
                        color: theme.muted
                        font.weight: Font.DemiBold
                        Layout.topMargin: 4
                    }
                    // Three columns of one fixed width in both groups, so they line up;
                    // down each column, then across, so the order reads like a list.
                    Grid {
                        id: tagGrid
                        // As wide as the longest tag name (both groups, so they line up), never past a third of the row.
                        readonly property real columnWidth: Math.min(Math.floor((tagGroup.width - 2 * columnSpacing) / 3),
                                                                     tagNameWidth.longest + 8 + 10 + 8 + 16)
                        Layout.fillWidth: true
                        flow: Grid.TopToBottom
                        // The connection types in one row (Tony, 2026-12-04); your tags in three columns.
                        rows: tagGroup.modelData ? 1 : Math.max(1, Math.ceil(tagGroup.list.length / 3))
                        columnSpacing: 12
                        Repeater {
                            model: tagGroup.list
                            ItemDelegate {
                                required property var modelData
                                width: tagGrid.columnWidth
                                leftPadding: 8
                                topPadding: 4
                                bottomPadding: 4
                                contentItem: Row {
                                    spacing: 8
                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 10; height: 10; radius: 5
                                        color: win.slotColor(modelData.color)
                                    }
                                    Label {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: tagGrid.columnWidth - 8 - 8 - 10 - 8
                                        text: modelData.name
                                        elide: Text.ElideRight
                                        color: theme.foreground
                                    }
                                }
                                onClicked: tagEditor.openFor(modelData.name)
                            }
                        }
                    }
                }
            }

            // New tag: a button that reveals the name, the palette and Add (Tony, 2026-12-04).
            JiButton {
                id: newTagButton
                visible: !newTagForm.visible
                text: qsTr("New tag")
                onClicked: {
                    newTag.text = ""
                    newTagForm.slot = "accent"
                    newTagForm.visible = true
                    newTag.forceActiveFocus()
                }
            }
            ColumnLayout {
                id: newTagForm
                property string slot: "accent"
                readonly property string name: newTag.text.trim()
                readonly property bool taken: backend.tags.some(t => t.name === name)
                function add() {
                    if (!name || taken) return
                    backend.saveTag(name, slot)
                    visible = false
                    newTagButton.forceActiveFocus()
                }
                function cancel() { visible = false; newTagButton.forceActiveFocus() }
                visible: false
                Layout.fillWidth: true
                spacing: 10
                JiField {
                    id: newTag
                    Layout.fillWidth: true
                    placeholderText: qsTr("New tag")
                    onAccepted: newTagForm.add()
                    Keys.onEscapePressed: newTagForm.cancel()
                }
                Label {
                    visible: newTagForm.taken
                    color: theme.muted
                    text: qsTr("There is already a tag with that name.")
                }
                SlotPicker {
                    Layout.fillWidth: true
                    slot: newTagForm.slot
                    onChosen: s => newTagForm.slot = s
                }
                RowLayout {
                    spacing: 8
                    JiButton {
                        text: qsTr("Add")
                        enabled: newTagForm.name !== "" && !newTagForm.taken
                        onClicked: newTagForm.add()
                    }
                    JiButton { text: qsTr("Cancel"); flat: true; onClicked: newTagForm.cancel() }
                }
            }

                    Item { implicitHeight: 24 }
                }
                Section {
                    sectionIndex: 1; visible: root.shown.indexOf(1) >= 0
            Label { text: qsTr("Host colors and tiles"); font.pixelSize: 16; font.weight: Font.DemiBold; color: theme.strongForeground; Layout.topMargin: 16 }
            RowLayout {
                Layout.fillWidth: true
                Label { Layout.fillWidth: true; text: qsTr("Host color from"); color: theme.foreground }
                ComboBox {
                    readonly property var choices: ["type", "folder", "firsttag", "env"]
                    Layout.preferredWidth: 240
                    model: choices.map(c => win.colorFromName(c))
                    currentIndex: Math.max(0, choices.indexOf(win.appColorFrom))
                    onActivated: backend.setSetting("hostColorFrom", choices[currentIndex])
                }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: theme.muted
                text: qsTr("The app's choice. A folder can choose otherwise for its hosts, and a host for itself; the nearest choice wins. With nothing to go by (no folder color, no tag), a host takes its connection type's color.")
            }
            Label { text: qsTr("Environment tags"); color: theme.foreground; Layout.topMargin: 4 }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: theme.muted
                text: qsTr("The tags that name an environment, for \"Environment tag\": a host takes the color of the first one it carries.")
            }
            Flow {
                Layout.fillWidth: true
                spacing: 6
                Repeater {
                    model: backend.tags.filter(t => t.builtin !== true)
                    TagChip {
                        readonly property var env: backend.settings.envTags || []
                        name: modelData.name
                        slot: modelData.color
                        selected: env.indexOf(modelData.name) >= 0
                        onClicked: {
                            const list = env.slice()
                            const i = list.indexOf(modelData.name)
                            if (i >= 0) list.splice(i, 1); else list.push(modelData.name)
                            backend.setSetting("envTags", list)
                        }
                    }
                }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: theme.muted
                text: qsTr("The color shows on the sidebar, the Home tiles, the tabs and a host's details.")
            }
            RowLayout {
                Layout.fillWidth: true
                Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: qsTr("When a tile flips to its details on hover (Space flips the selected tile)"); color: theme.foreground }
                ComboBox {
                    readonly property var choices: [0, 250, 500, 1000, -1]
                    Layout.preferredWidth: 240
                    model: [qsTr("At once"), qsTr("After a quarter second (default)"), qsTr("After half a second"), qsTr("After a second"), qsTr("Never")]
                    currentIndex: Math.max(0, choices.indexOf(backend.settings.tileFlipDelay === undefined ? 250 : backend.settings.tileFlipDelay))
                    onActivated: backend.setSetting("tileFlipDelay", choices[currentIndex])
                }
            }
            RowLayout {
                Layout.fillWidth: true
                Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: qsTr("How fast a tile flips"); color: theme.foreground }
                ComboBox {
                    readonly property var choices: [0, 150, 260, 500]
                    Layout.preferredWidth: 240
                    model: [qsTr("No animation"), qsTr("Fast"), qsTr("Normal (default)"), qsTr("Slow")]
                    currentIndex: Math.max(0, choices.indexOf(backend.settings.tileFlipSpeed === undefined ? 260 : backend.settings.tileFlipSpeed))
                    onActivated: backend.setSetting("tileFlipSpeed", choices[currentIndex])
                }
            }

                    Item { implicitHeight: 24 }
                }
                Section {
                    sectionIndex: 2; visible: root.shown.indexOf(2) >= 0
            Label { text: qsTr("Sessions"); font.pixelSize: 16; font.weight: Font.DemiBold; color: theme.strongForeground; Layout.topMargin: 16 }
            RowLayout {
                Layout.fillWidth: true
                Label { Layout.fillWidth: true; text: qsTr("Connect opens a host"); color: theme.foreground }
                ComboBox {
                    Layout.preferredWidth: 240
                    // 0.7 had this for SSH only ("sshOpenIn"); it still counts until this is set.
                    readonly property string value: backend.settings.openIn || backend.settings.sshOpenIn || "tab"
                    model: [qsTr("In a tab here"), qsTr("Popped out")]
                    currentIndex: value === "window" ? 1 : 0
                    onActivated: backend.setSetting("openIn", currentIndex === 1 ? "window" : "tab")
                }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: theme.muted
                text: qsTr("A host can choose otherwise in its own settings, and its menu always offers both.")
            }

            // Pop out: a Ji window (default) or an external app (Tony, 2026-12-02).
            RowLayout {
                Layout.fillWidth: true
                spacing: 4
                Label { Layout.fillWidth: true; text: qsTr("Pop out to"); color: theme.foreground }
                IconButton {
                    implicitWidth: 28; implicitHeight: 28; padding: 6
                    iconName: "info"
                    tint: theme.muted
                    tip: qsTr("A Ji window looks like the rest of Ji, follows the theme and your workspace layout (tile, slide or float) like any window, and keeps Ji's options for the host; it closes when Ji quits. An external app keeps running after Ji quits and has all of its own features, but it uses its own settings and its own look. A session already open in Ji always pops out to a Ji window.")
                }
                ComboBox {
                    Layout.preferredWidth: 240
                    model: [qsTr("A Ji window"), qsTr("An external app")]
                    currentIndex: backend.settings.popOutTo === "external" ? 1 : 0
                    onActivated: backend.setSetting("popOutTo", currentIndex === 1 ? "external" : "ji")
                }
            }
            RowLayout {
                Layout.fillWidth: true
                visible: backend.settings.popOutTo === "external"
                Label { Layout.fillWidth: true; text: qsTr("External app"); color: theme.foreground }
                ComboBox {
                    Layout.preferredWidth: 240
                    model: [qsTr("Default system app"), qsTr("Custom")]
                    currentIndex: backend.settings.externalApp === "custom" ? 1 : 0
                    onActivated: backend.setSetting("externalApp", currentIndex === 1 ? "custom" : "default")
                }
            }
            Label {
                Layout.fillWidth: true
                visible: backend.settings.popOutTo === "external"
                wrapMode: Text.Wrap
                color: theme.muted
                text: backend.settings.externalApp === "custom"
                      ? qsTr("Your own command for each type. {host}, {port}, {user}, {target} (user@host) and {name} are filled in. A type left empty uses the default app.")
                      : qsTr("The defaults: your terminal (through xdg-terminal-exec) for SSH, FreeRDP for RDP, Remote Viewer for VNC.")
            }
            Repeater {
                model: backend.settings.popOutTo === "external" && backend.settings.externalApp === "custom"
                       ? [{ key: "ssh", label: "SSH", hint: "kitty ssh -p {port} {target}" },
                          { key: "rdp", label: "RDP", hint: "remmina -c rdp://{target}:{port}" },
                          { key: "vnc", label: "VNC", hint: "vncviewer {host}::{port}" }] : []
                RowLayout {
                    Layout.fillWidth: true
                    Label { text: modelData.label; color: theme.foreground; Layout.preferredWidth: 48 }
                    JiField {
                        Layout.fillWidth: true
                        font.family: "monospace"
                        text: (backend.settings.customApps || {})[modelData.key] || ""
                        placeholderText: modelData.hint
                        onEditingFinished: {
                            const apps = Object.assign({}, backend.settings.customApps || {})
                            if (text.trim() === (apps[modelData.key] || "")) return
                            apps[modelData.key] = text.trim()
                            backend.setSetting("customApps", apps)
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    color: theme.foreground
                    text: qsTr("Ctrl+V (and Super+V) pastes in SSH sessions. Turn off to send Ctrl+V to the remote program, such as vim's block select; Ctrl+Shift+V still pastes.")
                }
                Switch {
                    checked: backend.settings.ctrlVPastes !== false
                    onToggled: backend.setSetting("ctrlVPastes", checked)
                }
            }

            Label { text: qsTr("Remote Desktop"); font.pixelSize: 16; font.weight: Font.DemiBold; color: theme.strongForeground; Layout.topMargin: 16 }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: theme.muted
                text: qsTr("FreeRDP options every RDP host gets. A host's own options come after these.")
            }
            JiField {
                id: rdpField
                Layout.fillWidth: true
                font.family: "monospace"
                text: backend.settings.rdpOptions
                placeholderText: qsTr("Default FreeRDP options")
                onEditingFinished: if (text !== backend.settings.rdpOptions) backend.setSetting("rdpOptions", text)
            }
            Label {
                Layout.fillWidth: true
                Layout.topMargin: 8
                wrapMode: Text.Wrap
                color: theme.foreground
                text: qsTr("How long to wait for a slow machine to set up its desktop after the login. Machines that were asleep or are starting a fresh session can need longer.")
            }
            Flow {
                Layout.fillWidth: true
                spacing: 6
                Repeater {
                    // 0 keeps FreeRDP's own wait.
                    model: [0, 10, 20, 30, 45, 60]
                    JiButton {
                        required property int modelData
                        text: modelData === 0 ? qsTr("FreeRDP's default") : qsTr("%1 seconds").arg(modelData)
                        checkable: true
                        checked: (backend.settings.rdpWaitSeconds || 0) === modelData
                        highlighted: checked
                        flat: !checked
                        onClicked: backend.setSetting("rdpWaitSeconds", modelData)
                    }
                }
            }

                    Item { implicitHeight: 24 }
                }
                Section {
                    sectionIndex: 3; visible: root.shown.indexOf(3) >= 0
            Label { text: qsTr("Tabs and tiles"); font.pixelSize: 16; font.weight: Font.DemiBold; color: theme.strongForeground; Layout.topMargin: 16 }
            RowLayout {
                Layout.fillWidth: true
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    color: theme.foreground
                    text: qsTr("Tabs and tiles share one order: moving a tab moves its tile, and swapping tiles swaps their tabs.")
                }
                Switch {
                    checked: backend.settings.sharedOrder !== false
                    onToggled: backend.setSetting("sharedOrder", checked)
                }
            }
            RowLayout {
                Layout.fillWidth: true
                Label { Layout.fillWidth: true; text: qsTr("A new session's tile"); color: theme.foreground }
                ComboBox {
                    Layout.preferredWidth: 240
                    model: [qsTr("Splits the current tile"), qsTr("Splits the last tile")]
                    currentIndex: backend.settings.newTile === "end" ? 1 : 0
                    onActivated: backend.setSetting("newTile", currentIndex === 1 ? "end" : "dwindle")
                }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: theme.muted
                text: qsTr("The keys for moving, resizing and going between tiles are under Keyboard.")
            }

                    Item { implicitHeight: 24 }
                }
                Section {
                    sectionIndex: 4; visible: root.shown.indexOf(4) >= 0
            Label { text: qsTr("Keyboard"); font.pixelSize: 16; font.weight: Font.DemiBold; color: theme.strongForeground; Layout.topMargin: 16 }
            RowLayout {
                Layout.fillWidth: true
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    color: theme.foreground
                    text: qsTr("Every key can be changed: pick a key (click it, or Tab to it and press Enter), then press the new keys. Esc cancels. Keys after the · are fixed second keys. F keys aren't used.")
                }
                JiButton { text: qsTr("Keyboard shortcuts"); onClicked: root.helpRequested() }
            }
            Repeater {
                model: win.keyActions
                ColumnLayout {
                    id: keyRow
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    spacing: 0
                    Label {
                        visible: keyRow.index === 0 || win.keyActions[keyRow.index - 1].group !== keyRow.modelData.group
                        Layout.topMargin: 12
                        text: keyRow.modelData.group === "app" ? qsTr("Anywhere") : keyRow.modelData.group === "host" ? qsTr("Hosts and folders") : qsTr("Sessions")
                        font.weight: Font.DemiBold
                        color: theme.strongForeground
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Label {
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            color: theme.foreground
                            text: keyRow.modelData.label + ((keyRow.modelData.also || []).length
                                  ? "   · " + keyRow.modelData.also.map(k => Keymap.display(k)).join("  ") : "")
                        }
                        KeyCapture {
                            visible: !keyRow.modelData.mods
                            sequence: win.keys[keyRow.modelData.id].main
                            onCaptured: seq => root.askKey(keyRow.modelData, seq)
                        }
                        ComboBox {
                            visible: !!keyRow.modelData.mods
                            Layout.preferredWidth: 200
                            readonly property var choices: ["Ctrl+Shift", "Ctrl+Alt", "Alt+Shift", "Ctrl+Shift+Alt"]
                            model: choices.map(c => Keymap.display(c) + " + " + qsTr("arrows"))
                            readonly property int saved: Math.max(0, choices.indexOf(win.keys[keyRow.modelData.id].main))
                            currentIndex: saved
                            // The box shows what is saved: after Cancel on the prompt it goes back.
                            onActivated: {
                                const pick = choices[currentIndex]
                                currentIndex = Qt.binding(() => saved)
                                root.askKey(keyRow.modelData, pick)
                            }
                        }
                        JiButton {
                            text: qsTr("Reset")
                            flat: true
                            enabled: win.keys[keyRow.modelData.id].main !== (keyRow.modelData.key || keyRow.modelData.mods)
                            onClicked: root.askKey(keyRow.modelData, "")
                        }
                    }
                }
            }

                    Item { implicitHeight: 24 }
                }
                Section {
                    sectionIndex: 5; visible: root.shown.indexOf(5) >= 0
            Label { text: qsTr("Connections"); font.pixelSize: 16; font.weight: Font.DemiBold; color: theme.strongForeground; Layout.topMargin: 16 }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: theme.foreground
                text: qsTr("Hosts, folders, tags and settings live in %1. A synced folder (such as OpenCloud) shares them between machines. Passwords stay in each machine's keyring.").arg(backend.storePath)
            }
            RowLayout {
                Layout.fillWidth: true
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    color: theme.foreground
                    text: qsTr("Share these settings through the connections folder too (otherwise they stay on this machine)")
                }
                Switch {
                    checked: backend.settings.shareSettings === true
                    onToggled: backend.setSetting("shareSettings", checked)
                }
            }
            RowLayout {
                spacing: 8
                JiButton { text: qsTr("Change folder…"); onClicked: portal.pickFolder("connections", qsTr("Folder for Ji's connections")) }
                JiButton { text: qsTr("Import…"); flat: true; onClicked: portal.openFile("import", qsTr("Import hosts from a Ji file, an SSH config or an .rdp file")) }
                JiButton { text: qsTr("Import ~/.ssh/config"); flat: true; onClicked: backend.importFrom(backend.sshConfigPath()) }
                JiButton { text: qsTr("Export…"); flat: true; onClicked: exportDialog.open() }
            }
            Label { text: qsTr("History"); font.pixelSize: 16; font.weight: Font.DemiBold; color: theme.strongForeground; Layout.topMargin: 16 }
            RowLayout {
                Layout.fillWidth: true
                Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: qsTr("Keep history: sessions per host"); color: theme.foreground }
                ComboBox {
                    readonly property var choices: [10, 25, 50, 100]
                    Layout.preferredWidth: 240
                    model: [qsTr("The last 10"), qsTr("The last 25 (default)"), qsTr("The last 50"), qsTr("The last 100")]
                    currentIndex: Math.max(0, choices.indexOf(backend.settings.keepHistory || 25))
                    onActivated: backend.setSetting("keepHistory", choices[currentIndex])
                }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: theme.muted
                text: qsTr("History stays on this machine. A smaller number drops the oldest sessions at once.")
            }
            RowLayout {
                spacing: 8
                JiButton {
                    text: qsTr("Clear all history…"); flat: true
                    onClicked: confirmDialog.ask(qsTr("Clear all history?"), qsTr("Every session recorded for every host goes. This can't be undone."),
                                                 qsTr("Clear all history"), () => backend.clearHistory(""))
                }
            }
                    Item { implicitHeight: 24 }
                }
                Section {
                    sectionIndex: 6; visible: root.shown.indexOf(6) >= 0
            Label { text: qsTr("Help"); font.pixelSize: 16; font.weight: Font.DemiBold; color: theme.strongForeground }
            Paragraph { text: qsTr("On Home and a folder's dashboard, click a tile or a host to connect. Right-click it, or use its ⋯, for everything else: its dashboard, fullscreen, pop out, edit, move, delete.") }
            Paragraph { text: qsTr("In the sidebar, click a host to see its dashboard and double-click it to connect. Star a host to keep it on the collapsed sidebar. Drag hosts and folders to move them.") }
            Paragraph { text: qsTr("Sessions open in tabs, or side by side as tiles. Pop out moves a session to its own window, and Pop in brings it back. Fullscreen gives a session the whole screen; Super+B shows the controls over it.") }
            Paragraph { text: qsTr("Options: each host has one options line. The buttons above it add or take out the common ones; anything else can be typed.") }
            RowLayout {
                Layout.fillWidth: true
                Paragraph { text: qsTr("Every keyboard shortcut, also with ? outside a session.") }
                JiButton { text: qsTr("Keyboard shortcuts"); onClicked: root.helpRequested() }
            }
            RowLayout {
                Layout.fillWidth: true
                Paragraph { text: qsTr("The manual covers everything, with examples of common options and an FAQ.") }
                JiButton { text: qsTr("Open the manual"); onClicked: root.manualRequested("") }
            }
                    Item { implicitHeight: 24 }
                }
                Section {
                    sectionIndex: 7; visible: root.shown.indexOf(7) >= 0
            RowLayout {
                spacing: 16
                JiMark { size: 72 }
                ColumnLayout {
                    spacing: 2
                    Label { text: "Ji"; font.pixelSize: 26; font.weight: Font.DemiBold; color: theme.strongForeground }
                    Label { text: qsTr("Version %1").arg(Qt.application.version); color: theme.muted }
                }
            }
            // The same About as Omadjinn's (Tony, 2026-12-04): links, a few words from the developer.
            Flow {
                Layout.fillWidth: true
                spacing: 18
                Link { text: qsTr("Suggestions?"); url: "https://github.com/tonyfarson/ji/discussions" }
                Link { text: qsTr("Bugs?"); url: "https://github.com/tonyfarson/ji/issues/new?labels=bug" }
                Link { text: qsTr("Buy me a coffee"); url: "https://www.buymeacoffee.com/tonyfarson" }
            }
            Rectangle { Layout.fillWidth: true; height: 1; color: theme.selection }
            Paragraph { text: qsTr("A remote desktop and SSH manager for Omarchy. Ji (几) means \"table\".") }
            Paragraph { text: qsTr("Ji was built by Tony Farson. I'm a US Navy (Hospital Corpsman) veteran, and my post military career spans 25 years in Information Technology, infrastructure, support, project management, customer success, and now software development and release management. I'm in the middle of my next career pivot into AI solutions with an emphasis on building trust through observability, governance, and compliance.") }
            Paragraph { text: qsTr("I use local and frontier models in all aspects of my professional work and my tinkering projects. I design, drive, test, and QA. I dabble in code but let AI do the heavy lifting. Ji is one such project. I hope you enjoy it.") }
            // Whole sentences as links, so each language keeps its own word order.
            Link { text: qsTr("Learn more about Ji"); url: "https://github.com/tonyfarson/ji" }
            Link { text: qsTr("Learn more about me"); url: "https://farsononline.com" }
            Label {
                text: qsTr("Read the manual")
                color: theme.accent
                font.underline: manualMouse.containsMouse || activeFocus
                activeFocusOnTab: true
                Keys.onReturnPressed: root.manualRequested("")
                Keys.onSpacePressed: root.manualRequested("")
                MouseArea { id: manualMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.manualRequested("") }
            }
            Paragraph { text: qsTr("MIT License. © 2026 Tony Farson."); Layout.topMargin: 8 }
            Label { Layout.fillWidth: true; wrapMode: Text.Wrap; color: theme.muted; text: qsTr("Built with Qt, FreeRDP, libvncclient (LibVNCServer) and QMLTermWidget, and drawn in the colors of your Omarchy theme.") }
                    Item { implicitHeight: 24 }
                }
            }
        }
    }
}
