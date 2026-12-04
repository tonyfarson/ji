import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// "Color from", on a host or a folder (0.8 layered settings, Tony 2026-12-02):
// Inherit (the folder's choice, else the app's, as shown), or the host's
// connection type, its folder's color, its first tag, its environment tag, or
// a picked color. The nearest choice wins: host, then folder, then the app.
ColumnLayout {
    id: root
    property string from: ""            // "" inherits
    property string slot: ""            // for "pick"
    property var inherited: ({ from: "type", slot: "", source: "" })
    // The choices besides Inherit: hosts get them all; a folder no picked color (Tony, 2026-12-02).
    property var choices: ["type", "folder", "firsttag", "env", "pick"]
    signal edited(string from, string slot)
    spacing: 6

    // "Inherit" first; the choice that would only repeat what is inherited is left out.
    // A choice saved before (such as a folder's picked color from testing) still shows until changed.
    readonly property var keys: [""].concat(choices.filter(c => c !== inherited.from || c === from))
                                     .concat(from && choices.indexOf(from) < 0 ? [from] : [])
    RowLayout {
        Layout.fillWidth: true
        Label { text: qsTr("Color from"); color: theme.foreground; Layout.fillWidth: true }
        ComboBox {
            Layout.preferredWidth: 300
            model: root.keys.map(k => k === "" ? qsTr("Inherit") : win.colorFromName(k))
            currentIndex: Math.max(0, root.keys.indexOf(root.from))
            onActivated: {
                root.from = root.keys[currentIndex]
                if (root.from === "pick" && !root.slot) root.slot = "accent"
                root.edited(root.from, root.slot)
            }
        }
    }
    Label {
        Layout.fillWidth: true
        visible: root.from === ""
        horizontalAlignment: Text.AlignRight
        color: theme.muted
        font.pixelSize: 12
        text: root.inherited.source
              ? qsTr("Inherits %1 from the folder %2").arg(win.colorFromName(root.inherited.from)).arg(root.inherited.source.split("/").join(" / "))
              : qsTr("Inherits %1 from Settings").arg(win.colorFromName(root.inherited.from))
    }
    SlotPicker {
        Layout.fillWidth: true
        visible: root.from === "pick"
        slot: root.slot
        onChosen: s => { root.slot = s; root.edited(root.from, s) }
    }
}
