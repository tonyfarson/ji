# Ji

Ji (jee, from 几, "table") is a remote desktop and SSH manager for [Omarchy](https://omarchy.org). Keep every
machine you reach in one narrow sidebar, tag and color them, and open any of
them with one key.

![Ji](docs/screenshot.png)

- **SSH, RDP, VNC and Spice.** SSH, RDP and VNC open inside Ji as tabs (or
  popped out, per host or for all); Spice opens in Remote Viewer.
  RDP shares the clipboard both ways and takes display settings you click
  rather than type. Installing Ji brings in whichever of those you don't have yet.
- **Tabs, fullscreen and pop-out.** Sessions are tabs in the main frame.
  Omarchy's Super+F makes the whole app fullscreen, layout unchanged. A
  session's own fullscreen button (or Ctrl+Shift+F) gives it the whole screen, with the
  sidebar and a bar with the tabs floating over it: touch the top edge or press
  Super+B to show them, Esc, Super+B or a click away to hide them. Pop a
  session out into its own window, which Omarchy places like any other (tiled,
  floating or scrolling), with the same floating controls, and pop it back in;
  or have Pop out open an external app instead (the default one, or your own
  command). Right-click a tab or a tile for these and Ctrl+Alt+Del. When the
  tabs run out of room they shrink to mini tiles that open on hover.
- **Follows your Omarchy theme, live.** Every color comes from the theme you
  have on, including tag colors: a tag stores a palette slot ("green"), not a
  color, so it changes when the theme does. Corners follow Hyprland's rounding,
  except the host tiles and badges, which take the Ji mark's.
- **Dashboards.** Home is a Table of Hosts: a tile per host, like an element
  in the periodic table, that turns over on hover to show its folder, tags and
  notes. Three sizes, a list view, sort and group. Each folder has the same
  page for what's inside it. Each host has its own dashboard: for SSH hosts
  with a key login, live CPU, memory, disk and network rings and the system's
  uptime, load and users, read every few seconds with read-only commands;
  for every host, its notes and a table of past sessions. Any dashboard can
  open in a tab of its own.
- **Favorites.** Starred hosts are the ones the collapsed sidebar shows, with
  the hosts you have a session open to below a line.
- **Folders, tags and history.** Folders inside folders (each with its own
  color and tags), tag colors from the theme, and a history of every
  connection on each host's page. Drag tags to
  reorder them, on a host and in Settings. A host's first tag is its primary
  tag, and the Home tab can sort and group by it.
- **Colors in layers.** Settings says where host colors come from (connection
  type, folder color, first tag or environment tag); a folder can choose a
  default for its hosts, and a host for itself. The nearest choice wins.
- **One options line per host.** Common ssh, FreeRDP and VNC options are
  buttons that write into it; anything else can be typed.
- **Tabs or tiles.** Sessions as tabs, or side by side with one click. Tiles
  split and dwindle as in Hyprland: drag the lines between them (or a corner)
  to resize, drag a tile's title onto another to swap (middle) or to move it
  beside that one (an edge), and drag tabs to reorder. Tabs and tiles share one
  order unless Settings says otherwise.
- **Copy your key to a server.** `ssh-copy-id` from the host's menu, or a
  checkbox on a new SSH host; the password is typed once, in a tab.
- **Self-contained.** Hosts, folders, tags and settings live in one plain JSON
  file, `~/.config/ji/hosts.json` by default. Settings can move it to any
  folder, such as a synced one shared by several machines. Passwords live in
  each machine's keyring, never in that file. Import from `~/.ssh/config`,
  `.rdp` files or a Ji export; export to a Ji file, an SSH config or
  `.rdp` files.
- **Keyboard first.** Every action works from the keyboard; press `Ctrl+/` (or `?`) in the app for every shortcut.
- **Your language.** Ji follows the language picked in Omarchy, live; 26 languages so far.

Icons in `src/icons/` are drawn in black and tinted from the theme at run time.

## Install

```sh
git clone https://github.com/tonyfarson/ji && cd ji
bin/install
```

`bin/install` builds the app and installs it as an Arch package, so Ji shows
up in the app launcher (Super + Space).

## Shortcuts

| Key | Action |
| --- | --- |
| Ctrl+F, / | Search |
| Ctrl+/, ? | Show all shortcuts |
| Ctrl+Shift+H | Home |
| Ctrl+, | Settings |
| Ctrl+N, N | New host |
| Ctrl+Shift+N | New folder |
| Super+B | Keyboard to the host list, and back again; in fullscreen or a popped-out window, show or hide the floating controls |
| Super+Alt+B | Unpin the sidebar, keyboard back to the page (not in fullscreen) |
| Enter | Connect to the selected host (sidebar row, Home tile, list row) |
| Space | Show the selected host's details |
| E | Edit the selected host or folder |
| Delete | Delete the selected host or folder |
| F, * | Star or unstar the selected host |
| M, Menu | Menu for the selected host or folder |
| Ctrl+S | Save while editing |
| Tab / Shift+Tab | Next or previous control or area |
| Arrows, H J K L | Move in a list, the tiles or a menu; open or close a folder |
| Esc | Back out one level: close a menu or dialog, leave a field (its text stays), then Home |
| Ctrl+Tab / Ctrl+Shift+Tab (Ctrl+PgDn / PgUp) | Next or previous tab or tile |
| Ctrl+Alt+arrows | Keyboard to the next tile that way |
| Ctrl+Shift+arrows | Move the tab (tabs) or swap the tile (tiles) |
| Ctrl+Shift+Alt+arrows | Resize the tile |
| Ctrl+Shift+L | Tabs or tiles |
| Ctrl+Shift+F | A session fullscreen, or back |
| Ctrl+Shift+W | Close the session, asking first |
| Ctrl+Q | Close the session at once |
| Ctrl+Shift+C / V | Copy or paste in a terminal |
| Super+F | The app fullscreen, or a popped-out session's window (Omarchy's own key) |

Every key above can be changed in Settings > Keyboard; choosing one that Ji or
Hyprland already uses asks first. Ji uses no F keys and has no quit key: quit
from the ☰ Menu or with Omarchy's Super+W. Ctrl keys work everywhere, also in a
text field; single letters work outside text fields.

Inside a windowed session the terminal or remote desktop gets every key except
Super+B and the Ctrl+Shift, Ctrl+Alt, Ctrl+Tab and Ctrl+Q ones above. In a
fullscreen session only Super+B and Ctrl+Shift+F reach Ji, and with Keys to
remote on, only Super+B. Ji holds a Super press back until it knows whether
Super+B is meant, so the remote machine doesn't open its own Start menu; Super
on its own, or with any other key, still reaches it.

## Command line

```sh
ji                   # open the window
ji list [--json]     # print saved hosts
ji connect <name>    # open a saved host by name, id or address
```

## Passwords

Passwords typed in the host editor go into the desktop keyring with
`secret-tool`, never into Ji's own files. Ji reads them from the keyring as it
connects, so they never appear in the process list. SSH also uses your keys
and `~/.ssh/config`; Remote Viewer asks for Spice passwords itself.

The manual inside Ji (☰ menu, **Manual**) covers everything, with an FAQ.
How to report a security problem, and how releases are checked:
[SECURITY.md](SECURITY.md).

## Roadmap

See [docs/ROADMAP.md](docs/ROADMAP.md).

## Development

```sh
bin/build   # build/ji
bin/test    # unit tests, offscreen
bin/precheck  # the release security checks (see SECURITY.md)
```

`JI_SCREENSHOT=out.png` saves the window and quits; `JI_PAGE` (details, edit, new, settings, help, session, fullscreen, tiles) picks what it shows first; `JI_DELAY`, `JI_DRAG` and `JI_KEYS` click and type before the screenshot. `JI_THEME_DIR`
points at another Omarchy theme folder, to check the look under a second theme.

## License

MIT. See [LICENSE](LICENSE).
