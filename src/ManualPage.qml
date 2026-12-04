import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

// The manual and FAQ, inside Ji (1.0, Tony 2026-12-02: not a link to a
// website). One scrolling page with bookmarks on the left, like Settings.
Item {
    id: root
    signal done()
    signal shortcutsRequested()

    readonly property var sections: [
        { key: "start", title: qsTr("Getting started") },
        { key: "connect", title: qsTr("Connecting") },
        { key: "organize", title: qsTr("Hosts, folders and tags") },
        { key: "dashboards", title: qsTr("Dashboards") },
        { key: "keyboard", title: qsTr("Keyboard") },
        { key: "data", title: qsTr("Settings and your data") },
        { key: "advanced", title: qsTr("Advanced features") },
        { key: "security", title: qsTr("Security and privacy") },
        { key: "faq", title: qsTr("FAQ") }
    ]
    readonly property var shown: sections.map((s, i) => i)
    function openSection(key) {
        const i = sections.findIndex(s => s.key === key)
        Qt.callLater(() => i >= 0 ? pageView.jumpTo(i) : pageView.toTop())
    }

    component Part: ColumnLayout {
        property int sectionIndex: -1
        Layout.fillWidth: true
        spacing: 10
        Label {
            text: root.sections[parent.sectionIndex].title
            font.pixelSize: 18
            font.weight: Font.DemiBold
            color: theme.strongForeground
            Layout.topMargin: 16
        }
    }
    component Heading: Label {
        Layout.fillWidth: true
        Layout.topMargin: 6
        wrapMode: Text.Wrap
        font.weight: Font.DemiBold
        color: theme.strongForeground
    }
    component Para: Label {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        color: theme.foreground
        lineHeight: 1.15
    }
    // A question and its answer.
    component Faq: ColumnLayout {
        property alias question: q.text
        property alias answer: a.text
        Layout.fillWidth: true
        spacing: 4
        Heading { id: q }
        Para { id: a }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 24
        spacing: 16

        RowLayout {
            Layout.fillWidth: true
            spacing: 12
            Label {
                Layout.fillWidth: true
                text: qsTr("Ji manual")
                font.pixelSize: 22
                font.weight: Font.DemiBold
                color: theme.strongForeground
            }
            JiButton { text: qsTr("Keyboard shortcuts"); flat: true; onClicked: root.shortcutsRequested() }
            JiButton { text: qsTr("Done"); flat: true; onClicked: root.done() }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 12
            SectionList {
                Layout.preferredWidth: 190
                Layout.fillHeight: true
                titles: root.sections.map(s => s.title)
                shown: root.shown
                current: pageView.current
                onPicked: i => pageView.jumpTo(i)
            }
            Rectangle { Layout.fillHeight: true; width: 1; color: theme.selection }

            SectionPage {
                id: pageView
                Layout.fillWidth: true
                Layout.fillHeight: true
                columnWidth: 680

                Part {
                    sectionIndex: 0
                    Para { text: qsTr("Ji keeps your remote machines in one place and opens SSH, RDP, VNC and Spice connections to them, drawn in the colors of your Omarchy theme.") }
                    Heading { text: qsTr("Your first host") }
                    Para { text: qsTr("Press Ctrl+N (or N), or use + in the sidebar. Pick the connection type, type a name and the address, and add a user if the machine needs one. Save with the button or Ctrl+S. The host appears on Home and in the sidebar.") }
                    Heading { text: qsTr("Quick connect") }
                    Para { text: qsTr("To connect without saving a host, type into the search box on Home: \"ssh user@host\", \"rdp host\", \"vnc host:5901\" or \"spice host:5930\". A bare \"user@host\" opens SSH, and a bare \"host:port\" works for the well-known ports (22 SSH, 3389 RDP, 5900 to 5999 VNC). RDP and VNC ask for a user and a password that is used once and never saved. When you close a quick session, Ji offers to save it as a host.") }
                    Heading { text: qsTr("Home and the sidebar") }
                    Para { text: qsTr("Home shows your hosts as tiles. Click a tile to connect; right-click it, or use its ⋯, for everything else. The sidebar lists hosts and folders: click a host to see its dashboard, double-click to connect. Star a host to keep it on the collapsed sidebar. Super+B moves the keyboard to the sidebar and back.") }
                }

                Part {
                    sectionIndex: 1
                    Para { text: qsTr("SSH, RDP and VNC open inside Ji. Spice opens in Remote Viewer (from virt-viewer). Ji hands every connection to the standard tools, installed with it: OpenSSH, FreeRDP, libvncclient and Remote Viewer.") }
                    Heading { text: qsTr("Tabs and tiles") }
                    Para { text: qsTr("Sessions open as tabs, or side by side as tiles: Ctrl+Shift+L switches between the two. Ctrl+Tab and Ctrl+Shift+Tab move between them. With the arrow keys, Ctrl+Alt moves the keyboard to the next tile that way, Ctrl+Shift moves a tab or swaps tiles, and Ctrl+Shift+Alt resizes a tile.") }
                    Heading { text: qsTr("Fullscreen and pop out") }
                    Para { text: qsTr("Ctrl+Shift+F gives a session the whole screen, and Super+B shows its controls (Ctrl+Alt+Del, scaling, keys to the remote machine). Pop out moves a session to its own window, and Pop in brings it back. In Settings, Pop out can open another app instead, such as FreeRDP's own window.") }
                    Heading { text: qsTr("Closing") }
                    Para { text: qsTr("Ctrl+Shift+W closes a session and asks first; Ctrl+Q closes it at once.") }
                    Heading { text: qsTr("Passwords") }
                    Para { text: qsTr("Type a password in the host editor and Ji saves it in your desktop keyring, never in its own files. RDP needs a saved password, since FreeRDP can't ask for one inside Ji. VNC and SSH use a saved one when there is one; SSH asks in its terminal otherwise.") }
                }

                Part {
                    sectionIndex: 2
                    Heading { text: qsTr("Hosts") }
                    Para { text: qsTr("The host editor (E, or Edit… on a host's menu) is one page with every setting: connection, tags, color, display (RDP), options and notes. The list on the left jumps to a section.") }
                    Heading { text: qsTr("Folders") }
                    Para { text: qsTr("Folders group hosts, and can hold folders of their own. Drag hosts and folders in the sidebar to move them. A folder can have a color and tags, and can choose where its hosts take their color from.") }
                    Heading { text: qsTr("Tags") }
                    Para { text: qsTr("Tags label hosts and folders, each in a color of your theme. A host's first tag is its primary tag: it colors the host when nothing else does, and it groups Home under \"First tag\". Drag a host's or folder's tags in its editor to set their order. Settings lists every tag; click one to rename it, recolor it or delete it.") }
                    Heading { text: qsTr("Colors") }
                    Para { text: qsTr("A host's color comes from the nearest choice: its own, then its folder's, then the app's (Settings, Appearance). The choices are its connection type, its folder, its first tag, an environment tag, or a picked color. Every color is a slot of your Omarchy theme, so it changes with the theme.") }
                    Heading { text: qsTr("Import and export") }
                    Para { text: qsTr("Settings, Data imports a Ji file, an SSH config or an .rdp file, and skips hosts you already have. Export writes a Ji file (with or without settings), an SSH config of your SSH hosts, or one .rdp file per RDP host. Passwords are never exported.") }
                }

                Part {
                    sectionIndex: 3
                    Para { text: qsTr("Every host and folder has a dashboard: select it in the sidebar, or choose Host details or Folder details on its menu. Show details (tabbed) opens it as a tab of its own.") }
                    Heading { text: qsTr("A host's dashboard") }
                    Para { text: qsTr("It shows the host's address, tags, notes and its recent sessions. For a Linux host over SSH it also reads live: uptime, load, CPU, memory and disks on Overview, then Storage, Network and Traffic tabs. The readings refresh every five seconds while the dashboard is open.") }
                    Heading { text: qsTr("A folder's dashboard") }
                    Para { text: qsTr("It shows the folder's hosts as tiles, like Home.") }
                }

                Part {
                    sectionIndex: 4
                    Para { text: qsTr("Everything in Ji works from the keyboard. Ctrl+/ (or ? outside a session) lists every shortcut, with search. Settings, Keyboard changes them; Ji warns when a key is already used by Ji or by Hyprland.") }
                    Para { text: qsTr("Some of the most used: Ctrl+F or / to search, Ctrl+N for a new host, Ctrl+Shift+N for a new folder, E to edit, F to star, M for a host's menu, Ctrl+, for Settings, Ctrl+Shift+H for Home.") }
                }

                Part {
                    sectionIndex: 5
                    Heading { text: qsTr("Where Ji keeps things") }
                    Para { text: qsTr("Hosts, folders and tags are in ~/.config/ji/hosts.json, settings in ~/.config/ji/local.json, and session history in ~/.local/state/ji/history.json. Passwords are only in your keyring.") }
                    Heading { text: qsTr("A connections folder") }
                    Para { text: qsTr("Settings, Data, Change folder… moves your hosts into another folder, such as one a sync app (OpenCloud, Nextcloud) shares between your machines. Each machine then sees the same hosts. Settings can travel with them too, if you choose. Passwords stay in each machine's own keyring.") }
                    Heading { text: qsTr("History") }
                    Para { text: qsTr("Ji remembers the last sessions of each host (25 unless you change it in Settings, Data). History stays on this machine, and Clear all history… removes it.") }
                }

                Part {
                    sectionIndex: 6
                    Heading { text: qsTr("Live readings over SSH") }
                    Para { text: qsTr("The dashboard's live readings log in on their own every few seconds, so they need a login that doesn't ask: a key, or a saved password. The host key must already be known, so connect once by hand first and accept it.") }
                    Para { text: qsTr("To set up a key: if you have none, make one in a terminal with ssh-keygen. Then choose Copy key to server on the host's menu and pick your key. Ji opens a tab that runs ssh-copy-id, which asks for the server's password one last time.") }
                    Heading { text: qsTr("Host options") }
                    Para { text: qsTr("Each host has one options line, passed to its connection tool. The buttons above it add or take out the common ones; anything else can be typed.") }
                    Para { text: qsTr("For SSH, for example: -J jumphost (through a jump host), -i ~/.ssh/work (a particular key), -L 8080:localhost:80 (forward a port), -o ServerAliveInterval=30 (keep the connection alive). For RDP: /d:CORP (a domain), /g:gateway.example (an RD gateway), /size:1920x1080, /drive:home,/home/me (share a folder). For VNC: -quality 9 or -compress 2, and -viewonly to look without touching.") }
                    Para { text: qsTr("Ji passes on only options known to be safe, and says so when it leaves one out. Options that run a command on this machine, turn off a check, or put a password on a command line are never passed on. For anything Ji leaves out, such as a ProxyCommand, use your own ~/.ssh/config: Ji's SSH reads it as usual.") }
                    Heading { text: qsTr("Jump hosts") }
                    Para { text: qsTr("The Jump host… button adds -J for SSH. Live readings go through the jump host too.") }
                    Heading { text: qsTr("Your own apps") }
                    Para { text: qsTr("In Settings, Sessions, Pop out can open your own app for each connection type. Its command may hold {host}, {port}, {user}, {target} (user@host) and {name}; it runs without a shell, and keeps its own settings.") }
                }

                Part {
                    sectionIndex: 7
                    Heading { text: qsTr("Passwords") }
                    Para { text: qsTr("Passwords live in your desktop keyring. They reach SSH, FreeRDP and VNC through a pipe or a small helper, never on a command line, in a file or in a log. The SSH helper answers only that host's password prompt, and only once its host key is known.") }
                    Heading { text: qsTr("Checking the server") }
                    Para { text: qsTr("SSH always checks host keys. RDP trusts a server's certificate the first time it connects, and refuses it if it changes later; if a server really did get a new certificate, delete its file in ~/.config/freerdp/server/ (named after the host and port) and connect again. A VNC connection without encryption says \"not encrypted\" in the status bar.") }
                    Heading { text: qsTr("The clipboard") }
                    Para { text: qsTr("RDP shares the clipboard by default, so a server you're connected to can read what you copy, passwords included. Take /clipboard out of the RDP options in Settings, or on one host, to turn it off.") }
                    Heading { text: qsTr("Your connections folder") }
                    Para { text: qsTr("Ji trusts the hosts and settings in its connections folder. If you sync it, use a folder only you can write to.") }
                    Heading { text: qsTr("Removing Ji") }
                    Para { text: qsTr("Uninstalling Ji leaves your hosts and history. To remove them too, delete ~/.config/ji and ~/.local/state/ji. To remove Ji's saved passwords from your keyring, run: secret-tool clear service ji") }
                }

                Part {
                    sectionIndex: 8
                    Faq {
                        question: qsTr("Why didn't my RDP connection work?")
                        answer: qsTr("Ji shows FreeRDP's reason. The common ones: no saved password (RDP needs one), Remote Desktop turned off on the machine, a wrong user name or password (on a domain, add /d:DOMAIN), or a server certificate that changed since last time (see Security and privacy).")
                    }
                    Faq {
                        question: qsTr("Why are there no live readings on a dashboard?")
                        answer: qsTr("Live readings need an SSH host running Linux, a login that doesn't ask (a key or a saved password), and a known host key. The dashboard says which is missing. See Advanced features.")
                    }
                    Faq {
                        question: qsTr("Why did Ji leave out one of my options?")
                        answer: qsTr("It could run a command on this machine, turn off a check, or put a password on a command line, so Ji never passes it on. An import also leaves out options that share this computer with the server (drives, devices, forwarding). Put what you need in ~/.ssh/config instead, or type sharing options into the host yourself.")
                    }
                    Faq {
                        question: qsTr("How do I move my hosts to another machine?")
                        answer: qsTr("Export a Ji file in Settings, Data, and import it on the other machine. Or keep your hosts in a synced connections folder, and every machine sees them. Passwords don't travel: save them again on each machine.")
                    }
                    Faq {
                        question: qsTr("Can I use Ji with hosts in my ~/.ssh/config?")
                        answer: qsTr("Yes. Import ~/.ssh/config (Settings, Data) brings them in, and Ji's SSH still reads your config when it connects.")
                    }
                    Faq {
                        question: qsTr("Why does Spice open in another window?")
                        answer: qsTr("Spice opens in Remote Viewer, which handles it fully. SSH, RDP and VNC are drawn inside Ji.")
                    }
                    Item { implicitHeight: 24 }
                }
            }
        }
    }
}
