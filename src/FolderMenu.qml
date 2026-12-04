import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

// The ⋯ and right-click menu on a folder.
JiMenu {
    id: folderMenuRoot
    property var folder: ({})
    width: 280
    function openFor(f, item, x, y) { folder = f; popup(item, x, y) }

    MenuItem { text: qsTr("Folder details"); icon.source: "qrc:/icons/tiles.svg"; icon.color: theme.foreground
        onTriggered: win.openFolder(folderMenuRoot.folder.path) }
    MenuItem { text: qsTr("Show details (tabbed)"); icon.source: "qrc:/icons/tabs.svg"; icon.color: theme.foreground
        onTriggered: win.openPageTab("folder", folderMenuRoot.folder.path) }
    MenuSeparator {}
    MenuItem { text: qsTr("New host here"); icon.source: "qrc:/icons/plus.svg"; icon.color: theme.foreground
        onTriggered: win.newHost({ folder: folderMenuRoot.folder.path, protocol: "ssh", port: 22 }) }
    MenuItem { text: qsTr("New folder inside"); icon.source: "qrc:/icons/folder-plus.svg"; icon.color: theme.foreground
        onTriggered: win.newFolder(folderMenuRoot.folder.path, "") }
    MenuItem { text: qsTr("Edit…"); icon.source: "qrc:/icons/edit.svg"; icon.color: theme.foreground
        onTriggered: win.editFolder(folderMenuRoot.folder.path) }
    MenuSeparator {}
    MenuItem { text: qsTr("Delete folder…"); icon.source: "qrc:/icons/trash.svg"; icon.color: theme.color("red")
        onTriggered: win.confirmRemoveFolder(folderMenuRoot.folder.path) }
}
