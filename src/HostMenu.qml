import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

// The per-host menu, from the ⋯ button or a right-click.
JiMenu {
    id: hostMenuRoot
    property var host: ({})
    width: 300
    readonly property bool isSsh: host.protocol === "ssh"
    // Spice always opens in Remote Viewer, so it has no fullscreen or pop out of Ji's.
    readonly property bool inJi: host.protocol === "ssh" || host.protocol === "rdp" || host.protocol === "vnc"

    function openFor(h, item, x, y) {
        host = h
        popup(item, x, y)
    }

    MenuItem { text: qsTr("Host details"); icon.source: "qrc:/icons/tiles.svg"; icon.color: theme.foreground; onTriggered: win.pickHost(hostMenuRoot.host.id) }
    MenuItem { text: qsTr("Show details (tabbed)"); icon.source: "qrc:/icons/tabs.svg"; icon.color: theme.foreground; onTriggered: win.openPageTab("host", hostMenuRoot.host.id) }
    MenuSeparator {}
    MenuItem { text: qsTr("Connect"); icon.source: "qrc:/icons/play.svg"; icon.color: theme.foreground; onTriggered: win.openHost(hostMenuRoot.host, {}) }
    MenuItem { text: qsTr("Fullscreen"); visible: hostMenuRoot.inJi; height: visible ? implicitHeight : 0; icon.source: "qrc:/icons/fullscreen.svg"; icon.color: theme.foreground; onTriggered: win.openHost(hostMenuRoot.host, { fullscreen: true }) }
    MenuItem { text: qsTr("Pop out"); visible: hostMenuRoot.inJi; height: visible ? implicitHeight : 0; icon.source: "qrc:/icons/popout.svg"; icon.color: theme.foreground; onTriggered: win.popOutHost(hostMenuRoot.host) }
    MenuItem { text: qsTr("Connect in new tab"); visible: hostMenuRoot.isSsh; height: visible ? implicitHeight : 0; icon.source: "qrc:/icons/tabs.svg"; icon.color: theme.foreground; onTriggered: win.openHost(hostMenuRoot.host, { newTab: true }) }
    MenuItem {
        text: hostMenuRoot.host.favorite ? qsTr("Remove from favorites") : qsTr("Add to favorites")
        icon.source: hostMenuRoot.host.favorite ? "qrc:/icons/starred.svg" : "qrc:/icons/star.svg"
        icon.color: hostMenuRoot.host.favorite ? theme.accent : theme.foreground
        onTriggered: backend.toggleFavorite(hostMenuRoot.host.id)
    }
    MenuSeparator {}
    MenuItem { text: qsTr("Edit…"); icon.source: "qrc:/icons/edit.svg"; icon.color: theme.foreground; onTriggered: win.editHost(hostMenuRoot.host.id) }
    MenuItem { text: qsTr("Duplicate"); icon.source: "qrc:/icons/duplicate.svg"; icon.color: theme.foreground
        onTriggered: Qt.callLater(win.duplicateHost, hostMenuRoot.host.id) }
    MenuItem { text: qsTr("Save password…"); visible: hostMenuRoot.host.protocol === "ssh" || hostMenuRoot.host.protocol === "rdp" || hostMenuRoot.host.protocol === "vnc"
        height: visible ? implicitHeight : 0; icon.source: "qrc:/icons/key.svg"; icon.color: theme.foreground
        onTriggered: win.askPassword(hostMenuRoot.host.id) }
    MenuItem { text: qsTr("Copy address"); icon.source: "qrc:/icons/copy.svg"; icon.color: theme.foreground; onTriggered: backend.copyText(hostMenuRoot.host.address) }
    // Copy a public key to the server with ssh-copy-id, in a tab.
    JiMenu {
        id: keyMenu
        title: qsTr("Copy key to server")
        enabled: hostMenuRoot.isSsh
        icon.source: "qrc:/icons/key.svg"
        icon.color: theme.foreground
        property var keys: []
        onAboutToShow: keys = backend.publicKeys()
        Instantiator {
            model: keyMenu.keys
            delegate: MenuItem {
                required property string modelData
                text: modelData.split("/").pop()
                onTriggered: win.copyKeyTo(hostMenuRoot.host, modelData)
            }
            onObjectAdded: (index, object) => keyMenu.insertItem(index, object)
            onObjectRemoved: (index, object) => keyMenu.removeItem(object)
        }
        MenuItem { text: qsTr("No key in ~/.ssh (make one with ssh-keygen)"); enabled: false; visible: keyMenu.keys.length === 0; height: visible ? implicitHeight : 0 }
    }
    MenuItem { text: qsTr("Copy SSH command"); visible: hostMenuRoot.isSsh; height: visible ? implicitHeight : 0; icon.source: "qrc:/icons/terminal.svg"; icon.color: theme.foreground; onTriggered: backend.copyText(backend.sshCommand(hostMenuRoot.host.id)) }
    JiMenu {
        id: moveMenu
        title: qsTr("Move to folder")
        icon.source: "qrc:/icons/folder.svg"
        icon.color: theme.foreground
        MenuItem { text: qsTr("No folder"); enabled: (hostMenuRoot.host.folder || "") !== ""; onTriggered: backend.moveHost(hostMenuRoot.host.id, "") }
        Instantiator {
            model: backend.folders
            delegate: MenuItem {
                text: "    ".repeat(modelData.depth) + modelData.name
                enabled: modelData.path !== hostMenuRoot.host.folder
                onTriggered: backend.moveHost(hostMenuRoot.host.id, modelData.path)
            }
            onObjectAdded: (index, object) => moveMenu.insertItem(index + 1, object)
            onObjectRemoved: (index, object) => moveMenu.removeItem(object)
        }
        MenuSeparator {}
        MenuItem { text: qsTr("New folder…"); onTriggered: win.newFolder(hostMenuRoot.host.folder || "", hostMenuRoot.host.id) }
    }
    MenuSeparator {}
    MenuItem { text: qsTr("Delete host…"); icon.source: "qrc:/icons/trash.svg"; icon.color: theme.color("red"); onTriggered: win.confirmDelete(hostMenuRoot.host.id) }
}
