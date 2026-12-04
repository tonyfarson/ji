import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// Spike for 0.6: each named host opens in a tab here, drawn by Ji's own
// session view. "Pop out" moves the live view into its own top-level window;
// "Pop in", or closing that window, moves it back. Watch the "up for" timer:
// if the connection dropped, the session view shows its ended screen.
ApplicationWindow {
    id: win
    visible: true
    width: 1200; height: 800
    title: "Ji pop-out spike"
    color: theme.background
    Material.theme: theme.dark ? Material.Dark : Material.Light
    Material.foreground: theme.foreground
    Material.background: theme.background
    Material.accent: theme.accent

    // Called by the session views; the real app's versions are in Main.qml.
    function tint(c, a) { const q = Qt.lighter(c, 1.0); return Qt.rgba(q.r, q.g, q.b, a) }
    function reconnect(terminal) { console.log("spike: reconnect asked") }
    function closeSessionOf(terminal) { console.log("spike: close asked") }

    function hostNamed(name) {
        const all = backend.hosts
        for (let i = 0; i < all.length; ++i)
            if ((all[i].name || "").toLowerCase() === name.toLowerCase()) return all[i]
        return null
    }

    header: TabBar {
        id: tabs
        Repeater {
            model: hostNames
            TabButton { text: modelData; width: implicitWidth + 24 }
        }
    }

    StackLayout {
        anchors.fill: parent
        currentIndex: tabs.currentIndex
        Repeater {
            model: hostNames
            delegate: Item {
                id: holder
                required property string modelData
                readonly property var host: win.hostNamed(modelData)
                property bool poppedOut: false
                property var session: null
                property int upSeconds: 0

                function popOut() {
                    if (!session || poppedOut) return
                    poppedOut = true
                    session.parent = popWindow.contentItem
                    popWindow.show()
                    popWindow.requestActivate()
                    session.focusTerminal()
                }
                function popIn() {
                    if (!session || !poppedOut) return
                    poppedOut = false
                    session.parent = slot
                    popWindow.hide()
                    win.requestActivate()
                    session.focusTerminal()
                }

                // --auto flips pop out and pop in every 4 s, for a check without a person.
                Timer {
                    interval: 4000; repeat: true
                    running: Qt.application.arguments.indexOf("--auto") > 0 && holder.session !== null
                    onTriggered: {
                        if (holder.upSeconds < 12) return   // let a desktop draw first
                        holder.poppedOut ? holder.popIn() : holder.popOut()
                        console.log("spike:", holder.modelData, holder.poppedOut ? "out" : "in", "ended:", holder.session.ended)
                    }
                }
                Timer { interval: 1000; repeat: true; running: holder.session !== null; onTriggered: holder.upSeconds++ }

                RowLayout {
                    id: bar
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 }
                    Label {
                        text: holder.host
                              ? holder.host.name + " (" + holder.host.protocol + "), up for " + holder.upSeconds + " s"
                                + (holder.session && holder.session.ended ? ", ENDED" : "")
                              : "No saved host named " + holder.modelData
                        Layout.fillWidth: true
                    }
                    Button {
                        text: holder.poppedOut ? "Pop in" : "Pop out"
                        enabled: holder.session !== null
                        onClicked: holder.poppedOut ? holder.popIn() : holder.popOut()
                    }
                }

                // Where the session lives while it is popped in.
                Item {
                    id: slot
                    anchors { left: parent.left; right: parent.right; top: bar.bottom; bottom: parent.bottom; topMargin: 6 }
                    Label {
                        anchors.centerIn: parent
                        visible: holder.poppedOut
                        text: "Popped out: in its own window"
                    }
                }

                Window {
                    id: popWindow
                    // A top-level window, not a dialog of the main window, so
                    // Hyprland places it like any other app window.
                    transientParent: null
                    width: 1000; height: 700
                    color: theme.background
                    title: "Ji: " + holder.modelData
                    onClosing: (close) => { close.accepted = false; holder.popIn() }
                }

                Component.onCompleted: {
                    if (!host) return
                    const file = host.protocol === "rdp" ? "qrc:/RdpSession.qml"
                               : host.protocol === "vnc" ? "qrc:/VncSession.qml"
                               : host.protocol === "ssh" ? "qrc:/SshTerminal.qml" : ""
                    if (!file) return
                    const c = Qt.createComponent(file)
                    if (c.status !== Component.Ready) { console.log("spike:", c.errorString()); return }
                    session = c.createObject(slot, { host: host })
                    session.anchors.fill = Qt.binding(() => session.parent)
                }
            }
        }
    }
}
