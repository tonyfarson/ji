import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// A section of an editor (host or folder): a heading over its fields, one of
// the sections of a scrolling SectionPage (Tony, 2026-12-04).
ColumnLayout {
    id: section
    property string title
    property string words
    property string query
    property bool available: true       // e.g. Display only for RDP
    property int sectionIndex: -1       // its place in the page's list of sections
    width: parent ? parent.width : implicitWidth
    Layout.fillWidth: true
    Layout.topMargin: 8
    spacing: 10
    Label {
        text: section.title
        font.pixelSize: 15
        font.weight: Font.DemiBold
        color: theme.strongForeground
    }
}
