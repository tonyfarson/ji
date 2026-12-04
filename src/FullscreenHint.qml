import QtQuick
import QtQuick.Controls
import QtQuick.Shapes

// On the start page in fullscreen, while the floating controls are hidden:
// a swooping arrow up to the corner where the rail and the top bar meet, and
// how to show them. Drawn in the theme's muted color.
Item {
    id: root
    width: 300
    height: 120

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: theme.muted
            strokeWidth: 2
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            // From just left of the text, curving up into the corner.
            startX: 62; startY: 92
            PathCubic { x: 10; y: 12; control1X: 18; control1Y: 96; control2X: 6; control2Y: 50 }
        }
        ShapePath {
            strokeColor: theme.muted
            strokeWidth: 2
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            // The arrowhead at the corner.
            startX: 1; startY: 22
            PathLine { x: 10; y: 12 }
            PathLine { x: 21; y: 19 }
        }
    }
    Label {
        x: 72
        y: 80
        text: qsTr("Super+B to show controls")
        color: theme.muted
        font.pixelSize: 14
    }
}
