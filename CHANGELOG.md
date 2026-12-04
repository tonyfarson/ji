# Changelog

All notable changes to Ji. This project follows [Semantic Versioning](https://semver.org).

## 1.0.0 - 2026-12-04

The first public release: a manual inside the app, Settings and the editors
as one scrolling page, and a full security review.

- A manual and FAQ inside Ji (☰ menu, Manual; also from Help and About):
  getting started, connecting, hosts, folders and tags, dashboards, the
  keyboard, your data, advanced features (live readings over SSH, host
  options, jump hosts, your own apps), security and privacy. English for
  now; translated in 1.0.1.
- Settings, Edit host and the folder editor are each one scrolling page.
  The list on the left jumps to a section and follows as you scroll; Save
  and Cancel stay in view.
- Tags in Settings are a compact list, a dot in each tag's color beside its
  name. A click opens the tag's editor (name, color, delete); New tag opens
  a name field and the palette. A tag's order is set on each host or folder.
- About Ji: Suggestions, Bugs, Buy me a coffee, a few words from the
  developer, and links to Ji and to the developer.

### Security
- A host's options pass on only what is known to be safe. Options that run a
  local command (ssh `ProxyCommand`, `LocalCommand`, `-F`), turn off a check
  (`StrictHostKeyChecking=no`, FreeRDP `/cert:ignore`) or put a secret on a
  command line (FreeRDP `/p:`) are left out, and saving such a host says so.
  Importing a hosts file also drops what would share this computer with the
  server (drives, devices, forwarding, agent and X11) and names every option
  it left out. The dashboard's automatic readout uses only how to log in.
- The package is built from a release tarball in makepkg's own folder, so the
  binary always gets Arch's hardening flags (full RELRO, FORTIFY, CET). The
  0.9.0 package had been built without some of them.
- Files Ji reads are limited in size (5 MB for hosts and imports, 1 MB for
  history and local settings), and the dashboard's readout stops after 15
  seconds or 1 MB.
- A VNC session without encryption says "not encrypted" in the status bar.
- Ji's folders are 700 and its files 600, including files older versions made.
- Leftover files in the runtime folder (terminal color schemes, RDP exit
  files) are cleaned up.
- `SECURITY.md`: how to report a problem privately. `bin/precheck` runs the
  automatic part of the release security gate.

## 0.9.0 - 2026-12-04

Ready to share: the keyboard, fixes, quick connect, SSH passwords, more on
the dashboard, a status bar and translations.

- Quick connect from the Home search box: `ssh user@host`, `rdp host`,
  `vnc host:5901`, or just `host:port` with a well-known port (22, 3389,
  5900 to 5999). RDP and VNC ask for a user and a password used once, never
  saved. A Connect button sits at the end of the search box. Closing a quick
  session offers to save it as a host, password included.
- Saved passwords for SSH hosts too, on New host and Edit host, kept in the
  desktop keyring. ssh gets them through a small SSH_ASKPASS helper that
  answers only that host's password prompt, and only once its host key is
  known, so a new host key is still confirmed by hand. Live readings work for
  password hosts as well.
- The SSH host dashboard has tabs: Overview, Storage (every filesystem),
  Network (interfaces, addresses, the default route, DNS) and Traffic (rates
  per interface and the last five minutes).
- A status bar at the bottom of every screen but a fullscreen session: what
  the screen shows, the open sessions and the shortcut list's key.
- Ji follows Omarchy's language, live: 26 languages so far. `bin/i18n` lists
  and checks the translations, and runs with the tests.
- The host and folder editors look like Settings: a search box on top, the
  sections on the left, one section at a time. They are as tall as their
  longest section, with Save and Cancel always in view; Ctrl+S saves and
  closes. Edit host has a favorites star and a Password field; the folder
  list opens on a click.
- Menu items read Host details, Folder details and Show details (tabbed).
- The shortcut list is sorted by name in two columns, with a search box.
- Search boxes select their text on a click and clear after you connect or
  pick a result.
- Tiles: a connection dot under the connection type while connected; tags cut
  to four letters; a setting for how fast tiles flip.
- Fixes: Home's Sort, Group and view buttons no longer squash with one tile;
  the floating sidebar stays open while its menu is used; a favorite with a
  session shows once on the sidebar rail.

Keyboard: one set of rules for the whole app, from a keyboard-only audit.

- Every key can be changed in Settings > Keyboard. Choosing a key that Ji or
  Hyprland already uses asks first; F keys are refused.
- No F keys: session fullscreen is Ctrl+Shift+F, in and out; F6, F10, F2 and
  Shift+F10 are gone (Super+B, the ☰ button, E and M do those jobs).
- Ji has no quit key: Q is gone, and Ctrl+Q now closes the session in focus at
  once. Quit from the ☰ Menu or with Super+W.
- Ctrl keys work everywhere, text fields included; Ctrl+/ shows the shortcuts.
  The shortcut list is built from the keys as set.
- Home and Settings open with nothing selected: letter keys work at once, the
  first Tab goes to the search box, an arrow to the tiles.
- Esc backs out one level and keeps a field's text; Tab back into a field
  selects its text. Ctrl+A selects all in every field.
- Tab reaches Home's Sort, Group and view buttons, the sidebar's type filters
  and the Settings sections; Shift+Tab is its exact reverse.
- E, Delete, F and M work on Home tiles and list rows as in the sidebar.
- Ctrl+Alt+arrows move the keyboard between tiles.
- Menus opened by a key start on their first item. Dialogs that delete or
  clear open on Cancel and name their button for what it does; Enter presses
  the selected button.
- The failed-connection screen is one piece for SSH, RDP and VNC, with Edit
  connection, and Tab walks the whole window from it.
- Super+B always gets back to Ji, also with Keys to remote on; the Keys to
  remote button shows its state for VNC too.
- The pop-out window has the main window's session keys.

## 0.8.0 - 2026-12-02

Polish, from a crawl of the whole app for anything that broke normal UI
conventions.

- Settings in sections (Tags, Appearance, Sessions, Tabs and tiles, Keyboard,
  Data, Help, About Ji) with a search box. The ☰ Menu opens Help and About Ji.
- The host and folder editors in sections, each with a search box. Both ask
  "Discard changes?" before throwing away unsaved edits (Cancel, Esc or a click
  outside).
- Host colors in layers: Settings says where they come from (connection type,
  folder color, first tag or environment tag); a folder can set a default for
  its hosts and a host its own (or a picked color). The nearest choice wins.
  0.7's settings and host colors read the same.
- One options line per host: common ssh, FreeRDP and VNC options are buttons
  that write into it, and it grows and wraps. VNC inside Ji takes
  libvncclient's -encodings, -compress, -quality and -scale, plus -viewonly.
- Fullscreen and Pop out for SSH, RDP and VNC alike, from the host menu, the
  dashboard and the editor. Pop out opens a Ji window (the default) or an
  external app: the default one or your own command per type. Connect can open
  hosts popped out. Pop out leaves fullscreen first; a popped-out session has
  no tab until it pops back in, and its window has the floating controls,
  fullscreen or not. The floating bar has no pin: it always floats and hides.
- Dashboards in tabs: "Open dashboard in new tab" on hosts and folders. When
  tabs run out of room they shrink to mini tiles (a folder shows its color and
  a folder icon) that open in place on hover, with the name and ×.
- The main window's top bar, with Home, is always there.
- Home: a line under the search box says how tiles work; the back of a tile has
  ⋯ (the host menu) top right and the star bottom right; tags read in order;
  with no grouping the list is one list poured into columns that each fill to
  the bottom first.
- One host menu everywhere (the dashboard's ⋯ included), with Save password…
  for RDP and VNC. Open dashboard comes first in host and folder menus.
- Words: Delete host…, Delete folder…, Delete tag… (a tag comes off ALL HOSTS,
  said in the accent), Clear history… and Clear all history… ask first;
  Close… everywhere for ending a session; Home everywhere; Connection type
  instead of Protocol; Connect in new tab for a second SSH session.
- Keep history: how many sessions per host to keep (25 by default).
- Super+B toggles: a second press hands the keyboard back and slides the
  sidebar away. A tooltip on every icon button; Expand and Collapse on folder
  arrows; a panel icon on the sidebar's slide button.

## 0.7.0 - 2026-12-02

- Renamed from Hekien to Ji (几, "table"). The program, package, settings
  folder (`~/.config/ji`), keyring entries (service `ji`) and environment
  variables (`JI_*`) all carry the new name. A search for "Table" in the app
  menu finds Ji too. The start page shows the Ji element tile, drawn in the
  theme's colors.
- Home is a dashboard: the Table of Hosts, a tile per host like an element in
  the periodic table (protocol, up to three tags, the two letters the
  collapsed sidebar shows, the name), with the Ji mark's rounded corners and
  bold border. Hover (after a quarter second, a setting) or Space turns a tile
  over to its folder, tags, notes and a favorite star. Three tile sizes, a
  list view in columns, sort (A to Z, connection, recent, first tag, ticked
  tags) and group (connection, folder, first tag, ticked tags). Search filters
  the tiles; the arrow keys, Tab and Enter work throughout.
- Folder dashboards: a click on a folder opens the same page for that folder
  and its subfolders, with Group by subfolder; the chevron alone opens and
  closes it. Folders take tags, and the folder menu's Edit (name, where it
  sits, color, tags) replaces Rename and color; a folder moves with its hosts
  and subfolders.
- Host dashboards: a Live box for SSH hosts with a key login (CPU, memory,
  disk and network rings, read every 5 seconds with read-only commands while
  the page is open) beside a System box (uptime, load, system, kernel, who is
  logged in); Notes; History as a table with when each session started and
  ended, how long it lasted, how long it took to connect, and how it ended.
  Go to dashboard is in every host menu.
- One "Host color from" setting (protocol, the host's own color, or
  environment tags) colors the sidebar, tiles, tabs and dashboards.
- A host's first tag is its primary tag. Tags drag to reorder, on a host, a
  folder and in Settings (where the order is kept and used everywhere).
- Duplicate opens the editor on an unsaved copy.
- A click anywhere outside an open, unpinned sidebar closes it, on every page.
- US English throughout.

## 0.6.0 - 2026-12-01

- App fullscreen and session fullscreen are separate. Super+F makes the whole
  app fullscreen with its normal layout; a session's fullscreen button (or F11)
  is the floating layout from 0.4, and leaving it returns to where the app was.
- Pop out: a session moves into a window of its own, which Omarchy places like
  any other, and back in (its tab stays, marked). The connection stays up.
  Super+F works on that window; when it is fullscreen, the floating controls
  show there with Pop in.
- Right-click a tab or a tile: Fullscreen, Pop out or Pop in, Ctrl+Alt+Del
  (remote desktops), Disconnect. Disconnect is now the last button on the
  floating bar.
- Tiles split and dwindle as in Hyprland. Drag the lines between tiles, or a
  corner, to resize; drag a tile's title onto another tile to swap them
  (middle) or move it beside that one (an edge), with a preview; drag tabs to
  reorder. Ctrl+Shift+arrows move a tab or swap a tile, Ctrl+Shift+Alt+arrows
  resize. Tabs and tiles share one order by default. Settings: shared order,
  where a new tile goes, and both sets of keys.
- A click in a tile gives it the keyboard; a terminal keeps its prompt in view
  when its tile shrinks.
- Copy key to server: `ssh-copy-id` in a tab, from the host menu (a key from
  `~/.ssh`) or a checkbox on a new SSH host.
- Import `.rdp` files; `~/.ssh/config` import keeps ProxyJump and
  IdentityFile. Export to an SSH config or to `.rdp` files as well as
  Hekien's own file. Passwords are never included.
- Fixed: one Shift press jumped to the start page. Double Shift to search is
  gone; Shift always belongs to the session.

## 0.5.0 - 2026-12-01

- VNC inside Hekien: libvncclient draws the remote desktop in a tab, a tile or
  fullscreen, with the same fullscreen controls as RDP (Ctrl+Alt+Del, scaling,
  keys to the remote) and the held-back Super key. VNC passwords are saved from
  the host page (**Save password**) into the keyring; a server that wants none
  needs none. The remote desktop keeps its own size, scaled to fit:
  libvncclient 0.9.15 drops TigerVNC's resize replies (fixed upstream, not yet
  released). Spice still opens in Remote Viewer.
- The close prompt stays as it is: Disconnect, and Log out for SSH. Log out and
  Shut down for RDP and VNC were looked into and dropped; the remote desktop's
  own menu has them.

## 0.4.0 - 2026-12-01

- RDP inside Hekien: FreeRDP draws the remote desktop in a tab, a tile or
  fullscreen; RDP hosts open in a tab by default (their own window stays a
  per-host choice). Failures say why in plain words, or give FreeRDP's own
  error name, and FreeRDP's log goes to the private runtime folder. Settings
  gains "wait for a slow machine".
- RDP clipboard shared both ways (Super+C/V reach the remote). Per-host display
  choices, saved with the host: follow the window, match the screen or a custom
  size; fit, stretch or 1:1; remote text size. Follow-the-window resizes the
  remote through display control.
- Fullscreen, on any tab: the sidebar rail and a top bar with the tabs (Home
  first) and the RDP controls (Ctrl+Alt+Del, scaling, keys to the remote) float
  over the page. The top edge or Super+B shows them, Esc, Super+B or a click on
  the page hides them, and the keyboard stays on them until then: Down walks
  the rail, Tab swaps rail and top bar, Left and Right cross it. Only Super+F or
  the fullscreen button leave fullscreen. The start page says how to bring the
  controls up.
- Over a fullscreen session Hekien's own keys stand down, Super+B aside. A
  Super press is held back, so Super+B no longer opens the remote's Start menu.
- The collapsed sidebar shows the hosts with an open session under the
  favorites.
- The sidebar slides out from its arrow, a click on blank space or the
  spyglass, no longer on hover; the main menu is shorter, with icons.
- The sidebar filters by connection type; ssh, rdp, vnc and spice are built-in
  tags. Tag colors gain the theme's bright colors.
- Floating panels close on a click outside, like Esc. Closing a session moves to
  its neighbor; only the last goes home. Editing a host keeps its star.

## 0.3.5 - 2026-11-30

- Favorites: star a host from its row, its menu, its details page, or with F
  (or *) on the sidebar's keyboard cursor. The collapsed sidebar shows only
  favorites, as two-letter squares, so it never fills up.

## 0.3.4 - 2026-11-30

- An unpinned sidebar slides away when you click in the main frame. Clicking a
  sidebar button no longer takes the keyboard (Tab still reaches it), which had
  held the sidebar open.

## 0.3.3 - 2026-11-30

- Omarchy's Super+C, Super+V and Super+X work in SSH tabs. Omarchy sends them
  as Ctrl+C, Ctrl+V and Ctrl+X to windows it does not tag as terminals, so in a
  session Ctrl+C and Ctrl+X copy when text is selected and otherwise reach the
  remote program (interrupt, nano's exit), and Ctrl+V pastes. A setting turns
  the Ctrl+V paste off for programs that need the key, such as vim's block
  select; Ctrl+Shift+V always pastes.

## 0.3.2 - 2026-11-30

- Function keys are no longer needed (many keyboards put media keys first):
  Super+B slides the sidebar out and puts the keyboard on its pin; Tab and
  Shift+Tab walk the bar and the list, with the focused control ringed in the
  accent; Enter presses it. Super+Alt+B unpins the sidebar and hands the
  keyboard back to the main area. Both keys can be changed in settings.
  E edits the sidebar row; Super+F (Omarchy's own) makes the window fullscreen.
  The F keys still work.
- Export asks whether to include the settings or only the connections.
  Passwords are never exported.

## 0.3.1 - 2026-11-30

- Keyboard first: the sidebar has a keyboard cursor over hosts and folders
  (J/K or arrows, Enter, H/L to close and open folders, Menu/Shift+F10/M for
  the row's menu, F2 to edit, Delete); F6 moves between the sidebar and the
  main area; F10 opens the main menu; Ctrl+Shift+N makes a folder and
  Ctrl+Shift+L switches tabs and tiles. Panels, prompts and menus keep the
  keyboard: app shortcuts stand down while they are open. The close prompt
  takes arrows, Tab and Enter; yes/no prompts take Enter; the color picker
  takes arrow keys; Backspace in an empty tag field removes the last tag.
- A connection that ends normally (exit, logout) closes its tab and returns to
  the start page. Only a failed or dropped connection (ssh exit status 255)
  keeps the tab, with Reconnect (Enter) and Close tab (Esc).
- Closing a connection by any route returns to the start page, and a home
  button is always on the sidebar bar.
- Drag hosts and folders onto folders in the sidebar to move them.
- New host: a button next to the folder field makes a new folder for it.
- History keeps the last 25 sessions per host and can be cleared, per host
  or all at once.
- Settings stay on this machine unless "Share these settings" is on; then
  they travel with the connections folder. Settings from 0.3.0 carry over.

## 0.3.0 - 2026-11-30

- Folders: hosts sit in folders and folders in folders (`Lab/Servers`). Each
  folder can have a theme color; a host can take its folder's color (or the
  nearest parent's). Folders open and close, and have their own menu.
- Tiles: one button in the tab bar shows sessions side by side instead of as tabs.
- Where SSH opens: in a tab or in its own terminal window, set for the app in
  settings, per host in its editor, and once from the menu or the details page.
- Connection history per host on its details page: when, how long, and why a
  connection failed. Kept per machine in `~/.local/state/hekien/history.json`.
- Connections folder: settings can move the hosts file to another folder (for
  example a synced one, to share hosts between machines), or use the hosts
  already there.
- Import from a Hekien file or an OpenSSH config (`~/.ssh/config` in one click);
  export through the desktop's file chooser.
- The sidebar pin key can be changed in settings (Super+B by default).
- Choosing Disconnect or Log out in the close prompt returns to the start page.

## 0.2.1 - 2026-11-30

- Log out from the close prompt now closes the tab once the session ends,
  without the "connection closed" screen.

## 0.2.0 - 2026-11-30

- SSH sessions open inside Hekien, as tabs in the main frame, in the theme's
  own terminal colors. Each tab has an ×; closing a live session asks whether
  to disconnect or log out. A closed connection offers Reconnect.
- Fullscreen (F11): only the session shows; a bar with the tabs and controls
  drops down from the top edge, or stays if pinned.
- Start page: one search box that also connects (`ssh user@host`), and the
  recent connections. Shift twice jumps to it from anywhere.
- Sidebar: a ⋯ menu per host and the same menu on right-click; search behind
  a spyglass; slides out over the main frame on hover, and pinned (Super+B)
  pushes it aside.
- Editing a host and the settings open as floating panels, so sessions keep
  running underneath.
- Extra options with single quotes (`-o 'ProxyJump=a b'`) now split like a shell.

## 0.1.2 - 2026-11-30

- RDP: a connection that fails now says why in the banner (nothing answering on
  the port, host not found, password refused, or FreeRDP's own error), instead
  of failing silently.
- The app icon, by Tony Farson.

## 0.1.1 - 2026-11-30

- RDP: with no saved password, Hekien now asks for one and then connects. Before,
  FreeRDP looked for a terminal to ask in, found none and quit silently.
- The "Opening…" note clears itself after a few seconds; problems stay until dismissed.

## 0.1.0 - 2026-11-30

First version.

- Sidebar of hosts with search, tag filter and a collapsed icon-only mode.
- SSH, RDP, VNC and Spice through the terminal, FreeRDP and Remote Viewer.
- Tags and host colors taken from the current Omarchy theme's palette.
- Hosts, tags and settings in `~/.config/hekien/hosts.json`; RDP passwords in the keyring.
- Command line: `hekien list`, `hekien connect`.
