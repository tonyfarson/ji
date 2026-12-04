.pragma library

// Key sequences, written the way Qt writes them ("Ctrl+Shift+F", "Meta+B").
// The list of Ji's actions and their keys lives in Main.qml (keyActions);
// these helpers read key presses, compare sequences and show them.

const NAMES = {}
function name(code, text) { NAMES[code] = text }
// Qt key codes for keys that have no text of their own.
name(0x01000012, "Left"); name(0x01000014, "Right"); name(0x01000013, "Up"); name(0x01000015, "Down")
name(0x01000010, "Home"); name(0x01000011, "End"); name(0x01000016, "PgUp"); name(0x01000017, "PgDown")
name(0x01000007, "Delete"); name(0x01000006, "Insert"); name(0x01000003, "Backspace")
name(0x01000004, "Return"); name(0x01000005, "Enter"); name(0x01000001, "Tab"); name(0x01000002, "Backtab")
name(0x20, "Space"); name(0x01000000, "Escape"); name(0x01000055, "Menu")

const LONE = [0x01000020, 0x01000021, 0x01000023, 0x01000022, 0x01000053, 0x01000054, 0x01001103]

// A key press as a sequence, or "" for a modifier on its own.
function eventSeq(event) {
    const k = event.key
    if (LONE.indexOf(k) >= 0) return ""
    let key = NAMES[k] || ""
    if (!key && k >= 0x01000030 && k <= 0x01000052) key = "F" + (k - 0x01000030 + 1)
    if (!key && k >= 0x41 && k <= 0x5a) key = String.fromCharCode(k)            // A to Z
    if (!key && k >= 0x30 && k <= 0x39) key = String.fromCharCode(k)            // 0 to 9
    if (!key && k > 0x20 && k < 0x7f) key = String.fromCharCode(k)              // punctuation
    if (!key) return ""
    const m = event.modifiers
    const parts = []
    if (m & 0x04000000) parts.push("Ctrl")
    if (m & 0x08000000) parts.push("Alt")
    // Shift is part of the character for punctuation ("?" is Shift+/).
    const punct = key.length === 1 && !/[A-Z0-9]/.test(key)
    if ((m & 0x02000000) && !punct) parts.push("Shift")
    if (m & 0x10000000) parts.push("Meta")
    parts.push(key)
    return parts.join("+")
}

const MOD_ALIASES = { CTRL: "CTRL", CONTROL: "CTRL", ALT: "ALT", SHIFT: "SHIFT", META: "META", SUPER: "META", WIN: "META", MOD4: "META" }
const KEY_ALIASES = {
    RETURN: "ENTER", ENTER: "ENTER", PGDOWN: "PGDOWN", PAGEDOWN: "PGDOWN", PAGE_DOWN: "PGDOWN", NEXT: "PGDOWN",
    PGUP: "PGUP", PAGEUP: "PGUP", PAGE_UP: "PGUP", PRIOR: "PGUP", ESC: "ESCAPE", ESCAPE: "ESCAPE",
    DEL: "DELETE", DELETE: "DELETE", SLASH: "/", QUESTION: "?", COMMA: ",", PERIOD: ".", MINUS: "-",
    EQUAL: "=", ASTERISK: "*", SPACE: "SPACE", BACKTAB: "TAB", MENU: "MENU"
}
// One spelling for a sequence, for comparing: modifiers sorted, names upper case.
function norm(seq) {
    if (!seq) return ""
    let s = String(seq).trim()
    // A "+" key at the end ("Ctrl++") would split badly.
    let key = ""
    if (s.endsWith("++")) { key = "+"; s = s.slice(0, -2) }
    const parts = s.split("+").filter(p => p !== "")
    if (!key) key = parts.pop() || ""
    const mods = []
    parts.forEach(p => { const m = MOD_ALIASES[p.toUpperCase()]; if (m && mods.indexOf(m) < 0) mods.push(m) })
    let k = key.toUpperCase()
    k = KEY_ALIASES[k] || k
    // Shift+Tab is Backtab.
    mods.sort()
    return mods.concat([k]).join("+")
}
function same(a, b) { return norm(a) !== "" && norm(a) === norm(b) }

function isFKey(seq) { return /(^|\+)F([1-9]|[1-2][0-9]|3[0-5])$/i.test(String(seq || "")) }

// For people: Super, not Meta.
function display(seq) {
    return String(seq || "").replace(/Meta/g, "Super").replace(/PgDown/g, "PgDn").replace(/Return/g, "Enter")
}

// A Hyprland bind (its modmask and key) as a sequence.
function hyprSeq(modmask, key) {
    const parts = []
    if (modmask & 4) parts.push("Ctrl")
    if (modmask & 8) parts.push("Alt")
    if (modmask & 1) parts.push("Shift")
    if (modmask & 64) parts.push("Meta")
    parts.push(key)
    return parts.join("+")
}
