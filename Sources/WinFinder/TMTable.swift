import AppKit

// MARK: - Model

struct TMCol {
    let id: String
    var title: String
    var width: CGFloat
    var align: NSTextAlignment = .left
    var heat = false
    /// Value shown above the title in two-line headers ("12%").
    var top: String? = nil
    var topHeat: Double? = nil
}

final class TMRow {
    let id: String
    var level = 0
    var isGroup = false
    var expandable = false
    var expanded = false
    var icon: NSImage?
    var cells: [String: String] = [:]
    var heat: [String: Double] = [:]
    var dim = false
    var payload: Any?
    init(id: String) { self.id = id }
}

/// Win10 Task Manager heat-map colors (yellow → orange).
enum Heat {
    private static let light: [(Double, UInt32)] = [(0, 0xFFF4C4), (0.35, 0xFFE8A0), (0.6, 0xFFD36B), (0.85, 0xF9A13C), (1, 0xF57B3A)]
    private static let dark: [(Double, UInt32)] = [(0, 0x2F2B1C), (0.35, 0x45391C), (0.6, 0x5E461A), (0.85, 0x83501A), (1, 0x9A4418)]

    static func color(_ f: Double, dark isDark: Bool) -> NSColor {
        let stops = isDark ? dark : light
        let v = max(0, min(1, f))
        for i in 1..<stops.count where v <= stops[i].0 {
            let (a, ca) = stops[i - 1], (b, cb) = stops[i]
            let t = (v - a) / max(0.0001, b - a)
            return mix(ca, cb, t)
        }
        return NSColor(hex: stops.last!.1)
    }

    private static func mix(_ a: UInt32, _ b: UInt32, _ t: Double) -> NSColor {
        func ch(_ c: UInt32, _ s: UInt32) -> Double { Double((c >> s) & 0xFF) / 255 }
        return NSColor(srgbRed: ch(a, 16) + (ch(b, 16) - ch(a, 16)) * t,
                       green: ch(a, 8) + (ch(b, 8) - ch(a, 8)) * t,
                       blue: ch(a, 0) + (ch(b, 0) - ch(a, 0)) * t, alpha: 1)
    }
}

private extension NSView {
    var isDarkUI: Bool { effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}

// MARK: - Table container

final class TMTable: FlippedView {
    let header = TMHeaderView()
    let body = TMBodyView()
    let scroll: NSScrollView

    /// Compact list: the single column always fills the width and no horizontal scroller is shown.
    var fitWidth = false
    var columns: [TMCol] = [] { didSet { header.needsDisplay = true; body.relayout() } }
    var rows: [TMRow] = [] { didSet { body.relayout() } }
    var sortCol: String? { didSet { header.needsDisplay = true } }
    var ascending = true { didSet { header.needsDisplay = true } }
    var rowHeight: CGFloat = 24 { didSet { body.relayout() } }
    var showHeader = true { didSet { needsLayout = true } }
    var twoLineHeader = false { didSet { needsLayout = true } }
    var selectedID: String? { didSet { body.needsDisplay = true; if oldValue != selectedID { onSelect?(selectedRow) } } }

    var onSelect: ((TMRow?) -> Void)?
    var onActivate: ((TMRow) -> Void)?
    var onToggle: ((TMRow) -> Void)?
    var onMenu: ((TMRow?, NSEvent) -> Void)?
    var onHeaderMenu: ((NSEvent) -> Void)?
    var onSort: ((String) -> Void)?
    var onDelete: (() -> Void)?
    var onWidthsChanged: (() -> Void)?

    var selectedRow: TMRow? { rows.first { $0.id == selectedID } }

    override init(frame: NSRect) {
        scroll = NSScrollView.w10(document: body)
        super.init(frame: frame)
        header.table = self
        body.table = self
        scroll.hasHorizontalScroller = true
        addSubview(scroll)
        addSubview(header)
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.header.offsetX = self.scroll.contentView.bounds.minX
        }
        scroll.contentView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: scroll.contentView, queue: .main) { [weak self] _ in
            self?.body.relayout()
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    var headerHeight: CGFloat { showHeader ? (twoLineHeader ? 46 : 25) : 0 }

    override func layout() {
        super.layout()
        let hh = headerHeight
        header.isHidden = !showHeader
        header.frame = NSRect(x: 0, y: 0, width: bounds.width, height: hh)
        scroll.frame = NSRect(x: 0, y: hh, width: bounds.width, height: bounds.height - hh)
        body.relayout()
    }

    var totalWidth: CGFloat { columns.reduce(0) { $0 + $1.width } }

    func columnX(_ i: Int) -> CGFloat { columns.prefix(i).reduce(0) { $0 + $1.width } }

    func select(_ id: String?) {
        selectedID = id
        if let id, let i = rows.firstIndex(where: { $0.id == id }) {
            body.scrollToVisible(NSRect(x: scroll.contentView.bounds.minX, y: CGFloat(i) * rowHeight, width: 1, height: rowHeight))
        }
    }

    func focus() { window?.makeFirstResponder(body) }
}

// MARK: - Header

final class TMHeaderView: FlippedView {
    weak var table: TMTable?
    var offsetX: CGFloat = 0 { didSet { needsDisplay = true } }
    private var hover: Int?
    private var area: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let a = area { removeTrackingArea(a) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(a)
        area = a
    }

    private func col(at x: CGFloat) -> Int? {
        guard let t = table else { return nil }
        var cx = -offsetX
        for (i, c) in t.columns.enumerated() {
            if x >= cx && x < cx + c.width { return i }
            cx += c.width
        }
        return nil
    }

    private func divider(at x: CGFloat) -> Int? {
        guard let t = table else { return nil }
        var cx = -offsetX
        for (i, c) in t.columns.enumerated() {
            cx += c.width
            if abs(x - cx) <= 4 { return i }
        }
        return nil
    }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let h = divider(at: p.x) == nil ? col(at: p.x) : nil
        if h != hover { hover = h; needsDisplay = true }
    }
    override func mouseExited(with event: NSEvent) { hover = nil; needsDisplay = true }

    override func resetCursorRects() {
        guard let t = table else { return }
        var cx = -offsetX
        for c in t.columns {
            cx += c.width
            addCursorRect(NSRect(x: cx - 4, y: 0, width: 8, height: bounds.height), cursor: .resizeLeftRight)
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard let t = table else { return }
        let p = convert(event.locationInWindow, from: nil)
        if let d = divider(at: p.x) {
            let w0 = t.columns[d].width
            let x0 = p.x
            while let e = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
                let x = convert(e.locationInWindow, from: nil).x
                t.columns[d].width = max(40, w0 + x - x0)
                window?.invalidateCursorRects(for: self)
                if e.type == .leftMouseUp { break }
            }
            t.onWidthsChanged?()
            return
        }
        if let c = col(at: p.x) { t.onSort?(t.columns[c].id) }
    }

    override func rightMouseDown(with event: NSEvent) { table?.onHeaderMenu?(event) }

    override func draw(_ dirtyRect: NSRect) {
        guard let t = table else { return }
        let dark = isDarkUI
        fillRect(bounds, W10.bg)
        var x = -offsetX
        for (i, c) in t.columns.enumerated() {
            let r = NSRect(x: x, y: 0, width: c.width, height: bounds.height)
            if c.heat, let th = c.topHeat { fillRect(r, Heat.color(th, dark: dark)) }
            if hover == i { fillRect(r, W10.hoverFill.withAlphaComponent(c.heat ? 0.6 : 1)) }
            let inner = r.insetBy(dx: 7, dy: 0)
            if t.twoLineHeader {
                if let top = c.top {
                    top.draw(in: NSRect(x: inner.minX, y: 6, width: inner.width, height: 20), font: W10.font(15), color: W10.text, align: c.align)
                }
                c.title.draw(in: NSRect(x: inner.minX, y: bounds.height - 21, width: inner.width, height: 17), font: W10.ui, color: c.top == nil && !c.heat ? W10.text : W10.textGray, align: c.align)
            } else {
                c.title.draw(in: NSRect(x: inner.minX, y: 0, width: inner.width, height: bounds.height), font: W10.ui, color: W10.headerText, align: c.align)
            }
            if t.sortCol == c.id {
                Glyph.chevron(NSRect(x: r.midX - 5, y: 0, width: 10, height: 7), dir: t.ascending ? "u" : "d", color: W10.boxBorder, size: 3.5, width: 1)
            }
            vline(r.maxX - 1, t.twoLineHeader ? 0 : 3, bounds.height - (t.twoLineHeader ? 0 : 3), W10.headerDivider)
            x += c.width
        }
        hline(0, bounds.width, bounds.height - 1, W10.headerDivider)
    }
}

// MARK: - Body

final class TMBodyView: FlippedView {
    weak var table: TMTable?
    private var hoverRow: Int?
    private var area: NSTrackingArea?
    private var typeBuffer = ""
    private var typeTime = Date.distantPast

    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }

    func relayout() {
        guard let t = table else { return }
        let clip = t.scroll.contentView.bounds.size
        if t.fitWidth, t.columns.count == 1, abs(t.columns[0].width - clip.width) > 0.5 {
            t.scroll.hasHorizontalScroller = false
            t.columns[0].width = clip.width
            return
        }
        let w = t.fitWidth ? clip.width : max(clip.width, t.totalWidth)
        let h = max(clip.height, CGFloat(t.rows.count) * t.rowHeight)
        if frame.size != NSSize(width: w, height: h) { setFrameSize(NSSize(width: w, height: h)) }
        if t.fitWidth { t.scroll.hasHorizontalScroller = false }
        else if let s = t.scroll.horizontalScroller { t.scroll.hasHorizontalScroller = t.totalWidth > clip.width + 1 || s.isHidden == false && t.totalWidth > clip.width }
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let a = area { removeTrackingArea(a) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(a)
        area = a
    }

    private func rowIndex(at p: NSPoint) -> Int? {
        guard let t = table else { return nil }
        let i = Int(p.y / t.rowHeight)
        return i >= 0 && i < t.rows.count ? i : nil
    }

    override func mouseMoved(with event: NSEvent) {
        let i = rowIndex(at: convert(event.locationInWindow, from: nil))
        if i != hoverRow { hoverRow = i; needsDisplay = true }
    }
    override func mouseExited(with event: NSEvent) { hoverRow = nil; needsDisplay = true }

    private func chevronHit(_ row: TMRow, _ p: NSPoint) -> Bool {
        guard row.expandable else { return false }
        let x0 = CGFloat(row.level) * 20
        return p.x >= x0 && p.x < x0 + 22
    }

    override func mouseDown(with event: NSEvent) {
        guard let t = table else { return }
        window?.makeFirstResponder(self)
        let p = convert(event.locationInWindow, from: nil)
        guard let i = rowIndex(at: p) else { t.selectedID = nil; return }
        let row = t.rows[i]
        if row.isGroup {
            t.onToggle?(row)
            return
        }
        if chevronHit(row, p) { t.onToggle?(row); return }
        t.selectedID = row.id
        if event.clickCount == 2 { t.onActivate?(row) }
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let t = table else { return }
        window?.makeFirstResponder(self)
        let p = convert(event.locationInWindow, from: nil)
        if let i = rowIndex(at: p), !t.rows[i].isGroup {
            t.selectedID = t.rows[i].id
            t.onMenu?(t.rows[i], event)
        } else {
            t.onMenu?(nil, event)
        }
    }

    override func keyDown(with event: NSEvent) {
        guard let t = table else { return }
        let idx = t.rows.firstIndex { $0.id == t.selectedID }
        func move(_ d: Int) {
            var i = (idx ?? (d > 0 ? -1 : t.rows.count)) + d
            while i >= 0 && i < t.rows.count && t.rows[i].isGroup { i += d }
            if i >= 0 && i < t.rows.count { t.select(t.rows[i].id) }
        }
        switch event.keyCode {
        case 125: move(1)
        case 126: move(-1)
        case 116: move(-max(1, Int(visibleRect.height / t.rowHeight) - 1))
        case 121: move(max(1, Int(visibleRect.height / t.rowHeight) - 1))
        case 124: if let r = t.selectedRow, r.expandable, !r.expanded { t.onToggle?(r) }
        case 123:
            if let r = t.selectedRow {
                if r.expandable && r.expanded { t.onToggle?(r) }
                else if r.level > 0, let i = idx {
                    var j = i - 1
                    while j >= 0 && t.rows[j].level >= r.level { j -= 1 }
                    if j >= 0 && !t.rows[j].isGroup { t.select(t.rows[j].id) }
                }
            }
        case 36, 76: if let r = t.selectedRow { t.onActivate?(r) }
        case 51, 117: t.onDelete?()
        default:
            guard let ch = event.characters, !ch.isEmpty, !event.modifierFlags.contains(.command), ch.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else {
                super.keyDown(with: event)
                return
            }
            if Date().timeIntervalSince(typeTime) > 1 { typeBuffer = "" }
            typeTime = Date()
            typeBuffer += ch.lowercased()
            let nameCol = t.columns.first?.id ?? "name"
            if let r = t.rows.first(where: { !$0.isGroup && ($0.cells[nameCol] ?? "").lowercased().hasPrefix(typeBuffer) }) { t.select(r.id) }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let t = table else { return }
        let dark = isDarkUI
        fillRect(dirtyRect, W10.bg)
        let rh = t.rowHeight
        let first = max(0, Int(dirtyRect.minY / rh))
        let last = min(t.rows.count - 1, Int(dirtyRect.maxY / rh))
        let focused = window?.firstResponder === self && (window?.isKeyWindow ?? false)
        guard first <= last else { return }
        let heatCols = t.columns.enumerated().filter { $0.element.heat }
        for i in first...last {
            let row = t.rows[i]
            let rr = NSRect(x: 0, y: CGFloat(i) * rh, width: bounds.width, height: rh)
            if row.isGroup {
                if hoverRow == i { fillRect(rr, W10.hoverFill) }
                let x0: CGFloat = 8
                Glyph.chevron(NSRect(x: x0, y: rr.minY, width: 10, height: rh), dir: row.expanded ? "d" : "r", color: W10.glyph, size: 3.5, width: 1.1)
                row.cells["name", default: ""].draw(in: NSRect(x: x0 + 18, y: rr.minY, width: 600, height: rh), font: W10.font(12.5), color: W10.groupHeaderText)
                continue
            }
            // Heat cells first, then selection / hover over the whole row.
            for (ci, c) in heatCols {
                if let h = row.heat[c.id] {
                    fillRect(NSRect(x: t.columnX(ci), y: rr.minY, width: c.width - 1, height: rh), Heat.color(h, dark: dark))
                }
            }
            if t.selectedID == row.id {
                fillRect(rr, focused ? W10.selFill : W10.selInactive)
                if focused { strokeRect(rr.insetBy(dx: 0.5, dy: 0.5), W10.selBorder) }
            } else if hoverRow == i {
                fillRect(rr, W10.hoverFill)
            }
            var x: CGFloat = 0
            for (ci, c) in t.columns.enumerated() {
                let text = row.cells[c.id] ?? ""
                if ci == 0 {
                    var nx = x + CGFloat(row.level) * 20 + 6
                    if row.expandable {
                        Glyph.chevron(NSRect(x: nx, y: rr.minY, width: 10, height: rh), dir: row.expanded ? "d" : "r", color: W10.glyph, size: 3.5, width: 1.1)
                    }
                    nx += 16
                    if let ic = row.icon {
                        ic.draw(in: NSRect(x: nx, y: rr.minY + round((rh - 16) / 2), width: 16, height: 16), from: .zero, operation: .sourceOver, fraction: row.dim ? 0.5 : 1, respectFlipped: true, hints: nil)
                        nx += 22
                    }
                    text.draw(in: NSRect(x: nx, y: rr.minY, width: x + c.width - nx - 4, height: rh), font: W10.ui, color: row.dim ? W10.textGray : W10.text)
                } else {
                    text.draw(in: NSRect(x: x + 7, y: rr.minY, width: c.width - 14, height: rh), font: W10.ui, color: row.dim ? W10.textGray : W10.text, align: c.align)
                }
                x += c.width
            }
        }
    }
}
