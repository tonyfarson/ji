import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Settings, the host editor and the folder editor as one scrolling page (Tony,
// 2026-12-04, after the one-section-at-a-time pages of 0.9 proved annoying).
// Every section is on the page; the list on the left is a set of bookmarks
// that scroll to a section, and it follows the section at the top as the
// page scrolls. A section is any child with a `sectionIndex` of 0 or more.
ScrollView {
    id: page
    default property alias content: column.data
    // The section at the top of the view, for the list on the left.
    property int current: 0
    property real columnWidth: 640
    contentWidth: availableWidth
    clip: true

    property bool jumping: false
    function sectionItems() {
        const out = []
        for (let i = 0; i < column.children.length; ++i) {
            const c = column.children[i]
            if (c.sectionIndex !== undefined && c.sectionIndex >= 0 && c.visible) out.push(c)
        }
        return out
    }
    // Scroll so that section `index` starts at the top (or as near as the end allows).
    function jumpTo(index) {
        const it = sectionItems().find(c => c.sectionIndex === index)
        if (!it) return
        const f = page.contentItem
        jumping = true
        f.contentY = Math.max(0, Math.min(it.y - 4, f.contentHeight - f.height))
        current = index
        jumping = false
    }
    function toTop() {
        jumping = true
        page.contentItem.contentY = 0
        const items = sectionItems()
        current = items.length ? items[0].sectionIndex : 0
        jumping = false
    }
    // The last section whose start has reached the top; at the very end, the last one.
    function atTop() {
        const items = sectionItems()
        if (!items.length) return current
        const f = page.contentItem
        if (f.contentHeight > f.height && f.contentY >= f.contentHeight - f.height - 2)
            return items[items.length - 1].sectionIndex
        let best = items[0].sectionIndex
        for (const c of items)
            if (c.y <= f.contentY + 24) best = c.sectionIndex
        return best
    }
    Connections {
        target: page.contentItem
        function onContentYChanged() { if (!page.jumping) page.current = page.atTop() }
    }
    // The keyboard's control stays in view as Tab walks the page.
    Connections {
        target: win
        function onActiveFocusItemChanged() {
            const it = win.activeFocusItem
            if (!it || !win.inside(it, column)) return
            const f = page.contentItem
            const y = it.mapToItem(column, 0, 0).y
            if (y < f.contentY) f.contentY = Math.max(0, y - 12)
            else if (y + it.height > f.contentY + f.height) f.contentY = y + it.height - f.height + 12
        }
    }

    ColumnLayout {
        id: column
        width: Math.min(page.availableWidth - 40, page.columnWidth)
        x: 20
        spacing: 12
    }
}
