import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

// A session popped out of the main window into its own window (0.6, Tony,
// 2026-12-01). It is an ordinary top-level window, so Omarchy places it by the
// workspace's mode, and Super+F, Super+Ctrl+F and Super+Alt+F work as for any
// window. The floating controls (top edge or Super+B) work in it whether it is
// fullscreen or not, the same for SSH, RDP and VNC (Tony, 2026-12-02).
// Closing it pops the session back in.
Window {
    id: pw
    property string sid
    property var session: null           // the session view (SshTerminal, RdpSession, VncSession)
    readonly property alias holder: holder   // where the session view is put while popped out
    signal popInRequested()
    signal closeRequested(string sid)

    // A window of its own, not a dialog of the main window.
    transientParent: null
    width: 1100
    height: 720
    minimumWidth: 320
    minimumHeight: 240
    color: theme.background

    Material.theme: theme.dark ? Material.Dark : Material.Light
    Material.accent: theme.accent
    Material.primary: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground
    Material.roundedScale: theme.radius

    readonly property bool fullscreen: visibility === Window.FullScreen
    // Super+B, or the top edge: as in the main window's fullscreen session.
    property bool keys: false
    onFullscreenChanged: hideControls()
    function hideControls() {
        keys = false
        if (session) session.focusTerminal()
    }
    function toggleControls() {
        if (keys) { hideControls(); return }
        keys = true
        Qt.callLater(bar.focusFirst)
    }

    onClosing: close => { close.accepted = false; pw.popInRequested() }

    Item {
        id: holder
        anchors.fill: parent
    }

    // A click on the session while the controls show puts them away.
    MouseArea {
        anchors.fill: parent
        z: 5
        visible: pw.keys
        enabled: pw.keys
        onPressed: pw.hideControls()
    }

    FullscreenBar {
        id: bar
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        z: 50
        showTabs: false
        poppedOut: true
        windowFullscreen: pw.fullscreen
        forceShown: pw.keys
        currentSid: pw.sid
        session: pw.session
        onExitRequested: pw.fullscreen ? pw.showNormal() : pw.showFullScreen()
        onPopInRequested: pw.popInRequested()
        onCloseRequested: sid => pw.closeRequested(sid)
    }

    // Window shortcuts: they act only while this window has the keyboard.
    readonly property bool desktop: session !== null && session.isDesktop === true
    // The same keys as the main window (keyboard standard, opportunity 6).
    Shortcut { sequences: win.keys.sidebar.all; onActivated: pw.toggleControls() }
    Shortcut { sequences: win.keys.close.all; onActivated: pw.closeRequested(pw.sid) }
    Shortcut { sequences: win.keys.closeNow.all; onActivated: win.closeNow(pw.sid) }
    Shortcut { sequences: win.keys.fullscreen.all; onActivated: pw.fullscreen ? pw.showNormal() : pw.showFullScreen() }
    Shortcut { sequence: "Escape"; enabled: pw.keys; onActivated: pw.hideControls() }
    Shortcut { sequences: ["Tab", "Backtab", "Shift+Tab"]; enabled: pw.keys; onActivated: bar.step(1) }
    // Omarchy's Super+C/V/X arrive as Ctrl+C/V/X: copy, or send on to the remote program.
    Shortcut { sequence: "Ctrl+C"; enabled: pw.session !== null && !pw.desktop; onActivated: pw.session.copyOrSend("\x03") }
    Shortcut { sequence: "Ctrl+X"; enabled: pw.session !== null && !pw.desktop; onActivated: pw.session.copyOrSend("\x18") }
    Shortcut { sequence: "Ctrl+V"; enabled: pw.session !== null && !pw.desktop && backend.settings.ctrlVPastes !== false; onActivated: pw.session.paste() }
    Shortcut { sequences: win.keys.copy.all; enabled: pw.session !== null && !pw.desktop; onActivated: pw.session.copy() }
    Shortcut { sequences: win.keys.paste.all; enabled: pw.session !== null && !pw.desktop; onActivated: pw.session.paste() }
}
