import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Add or change a machine. Nothing is written until Save.
Item {
    id: root
    property var host: ({})
    property bool active: false
    signal saved(string id)
    signal canceled()

    property var tags: []
    property string colorSlot: ""
    property string colorFrom: ""       // "" inherits (layered settings)
    // RDP display: resolution, scaling and remote text size, as choices.
    property string rdpResolution: "window"
    property string rdpScaling: "fit"
    property int rdpTextScale: 100

    readonly property var protocols: ["ssh", "rdp", "vnc", "spice"]
    // New SSH hosts can get the user's public key right after saving.
    property var publicKeys: []
    property bool favorite: false
    // The sections, as in Settings: the list on the left picks one, the search
    // box narrows the list (uniform layout, Tony 2026-12-03).
    readonly property var sections: [
        { title: qsTr("Connection"), words: "type ssh rdp vnc spice name address host ip port user folder connect tab popped key password keyring favorite star" },
        { title: qsTr("Tags"), words: "tags tag primary" },
        { title: qsTr("Color"), words: "color colour inherit picked" },
        { title: qsTr("Display"), words: "display resolution size scaling fit stretch text", rdpOnly: true },
        { title: qsTr("Options"), words: "options ssh freerdp vnc agent x11 compress jump keep alive quality compression view only" },
        { title: qsTr("Notes"), words: "notes text" }
    ]
    readonly property var shownSections: {
        const q = editorSearch.text.trim().toLowerCase()
        const out = []
        sections.forEach((s, i) => {
            if (s.rdpOnly && protocolBox.currentIndex !== 1) return
            if (!q || (s.title + " " + s.words).toLowerCase().indexOf(q) >= 0) out.push(i)
        })
        return out
    }
    // A new search shows the page from its first matching section.
    onShownSectionsChanged: Qt.callLater(pageView.toTop)
    // SSH, RDP and VNC passwords go to the keyring on Save, never into hosts.json.
    readonly property bool takesPassword: protocolBox.currentIndex <= 2

    // Everything the editor holds, as one string, to compare with what was loaded.
    function snapshot() {
        return JSON.stringify([nameField.text, addressField.text, protocolBox.currentIndex, portField.text, userField.text,
                               optionsField.text, notesField.text, tags, colorFrom, colorSlot, tagField.text, folderBox.editText,
                               openInBox.currentIndex, rdpResolution, rdpScaling, rdpTextScale, rdpWidthField.text,
                               rdpHeightField.text, copyKeyBox.checked, favorite, passwordField.text !== ""])
    }
    property string loadedState: ""
    readonly property bool dirty: active && loadedState !== "" && snapshot() !== loadedState
    function load() {
        nameField.text = host.name || ""
        Qt.callLater(pageView.toTop)
        favorite = host.favorite === true
        passwordField.text = host.oncePassword || ""   // a quick connection being saved
        passwordField.saved = host.id ? backend.hasPassword(host.id) : false
        addressField.text = host.address || ""
        protocolBox.currentIndex = Math.max(0, protocols.indexOf(host.protocol || "ssh"))
        portField.text = String(host.port || backend.defaultPort(protocols[protocolBox.currentIndex]))
        userField.text = host.user || ""
        optionsField.text = host.options || ""
        notesField.text = host.notes || ""
        tags = (host.tags || []).slice()
        // 0.7 hosts kept their own color in "color", which counted when the app said "host".
        const legacy = !host.colorFrom && backend.settings.hostColorFrom === "host" && host.color
        colorFrom = host.colorFrom || (legacy ? (host.color === "folder" ? "folder" : "pick") : "")
        colorSlot = colorFrom === "pick" ? (host.color || "") : ""
        tagField.text = ""
        editorSearch.text = ""
        folderBox.editText = host.folder || ""
        openInBox.currentIndex = host.openIn === "tab" ? 1 : host.openIn === "window" ? 2 : 0
        rdpResolution = host.rdpResolution || "window"
        rdpScaling = host.rdpScaling || "fit"
        rdpTextScale = host.rdpTextScale || 100
        publicKeys = backend.publicKeys()
        copyKeyBox.checked = false
        keyBox.currentIndex = 0
        rdpWidthField.text = host.rdpWidth ? String(host.rdpWidth) : ""
        rdpHeightField.text = host.rdpHeight ? String(host.rdpHeight) : ""
        nameField.forceActiveFocus()
        loadedState = snapshot()
    }
    onActiveChanged: if (active) load(); else loadedState = ""
    onHostChanged: if (active) load()

    // The options shortcuts: whether one is in the line, and adding or taking it out.
    function words(text) { return text.trim().split(/\s+/).filter(w => w !== "") }
    function hasOption(text, o) {
        const w = words(text)
        for (let i = 0; i < w.length; ++i)
            if (w[i] === o.flag && (!o.value || w[i + 1] === o.value)) return true
        return false
    }
    // Adding appends and taking out cuts only that option, so quoted words
    // elsewhere in the line are left exactly as typed.
    function escaped(t) { return t.replace(/[.*+?^${}()|[\]\\]/g, "\\$&") }
    function toggleOption(o) {
        const text = optionsField.text
        if (hasOption(text, o)) {
            const value = o.value === undefined ? "" : o.value ? "\\s+" + escaped(o.value) : "(\\s+\\S+)?"
            const re = new RegExp("(^|\\s)" + escaped(o.flag) + value + "(?=\\s|$)")
            optionsField.text = text.replace(re, "").replace(/\s{2,}/g, " ").trim()
            return
        }
        const add = o.value ? o.flag + " " + o.value : o.flag
        optionsField.text = (text.trim() ? text.trim() + " " : "") + add + (o.value === "" ? " " : "")
        // A jump host needs its name typed: the cursor goes after the flag.
        if (o.value === "") { optionsField.forceActiveFocus(); optionsField.cursorPosition = optionsField.length }
    }
    function cancel() {
        if (!dirty) { root.canceled(); return }
        confirmDialog.ask(qsTr("Discard changes?"), qsTr("Your changes to this host aren't saved."),
                          qsTr("Discard"), () => root.canceled(), qsTr("Keep editing"))
    }
    function setFolder(path) { folderBox.editText = path }

    function addTag(t) {
        t = t.trim()
        if (t && tags.indexOf(t) < 0) tags = tags.concat([t])
        tagField.text = ""
    }

    function save() {
        if (tagField.text.trim()) addTag(tagField.text)
        const id = backend.saveHost({
            id: host.id || "",
            name: nameField.text,
            address: addressField.text,
            protocol: protocols[protocolBox.currentIndex],
            port: parseInt(portField.text) || 0,
            user: userField.text,
            tags: tags,
            color: colorFrom === "pick" ? colorSlot : "",
            colorFrom: colorFrom,
            options: optionsField.text,
            notes: notesField.text,
            folder: folderBox.editText.trim(),
            openIn: ["", "tab", "window"][openInBox.currentIndex],
            rdpResolution: rdpResolution,
            rdpWidth: parseInt(rdpWidthField.text) || 0,
            rdpHeight: parseInt(rdpHeightField.text) || 0,
            rdpScaling: rdpScaling,
            rdpTextScale: rdpTextScale,
            lastUsed: host.lastUsed || "",
            favorite: root.favorite
        })
        if (!id) return
        if (takesPassword && passwordField.text !== "") backend.storePassword(id, passwordField.text)
        passwordField.text = ""
        const copyKey = copyKeyRow.visible && copyKeyBox.checked ? publicKeys[keyBox.currentIndex] : ""
        root.saved(id)
        // ssh-copy-id opens in a tab, where the server's password is typed once.
        if (copyKey) win.copyKeyTo(backend.host(id), copyKey)
    }

    Shortcut { sequence: "Ctrl+S"; enabled: root.active; context: Qt.ApplicationShortcut; onActivated: root.save() }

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

        // Title, favorite star and the search box on one line, as Settings has.
        RowLayout {
            Layout.fillWidth: true
            spacing: 12
            Label {
                text: root.host.id ? qsTr("Edit host") : qsTr("New host")
                font.pixelSize: 22
                font.weight: Font.DemiBold
                color: theme.strongForeground
            }
            IconButton {
                id: favoriteButton
                iconName: root.favorite ? "starred" : "star"
                tint: root.favorite ? theme.accent : theme.foreground
                tip: root.favorite ? qsTr("Remove from favorites") : qsTr("Add to favorites")
                onClicked: root.favorite = !root.favorite
            }
            JiField {
                id: editorSearch
                Layout.fillWidth: true
                selectOnClick: true
                placeholderText: qsTr("Search this host's settings")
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

            EditorSection { title: qsTr("Connection"); sectionIndex: 0; visible: root.shownSections.indexOf(0) >= 0; words: "type ssh rdp vnc spice name address host ip port user folder connect tab popped key password keyring"
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                ComboBox {
                    id: protocolBox
                    Layout.preferredWidth: 140
                    model: ["SSH", "RDP", "VNC", "Spice"]
                    onActivated: portField.text = String(backend.defaultPort(root.protocols[currentIndex]))
                }
                JiField {
                    id: nameField
                    Layout.fillWidth: true
                    placeholderText: qsTr("Name")
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                JiField {
                    id: addressField
                    Layout.fillWidth: true
                    placeholderText: qsTr("Address (host name or IP)")
                    onAccepted: root.save()
                }
                JiField {
                    id: portField
                    Layout.preferredWidth: 100
                    placeholderText: qsTr("Port")
                    validator: IntValidator { bottom: 1; top: 65535 }
                    inputMethodHints: Qt.ImhDigitsOnly
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                JiField {
                    id: userField
                    Layout.fillWidth: true
                    placeholderText: qsTr("User (optional)")
                }
                JiField {
                    id: passwordField
                    // Whether the keyring already holds one, read when the editor opens.
                    property bool saved: false
                    visible: root.takesPassword
                    Layout.fillWidth: true
                    echoMode: TextInput.Password
                    placeholderText: saved ? qsTr("Password saved (type to change)") : qsTr("Password (saved in the keyring)")
                    ToolTip.visible: hovered
                    ToolTip.text: qsTr("Saved in the desktop keyring when you save the host, never in Ji's host file")
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                IconButton {
                    iconName: "folder-plus"
                    tip: qsTr("New folder")
                    onClicked: win.newFolderForEditor(folderBox.editText.trim())
                }
                ComboBox {
                    id: folderBox
                    Layout.fillWidth: true
                    editable: true
                    model: [""].concat(backend.folders.map(f => f.path))
                    displayText: editText === "" ? qsTr("No folder") : editText
                    ToolTip.visible: hovered
                    ToolTip.text: qsTr("Folder: pick one, or type a new path like Lab/Servers")
                    // A click in the text opens the list too, not only the arrow.
                    Connections {
                        target: folderBox.contentItem
                        function onReleased() { if (!folderBox.popup.visible) folderBox.popup.open() }
                    }
                }
                ComboBox {
                    id: openInBox
                    // SSH, RDP and VNC open in a tab or popped out (Spice always opens outside).
                    visible: protocolBox.currentIndex <= 2
                    Layout.preferredWidth: 220
                    model: [qsTr("Connect: app default"), qsTr("Connect in a tab"), qsTr("Connect popped out")]
                }
            }

            // A new SSH host: copy a public key to it after saving (off by default).
            RowLayout {
                id: copyKeyRow
                Layout.fillWidth: true
                visible: !root.host.id && protocolBox.currentIndex === 0 && root.publicKeys.length > 0
                CheckBox {
                    id: copyKeyBox
                    text: root.publicKeys.length === 1
                          ? qsTr("Copy my key (%1) to this server after saving").arg(root.publicKeys[0].split("/").pop())
                          : qsTr("Copy my key to this server after saving")
                }
                ComboBox {
                    id: keyBox
                    visible: root.publicKeys.length > 1
                    enabled: copyKeyBox.checked
                    Layout.preferredWidth: 220
                    model: root.publicKeys.map(k => k.split("/").pop())
                }
                Item { Layout.fillWidth: true }
            }

            }
            EditorSection { title: qsTr("Tags"); sectionIndex: 1; visible: root.shownSections.indexOf(1) >= 0; words: "tags tag primary"
            // Tags: type and press Enter, or pick a known one.
            // Drag a chip to reorder; the first tag is the host's primary tag.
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
                // Backspace in an empty field takes the last tag off.
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Backspace && text === "" && root.tags.length) {
                        root.tags = root.tags.slice(0, -1)
                        event.accepted = true
                    }
                }
            }
            Flow {
                Layout.fillWidth: true
                spacing: 6
                readonly property var unused: backend.tags.filter(t => root.tags.indexOf(t.name) < 0)
                visible: unused.length > 0
                Repeater {
                    model: parent.unused
                    TagChip {
                        name: "+ " + modelData.name
                        slot: modelData.color
                        opacity: 0.7
                        onClicked: root.addTag(modelData.name)
                    }
                }
            }

            }
            EditorSection { title: qsTr("Color"); sectionIndex: 2; visible: root.shownSections.indexOf(2) >= 0; words: "color colour inherit picked"
            ColorFromPicker {
                Layout.fillWidth: true
                Layout.topMargin: 6
                from: root.colorFrom
                slot: root.colorSlot
                inherited: win.inheritedColorFrom(folderBox.editText.trim())
                onEdited: (f, s) => { root.colorFrom = f; root.colorSlot = s }
            }

            }
            EditorSection { title: qsTr("Display"); sectionIndex: 3; visible: root.shownSections.indexOf(3) >= 0; words: "display resolution size scaling fit stretch text"; available: protocolBox.currentIndex === 1
            // How an RDP desktop is drawn inside Ji: clickable choices, no FreeRDP options.
            ColumnLayout {
                Layout.fillWidth: true
                Layout.topMargin: 6
                spacing: 4
                visible: protocolBox.currentIndex === 1

                Label { text: qsTr("Resolution"); color: theme.foreground }
                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    Repeater {
                        model: [{ key: "window", text: qsTr("Follow Ji's window") },
                                { key: "screen", text: qsTr("Match this screen") },
                                { key: "custom", text: qsTr("Custom size") }]
                        JiButton {
                            required property var modelData
                            text: modelData.text
                            checkable: true
                            checked: root.rdpResolution === modelData.key
                            highlighted: checked
                            flat: !checked
                            onClicked: root.rdpResolution = modelData.key
                        }
                    }
                }
                RowLayout {
                    visible: root.rdpResolution === "custom"
                    spacing: 6
                    JiField { id: rdpWidthField; implicitWidth: 100; placeholderText: qsTr("Width"); inputMethodHints: Qt.ImhDigitsOnly; validator: IntValidator { bottom: 200; top: 8192 } }
                    Label { text: "×"; color: theme.foreground }
                    JiField { id: rdpHeightField; implicitWidth: 100; placeholderText: qsTr("Height"); inputMethodHints: Qt.ImhDigitsOnly; validator: IntValidator { bottom: 200; top: 8192 } }
                    Label { text: qsTr("pixels"); color: theme.muted }
                }
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    color: theme.muted
                    font.pixelSize: 12
                    text: qsTr("Some machines (such as KDE desktops) always send their own size; then the scaling below decides how it fits.")
                }

                Label { text: qsTr("Scaling"); color: theme.foreground; Layout.topMargin: 4 }
                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    Repeater {
                        model: [{ key: "fit", text: qsTr("Fit, keep its shape") },
                                { key: "stretch", text: qsTr("Stretch to fill") },
                                { key: "actual", text: qsTr("Actual size (1:1)") }]
                        JiButton {
                            required property var modelData
                            text: modelData.text
                            checkable: true
                            checked: root.rdpScaling === modelData.key
                            highlighted: checked
                            flat: !checked
                            onClicked: root.rdpScaling = modelData.key
                        }
                    }
                }

                Label { text: qsTr("Text size on the remote desktop"); color: theme.foreground; Layout.topMargin: 4 }
                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    Repeater {
                        model: [100, 125, 150, 175, 200]
                        JiButton {
                            required property int modelData
                            text: qsTr("%1%").arg(modelData)
                            checkable: true
                            checked: root.rdpTextScale === modelData
                            highlighted: checked
                            flat: !checked
                            onClicked: root.rdpTextScale = modelData
                        }
                    }
                }
            }

            }
            EditorSection { title: qsTr("Options"); sectionIndex: 4; visible: root.shownSections.indexOf(4) >= 0; words: "options ssh freerdp vnc agent x11 compress jump keep alive quality compression view only"
            // One options line per host (Tony, 2026-12-02): the common options
            // are shortcuts that write into it, and it grows and wraps so every
            // option stays in view. SSH and RDP options go along to an external
            // app too (the same ssh and FreeRDP); VNC's work inside Ji only.
            Flow {
                Layout.fillWidth: true
                spacing: 6
                readonly property var shortcuts: protocolBox.currentIndex === 0 ? [
                        { flag: "-A", label: qsTr("Forward my SSH agent") },
                        { flag: "-X", label: qsTr("Forward X11 windows") },
                        { flag: "-C", label: qsTr("Compress") },
                        { flag: "-o", value: "ServerAliveInterval=30", label: qsTr("Keep the connection alive") },
                        { flag: "-o", value: "StrictHostKeyChecking=accept-new", label: qsTr("Trust a new host key") },
                        { flag: "-J", value: "", label: qsTr("Jump host…") }]
                    : protocolBox.currentIndex === 1 ? [
                        { flag: "+auto-reconnect", label: qsTr("Reconnect when dropped") },
                        { flag: "/microphone", label: qsTr("Microphone") },
                        { flag: "-wallpaper", label: qsTr("No wallpaper") },
                        { flag: "/network:auto", label: qsTr("Tune to the network") },
                        { flag: "/gfx:AVC420:off", label: qsTr("Turn off AVC video") }]
                    : protocolBox.currentIndex === 2 ? [
                        { flag: "-quality", value: "9", label: qsTr("Sharpest picture") },
                        { flag: "-compress", value: "9", label: qsTr("Most compression") },
                        { flag: "-encodings", value: "tight", label: qsTr("Tight encoding") },
                        { flag: "-viewonly", label: qsTr("View only") }]
                    : []
                visible: shortcuts.length > 0
                Repeater {
                    model: parent.shortcuts
                    JiButton {
                        required property var modelData
                        readonly property bool on: root.hasOption(optionsField.text, modelData)
                        text: modelData.label
                        checkable: true
                        checked: on
                        highlighted: on
                        flat: !on
                        font.pixelSize: 12
                        implicitHeight: 32
                        ToolTip.visible: hovered
                        ToolTip.delay: 500
                        ToolTip.text: modelData.flag + (modelData.value ? " " + modelData.value : modelData.value === "" ? " host" : "")
                        onClicked: root.toggleOption(modelData)
                    }
                }
            }
            TextArea {
                id: optionsField
                Layout.fillWidth: true
                placeholderText: protocolBox.currentIndex === 1 ? qsTr("FreeRDP options, such as /drive:home,/home/me")
                               : protocolBox.currentIndex === 0 ? qsTr("ssh options, such as -J jumphost")
                               : protocolBox.currentIndex === 2 ? qsTr("VNC options: -quality, -compress, -encodings, -scale, -viewonly")
                               : qsTr("Remote Viewer options")
                font.family: "monospace"
                wrapMode: TextEdit.WrapAnywhere
                // One line of words: Enter doesn't start a new one.
                Keys.onReturnPressed: event => event.accepted = true
                Keys.onEnterPressed: event => event.accepted = true
            }
            Label {
                Layout.fillWidth: true
                visible: protocolBox.currentIndex === 2
                wrapMode: Text.Wrap
                color: theme.muted
                font.pixelSize: 12
                text: qsTr("These work inside Ji. An external VNC app keeps its own settings; set it up in that app.")
            }

            }
            EditorSection { title: qsTr("Notes"); sectionIndex: 5; visible: root.shownSections.indexOf(5) >= 0; words: "notes text"
            TextArea {
                id: notesField
                Layout.fillWidth: true
                Layout.minimumHeight: 80
                placeholderText: qsTr("Notes")
                wrapMode: TextEdit.Wrap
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
                text: qsTr("Save")
                enabled: addressField.text.trim() !== ""
                onClicked: root.save()
                ToolTip.visible: hovered
                ToolTip.text: qsTr("Ctrl+S saves and closes")
            }
            JiButton { text: qsTr("Cancel"); flat: true; onClicked: root.cancel() }
        }
    }
}
