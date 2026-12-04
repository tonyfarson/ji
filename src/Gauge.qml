import QtQuick
import QtQuick.Controls

// A ring gauge in theme colors: the track in the selection color, the value
// in the accent, turning yellow past 75% and red past 90%.
Item {
    id: gauge
    property real value: 0            // 0 to 1
    property bool known: true         // false: no reading yet
    property string title
    property string detail
    property string centerText: ""    // in place of the percentage
    // The ring takes the width it is given (up to 190 pixels), the labels sit under it.
    readonly property real ringSize: Math.max(72, Math.min(width, 190))
    implicitWidth: 92
    implicitHeight: ringSize + labels.implicitHeight - ringSize * 0.08

    readonly property color valueColor: !known ? theme.muted
        : value >= 0.9 ? theme.color("red") : value >= 0.75 ? theme.color("yellow") : theme.accent

    Canvas {
        id: ring
        anchors.horizontalCenter: parent.horizontalCenter
        width: gauge.ringSize
        height: gauge.ringSize
        readonly property real thickness: Math.max(6, width * 0.09)
        property real shown: gauge.known ? Math.max(0, Math.min(1, gauge.value)) : 0
        Behavior on shown { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
        onShownChanged: requestPaint()
        Connections { target: theme; function onChanged() { ring.requestPaint() } }
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            const r = width / 2 - thickness / 2 - 1
            const start = Math.PI * 0.75, sweep = Math.PI * 1.5
            ctx.lineCap = "round"
            ctx.lineWidth = thickness
            ctx.strokeStyle = theme.selection
            ctx.beginPath(); ctx.arc(width / 2, height / 2, r, start, start + sweep); ctx.stroke()
            if (shown > 0) {
                ctx.strokeStyle = gauge.valueColor
                ctx.beginPath(); ctx.arc(width / 2, height / 2, r, start, start + sweep * shown); ctx.stroke()
            }
        }
        Label {
            anchors.centerIn: parent
            text: gauge.centerText !== "" ? gauge.centerText : gauge.known ? Math.round(gauge.value * 100) + "%" : "–"
            font.pixelSize: ring.width * 0.2
            font.weight: Font.DemiBold
            color: theme.strongForeground
        }
    }
    Column {
        id: labels
        anchors.top: ring.bottom
        anchors.topMargin: -ring.width * 0.08
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 1
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: gauge.title
            font.weight: Font.DemiBold
            font.pixelSize: Math.max(13, gauge.ringSize * 0.09)
            color: theme.foreground
        }
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: gauge.detail
            font.pixelSize: Math.max(11, gauge.ringSize * 0.07)
            color: theme.muted
        }
    }
}
