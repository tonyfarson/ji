import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

// A host on the Home tab's Table of Hosts, laid out like an element in the
// periodic table: protocol top left, up to three tags top right, the two
// letters the collapsed sidebar shows in the middle, the name under them.
// Hovering flips it (after the "Flip tiles" delay; Space flips the keyboard's
// tile) to show the name, folder, every tag and the first notes.
Item {
    id: tile
    property var host: ({})
    property bool current: false     // keyboard cursor
    property bool open: false        // has a live session
    property bool flippedByKey: false
    property bool keepFlipped: false     // the Home tab remembers a turned tile across a refresh
    signal hoverFlipStarted()
    signal hoverEnded()
    signal activated()
    signal menuRequested(Item item, real x, real y)

    // A small heading with a line running to the right edge, on the tile's back.
    component SectionRule: Item {
        property string title
        height: ruleLabel.implicitHeight + tile.px(3)
        Label {
            id: ruleLabel
            anchors.bottom: parent.bottom
            text: parent.title
            font.pixelSize: tile.px(8)
            font.weight: Font.DemiBold
            color: theme.foreground
            opacity: 0.75
        }
        Rectangle {
            anchors.left: ruleLabel.right
            anchors.leftMargin: tile.px(4)
            anchors.right: parent.right
            anchors.verticalCenter: ruleLabel.verticalCenter
            height: 1
            color: theme.foreground
            opacity: 0.4
        }
    }

    // Every size in the tile scales with it: written for a 120-pixel tile.
    readonly property real unit: Math.min(width, height) / 120
    function px(n) { return Math.max(1, Math.round(n * unit)) }
    readonly property color tileColor: win.hostColor(host)
    readonly property var shownTags: (host.tags || []).filter(t => t !== host.protocol)
    // -1: hover never flips; otherwise the wait in milliseconds.
    readonly property int flipDelay: backend.settings.tileFlipDelay === undefined ? 250 : backend.settings.tileFlipDelay
    property bool hoverFlip: false
    readonly property bool flipped: hoverFlip || flippedByKey || keepFlipped
    readonly property bool lit: hover.hovered || current


    Timer {
        id: flipTimer
        interval: Math.max(0, tile.flipDelay)
        onTriggered: { tile.hoverFlip = hover.hovered; if (tile.hoverFlip) tile.hoverFlipStarted() }
    }

    Flipable {
        id: card
        anchors.fill: parent
        anchors.margins: tile.px(3)

        transform: Rotation {
            id: rotation
            origin.x: card.width / 2
            origin.y: card.height / 2
            axis { x: 0; y: 1; z: 0 }
            angle: tile.flipped ? 180 : 0
            Behavior on angle { NumberAnimation { duration: backend.settings.tileFlipSpeed === undefined ? 260 : backend.settings.tileFlipSpeed; easing.type: Easing.InOutQuad } }
        }

        front: Rectangle {
            id: front
            anchors.fill: parent
            radius: height * 0.16      // the Ji mark's corners
            color: win.tint(tile.tileColor, tile.lit ? 0.36 : 0.22)
            // A bold border in the Ji mark's color; only the fill takes the host's color.
            // The keyboard's tile takes the accent.
            border.width: Math.max(2, tile.px(4.5))
            border.color: tile.current ? theme.accent : theme.foreground

            Label {
                id: protocolLabel
                x: tile.px(10); y: tile.px(8)
                text: (tile.host.protocol || "").toUpperCase()
                font.pixelSize: tile.px(10)
                font.weight: Font.DemiBold
                color: theme.foreground
            }
            // Up to three tags, a few letters each, in a line from the right edge.
            Row {
                anchors.right: parent.right
                anchors.rightMargin: tile.px(10)
                y: tile.px(8)
                spacing: tile.px(4)
                // Right-aligned, in reading order: the first tag reads first (Tony, 2026-12-02).
                Repeater {
                    model: tile.shownTags.slice(0, 3)
                    Label {
                        text: modelData.slice(0, 4)
                        font.pixelSize: tile.px(9)
                        color: theme.foreground
                    }
                }
                Label {
                    visible: tile.shownTags.length > 3
                    text: "+" + (tile.shownTags.length - 3)
                    font.pixelSize: tile.px(9)
                    color: theme.foreground
                    opacity: 0.7
                }
            }
            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.top
                anchors.verticalCenterOffset: parent.height * 0.47
                text: win.hostInitials(tile.host)
                font.pixelSize: Math.round(parent.height * 0.3)
                font.weight: Font.DemiBold
                color: theme.strongForeground
            }
            // The rule above the name, as on the Ji mark.
            Rectangle {
                x: parent.width * 0.1
                width: parent.width * 0.8
                y: parent.height * 0.72
                height: Math.max(1, tile.px(2))
                color: theme.foreground
                opacity: 0.8
            }
            Label {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: tile.px(8)
                anchors.rightMargin: tile.px(8)
                anchors.verticalCenter: parent.top
                anchors.verticalCenterOffset: parent.height * 0.85
                horizontalAlignment: Text.AlignHCenter
                text: tile.host.name || ""
                font.pixelSize: tile.px(11)
                color: theme.foreground
                elide: Text.ElideRight
            }
            // A live session shows as a dot in the accent, centered under the
            // connection type (SSH, RDP…), only while connected (Tony, 2026-12-02).
            Rectangle {
                visible: tile.open
                width: tile.px(8); height: width; radius: width / 2
                anchors.horizontalCenter: protocolLabel.horizontalCenter
                anchors.top: protocolLabel.bottom
                anchors.topMargin: tile.px(3)
                color: theme.accent
            }
        }

        back: Rectangle {
            anchors.fill: parent
            radius: height * 0.16
            color: win.tint(tile.tileColor, 0.42)
            border.width: Math.max(2, tile.px(4.5))
            border.color: tile.current ? theme.accent : theme.foreground
            clip: true

            Column {
                anchors.fill: parent
                anchors.margins: tile.px(9)
                anchors.bottomMargin: tile.px(30)     // room for the star
                spacing: 2
                Label {
                    width: parent.width - tile.px(22)
                    text: tile.host.name || ""
                    font.pixelSize: tile.px(11)
                    font.weight: Font.DemiBold
                    color: theme.strongForeground
                    elide: Text.ElideRight
                }
                Label {
                    width: parent.width
                    text: tile.host.folder || qsTr("No folder")
                    font.pixelSize: tile.px(9)
                    color: theme.foreground
                    elide: Text.ElideRight
                }
                SectionRule { width: parent.width; title: qsTr("Tags") }
                Label {
                    width: parent.width
                    text: (tile.host.tags || []).join(" · ")
                    font.pixelSize: tile.px(9)
                    color: theme.foreground
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }
                SectionRule { width: parent.width; title: qsTr("Notes"); visible: (tile.host.notes || "") !== "" }
                Label {
                    width: parent.width
                    visible: (tile.host.notes || "") !== ""
                    text: tile.host.notes || ""
                    font.pixelSize: tile.px(9)
                    font.italic: true
                    color: theme.foreground
                    wrapMode: Text.Wrap
                    maximumLineCount: 3
                    elide: Text.ElideRight
                }
            }
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: event => event.button === Qt.RightButton ? tile.menuRequested(tile, event.x, event.y) : tile.activated()
    }

    // Hover is read by a handler, not the MouseArea, so the star on top of it
    // doesn't count as leaving the tile.
    HoverHandler {
        id: hover
        onHoveredChanged: {
            if (hovered && tile.flipDelay >= 0) {
                if (tile.flipDelay === 0) { tile.hoverFlip = true; tile.hoverFlipStarted() }
                else flipTimer.restart()
            } else if (!hovered) {
                flipTimer.stop()
                tile.hoverFlip = false
                tile.hoverEnded()
            }
        }
    }

    // On the back: the favorite star, clickable.
    // The back of the tile: ⋯ top right for the host menu, the star bottom right (Tony, 2026-12-02).
    IconButton {
        id: backMore
        visible: tile.flipped && rotation.angle > 90
        anchors.right: card.right
        anchors.top: card.top
        anchors.margins: tile.px(5)
        implicitWidth: tile.px(26)
        implicitHeight: tile.px(26)
        padding: tile.px(5)
        iconName: "more"
        tint: theme.foreground
        tip: qsTr("More")
        onClicked: tile.menuRequested(backMore, 0, backMore.height)
    }
    IconButton {
        visible: tile.flipped && rotation.angle > 90
        anchors.right: card.right
        anchors.bottom: card.bottom
        anchors.margins: tile.px(5)
        implicitWidth: tile.px(26)
        implicitHeight: tile.px(26)
        padding: tile.px(5)
        iconName: tile.host.favorite ? "starred" : "star"
        tint: tile.host.favorite ? theme.accent : theme.foreground
        tip: tile.host.favorite ? qsTr("Remove from favorites") : qsTr("Add to favorites")
        onClicked: backend.toggleFavorite(tile.host.id)
    }
}
