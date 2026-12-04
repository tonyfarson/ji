.pragma library
// Tiles as a tree of splits, as in Hyprland's dwindle layout (0.6).
// A node is a leaf { sid } or a split { dir, ratio, a, b }: dir "h" puts a
// left of b, dir "v" puts a above b; ratio is a's share. Rectangles are in
// 0..1 of the session area. Functions change the tree in place.

// Each split has an id, so a drag handle can find its split again: model
// data handed to a Repeater is a copy, never the node itself.
var lastId = 0

function isLeaf(n) { return n && n.sid !== undefined }

function leaves(n, out) {
    out = out || []
    if (!n) return out
    if (isLeaf(n)) out.push(n.sid)
    else { leaves(n.a, out); leaves(n.b, out) }
    return out
}

function leafNodes(n, out) {
    out = out || []
    if (!n) return out
    if (isLeaf(n)) out.push(n)
    else { leafNodes(n.a, out); leafNodes(n.b, out) }
    return out
}

function splitRects(n, r) {
    if (n.dir === "h") {
        const w = r.w * n.ratio
        return [{ x: r.x, y: r.y, w: w, h: r.h }, { x: r.x + w, y: r.y, w: r.w - w, h: r.h }]
    }
    const h = r.h * n.ratio
    return [{ x: r.x, y: r.y, w: r.w, h: h }, { x: r.x, y: r.y + h, w: r.w, h: r.h - h }]
}

// sid -> rectangle
function rects(n, r, out) {
    out = out || {}
    if (!n) return out
    if (isLeaf(n)) { out[n.sid] = r; return out }
    const parts = splitRects(n, r)
    rects(n.a, parts[0], out)
    rects(n.b, parts[1], out)
    return out
}

// Every dividing line: the split it belongs to, its whole rectangle, and
// where the line runs (x for "h", y for "v") and how far.
function dividers(n, r, out) {
    out = out || []
    if (!n || isLeaf(n)) return out
    if (n.dir === "h") out.push({ id: n.id, node: n, dir: "h", area: r, pos: r.x + r.w * n.ratio, from: r.y, to: r.y + r.h })
    else out.push({ id: n.id, node: n, dir: "v", area: r, pos: r.y + r.h * n.ratio, from: r.x, to: r.x + r.w })
    const parts = splitRects(n, r)
    dividers(n.a, parts[0], out)
    dividers(n.b, parts[1], out)
    return out
}

// Where an upright line meets a level one: a corner that moves both.
function corners(divs) {
    const eps = 0.002
    const out = []
    for (const v of divs) {
        if (v.dir !== "h") continue
        for (const h of divs) {
            if (h.dir !== "v") continue
            if (v.pos >= h.from - eps && v.pos <= h.to + eps && h.pos >= v.from - eps && h.pos <= v.to + eps)
                out.push({ x: v.pos, y: h.pos, v: v, h: h })
        }
    }
    return out
}

function findSplit(n, id) {
    if (!n || isLeaf(n)) return null
    if (n.id === id) return n
    return findSplit(n.a, id) || findSplit(n.b, id)
}

function findLeaf(n, sid) {
    if (!n) return null
    if (isLeaf(n)) return n.sid === sid ? n : null
    return findLeaf(n.a, sid) || findLeaf(n.b, sid)
}

// The splits from the root down to the leaf, each with the side the leaf is on.
function path(n, sid, out) {
    out = out || []
    if (!n || isLeaf(n)) return isLeaf(n) && n.sid === sid ? out : null
    out.push({ node: n, side: "a" })
    if (path(n.a, sid, out)) return out
    out[out.length - 1].side = "b"
    if (path(n.b, sid, out)) return out
    out.pop()
    return null
}

// Splits the leaf `target` in two: target stays first, the new one second.
// Returns the (possibly new) root.
function insert(root, target, sid, dir) {
    if (!root) return { sid: sid }
    const leaf = findLeaf(root, target) || leafNodes(root).slice(-1)[0]
    const old = leaf.sid
    delete leaf.sid
    leaf.id = ++lastId
    leaf.dir = dir
    leaf.ratio = 0.5
    leaf.a = { sid: old }
    leaf.b = { sid: sid }
    return root
}

// Takes a leaf out; its neighbor takes the split's place. Returns the root.
function remove(root, sid) {
    if (!root) return null
    if (isLeaf(root)) return root.sid === sid ? null : root
    const p = path(root, sid)
    if (!p || !p.length) return root
    const last = p[p.length - 1]
    const keep = last.side === "a" ? last.node.b : last.node.a
    const n = last.node
    for (const k of Object.keys(n)) delete n[k]
    for (const k of Object.keys(keep)) n[k] = keep[k]
    return root
}

function rename(root, from, to) {
    const leaf = findLeaf(root, from)
    if (leaf) leaf.sid = to
    return !!leaf
}

function swap(root, s1, s2) {
    const a = findLeaf(root, s1), b = findLeaf(root, s2)
    if (!a || !b) return false
    a.sid = s2
    b.sid = s1
    return true
}

// Puts the sessions into the tiles in this order, keeping the shape.
function setOrder(root, order) {
    const nodes = leafNodes(root)
    const known = order.filter(s => nodes.some(n => n.sid === s))
    if (known.length !== nodes.length) return
    for (let i = 0; i < nodes.length; ++i) nodes[i].sid = known[i]
}

// Splits `target` and puts `sid` on one side of it: "left", "right", "top"
// or "bottom". `sid` must not be in the tree. Returns the root.
function insertBeside(root, target, sid, side) {
    const leaf = findLeaf(root, target)
    if (!leaf) return root
    const old = leaf.sid
    const first = side === "left" || side === "top"
    delete leaf.sid
    leaf.id = ++lastId
    leaf.dir = side === "left" || side === "right" ? "h" : "v"
    leaf.ratio = 0.5
    leaf.a = first ? { sid: sid } : { sid: old }
    leaf.b = first ? { sid: old } : { sid: sid }
    return root
}

// Moves a tile next to another, as Hyprland does when a window is dragged
// onto the edge of another: its old place closes up. Returns the root.
function moveBeside(root, sid, target, side) {
    if (sid === target || !findLeaf(root, sid) || !findLeaf(root, target)) return root
    root = remove(root, sid)
    return insertBeside(root, target, sid, side)
}

