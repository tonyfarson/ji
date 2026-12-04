import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// A host's dashboard: who it is and Connect at the top, then panels: live
// readings and the system (SSH hosts with a key login), notes, history.
Item {
    id: root
    property var host: ({})
    readonly property bool hasHost: host && host.id !== undefined
    function focusConnect() { connectButton.forceActiveFocus() }
    // M or the Menu key on the host page opens the ⋯ menu.
    function openMenu() { root.menuRequested(moreButton, 0, moreButton.height) }
    // The page itself can hold the keyboard with nothing picked (Main.qml's idle).
    readonly property bool idleFocus: true
    signal connectRequested()
    signal fullscreenRequested()
    signal windowRequested()
    signal editRequested()
    signal deleteRequested()
    signal passwordRequested()
    signal addRequested()
    signal menuRequested(Item item, real x, real y)

    readonly property var protocolNames: ({ ssh: "SSH", rdp: qsTr("Remote Desktop (RDP)"), vnc: "VNC", spice: "Spice" })
    readonly property var entries: { backend.historyRevision; return root.hasHost ? backend.historyFor(root.host.id) : [] }

    function duration(seconds) {
        if (seconds === undefined) return ""
        if (seconds < 60) return qsTr("%1 s").arg(Math.round(seconds))
        if (seconds < 3600) return qsTr("%1 min").arg(Math.round(seconds / 60))
        if (seconds < 86400) return qsTr("%1 h %2 min").arg(Math.floor(seconds / 3600)).arg(Math.round(seconds % 3600 / 60))
        return qsTr("%1 days %2 h").arg(Math.floor(seconds / 86400)).arg(Math.floor(seconds % 86400 / 3600))
    }
    function size(kb) {
        const gb = kb / 1048576
        return gb >= 100 ? Math.round(gb) + " GB" : gb >= 1 ? gb.toFixed(1) + " GB" : Math.round(kb / 1024) + " MB"
    }

    // ---- Live readings over SSH, every 5 seconds while the page shows ----
    property var stats: ({})
    property var lastCpu: null           // the previous CPU counters, for a percentage
    property real cpuShare: -1
    property var lastNet: null           // the previous network counters
    property real netIn: -1              // bytes per second, as the remote counts them
    property real netOut: -1
    // Per interface: the previous counters and the rates from them (Traffic tab).
    property var lastIfs: null
    property var ifRates: ({})
    // The last five minutes of total traffic, one point per reading (Traffic tab).
    property var trafficIn: []
    property var trafficOut: []
    property int dashTab: 0              // Overview, Storage, Network, Traffic
    function rate(bps) {
        if (bps < 0) return "–"
        return bps >= 1048576 ? (bps / 1048576).toFixed(1) + " MB/s" : bps >= 1024 ? Math.round(bps / 1024) + " kB/s" : Math.round(bps) + " B/s"
    }
    readonly property bool liveCapable: hasHost && host.protocol === "ssh"
    readonly property bool hasStats: stats.uptime !== undefined
    onHostChanged: {
        stats = ({}); lastCpu = null; cpuShare = -1; lastNet = null; netIn = -1; netOut = -1
        lastIfs = null; ifRates = ({}); trafficIn = []; trafficOut = []; dashTab = 0
        if (liveCapable && visible) backend.readStats(host)
    }
    onVisibleChanged: if (visible && liveCapable) backend.readStats(host)
    Timer {
        interval: 5000
        repeat: true
        running: root.visible && root.liveCapable
        onTriggered: backend.readStats(root.host)
    }
    Connections {
        target: backend
        function onStatsRead(id, s) {
            if (!root.hasHost || id !== root.host.id) return
            if (s.cpuTotal !== undefined && root.lastCpu) {
                const dt = s.cpuTotal - root.lastCpu.total, di = s.cpuIdle - root.lastCpu.idle
                if (dt > 0) root.cpuShare = Math.max(0, Math.min(1, 1 - di / dt))
            }
            if (s.cpuTotal !== undefined) root.lastCpu = { total: s.cpuTotal, idle: s.cpuIdle }
            // Network: bytes moved between two readings, over the remote's own clock.
            if (s.netRx !== undefined && root.lastNet && s.uptime > root.lastNet.uptime) {
                const dt = s.uptime - root.lastNet.uptime
                root.netIn = Math.max(0, (s.netRx - root.lastNet.rx) / dt)
                root.netOut = Math.max(0, (s.netTx - root.lastNet.tx) / dt)
            }
            if (s.netRx !== undefined) root.lastNet = { rx: s.netRx, tx: s.netTx, uptime: s.uptime }
            if (s.netIfs !== undefined) {
                if (root.lastIfs && s.uptime > root.lastIfs.uptime) {
                    const dt = s.uptime - root.lastIfs.uptime, rates = {}
                    for (const name in s.netIfs) {
                        const was = root.lastIfs.ifs[name]
                        if (was) rates[name] = { rx: Math.max(0, (s.netIfs[name].rx - was.rx) / dt),
                                                 tx: Math.max(0, (s.netIfs[name].tx - was.tx) / dt) }
                    }
                    root.ifRates = rates
                }
                root.lastIfs = { ifs: s.netIfs, uptime: s.uptime }
            }
            if (root.netIn >= 0) {
                root.trafficIn = root.trafficIn.concat([root.netIn]).slice(-60)
                root.trafficOut = root.trafficOut.concat([root.netOut]).slice(-60)
            }
            root.stats = s
        }
    }

    // The tabs other than Overview say why they are empty in the same words.
    component ReadState: Label {
        visible: !root.hasStats
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        color: root.stats.error !== undefined ? theme.foreground : theme.muted
        text: root.stats.error !== undefined ? qsTr("No readings: see Overview.") : qsTr("Reading…")
    }
    // A thin bar: the track in the selection color, the share in the
    // accent, yellow past 75% and red past 90%, as the rings.
    component ShareBar: Rectangle {
        property real value: 0
        Layout.fillWidth: true
        implicitHeight: 6
        radius: 3
        color: theme.selection
        Rectangle {
            width: parent.width * Math.max(0, Math.min(1, parent.value))
            height: parent.height
            radius: parent.radius
            color: parent.value >= 0.9 ? theme.color("red") : parent.value >= 0.75 ? theme.color("yellow") : theme.accent
        }
    }

    // A panel: a heading and its content, on the theme's surface.
    component DashPanel: Rectangle {
        default property alias content: body.data
        property string title
        Layout.fillWidth: true
        implicitHeight: body.implicitHeight + heading.implicitHeight + 36
        radius: Math.min(12, theme.radius)
        color: theme.surface
        border.width: 1
        border.color: theme.selection
        Label {
            id: heading
            x: 16; y: 12
            text: parent.title
            color: theme.muted
            font.pixelSize: 12
            font.weight: Font.DemiBold
        }
        ColumnLayout {
            id: body
            x: 16
            y: heading.y + heading.implicitHeight + 10
            width: parent.width - 32
            spacing: 6
        }
    }

    // Empty state.
    ColumnLayout {
        anchors.centerIn: parent
        visible: !root.hasHost
        spacing: 12
        Label {
            Layout.alignment: Qt.AlignHCenter
            text: backend.hosts.length ? qsTr("Pick a host on the left.") : qsTr("Add your first machine.")
            font.pixelSize: 18
            color: theme.foreground
        }
        AccentButton {
            Layout.alignment: Qt.AlignHCenter
            visible: backend.hosts.length === 0
            text: qsTr("New host")
            onClicked: root.addRequested()
        }
    }

    ScrollView {
        anchors.fill: parent
        visible: root.hasHost
        contentWidth: availableWidth

        ColumnLayout {
            width: Math.min(parent.width - 64, 1100)
            x: Math.max(32, (parent.width - width) / 2)
            spacing: 16

            Item { implicitHeight: 12 }

            // ---- Header: the host as a tile, its name, how to reach it, Connect ----
            RowLayout {
                Layout.fillWidth: true
                spacing: 18
                Rectangle {
                    readonly property color c: win.hostColor(root.host)
                    width: 76; height: 76
                    radius: height * 0.16
                    color: win.tint(c, 0.3)
                    border.width: 3
                    border.color: theme.foreground
                    Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: parent.height * 0.12
                        text: win.hostInitials(root.host)
                        font.pixelSize: 28
                        font.weight: Font.DemiBold
                        color: theme.strongForeground
                    }
                    Rectangle {
                        x: parent.width * 0.15; width: parent.width * 0.7
                        y: parent.height * 0.66; height: 2
                        color: theme.foreground
                        opacity: 0.8
                    }
                    Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: parent.height * 0.7
                        text: (root.host.protocol || "").toUpperCase()
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                        color: theme.foreground
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    RowLayout {
                        spacing: 4
                        Label {
                            text: root.host.name || ""
                            font.pixelSize: 26
                            font.weight: Font.DemiBold
                            color: theme.strongForeground
                        }
                        IconButton {
                            iconName: root.host.favorite ? "starred" : "star"
                            tint: root.host.favorite ? theme.accent : theme.muted
                            tip: root.host.favorite ? qsTr("Remove from favorites") : qsTr("Add to favorites")
                            onClicked: backend.toggleFavorite(root.host.id)
                        }
                    }
                    Label {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: [root.protocolNames[root.host.protocol] || "",
                               (root.host.user ? root.host.user + "@" : "") + (root.host.address || "") + ":" + (root.host.port || ""),
                               (root.host.folder || "").split("/").join(" / ")].filter(x => x).join("  ·  ")
                        color: theme.muted
                    }
                    Flow {
                        Layout.fillWidth: true
                        spacing: 6
                        visible: (root.host.tags || []).length > 0
                        Repeater {
                            model: root.host.tags || []
                            TagChip { name: modelData; slot: backend.tagColor(modelData) }
                        }
                    }
                }
                RowLayout {
                    Layout.alignment: Qt.AlignTop
                    spacing: 6
                    AccentButton {
                        id: connectButton
                        text: qsTr("Connect")
                        font.pixelSize: 15
                        onClicked: root.connectRequested()
                        ToolTip.visible: hovered
                        ToolTip.text: qsTr("Space or Enter")
                    }
                    IconButton {
                        iconName: "fullscreen"
                        tip: qsTr("Fullscreen")
                        visible: root.host.protocol !== "spice"
                        onClicked: root.fullscreenRequested()
                    }
                    IconButton {
                        iconName: "popout"
                        tip: win.popOutExternal ? qsTr("Pop out (to an external app)") : qsTr("Pop out (to a Ji window)")
                        visible: root.host.protocol !== "spice"
                        onClicked: root.windowRequested()
                    }
                    JiButton { text: qsTr("Edit"); flat: true; onClicked: root.editRequested() }
                    IconButton {
                        id: moreButton
                        iconName: "more"
                        tip: qsTr("More")
                        onClicked: root.menuRequested(moreButton, 0, moreButton.height)
                    }
                }
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: theme.muted
                font.pixelSize: 12
                readonly property string where: !win.opensPoppedOut(root.host) ? qsTr("Connect opens it in a tab here.")
                                                : win.popOutExternal ? qsTr("Connect pops it out to an external app.")
                                                : qsTr("Connect pops it out to a Ji window.")
                text: root.host.protocol === "ssh" ? where + " " + qsTr("SSH keys and ~/.ssh/config work as usual.")
                      : root.host.protocol === "vnc" ? where + " " + qsTr("Save a password if the server wants one.")
                      : root.host.protocol === "spice" ? qsTr("Opens in Remote Viewer, which asks for a password if the server wants one.")
                      : where
            }

            // ---- Tabs for an SSH host's readings (Tony, 2026-12-03) ----
            TabBar {
                id: dashTabs
                visible: root.liveCapable
                currentIndex: root.dashTab
                onCurrentIndexChanged: root.dashTab = currentIndex
                background: Rectangle { color: "transparent" }
                TabButton { text: qsTr("Overview"); width: implicitWidth + 24 }
                TabButton { text: qsTr("Storage"); width: implicitWidth + 24 }
                TabButton { text: qsTr("Network"); width: implicitWidth + 24 }
                TabButton { text: qsTr("Traffic"); width: implicitWidth + 24 }
            }

            // ---- Storage: every real filesystem ----
            DashPanel {
                visible: root.liveCapable && root.dashTab === 1
                title: qsTr("Storage")
                ReadState {}
                GridLayout {
                    visible: root.hasStats
                    Layout.fillWidth: true
                    columns: 4
                    columnSpacing: 16
                    rowSpacing: 4
                    Label { text: qsTr("Mounted on"); color: theme.muted; font.pixelSize: 12 }
                    Label { text: qsTr("Type"); color: theme.muted; font.pixelSize: 12 }
                    Label { text: qsTr("Used"); color: theme.muted; font.pixelSize: 12; Layout.fillWidth: true }
                    Label { text: qsTr("Device"); color: theme.muted; font.pixelSize: 12 }
                    Repeater {
                        model: (root.stats.filesystems || []).length * 4
                        delegate: Item {
                            readonly property var fs: root.stats.filesystems[Math.floor(index / 4)]
                            readonly property int col: index % 4
                            readonly property real share: fs.kb > 0 ? fs.usedKb / fs.kb : 0
                            Layout.fillWidth: col === 2
                            implicitWidth: col === 2 ? 200 : cell.implicitWidth
                            implicitHeight: col === 2 ? usedCol.implicitHeight : cell.implicitHeight
                            Label {
                                id: cell
                                visible: col !== 2
                                text: col === 0 ? fs.mount + ((fs.alsoMounted || []).length ? "  +" + fs.alsoMounted.length : "") : col === 1 ? fs.type : fs.device
                                color: col === 0 ? theme.strongForeground : theme.foreground
                                elide: Text.ElideMiddle
                                width: Math.min(implicitWidth, 260)
                                // Other mount points of the same filesystem (btrfs subvolumes).
                                ToolTip.visible: col === 0 && (fs.alsoMounted || []).length > 0 && mountHover.hovered
                                ToolTip.text: qsTr("Also mounted on %1").arg((fs.alsoMounted || []).join(", "))
                                HoverHandler { id: mountHover }
                            }
                            ColumnLayout {
                                id: usedCol
                                visible: col === 2
                                width: parent.width
                                spacing: 3
                                Label {
                                    text: root.size(fs.usedKb) + " / " + root.size(fs.kb) + "  ·  " + Math.round(share * 100) + "%"
                                    color: theme.foreground
                                }
                                ShareBar { value: share }
                            }
                        }
                    }
                }
            }

            // ---- Network: interfaces, addresses, the way out, DNS ----
            DashPanel {
                visible: root.liveCapable && root.dashTab === 2
                title: qsTr("Network")
                ReadState {}
                GridLayout {
                    visible: root.hasStats
                    Layout.fillWidth: true
                    columns: 4
                    columnSpacing: 16
                    rowSpacing: 6
                    Label { text: qsTr("Interface"); color: theme.muted; font.pixelSize: 12 }
                    Label { text: qsTr("State"); color: theme.muted; font.pixelSize: 12 }
                    Label { text: qsTr("Addresses"); color: theme.muted; font.pixelSize: 12; Layout.fillWidth: true }
                    Label { text: qsTr("Hardware address"); color: theme.muted; font.pixelSize: 12 }
                    Repeater {
                        model: (root.stats.interfaces || []).length * 4
                        delegate: Label {
                            readonly property var nic: root.stats.interfaces[Math.floor(index / 4)]
                            readonly property int col: index % 4
                            Layout.fillWidth: col === 2
                            wrapMode: col === 2 ? Text.WrapAnywhere : Text.NoWrap
                            color: col === 0 ? theme.strongForeground
                                   : col === 1 && nic.state === "up" ? theme.accent
                                   : col === 1 ? theme.muted : theme.foreground
                            text: col === 0 ? nic.name
                                  : col === 1 ? (nic.state === "up" ? qsTr("up") : nic.state === "down" ? qsTr("down") : nic.state || "–")
                                                + (nic.mbps > 0 ? "  ·  " + qsTr("%1 Mbit/s").arg(nic.mbps) : "")
                                  : col === 2 ? ((root.stats.addresses || {})[nic.name] || []).join("\n") || "–"
                                  : nic.mac || "–"
                        }
                    }
                }
                GridLayout {
                    visible: root.hasStats
                    Layout.topMargin: 10
                    columns: 2
                    columnSpacing: 16
                    rowSpacing: 6
                    Label { text: qsTr("Default route"); color: theme.muted }
                    Label {
                        color: theme.foreground
                        text: root.stats.gateway ? qsTr("via %1 on %2").arg(root.stats.gateway).arg(root.stats.gatewayDev || "–") : "–"
                    }
                    Label { text: qsTr("DNS servers"); color: theme.muted }
                    Label { color: theme.foreground; text: (root.stats.dns || []).join(", ") || "–" }
                }
            }

            // ---- Traffic: rates per interface, and the last five minutes ----
            DashPanel {
                visible: root.liveCapable && root.dashTab === 3
                title: qsTr("Traffic")
                ReadState {}
                // In and out over the last five minutes, both on one scale.
                Canvas {
                    id: trafficChart
                    visible: root.hasStats
                    Layout.fillWidth: true
                    implicitHeight: 140
                    readonly property var inData: root.trafficIn
                    readonly property var outData: root.trafficOut
                    onInDataChanged: requestPaint()
                    onWidthChanged: requestPaint()
                    Connections { target: theme; function onChanged() { trafficChart.requestPaint() } }
                    onPaint: {
                        const ctx = getContext("2d")
                        ctx.reset()
                        const n = 60, top = Math.max(1024, ...inData, ...outData)
                        ctx.strokeStyle = theme.selection
                        ctx.lineWidth = 1
                        ctx.beginPath(); ctx.moveTo(0, height - 0.5); ctx.lineTo(width, height - 0.5); ctx.stroke()
                        function line(data, color) {
                            if (data.length < 2) return
                            ctx.strokeStyle = color
                            ctx.lineWidth = 2
                            ctx.beginPath()
                            for (let i = 0; i < data.length; ++i) {
                                const x = width - (data.length - 1 - i) * width / (n - 1)
                                const y = height - 2 - (height - 6) * data[i] / top
                                if (i === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y)
                            }
                            ctx.stroke()
                        }
                        line(inData, theme.accent)
                        line(outData, theme.foreground)
                    }
                }
                RowLayout {
                    visible: root.hasStats
                    spacing: 16
                    Label { text: "↓ " + qsTr("in") + "  " + root.rate(root.netIn); color: theme.accent }
                    Label { text: "↑ " + qsTr("out") + "  " + root.rate(root.netOut); color: theme.foreground }
                    Label { text: qsTr("Peak %1").arg(root.rate(Math.max(0, ...root.trafficIn, ...root.trafficOut))); color: theme.muted }
                    Label { text: qsTr("The last five minutes, every 5 seconds"); color: theme.muted; font.pixelSize: 11 }
                }
                GridLayout {
                    visible: root.hasStats
                    Layout.topMargin: 10
                    Layout.fillWidth: true
                    columns: 5
                    columnSpacing: 16
                    rowSpacing: 6
                    Label { text: qsTr("Interface"); color: theme.muted; font.pixelSize: 12 }
                    Label { text: "↓ " + qsTr("now"); color: theme.muted; font.pixelSize: 12 }
                    Label { text: "↑ " + qsTr("now"); color: theme.muted; font.pixelSize: 12 }
                    Label { text: "↓ " + qsTr("since boot"); color: theme.muted; font.pixelSize: 12 }
                    Label { text: "↑ " + qsTr("since boot"); color: theme.muted; font.pixelSize: 12; Layout.fillWidth: true }
                    Repeater {
                        model: Object.keys(root.stats.netIfs || {}).sort().length * 5
                        delegate: Label {
                            readonly property string name: Object.keys(root.stats.netIfs || {}).sort()[Math.floor(index / 5)]
                            readonly property var now: root.ifRates[name]
                            readonly property var total: (root.stats.netIfs || {})[name] || ({})
                            readonly property int col: index % 5
                            color: col === 0 ? theme.strongForeground : theme.foreground
                            text: col === 0 ? name
                                  : col === 1 ? (now ? root.rate(now.rx) : "–")
                                  : col === 2 ? (now ? root.rate(now.tx) : "–")
                                  : col === 3 ? root.size((total.rx || 0) / 1024)
                                  : root.size((total.tx || 0) / 1024)
                        }
                    }
                }
            }

            // ---- Live readings and the system they come from, side by side ----
            RowLayout {
                Layout.fillWidth: true
                visible: root.liveCapable && root.dashTab === 0
                spacing: 16
                DashPanel {
                    Layout.fillHeight: true
                    title: qsTr("Live")
                    // What stands in the way, when the read fails.
                    Label {
                        visible: root.stats.error !== undefined
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        color: theme.foreground
                        text: root.stats.error === "key"
                              ? qsTr("Live readings need a key login or a saved password, and this host asked for a password. Save one with Edit, or add your key with Copy key to server in the host menu.")
                              : root.stats.error === "hostkey"
                              ? qsTr("Connect once first, so ssh knows this host's key; then the readings start.")
                              : root.stats.error === "unreachable"
                              ? qsTr("Can't reach the host right now. Trying again every 5 seconds.")
                              : qsTr("The readings didn't work: %1").arg(root.stats.detail || "")
                    }
                    Label {
                        visible: !root.hasStats && root.stats.error === undefined
                        color: theme.muted
                        text: qsTr("Reading…")
                    }
                    // Four rings sharing the panel's width evenly.
                    RowLayout {
                        visible: root.hasStats
                        Layout.fillWidth: true
                        spacing: 16
                        Gauge {
                            Layout.fillWidth: true
                            title: qsTr("CPU")
                            known: root.cpuShare >= 0
                            value: root.cpuShare
                            detail: root.stats.cores ? qsTr("%n core(s)", "", root.stats.cores) : ""
                        }
                        Gauge {
                            readonly property real total: root.stats.kbMemTotal || 0
                            Layout.fillWidth: true
                            title: qsTr("Memory")
                            known: total > 0
                            value: total > 0 ? 1 - (root.stats.kbMemAvailable || 0) / total : 0
                            detail: total > 0 ? root.size(total - (root.stats.kbMemAvailable || 0)) + " / " + root.size(total) : ""
                        }
                        Gauge {
                            readonly property real total: root.stats.diskKb || 0
                            Layout.fillWidth: true
                            title: qsTr("Disk %1").arg(root.stats.diskMount || "/")
                            known: total > 0
                            value: total > 0 ? (root.stats.diskUsedKb || 0) / total : 0
                            detail: total > 0 ? root.size(root.stats.diskUsedKb || 0) + " / " + root.size(total) : ""
                        }
                        // Network as the remote sees it: the ring is the share of its link
                        // speed in use (when the link reports one; virtual cards don't).
                        Gauge {
                            readonly property real link: (root.stats.linkMbps || 0) * 125000   // Mbit/s to bytes/s
                            readonly property bool measured: root.netIn >= 0
                            Layout.fillWidth: true
                            title: qsTr("Network")
                            known: measured && link > 0
                            value: link > 0 ? (root.netIn + root.netOut) / link : 0
                            centerText: measured && link <= 0 ? root.rate(root.netIn + root.netOut).split(" ")[0] : ""
                            detail: measured ? "↓ " + root.rate(root.netIn) + "  ↑ " + root.rate(root.netOut) : ""
                            ToolTip.visible: netHover.hovered
                            ToolTip.text: link > 0 ? qsTr("Traffic on %1 as the host counts it, as a share of its %2 Mbit/s link.").arg(root.stats.linkName || "").arg(root.stats.linkMbps)
                                                   : qsTr("Traffic on %1 as the host counts it. Its network card doesn't report a link speed, so the ring shows the rate instead.").arg(root.stats.linkName || qsTr("its network"))
                            HoverHandler { id: netHover }
                        }
                    }
                    Label {
                        color: theme.muted
                        font.pixelSize: 11
                        text: qsTr("Read over SSH every 5 seconds while this page is open; only reads, changes nothing.")
                    }
                }
                DashPanel {
                    Layout.fillHeight: true
                    Layout.fillWidth: false
                    Layout.preferredWidth: Math.max(280, systemGrid.implicitWidth + 32)
                    title: qsTr("System")
                    GridLayout {
                        id: systemGrid
                        Layout.fillWidth: true
                        columns: 2
                        columnSpacing: 14
                        rowSpacing: 8
                        Label { text: qsTr("Up"); color: theme.muted }
                        Label { text: root.hasStats ? root.duration(root.stats.uptime) : "–"; color: theme.strongForeground; font.weight: Font.DemiBold }
                        Label { text: qsTr("Load"); color: theme.muted }
                        Label {
                            text: root.hasStats ? [root.stats.load1, root.stats.load5, root.stats.load15].map(x => x.toFixed(2)).join("  ") : "–"
                            color: theme.foreground
                            ToolTip.visible: loadHover.hovered
                            ToolTip.text: qsTr("Average waiting work over 1, 5 and 15 minutes; up to the number of cores is comfortable.")
                            HoverHandler { id: loadHover }
                        }
                        Label { text: qsTr("System"); color: theme.muted }
                        Label { Layout.maximumWidth: 260; elide: Text.ElideRight; text: root.stats.os || "–"; color: theme.foreground }
                        Label { text: qsTr("Kernel"); color: theme.muted }
                        Label { text: root.stats.kernel || "–"; color: theme.foreground }
                        Label { text: qsTr("Logged in"); color: theme.muted }
                        Label {
                            Layout.maximumWidth: 260
                            wrapMode: Text.Wrap
                            text: root.hasStats ? ((root.stats.users || []).join(", ") || qsTr("nobody")) : "–"
                            color: theme.foreground
                        }
                    }
                }
            }

            // ---- Notes and history, side by side, the same height ----
            RowLayout {
                Layout.fillWidth: true
                spacing: 16
                DashPanel {
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1
                    title: qsTr("Notes")
                    Label {
                        Layout.fillWidth: true
                        text: root.host.notes || qsTr("No notes. Add some with Edit.")
                        wrapMode: Text.Wrap
                        color: root.host.notes ? theme.foreground : theme.muted
                        textFormat: Text.PlainText
                    }
                    Label {
                        visible: (root.host.options || "") !== ""
                        Layout.topMargin: 6
                        text: qsTr("Options")
                        color: theme.muted
                        font.pixelSize: 12
                    }
                    Label {
                        visible: (root.host.options || "") !== ""
                        Layout.fillWidth: true
                        text: root.host.options || ""
                        font.family: "monospace"
                        wrapMode: Text.WrapAnywhere
                        color: theme.foreground
                    }
                }
                // History: a table, headers and no lines.
                DashPanel {
                    Layout.fillHeight: true
                    Layout.preferredWidth: 2
                    // The totals ride in the heading: sessions, failures, time connected.
                readonly property int failed: root.entries.filter(e => e.outcome === "failed").length
                readonly property real seconds: root.entries.reduce((n, e) => n + (e.seconds || 0), 0)
                title: qsTr("History") + "   ·   " + qsTr("%n session(s)", "", root.entries.length)
                       + (failed ? "  ·  " + qsTr("%1 failed").arg(failed) : "")
                       + (seconds > 0 ? "  ·  " + qsTr("%1 connected").arg(root.duration(seconds)) : "")
                    visible: root.entries.length > 0
                    // Header and rows share the column widths, so they line up without lines.
                    component HistoryRow: RowLayout {
                        property alias dot: dotItem
                        property alias date: dateLabel
                        property alias end: endLabel
                        property alias length: lengthLabel
                        property alias connect: connectLabel
                        property alias result: resultLabel
                        Layout.fillWidth: true
                        spacing: 18
                        Rectangle { id: dotItem; width: 8; height: 8; radius: 4; color: "transparent" }
                        Label { id: dateLabel; Layout.preferredWidth: 150; color: theme.foreground }
                        Label { id: endLabel; Layout.preferredWidth: 70; color: theme.foreground }
                        Label { id: lengthLabel; Layout.preferredWidth: 100; color: theme.foreground }
                        Label { id: connectLabel; Layout.preferredWidth: 90; color: theme.foreground }
                        Label { id: resultLabel; Layout.fillWidth: true; elide: Text.ElideRight; color: theme.muted }
                    }
                    HistoryRow {
                        Layout.bottomMargin: 2
                        date.text: qsTr("Started"); date.color: theme.muted; date.font.weight: Font.DemiBold; date.font.pixelSize: 12
                    end.text: qsTr("Ended"); end.color: theme.muted; end.font.weight: Font.DemiBold; end.font.pixelSize: 12
                    connect.text: qsTr("Connect time"); connect.color: theme.muted; connect.font.weight: Font.DemiBold; connect.font.pixelSize: 12
                        length.text: qsTr("Duration"); length.color: theme.muted; length.font.weight: Font.DemiBold; length.font.pixelSize: 12
                        result.text: qsTr("Result"); result.font.weight: Font.DemiBold; result.font.pixelSize: 12
                    }
                    Repeater {
                        model: root.entries
                        HistoryRow {
                            dot.color: modelData.outcome === "failed" ? theme.color("red")
                                     : modelData.outcome === "open" ? theme.color("green") : theme.muted
                            date.text: { translator.language; return new Date(modelData.start).toLocaleString(Qt.locale(), Locale.ShortFormat) }
                            // How long from Connect until the session was up; Spice opens elsewhere, so none.
                            connect.text: modelData.connectMs === undefined ? "–"
                                        : modelData.connectMs < 1000 ? qsTr("%1 ms").arg(Math.round(modelData.connectMs))
                                        : qsTr("%1 s").arg((modelData.connectMs / 1000).toFixed(1))
                            end.text: {
                            if (modelData.seconds === undefined || modelData.outcome === "open") return ""
                            translator.language
                            return new Date(new Date(modelData.start).getTime() + modelData.seconds * 1000).toLocaleTimeString(Qt.locale(), Locale.ShortFormat)
                        }
                        length.text: modelData.outcome === "open" ? qsTr("connected now")
                                       : modelData.outcome === "interrupted" ? qsTr("cut short")
                                       : modelData.outcome === "opened" ? qsTr("opened")
                                       : root.duration(modelData.seconds)
                            result.text: modelData.outcome === "failed" ? (modelData.detail || qsTr("failed"))
                                       : modelData.outcome === "open" ? qsTr("connected")
                                       : modelData.outcome === "opened" ? qsTr("opened in an external app") : qsTr("ok")
                            result.color: modelData.outcome === "failed" ? theme.color("red") : theme.muted
                        }
                    }
                    JiButton {
                        Layout.alignment: Qt.AlignRight
                        text: qsTr("Clear history…")
                        flat: true
                        font.pixelSize: 12
                        implicitHeight: 28
                        onClicked: {
                            const id = root.host.id
                            confirmDialog.ask(qsTr("Clear the history of %1?").arg(root.host.name),
                                              qsTr("Every session recorded for this host goes. This can't be undone."),
                                              qsTr("Clear history"), () => backend.clearHistory(id))
                        }
                    }
                }
            }

            Item { implicitHeight: 24 }
        }
    }
}
