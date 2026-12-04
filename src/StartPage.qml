import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// What Ji opens on: the icon, one search box that also connects
// ("ssh user@host"), and the Table of Hosts: a tile per host, as many to a
// row as the width allows. Typing filters the tiles.
Item {
    id: root
    signal infoRequested(string id)
    signal menuRequested(var host, Item item, real x, real y)
    property var openHostIds: []
    // "" for Home; a folder's path for its dashboard: the same page, showing
    // only the hosts in that folder and all its subfolders.
    property string folder: ""
    readonly property var folderInfo: backend.folders.find(f => f.path === root.folder) || ({})
    function inFolder(h) { return !root.folder || h.folder === root.folder || (h.folder || "").indexOf(root.folder + "/") === 0 }

    function focusSearch() { search.forceActiveFocus(); search.selectAll() }
    // Home opens with nothing picked (keyboard standard, K1): the letter keys
    // work at once, the first Tab goes to the search box, an arrow to the tiles.
    readonly property bool idleFocus: true
    function focusIdle() { root.forceActiveFocus() }
    readonly property bool hostsFocused: table.activeFocus || list.activeFocus
    function currentHost() { return root.listView ? list.colHosts[list.row] : table.flat[table.cursor] }
    function openCurrentMenu() {
        if (root.listView) { const r = list.currentRow; if (r && currentHost()) root.menuRequested(currentHost(), r, r.width / 2, r.height / 2) }
        else if (table.flat[table.cursor] && table.currentTile) root.menuRequested(table.flat[table.cursor], table.currentTile, table.currentTile.width / 2, table.currentTile.height / 2)
    }

    readonly property var quick: backend.parseQuick(search.text)
    readonly property var matches: {
        const q = search.text.trim().toLowerCase()
        const list = backend.hosts.filter(h => root.inFolder(h))
        if (!q) return list
        return list.filter(h => h.name.toLowerCase().indexOf(q) >= 0 || h.address.toLowerCase().indexOf(q) >= 0
                           || h.tags.some(t => t.toLowerCase().indexOf(q) >= 0))
    }

    function enterHosts() {
        if (!root.matches.length) return
        if (root.listView) {
            if (list.col >= root.columns.length) { list.col = 0; list.row = 0 }
            list.forceActiveFocus()
        } else {
            table.moveTo(table.cursor)
            table.forceActiveFocus()
        }
    }

    // Connecting or picking from the page clears the search (Tony, 2026-12-03).
    function go(h, opts) { search.text = ""; win.openHost(h, opts) }
    function pick(id) { search.text = ""; win.pickHost(id) }
    function activate() {
        if (quick.address) {
            // RDP and VNC ask for a password used once (Tony, 2026-12-03).
            if (quick.protocol === "rdp" || quick.protocol === "vnc") win.quickConnect(quick)
            else root.go(quick, {})
            search.text = ""
        } else if (matches.length) {
            root.go(matches[0], {})
        }
    }

    ColumnLayout {
        id: top
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.max(24, parent.height * 0.06)
        width: Math.min(parent.width - 64, 760)
        spacing: 18

        JiMark {
            visible: root.folder === ""
            Layout.alignment: Qt.AlignHCenter
            size: 112
        }
        // A folder's dashboard: its name in its color, where it sits, its tags.
        ColumnLayout {
            visible: root.folder !== ""
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredHeight: 112
            spacing: 6
            Item { Layout.fillHeight: true }
            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 10
                IconButton {
                    implicitWidth: 40; implicitHeight: 40; padding: 4
                    iconName: "folder"
                    enabled: false
                    tint: { const s = backend.folderColor(root.folder); return s ? win.slotColor(s) : theme.muted }
                }
                Label {
                    text: root.folderInfo.name || root.folder
                    font.pixelSize: 30
                    font.weight: Font.DemiBold
                    color: theme.strongForeground
                }
                // "· 12 hosts · 3 subfolders": the subfolder part only when it has any.
                Label {
                    readonly property int subfolders: backend.folders.filter(f => f.path.indexOf(root.folder + "/") === 0).length
                    text: "·  " + qsTr("%n host(s)", "", root.matches.length)
                          + (subfolders > 0 ? "  ·  " + qsTr("%n subfolder(s)", "", subfolders) : "")
                    color: theme.muted
                    font.pixelSize: 15
                    Layout.alignment: Qt.AlignBottom
                    bottomPadding: 6
                }
            }
            Label {
                visible: root.folder.indexOf("/") >= 0
                Layout.alignment: Qt.AlignHCenter
                text: root.folder.split("/").slice(0, -1).join("  /  ")
                color: theme.muted
            }
            Flow {
                visible: (root.folderInfo.tags || []).length > 0
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: childrenRect.width
                spacing: 6
                Repeater {
                    model: root.folderInfo.tags || []
                    TagChip { name: modelData; slot: backend.tagColor(modelData) }
                }
            }
            Item { Layout.fillHeight: true }
        }

        JiField {
            id: search
            selectOnClick: true
            Layout.fillWidth: true
            placeholderText: root.folder ? qsTr("Search this folder, or type an address to connect (ssh user@host, rdp host, host:5901)") : qsTr("Search hosts, or type an address to connect (ssh user@host, rdp host, host:5901)")
            font.pixelSize: 15
            leftPadding: 44
            rightPadding: connectButton.width + 16
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                x: 6
                iconName: "search"
                tint: theme.muted
                enabled: false
            }
            // Connect at the box's right end, always there, to click or Tab to,
            // besides Enter: it connects to a typed address or the first match,
            // and is dimmed while there is nothing to connect to (Tony, 2026-12-03).
            AccentButton {
                id: connectButton
                enabled: search.text.trim() !== "" && (root.quick.address !== undefined || root.matches.length > 0)
                anchors.right: parent.right
                anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                height: parent.height - 12
                topInset: 0; bottomInset: 0
                text: qsTr("Connect")
                onClicked: root.activate()
            }
            onAccepted: root.activate()
            // Down goes to the hosts right below; Tab goes on along the toolbar.
            // Esc leaves the box, text kept, keyboard to the hosts (K2).
            Keys.onDownPressed: root.enterHosts()
            onEscaped: Qt.callLater(() => { if (root.matches.length) root.enterHosts(); else root.focusIdle() })
            escapeTo: root
        }

        // How the tiles and the list work, in one quiet line (Tony, 2026-12-02).
        Label {
            visible: root.quick.address === undefined && root.matches.length > 0
            Layout.alignment: Qt.AlignHCenter
            color: theme.muted
            font.pixelSize: 12
            // Tony's wording (2026-12-02); people know what a ⋯ menu is.
            text: root.listView ? qsTr("Click a host to connect. Right-click for more options.")
                  : root.tileFlips ? qsTr("Hover over a tile to see details. Click a tile to connect. Right-click for more options.")
                  : qsTr("Click a tile to connect. Right-click for more options.")
        }
        Label {
            visible: root.quick.address !== undefined
            text: qsTr("Enter or Connect: %1 over %2").arg(
                      (root.quick.user ? root.quick.user + "@" : "") + (root.quick.address || ""),
                      (root.quick.protocol || "").toUpperCase())
            color: theme.accent
        }
    }

    // Tile sizes: small (default), medium, large. Each is the smallest a tile
    // may be; tiles grow up to a third larger to fill the row.
    readonly property var tileSizes: [112, 150, 200]
    readonly property int tileSize: Math.min(2, Math.max(0, backend.settings.tileSize === undefined ? 0 : backend.settings.tileSize))
    // The tile turned over by hover, kept by id so it stays turned when the
    // host list refreshes (as a click on its star does).
    property string flippedId: ""
    property string keyFlippedId: ""     // turned with Space
    readonly property bool listView: backend.settings.homeView === "list"
    readonly property bool tileFlips: backend.settings.tileFlipDelay === undefined || backend.settings.tileFlipDelay >= 0
    // Sort and group, both saved as settings.
    readonly property string sortBy: backend.settings.homeSort || "alpha"
    readonly property string groupBy: backend.settings.homeGroup || "none"
    readonly property var protocolOrder: ["ssh", "rdp", "vnc", "spice"]
    // Your own tags in their Settings order, which is the order of tag groups.
    readonly property var tagOrder: backend.tags.filter(t => t.builtin !== true).map(t => t.name)
    // The ticked tags that sort and group ("tag"); until ticked, the
    // environment tags used for color.
    readonly property var tickedTags: backend.settings.groupTags || backend.settings.envTags || []
    readonly property var groupTags: root.tagOrder.filter(t => root.tickedTags.indexOf(t) >= 0)
    // A host's own first tag, its primary tag (its connection type left out).
    function primaryTag(h) { return (h.tags || []).filter(t => t !== h.protocol)[0] || "" }
    // The tag a host sorts and groups by: its primary tag ("firsttag"), or
    // the first ticked tag it carries ("tag"); "" when none.
    function tagOf(h, mode) {
        if (mode === "firsttag") return primaryTag(h)
        return root.groupTags.find(t => (h.tags || []).indexOf(t) >= 0) || ""
    }
    // Where a tag stands: its Settings order (tags not in Settings last).
    function tagRank(t) { const i = root.tagOrder.indexOf(t); return i < 0 ? 1e6 : i }
    function byName(a, b) { return a.name.localeCompare(b.name, undefined, { sensitivity: "base" }) }
    readonly property var sorted: {
        const list = root.matches.slice()
        const by = root.sortBy
        list.sort((a, b) => {
            if (by === "connection") {
                const d = protocolOrder.indexOf(a.protocol) - protocolOrder.indexOf(b.protocol)
                if (d) return d
            } else if (by === "tag" || by === "firsttag") {
                const ta = tagOf(a, by), tb = tagOf(b, by)
                if (ta !== tb) return !ta ? 1 : !tb ? -1 : (tagRank(ta) - tagRank(tb)) || ta.localeCompare(tb)
            } else if (by === "recent") {
                const la = a.lastUsed || "", lb = b.lastUsed || ""
                if (la !== lb) return lb.localeCompare(la)
            }
            return byName(a, b)
        })
        return list
    }
    // Groups: by connection type in the built-in order, or one per tag in the
    // Settings order, by primary tag or by ticked tags ("Other" last).
    // Sorting applies inside each group.
    function groupsBy(kind) {
        if (kind === "connection")
            return protocolOrder.map(p => ({ title: p.toUpperCase(), slot: backend.tagColor(p), hosts: root.sorted.filter(h => h.protocol === p) }))
                                .filter(g => g.hosts.length > 0)
        if (kind === "folder") {
            // By the folder each host sits in, shown below the dashboard's own
            // folder ("" is the folder itself, or no folder on Home).
            const rel = h => root.folder ? (h.folder || "").slice(root.folder.length + 1) : (h.folder || "")
            const paths = []
            root.sorted.forEach(h => { const p = rel(h); if (paths.indexOf(p) < 0) paths.push(p) })
            paths.sort((a, b) => a === "" ? -1 : b === "" ? 1 : a.localeCompare(b))
            return paths.map(p => ({
                title: p ? p.split("/").join("  /  ") : (root.folder ? root.folderInfo.name || root.folder : qsTr("No folder")),
                slot: backend.folderColor(p ? (root.folder ? root.folder + "/" + p : p) : root.folder) || "muted",
                hosts: root.sorted.filter(h => rel(h) === p)
            }))
        }
        if (kind === "tag" || kind === "firsttag") {
            const names = []
            root.sorted.forEach(h => { const t = tagOf(h, kind); if (t && names.indexOf(t) < 0) names.push(t) })
            names.sort((a, b) => (tagRank(a) - tagRank(b)) || a.localeCompare(b))
            const out = names.map(t => ({ title: t, slot: backend.tagColor(t), hosts: root.sorted.filter(h => tagOf(h, kind) === t) }))
            const none = root.sorted.filter(h => !tagOf(h, kind))
            if (none.length) out.push({ title: qsTr("Other"), slot: "muted", hosts: none })
            return out
        }
        return [{ title: "", slot: "", hosts: root.sorted }]
    }
    readonly property var groups: groupsBy(root.groupBy)
    // List view columns: one per group; with no grouping, one plain list poured
    // into as many columns as fit, so it stays short (Tony, 2026-12-02).
    readonly property int listColumnsFit: Math.max(1, Math.floor((root.width - 48) / 280))
    readonly property var columns: {
        if (root.groupBy !== "none") return groupsBy(root.groupBy)
        // A column fills to the bottom of the page before the next one starts,
        // so there's no empty space below and no sideways scrolling; past the
        // columns that fit, the columns grow and the page scrolls down (Tony, 2026-12-02).
        const all = root.sorted
        const rowsFit = Math.max(1, Math.floor((list.height - 24) / 52))
        const n = Math.max(1, Math.min(root.listColumnsFit, Math.ceil(all.length / rowsFit)))
        const per = Math.max(rowsFit, Math.ceil(all.length / n))
        const out = []
        for (let i = 0; i < n; ++i) out.push({ title: "", slot: "", hosts: all.slice(i * per, (i + 1) * per) })
        return out.filter(c => c.hosts.length > 0)
    }

    // The toolbar comes before the hosts in the Tab order (K5): search, Sort,
    // Group, the view buttons, then the hosts.
    // One box above the grid holds both toolbar rows. It is as wide as the
    // grid, but never narrower than the two rows side by side, so a search
    // that leaves one tile can't squash them together.
    Item {
        id: toolbarBox
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: table.top
        anchors.bottomMargin: 6
        width: Math.max(root.listView ? list.width : table.width, sortRow.implicitWidth + sizeRow.implicitWidth + 34)
        height: Math.max(sortRow.implicitHeight, sizeRow.implicitHeight)
    }
    Row {
        id: sortRow
        visible: root.matches.length > 0
        anchors.left: toolbarBox.left
        anchors.leftMargin: 5
        anchors.bottom: toolbarBox.bottom
        spacing: 14
        ChoiceButton {
            caption: qsTr("Sort")
            keys: ["alpha", "connection", "recent", "firsttag", "tag"]
            labels: [qsTr("A to Z"), qsTr("Connection"), qsTr("Recent"), qsTr("First tag"), qsTr("Ticked tags")]
            value: root.sortBy
            setting: "homeSort"
        }
        ChoiceButton {
            caption: qsTr("Group")
            keys: ["none", "connection", "folder", "firsttag", "tag"]
            labels: [qsTr("None"), qsTr("Connection"), root.folder ? qsTr("Subfolder") : qsTr("Folder"), qsTr("First tag"), qsTr("Ticked tags")]
            value: root.groupBy
            setting: "homeGroup"
        }
    }

    // Four small squares above the grid's right end pick the tile size,
    // drawn like tiny tiles: the chosen one filled in the accent.
    Row {
        id: sizeRow
        visible: root.matches.length > 0
        anchors.right: toolbarBox.right
        anchors.rightMargin: 5
        anchors.bottom: toolbarBox.bottom
        spacing: 4
        // The list view toggle: a tiny bullet list, filled in the accent when on.
        Item {
            id: listToggle
            width: 22; height: 22
            // By key too (K5): Tab reaches it, Enter or Space picks it.
            activeFocusOnTab: true
            function pick() { backend.setSetting("homeView", "list") }
            Keys.onSpacePressed: pick()
            Keys.onReturnPressed: pick()
            Keys.onEnterPressed: pick()
            Rectangle {
                anchors.fill: parent
                radius: Math.min(4, theme.radius)
                color: "transparent"
                border.width: 2
                border.color: theme.accent
                visible: listToggle.activeFocus
            }
            Column {
                anchors.centerIn: parent
                spacing: 2
                Repeater {
                    model: 3
                    Row {
                        spacing: 2
                        Rectangle { width: 3; height: 3; radius: 1.5; color: root.listView || (listMouse.enabled && listMouse.containsMouse) ? theme.accent : theme.muted }
                        Rectangle { width: 9; height: 3; radius: 1; color: root.listView || (listMouse.enabled && listMouse.containsMouse) ? theme.accent : theme.muted }
                    }
                }
            }
            MouseArea {
                id: listMouse
                anchors.fill: parent
                hoverEnabled: true
                enabled: !root.listView
                cursorShape: Qt.PointingHandCursor
                onClicked: backend.setSetting("homeView", "list")
            }
            ToolTip.visible: (listMouse.containsMouse && !root.listView) || activeFocus
            ToolTip.delay: 600
            ToolTip.text: qsTr("List tiles")
        }
        Repeater {
            model: [qsTr("Small tiles"), qsTr("Medium tiles"), qsTr("Large tiles")]
            Item {
                id: sizeButton
                width: 22; height: 22
                readonly property bool chosen: !root.listView && root.tileSize === index
                activeFocusOnTab: true
                function pick() { backend.setSetting("tileSize", index); if (root.listView) backend.setSetting("homeView", "tiles") }
                Keys.onSpacePressed: pick()
                Keys.onReturnPressed: pick()
                Keys.onEnterPressed: pick()
                Rectangle {
                    anchors.fill: parent
                    radius: Math.min(4, theme.radius)
                    color: "transparent"
                    border.width: 2
                    border.color: theme.accent
                    visible: sizeButton.activeFocus
                }
                Rectangle {
                    anchors.centerIn: parent
                    readonly property int side: 8 + index * 4
                    width: side; height: side
                    radius: Math.min(2, theme.radius)
                    color: parent.chosen ? theme.accent : sizeMouse.enabled && sizeMouse.containsMouse ? win.tint(theme.accent, 0.35) : "transparent"
                    border.width: 1
                    border.color: parent.chosen || (sizeMouse.enabled && sizeMouse.containsMouse) ? theme.accent : theme.muted
                }
                MouseArea {
                    id: sizeMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: !parent.chosen
                    cursorShape: Qt.PointingHandCursor
                    onClicked: sizeButton.pick()
                }
                ToolTip.visible: (sizeMouse.containsMouse && !chosen) || activeFocus
                ToolTip.delay: 600
                ToolTip.text: modelData
            }
        }
    }

    // The Table of Hosts: square tiles, as many columns as fit, in groups
    // with a heading when grouped; it sits centered under the search box.
    Flickable {
        id: table
        readonly property real room: root.width - 48
        readonly property real smallest: root.tileSizes[root.tileSize]
        readonly property int columns: Math.max(1, Math.floor(room / smallest))
        readonly property real cell: Math.min(Math.round(smallest * 1.34), Math.floor(room / columns))
        readonly property int widest: Math.max(1, ...root.groups.map(g => g.hosts.length))
        anchors.top: top.bottom
        anchors.topMargin: 34
        visible: !root.listView
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 16
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(columns, root.groupBy === "none" ? widest : columns) * cell
        contentHeight: groupColumn.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: table.contentHeight > table.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }

        // The keyboard's tile, as an index into all tiles in order, and where
        // each one sits: [row counted across groups, column].
        property int cursor: 0
        property Item currentTile: null
        readonly property var flat: [].concat(...root.groups.map(g => g.hosts))
        readonly property var places: {
            const out = []
            let rowBase = 0
            root.groups.forEach(g => {
                g.hosts.forEach((h, i) => out.push([rowBase + Math.floor(i / columns), i % columns]))
                rowBase += Math.ceil(g.hosts.length / columns)
            })
            return out
        }
        function moveTo(i) {
            cursor = Math.max(0, Math.min(flat.length - 1, i))
            root.keyFlippedId = ""
        }
        function moveRow(dr) {
            const here = places[cursor]
            if (!here) return
            const want = here[0] + dr
            let best = -1
            for (let i = 0; i < places.length; ++i)
                if (places[i][0] === want && (best < 0 || places[i][1] <= here[1])) best = i
            if (best >= 0) moveTo(best)
            else if (dr < 0) search.forceActiveFocus()
        }
        // One Tab stop; arrows (and H J K L) move inside, Home and End to the
        // ends, Enter connects, Space turns the tile over (keyboard standard).
        activeFocusOnTab: !root.listView && root.matches.length > 0
        Keys.onPressed: event => {
            const k = event.key
            const plain = !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
            if (k === Qt.Key_Left || (k === Qt.Key_H && plain)) moveTo(cursor - 1)
            else if (k === Qt.Key_Right || (k === Qt.Key_L && plain)) moveTo(cursor + 1)
            else if (k === Qt.Key_Up || (k === Qt.Key_K && plain)) moveRow(-1)
            else if (k === Qt.Key_Down || (k === Qt.Key_J && plain)) moveRow(1)
            else if (k === Qt.Key_Home) moveTo(0)
            else if (k === Qt.Key_End) moveTo(flat.length - 1)
            else if (k === Qt.Key_Return || k === Qt.Key_Enter) { if (flat[cursor]) root.go(flat[cursor], {}) }
            else if (k === Qt.Key_Space) { if (flat[cursor]) root.keyFlippedId = root.keyFlippedId === flat[cursor].id ? "" : flat[cursor].id }
            else return
            event.accepted = true
        }

        Column {
            id: groupColumn
            width: table.width
            Repeater {
                model: root.groups
                Column {
                    id: group
                    readonly property int offset: {
                        let n = 0
                        for (let g = 0; g < index; ++g) n += root.groups[g].hosts.length
                        return n
                    }
                    width: table.width
                    Label {
                        visible: modelData.title !== ""
                        x: 5
                        topPadding: index > 0 ? 14 : 0
                        bottomPadding: 6
                        text: modelData.title + "  ·  " + modelData.hosts.length
                        color: win.slotColor(modelData.slot)
                        font.weight: Font.DemiBold
                    }
                    Grid {
                        columns: table.columns
                        Repeater {
                            model: modelData.hosts
                            HostTile {
                                id: tileItem
                                readonly property int flatIndex: group.offset + index
                                width: table.cell
                                height: table.cell
                                host: modelData
                                current: table.activeFocus && table.cursor === flatIndex
                                onCurrentChanged: if (current) {
                                    table.currentTile = tileItem
                                    const y = mapToItem(groupColumn, 0, 0).y
                                    if (y < table.contentY) table.contentY = y
                                    else if (y + height > table.contentY + table.height) table.contentY = y + height - table.height
                                }
                                open: root.openHostIds.indexOf(modelData.id) >= 0
                                keepFlipped: root.flippedId === modelData.id
                                flippedByKey: root.keyFlippedId === modelData.id
                                onHoverFlipStarted: root.flippedId = modelData.id
                                onHoverEnded: if (root.flippedId === modelData.id) root.flippedId = ""
                                onActivated: root.go(modelData, {})
                                onMenuRequested: (item, x, y) => root.menuRequested(modelData, item, x, y)
                            }
                        }
                    }
                }
            }
        }
    }

    // The list view: hosts in columns by connection type, each row the
    // sidebar's own (badge with the two letters, name, address, tag dots, star).
    Flickable {
        id: list
        visible: root.listView
        anchors.top: top.bottom
        anchors.topMargin: 34
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 16
        anchors.horizontalCenter: parent.horizontalCenter
        // The keyboard's place: column and row.
        property int col: 0
        property int row: 0
        readonly property var colHosts: (root.columns[col] || { hosts: [] }).hosts
        function step(dc, dr) {
            if (dr < 0 && row === 0) { search.forceActiveFocus(); return }
            const c = Math.max(0, Math.min(root.columns.length - 1, col + dc))
            const n = root.columns[c].hosts.length
            col = c
            row = Math.max(0, Math.min(n - 1, row + dr))
        }
        property Item currentRow: null
        // As the tiles: one Tab stop, arrows and H J K L inside, Enter connects,
        // Space shows the host's page.
        activeFocusOnTab: root.listView && root.matches.length > 0
        Keys.onPressed: event => {
            const k = event.key
            const plain = !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
            if (k === Qt.Key_Up || (k === Qt.Key_K && plain)) step(0, -1)
            else if (k === Qt.Key_Down || (k === Qt.Key_J && plain)) step(0, 1)
            else if (k === Qt.Key_Left || (k === Qt.Key_H && plain)) step(-1, 0)
            else if (k === Qt.Key_Right || (k === Qt.Key_L && plain)) step(1, 0)
            else if (k === Qt.Key_Home) { col = 0; row = 0 }
            else if (k === Qt.Key_End) { col = root.columns.length - 1; row = Math.max(0, (root.columns[col] || { hosts: [] }).hosts.length - 1) }
            else if (k === Qt.Key_Return || k === Qt.Key_Enter) { if (colHosts[row]) root.go(colHosts[row], {}) }
            else if (k === Qt.Key_Space) { if (colHosts[row]) root.pick(colHosts[row].id) }
            else return
            event.accepted = true
        }
        readonly property int fit: Math.max(1, Math.min(root.columns.length, Math.floor((root.width - 48) / 280)))
        readonly property real colWidth: Math.min(380, Math.floor((root.width - 48) / fit))
        width: fit * colWidth
        contentHeight: flow.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: list.contentHeight > list.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }
        Flow {
            id: flow
            width: list.width
            Repeater {
                model: root.columns
                Column {
                    id: typeColumn
                    readonly property int colIndex: index
                    width: list.colWidth
                    bottomPadding: 16
                    Label {
                        x: 14
                        visible: modelData.title !== ""
                        text: modelData.title + "  ·  " + modelData.hosts.length
                        color: win.slotColor(modelData.slot)
                        font.weight: Font.DemiBold
                        bottomPadding: 6
                    }
                    Repeater {
                        model: modelData.hosts
                        HostRow {
                            id: listRow
                            width: list.colWidth
                            host: modelData
                            selected: list.activeFocus && list.col === typeColumn.colIndex && list.row === index
                            // Keep the keyboard's row in view.
                            onSelectedChanged: if (selected) {
                                list.currentRow = listRow
                                const y = mapToItem(flow, 0, 0).y
                                if (y < list.contentY) list.contentY = y
                                else if (y + height > list.contentY + list.height) list.contentY = y + height - list.height
                            }
                            showInitials: true
                            open: root.openHostIds.indexOf(modelData.id) >= 0
                            onClicked: root.go(modelData, {})
                            onMenuRequested: (item, x, y) => root.menuRequested(modelData, item, x, y)
                            onFavoriteToggled: backend.toggleFavorite(modelData.id)
                        }
                    }
                }
            }
        }
    }

    // Sort and group, small and quiet, above the first tile.
    component ChoiceButton: AbstractButton {
        id: choice
        property string caption
        property var labels: []
        property var keys: []
        property string value
        property string setting
        implicitHeight: 22
        implicitWidth: choiceText.implicitWidth + 8
        contentItem: Label {
            id: choiceText
            text: choice.caption + "  " + (choice.labels[choice.keys.indexOf(choice.value)] || "") + " ▾"
            font.pixelSize: 12
            color: choice.hovered || choiceMenu.visible || choice.activeFocus ? theme.accent : theme.muted
            font.underline: choice.activeFocus
            verticalAlignment: Text.AlignVCenter
        }
        background: Item {}
        focusPolicy: Qt.TabFocus
        Keys.onReturnPressed: clicked()
        Keys.onEnterPressed: clicked()
        onClicked: choiceMenu.popup(choice, 0, choice.height)
        JiMenu {
            id: choiceMenu
            Repeater {
                model: choice.keys
                MenuItem {
                    visible: modelData !== "tag" && modelData !== "firsttag"
                    height: visible ? implicitHeight : 0
                    text: choice.labels[index]
                    checkable: true
                    checked: choice.value === modelData
                    onTriggered: backend.setSetting(choice.setting, modelData)
                }
            }
            // Tag slides out: tick the tags that sort and group, in order.
            JiMenu {
                title: qsTr("Tag")
                MenuItem {
                    text: qsTr("First tag")
                    checkable: true
                    checked: choice.value === "firsttag"
                    onTriggered: backend.setSetting(choice.setting, "firsttag")
                    ToolTip.visible: hovered
                    ToolTip.delay: 600
                    ToolTip.text: qsTr("Each host by its primary tag, the first on the host")
                }
                MenuSeparator {}
                Repeater {
                    model: backend.tags.filter(t => t.builtin !== true)
                    CheckDelegate {
                        width: parent ? parent.width : implicitWidth
                        readonly property bool ticked: root.tickedTags.indexOf(modelData.name) >= 0
                        text: modelData.name
                        checked: choice.value === "tag" && ticked
                        onClicked: {
                            const list = choice.value === "tag" ? root.tickedTags.slice() : []
                            const at = list.indexOf(modelData.name)
                            if (at >= 0) list.splice(at, 1); else list.push(modelData.name)
                            backend.setSetting("groupTags", list)
                            // Unticking the last one goes back to the first choice (A to Z, or None).
                            backend.setSetting(choice.setting, list.length ? "tag" : choice.keys[0])
                        }
                    }
                }
            }
        }
    }
    Label {
        visible: root.matches.length === 0
        anchors.top: top.bottom
        anchors.topMargin: 24
        anchors.horizontalCenter: parent.horizontalCenter
        color: theme.muted
        text: backend.hosts.length === 0 ? qsTr("No hosts yet. Add one with + in the sidebar, or type ssh user@host above.")
                                         : qsTr("Nothing matches.")
    }
}
