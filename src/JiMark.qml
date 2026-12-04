import QtQuick

// The Ji mark: an element tile from the periodic table (29, copper, which
// conducts; Ji makes connections). Drawn here rather than shown as a picture,
// so it takes the theme's own colors and follows a switch of theme.
Rectangle {
    id: mark
    property real size: 112
    width: size
    height: size
    radius: size * 0.16
    color: theme.background
    border.color: theme.foreground
    border.width: Math.max(2, size * 0.045)

    Text {
        x: mark.size * 0.1
        y: mark.size * 0.08
        text: "29"
        color: theme.foreground
        font.pixelSize: mark.size * 0.17
        font.bold: true
    }
    Text {
        anchors.right: parent.right
        anchors.rightMargin: mark.size * 0.1
        y: mark.size * 0.11
        text: "[Ar] 3d<sup>10</sup> 4s<sup>1</sup>"
        textFormat: Text.RichText
        color: theme.foreground
        font.pixelSize: mark.size * 0.065
    }
    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        y: mark.size * 0.24
        text: "Jǐ"
        color: theme.foreground
        font.pixelSize: mark.size * 0.42
        font.bold: true
    }
    Rectangle {
        x: mark.size * 0.1
        width: mark.size * 0.8
        y: mark.size * 0.74
        height: Math.max(1, mark.size * 0.02)
        color: theme.foreground
    }
    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        y: mark.size * 0.78
        text: "(Table)"
        color: theme.foreground
        font.pixelSize: mark.size * 0.11
        font.bold: true
    }
}
