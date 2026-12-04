import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import QMLTermWidget

// One SSH session, drawn inside Ji with the theme's terminal colors.
Item {
    id: root
    property var host: ({})
    property bool ended: false
    // ssh's exit status: 255 when the connection failed or dropped.
    signal finishedWith(int code)
    readonly property string exitFile: backend.newExitFile()
    // ssh runs LocalCommand once the login is through: it touches this file,
    // which is how Ji knows the session is up (for the connect time).
    readonly property string upFile: exitFile + ".up"
    // A saved password goes to ssh through SSH_ASKPASS: the helper, user and
    // address arrive as $3 to $5 of the launch script (empty: ssh asks as usual).
    readonly property var askpass: backend.sshAskpass(host)
    readonly property string askpassSetup: "if [ -n \"$3\" ]; then export SSH_ASKPASS=\"$3\" SSH_ASKPASS_REQUIRE=force JI_ASKPASS_USER=\"$4\" JI_ASKPASS_HOST=\"$5\"; fi;"
    signal connectedUp()
    Timer {
        interval: 150
        repeat: true
        running: !root.host.copyKey && !root.ended
        onTriggered: if (backend.takeUpMark(root.upFile)) { stop(); root.connectedUp() }
    }
    signal titleChanged2(string title)

    function focusTerminal() { if (ended) failed.focusFirst(); else terminal.forceActiveFocus() }
    function sendText(text) { session.sendText(text) }
    function copy() { terminal.copyClipboard() }
    // Copy the selection if there is one; otherwise send the key on to the
    // remote program (Ctrl+C interrupts, Ctrl+X is nano's exit and more).
    function copyOrSend(controlCode) {
        if (!backend.copyFromTerminal(terminal)) session.sendText(controlCode)
    }
    function paste() { terminal.pasteClipboard() }

    Rectangle { anchors.fill: parent; color: theme.background }

    QMLTermWidget {
        id: terminal
        // Sized by hand, never below a few cells: the widget can't take a
        // zero or negative size (it aborts).
        x: 6
        y: 6
        width: Math.max(40, root.width - 12)
        height: Math.max(40, root.height - 12)
        font.family: "monospace"
        font.pointSize: 11
        colorScheme: terminalScheme.name
        enableBold: true
        blinkingCursor: true
        session: QMLTermSession {
            id: session
            // sh runs ssh and writes its exit status where Ji can read it.
            shellProgram: "sh"
            // "Copy key to server" runs ssh-copy-id instead, and waits for
            // Enter at the end so its result can be read.
            shellProgramArgs: root.host.copyKey
                ? ["-c", "f=$1; m=$2; " + root.askpassSetup + " shift 5; ssh-copy-id \"$@\"; echo $? >\"$f\"; printf '\\n%s' \"$m\"; read _",
                   "ji-ssh", root.exitFile, qsTr("Press Enter to close this tab."), root.askpass[0] || "", root.askpass[1] || "",
                   root.askpass[2] || "", "-i", root.host.copyKey]
                  .concat(backend.sshArguments(root.host))
                : ["-c", "f=$1; m=$2; " + root.askpassSetup + " shift 5; ssh \"$@\"; echo $? >\"$f\"", "ji-ssh", root.exitFile, "",
                   root.askpass[0] || "", root.askpass[1] || "", root.askpass[2] || "",
                   "-o", "PermitLocalCommand=yes", "-o", "LocalCommand=touch " + root.upFile]
                  .concat(backend.sshArguments(root.host))
            onFinished: {
                const code = backend.takeExitCode(root.exitFile)
                if (code === 255) { root.ended = true; Qt.callLater(() => failed.focusFirst()) }
                root.finishedWith(code)
            }
            onTitleChanged: root.titleChanged2(session.title)
        }
        Component.onCompleted: {
            session.startShellProgram()
            forceActiveFocus()
        }
        // A resize (dragging a tile's edge) can leave the view above the
        // prompt; if it was at the bottom, it goes back there.
        property bool atBottom: true
        onScrollbarValueChanged: if (!resizeSettle.running) atBottom = scrollbarCurrentValue >= scrollbarMaximum
        onWidthChanged: resizeSettle.restart()
        onHeightChanged: resizeSettle.restart()
        Timer {
            id: resizeSettle
            interval: 60
            // Shift+End is the terminal's own "scroll to bottom", handled here
            // and never sent on. Full-screen programs (vim, htop) have no
            // scrollback, so they never get it.
            onTriggered: if (terminal.atBottom && terminal.scrollbarMaximum > 0
                             && terminal.scrollbarCurrentValue < terminal.scrollbarMaximum)
                terminal.simulateKeyPress(Qt.Key_End, Qt.ShiftModifier, true, 0, "")
        }


        QMLTermScrollbar {
            terminal: terminal
            width: 8
            Rectangle {
                anchors.fill: parent
                radius: 4
                color: theme.muted
                opacity: 0.6
            }
        }
    }

    // When the connection fails or drops: why, and the ways on (one piece for every type).
    FailedScreen {
        id: failed
        anchors.fill: parent
        visible: root.ended
        hostName: root.host.name || ""
        hostId: root.host.id || ""
        reason: ""
        onReconnect: win.reconnect(root)
        onCloseTab: win.closeSessionOf(root)
    }
}
