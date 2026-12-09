import AppKit
import Quartz

struct ListGroup {
    var title: String?
    var items: [FileItem]
    var collapsed = false
}

struct Column {
    var key: SortKey
    var width: CGFloat
    var title: String { key.title }
    var rightAlign: Bool { key == .size }
}

final class FileListView: FlippedView, NSDraggingSource, NSTextFieldDelegate {
    weak var ctrl: ExplorerWindowController?
    private(set) var groups: [ListGroup] = []
    private(set) var items: [FileItem] = []
    private var groupOf: [Int] = []
    var mode: ViewMode = .details
    var columns: [Column] = []
    var showCheckboxes = false
    var emptyText = L("此文件夹为空。")
    var selected = Set<Int>()
    var anchor: Int?
    var focusIndex: Int?
    private var hover = -1 { didSet { if oldValue != hover { needsDisplay = true; updateTooltip() } } }
    private var hoverHeader = -1 { didSet { if oldValue != hoverHeader { needsDisplay = true } } }
    private var dropTarget = -1 { didSet { if oldValue != dropTarget { needsDisplay = true } } }
    private var frames: [NSRect] = []
    private var headerFrames: [NSRect] = []
    private var rubber: NSRect?
    private var area: NSTrackingArea?
    private var renameField: NSTextField?
    private var renameIndex: Int?
    private var renameTimer: Timer?
    private var typeAhead = ""
    private var typeAheadTime = Date.distantPast
    private(set) var cols = 1
    private var listRows = 1
    private var listColW: CGFloat = 200
    var contentWidth: CGFloat = 0

    let rowH: CGFloat = 22
    let groupH: CGFloat = 32
    var isFocused: Bool { (window?.isKeyWindow ?? false) && (window?.firstResponder === self || window?.firstResponder === renameField?.currentEditor()) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
        NotificationCenter.default.addObserver(forName: Thumbnails.ready, object: nil, queue: .main) { [weak self] _ in self?.needsDisplay = true }
        NotificationCenter.default.addObserver(forName: FileClipboard.changed, object: nil, queue: .main) { [weak self] _ in self?.needsDisplay = true }
    }
    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: data

    func setGroups(_ g: [ListGroup], keepSelection: Bool = true) {
        let oldSel = keepSelection ? Set(selectedItems.map { $0.url.path }) : []
        let oldFocus = focusIndex.flatMap { $0 < items.count ? items[$0].url.path : nil }
        cancelRename(commit: false)
        groups = g
        items = []
        groupOf = []
        for (gi, grp) in g.enumerated() where !grp.collapsed {
            items += grp.items
            groupOf += Array(repeating: gi, count: grp.items.count)
        }
        selected = Set(items.indices.filter { oldSel.contains(items[$0].url.path) })
        focusIndex = oldFocus.flatMap { p in items.firstIndex { $0.url.path == p } }
        if let f = focusIndex, !selected.contains(f), selected.isEmpty { focusIndex = nil }
        anchor = focusIndex
        hover = -1
        relayout()
        ctrl?.selectionChanged()
    }

    var selectedItems: [FileItem] { selected.sorted().compactMap { $0 < items.count ? items[$0] : nil } }

    func select(urls: [URL], focus: Bool = true) {
        let set = Set(urls.map { $0.standardizedFileURL.path })
        selected = Set(items.indices.filter { set.contains(items[$0].url.standardizedFileURL.path) })
        focusIndex = selected.min()
        anchor = focusIndex
        if let f = focusIndex { scrollToItem(f) }
        needsDisplay = true
        ctrl?.selectionChanged()
    }

    func selectAll() { selected = Set(items.indices); needsDisplay = true; ctrl?.selectionChanged() }
    func selectNone() { selected = []; needsDisplay = true; ctrl?.selectionChanged() }
    func invertSelection() { selected = Set(items.indices).subtracting(selected); needsDisplay = true; ctrl?.selectionChanged() }

    // MARK: layout

    struct Metrics { var cellW: CGFloat; var cellH: CGFloat; var icon: CGFloat }

    var metrics: Metrics {
        switch mode {
        case .extraLarge: return Metrics(cellW: 272, cellH: 256 + 46, icon: 256)
        case .large: return Metrics(cellW: 108, cellH: 96 + 42, icon: 96)
        case .medium: return Metrics(cellW: 78, cellH: 48 + 42, icon: 48)
        case .small: return Metrics(cellW: 232, cellH: 22, icon: 16)
        case .list: return Metrics(cellW: listColW, cellH: 22, icon: 16)
        case .details: return Metrics(cellW: 0, cellH: 22, icon: 16)
        case .tiles: return Metrics(cellW: 258, cellH: 62, icon: 48)
        case .content: return Metrics(cellW: 0, cellH: 56, icon: 32)
        }
    }

    var detailsWidth: CGFloat { columns.reduce(0) { $0 + $1.width } }

    var visibleSize: NSSize { enclosingScrollView?.contentView.bounds.size ?? bounds.size }

    func relayout() {
        let vis = visibleSize
        let W = max(vis.width, 100)
        frames = Array(repeating: .zero, count: items.count)
        headerFrames = Array(repeating: .zero, count: groups.count)
        var y: CGFloat = mode == .details ? 2 : 4
        var maxX: CGFloat = W
        let m = metrics
        let grouped = groups.count > 1 || groups.first?.title != nil

        if mode == .list {
            let maxName = items.prefix(2000).map { $0.name.width() }.max() ?? 100
            listColW = min(max(maxName + 40, 120), 360)
            listRows = max(1, Int((vis.height - 8) / rowH))
            for i in items.indices {
                let c = i / listRows, r = i % listRows
                frames[i] = NSRect(x: 4 + CGFloat(c) * listColW, y: 4 + CGFloat(r) * rowH, width: listColW - 4, height: rowH)
            }
            let ncols = (items.count + listRows - 1) / listRows
            contentWidth = 8 + CGFloat(ncols) * listColW
            setFrameSize(NSSize(width: max(W, contentWidth), height: vis.height))
            needsDisplay = true
            return
        }

        var idx = 0
        for (gi, g) in groups.enumerated() {
            if grouped {
                headerFrames[gi] = NSRect(x: 8, y: y + 4, width: (mode == .details ? max(detailsWidth, W - 16) : W - 24), height: 24)
                y += groupH
            }
            if g.collapsed { continue }
            switch mode {
            case .details:
                for _ in g.items {
                    frames[idx] = NSRect(x: 0, y: y, width: detailsWidth, height: rowH)
                    y += rowH
                    idx += 1
                }
                maxX = max(maxX, detailsWidth + 20)
            case .content:
                for _ in g.items {
                    frames[idx] = NSRect(x: 8, y: y, width: W - 24, height: m.cellH)
                    y += m.cellH
                    idx += 1
                }
            default:
                let gap: CGFloat = mode == .small ? 0 : 2
                let pad: CGFloat = 10
                cols = max(1, Int((W - 2 * pad + gap) / (m.cellW + gap)))
                for (k, _) in g.items.enumerated() {
                    let c = k % cols, r = k / cols
                    frames[idx] = NSRect(x: pad + CGFloat(c) * (m.cellW + gap), y: y + CGFloat(r) * (m.cellH + gap), width: m.cellW, height: m.cellH)
                    idx += 1
                }
                let rows = (g.items.count + cols - 1) / cols
                y += CGFloat(rows) * (m.cellH + gap)
            }
            if grouped { y += 8 }
        }
        if mode == .details || mode == .content { cols = 1 }
        contentWidth = maxX
        setFrameSize(NSSize(width: max(W, maxX), height: max(vis.height, y + 8)))
        needsDisplay = true
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
    }

    func scrollToItem(_ i: Int) {
        guard i >= 0, i < frames.count else { return }
        scrollToVisible(frames[i].insetBy(dx: 0, dy: -2))
    }

    // MARK: coming back to a folder

    /// How a folder was left: the item at the top-left of the view and how far it was scrolled past, plus
    /// the selection. Anchoring on an item rather than a pixel offset keeps the place right when the window
    /// was resized, the view mode changed or files were added in the meantime.
    struct Memory {
        var topItem: URL?
        var offset: NSPoint
        var origin: NSPoint
        var selected: [URL]
        var focus: URL?
    }

    func captureMemory() -> Memory {
        let o = enclosingScrollView?.contentView.bounds.origin ?? .zero
        let top = frames.indices.first { frames[$0].maxY > o.y && frames[$0].maxX > o.x }
        return Memory(topItem: top.map { items[$0].url },
                      offset: top.map { NSPoint(x: o.x - frames[$0].minX, y: o.y - frames[$0].minY) } ?? .zero,
                      origin: o,
                      selected: selectedItems.map { $0.url },
                      focus: focusIndex.flatMap { $0 < items.count ? items[$0].url : nil })
    }

    func restore(_ m: Memory) {
        let paths = Set(m.selected.map { $0.standardizedFileURL.path })
        selected = Set(items.indices.filter { paths.contains(items[$0].url.standardizedFileURL.path) })
        let fp = m.focus?.standardizedFileURL.path
        focusIndex = fp.flatMap { p in items.firstIndex { $0.url.standardizedFileURL.path == p } } ?? selected.min()
        anchor = focusIndex
        var o = m.origin
        if let t = m.topItem?.standardizedFileURL.path, let i = items.firstIndex(where: { $0.url.standardizedFileURL.path == t }) {
            o = NSPoint(x: frames[i].minX + m.offset.x, y: frames[i].minY + m.offset.y)
        }
        scrollClamped(to: o)
        needsDisplay = true
        ctrl?.selectionChanged()
    }

    /// Selects `url` and scrolls it to the middle of the view, the way Explorer shows the folder you came
    /// out of after going up.
    func reveal(_ url: URL) {
        let p = url.standardizedFileURL.path
        guard let i = items.firstIndex(where: { $0.url.standardizedFileURL.path == p }) else { return }
        selected = [i]
        focusIndex = i
        anchor = i
        let vis = visibleSize
        scrollClamped(to: NSPoint(x: frames[i].midX - vis.width / 2, y: frames[i].midY - vis.height / 2))
        needsDisplay = true
        ctrl?.selectionChanged()
    }

    private func scrollClamped(to p: NSPoint) {
        guard let sv = enclosingScrollView else { return }
        let cv = sv.contentView
        let x = max(0, min(frame.width - cv.bounds.width, p.x))
        let y = max(0, min(frame.height - cv.bounds.height, p.y))
        cv.scroll(to: NSPoint(x: x, y: y))
        sv.reflectScrolledClipView(cv)
    }

    // MARK: drawing

    private func colX(_ key: SortKey) -> (CGFloat, CGFloat)? {
        var x: CGFloat = 0
        for c in columns {
            if c.key == key { return (x, c.width) }
            x += c.width
        }
        return nil
    }

    private func value(_ it: FileItem, _ key: SortKey) -> String {
        switch key {
        case .name: return it.name
        case .date: return Fmt.date(it.modified)
        case .type: return it.typeName
        case .size:
            if let v = it.volume { return Fmt.size(v.total) }
            return it.isDir ? "" : Fmt.kb(it.size)
        case .created: return Fmt.date(it.created)
        case .folder: return it.parentPath
        }
    }

    private func iconImage(_ it: FileItem, _ size: CGFloat) -> NSImage {
        if size >= 32, let t = Thumbnails.shared.image(for: it, size: size) { return t }
        return it.icon(size)
    }

    private func drawIcon(_ it: FileItem, in r: NSRect) {
        let dim = FileClipboard.shared.isCut(it.url) || it.isHidden
        let img = iconImage(it, r.width)
        if img.size.width != img.size.height || it.canThumbnail && r.width >= 32 {
            let s = img.size
            let k = min(r.width / max(s.width, 1), r.height / max(s.height, 1))
            let sz = NSSize(width: floor(s.width * k), height: floor(s.height * k))
            var rr = r.centered(size: sz)
            if r.width >= 48 { rr.origin.y = r.maxY - sz.height } // sit on baseline like Explorer
            img.drawW10(in: rr, alpha: dim ? 0.5 : 1)
        } else {
            img.drawW10(in: r, alpha: dim ? 0.5 : 1)
        }
    }

    private func drawCheckbox(_ r: NSRect, on: Bool) {
        fillRect(r, W10.controlBox)
        strokeRect(r, on ? W10.accent : W10.boxBorder)
        if on { Glyph.check(r.insetBy(dx: 1.5, dy: 1.5), color: W10.accent, width: 1.5) }
    }

    override func draw(_ dirtyRect: NSRect) {
        fillRect(dirtyRect, W10.bg)
        let focused = isFocused
        if items.isEmpty && groups.allSatisfy({ !$0.collapsed }) {
            emptyText.draw(in: NSRect(x: 0, y: mode == .details ? 8 : 14, width: visibleSize.width, height: 20), color: W10.textGray, align: .center)
        }
        // group headers
        for (gi, r) in headerFrames.enumerated() where r.height > 0 && r.intersects(dirtyRect) {
            let g = groups[gi]
            if gi == hoverHeader { drawHighlight(r, fill: W10.hoverFill, border: W10.hoverBorder) }
            Glyph.chevron(NSRect(x: r.minX + 2, y: r.minY, width: 14, height: r.height), dir: g.collapsed ? "r" : "d", color: W10.groupHeaderText, size: 3.5, width: 1.1)
            let t = "\(g.title ?? "") (\(g.items.count))"
            let tw = t.width(W10.font(13))
            t.draw(in: NSRect(x: r.minX + 20, y: r.minY, width: tw + 4, height: r.height), font: W10.font(13), color: W10.groupHeaderText)
            hline(r.minX + 28 + tw, r.maxX - 6, floor(r.midY), W10.lineGray)
        }
        let m = metrics
        for i in items.indices {
            let f = frames[i]
            guard f.intersects(dirtyRect) else { continue }
            let it = items[i]
            let sel = selected.contains(i)
            let hov = i == hover || i == dropTarget
            var hl = f
            if mode.isGrid {
                hl = f
            }
            if sel {
                if focused || i == dropTarget { drawHighlight(hl, fill: W10.selFill, border: hov ? W10.selBorder : W10.selBorder) }
                else { drawHighlight(hl, fill: W10.selInactive, border: nil) }
            } else if hov {
                drawHighlight(hl, fill: W10.hoverFill, border: mode == .details ? nil : W10.hoverBorder)
            } else if i == focusIndex && focused && selected.isEmpty {
                strokeRect(hl, W10.selBorder)
            }
            let textColor = W10.text
            let showCB = showCheckboxes && (sel || hov)
            switch mode {
            case .details:
                var x: CGFloat = 0
                for c in columns {
                    let cr = NSRect(x: x, y: f.minY, width: c.width, height: f.height)
                    if c.key == .name {
                        var ix = cr.minX + 6
                        if showCheckboxes {
                            if showCB || sel { drawCheckbox(NSRect(x: ix, y: f.minY + 4, width: 13, height: 13), on: sel) }
                            ix += 19
                        }
                        drawIcon(it, in: NSRect(x: ix, y: f.minY + 3, width: 16, height: 16))
                        it.name.draw(in: NSRect(x: ix + 22, y: f.minY, width: cr.maxX - ix - 26, height: f.height), color: textColor)
                    } else {
                        let v = value(it, c.key)
                        v.draw(in: NSRect(x: cr.minX + 6, y: f.minY, width: c.width - 12, height: f.height), color: W10.textGray, align: c.rightAlign ? .right : .left)
                    }
                    x += c.width
                }
            case .small, .list:
                var ix = f.minX + 4
                if showCheckboxes {
                    if showCB || sel { drawCheckbox(NSRect(x: ix, y: f.minY + 4, width: 13, height: 13), on: sel) }
                    ix += 18
                }
                drawIcon(it, in: NSRect(x: ix, y: f.minY + 3, width: 16, height: 16))
                it.name.draw(in: NSRect(x: ix + 22, y: f.minY, width: f.maxX - ix - 26, height: f.height), color: textColor)
            case .extraLarge, .large, .medium:
                let ir = NSRect(x: f.midX - m.icon / 2, y: f.minY + 4, width: m.icon, height: m.icon)
                drawIcon(it, in: ir)
                let tr = NSRect(x: f.minX + 3, y: ir.maxY + 4, width: f.width - 6, height: f.maxY - ir.maxY - 6)
                it.name.drawWrapped(in: tr, color: textColor, align: .center, maxLines: sel ? 3 : 2)
                if showCheckboxes && (showCB || sel) { drawCheckbox(NSRect(x: f.minX + 3, y: f.minY + 3, width: 13, height: 13), on: sel) }
            case .tiles:
                drawIcon(it, in: NSRect(x: f.minX + 6, y: f.minY + 7, width: 48, height: 48))
                let tx = f.minX + 62, tw = f.width - 68
                if let v = it.volume {
                    it.name.draw(in: NSRect(x: tx, y: f.minY + 6, width: tw, height: 17), color: textColor)
                    let bar = NSRect(x: tx, y: f.minY + 25, width: min(tw, 190), height: 13)
                    fillRect(bar, W10.progressTrack)
                    strokeRect(bar, W10.progressBorder)
                    let frac = v.total > 0 ? CGFloat(v.used) / CGFloat(v.total) : 0
                    fillRect(NSRect(x: bar.minX + 1, y: bar.minY + 1, width: (bar.width - 2) * frac, height: bar.height - 2), frac > 0.9 ? W10.barRed : W10.barBlue)
                    Lf("%@ 可用，共 %@", "\(Fmt.size(v.free))", "\(Fmt.size(v.total))").draw(in: NSRect(x: tx, y: f.minY + 40, width: tw, height: 17), color: W10.textGray)
                } else {
                    it.name.draw(in: NSRect(x: tx, y: f.minY + 6, width: tw, height: 17), color: textColor)
                    it.typeName.draw(in: NSRect(x: tx, y: f.minY + 23, width: tw, height: 17), color: W10.textGray)
                    let third = it.isDir ? (it.modified.map { Fmt.date($0) } ?? "") : Fmt.size(it.size ?? 0)
                    third.draw(in: NSRect(x: tx, y: f.minY + 40, width: tw, height: 17), color: W10.textGray)
                }
                if showCheckboxes && (showCB || sel) { drawCheckbox(NSRect(x: f.minX + 3, y: f.minY + 3, width: 13, height: 13), on: sel) }
            case .content:
                drawIcon(it, in: NSRect(x: f.minX + 8, y: f.minY + 12, width: 32, height: 32))
                let half = (f.width - 56) / 2
                it.name.draw(in: NSRect(x: f.minX + 50, y: f.minY + 9, width: half, height: 18), color: textColor)
                it.typeName.draw(in: NSRect(x: f.minX + 50, y: f.minY + 29, width: half, height: 18), color: W10.textGray)
                if it.modified != nil {
                    (L("修改日期: ") + Fmt.date(it.modified)).draw(in: NSRect(x: f.minX + 56 + half, y: f.minY + 9, width: half - 8, height: 18), color: W10.textGray)
                }
                if !it.isDir { (L("大小: ") + Fmt.size(it.size ?? 0)).draw(in: NSRect(x: f.minX + 56 + half, y: f.minY + 29, width: half - 8, height: 18), color: W10.textGray) }
                hline(f.minX, f.maxX, f.maxY - 1, W10.lightLine)
            }
        }
        if let r = rubber {
            fillRect(r, W10.rubberFill)
            strokeRect(r, W10.rubberBorder)
        }
    }

    // MARK: hit testing

    func index(at p: NSPoint) -> Int {
        for i in items.indices where frames[i].contains(p) {
            if mode == .details {
                // Explorer: only the name column + other columns count, but blank right area does not.
                return p.x <= detailsWidth ? i : -1
            }
            return i
        }
        return -1
    }

    func headerIndex(at p: NSPoint) -> Int {
        headerFrames.firstIndex { $0.height > 0 && $0.contains(p) } ?? -1
    }

    private func checkboxHit(_ i: Int, _ p: NSPoint) -> Bool {
        guard showCheckboxes, i >= 0 else { return false }
        let f = frames[i]
        let r: NSRect
        switch mode {
        case .details, .small, .list: r = NSRect(x: f.minX + 2, y: f.minY, width: 22, height: f.height)
        default: r = NSRect(x: f.minX, y: f.minY, width: 20, height: 20)
        }
        return r.contains(p)
    }

    private func nameRect(_ i: Int) -> NSRect {
        let f = frames[i]
        let cb: CGFloat = showCheckboxes ? 19 : 0
        switch mode {
        case .details:
            let w = colX(.name)?.1 ?? 200
            return NSRect(x: 6 + cb + 20, y: f.minY + 1, width: w - 30 - cb, height: f.height - 2)
        case .small, .list: return NSRect(x: f.minX + 24 + cb, y: f.minY + 1, width: f.width - 28 - cb, height: f.height - 2)
        case .tiles: return NSRect(x: f.minX + 60, y: f.minY + 4, width: f.width - 64, height: 20)
        case .content: return NSRect(x: f.minX + 48, y: f.minY + 7, width: (f.width - 56) / 2, height: 20)
        default:
            let m = metrics
            return NSRect(x: f.minX + 1, y: f.minY + 4 + m.icon + 3, width: f.width - 2, height: 36)
        }
    }

    // MARK: mouse

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let a = area { removeTrackingArea(a) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(a)
        area = a
    }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        hover = index(at: p)
        hoverHeader = hover < 0 ? headerIndex(at: p) : -1
        if Settings.shared.singleClick && hover >= 0 { NSCursor.pointingHand.set() }
    }

    override func mouseExited(with event: NSEvent) { hover = -1; hoverHeader = -1 }

    private func updateTooltip() {
        guard hover >= 0, hover < items.count else { toolTip = nil; return }
        let it = items[hover]
        var lines = [Lf("类型: %@", "\(it.typeName)")]
        if let v = it.volume { lines.append(Lf("可用空间: %@", "\(Fmt.size(v.free))")); lines.append(Lf("总大小: %@", "\(Fmt.size(v.total))")) }
        else {
            if !it.isDir { lines.append(Lf("大小: %@", "\(Fmt.size(it.size ?? 0))")) }
            if let m = it.modified { lines.append(Lf("修改日期: %@", "\(Fmt.date(m))")) }
        }
        toolTip = lines.joined(separator: "\n")
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { rightMouseDown(with: event); return }
        window?.makeFirstResponder(self)
        renameTimer?.invalidate()
        let p = convert(event.locationInWindow, from: nil)
        let i = index(at: p)
        let cmd = event.modifierFlags.contains(.command)
        let shift = event.modifierFlags.contains(.shift)

        if i < 0 {
            let h = headerIndex(at: p)
            if h >= 0 {
                if p.x < headerFrames[h].minX + 18 { ctrl?.toggleGroup(groups[h].title) }
                else {
                    let paths = Set(groups[h].items.map { $0.url.path })
                    selected = Set(items.indices.filter { paths.contains(items[$0].url.path) })
                    needsDisplay = true
                    ctrl?.selectionChanged()
                }
                return
            }
            rubberBand(event, additive: cmd || shift)
            return
        }

        if checkboxHit(i, p) {
            if selected.contains(i) { selected.remove(i) } else { selected.insert(i) }
            focusIndex = i
            anchor = i
            needsDisplay = true
            ctrl?.selectionChanged()
            return
        }

        if event.clickCount >= 2 && !cmd && !shift {
            ctrl?.openItems([items[i]], event: event)
            return
        }

        let wasSoleSelected = selected == [i]
        var deferSelectOnly = false
        if shift, let a = anchor {
            let r = min(a, i)...max(a, i)
            selected = cmd ? selected.union(r) : Set(r)
        } else if cmd {
            if selected.contains(i) { selected.remove(i) } else { selected.insert(i) }
            anchor = i
        } else if selected.contains(i) {
            deferSelectOnly = true
            anchor = i
        } else {
            selected = [i]
            anchor = i
        }
        focusIndex = i
        needsDisplay = true
        ctrl?.selectionChanged()

        if Settings.shared.singleClick && !cmd && !shift {
            ctrl?.openItems([items[i]], event: event)
            return
        }

        // drag or click
        let start = event.locationInWindow
        while let e = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if e.type == .leftMouseUp {
                if deferSelectOnly {
                    selected = [i]
                    needsDisplay = true
                    ctrl?.selectionChanged()
                }
                if wasSoleSelected && !cmd && !shift && nameRect(i).contains(p) && event.clickCount == 1 {
                    renameTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: false) { [weak self] _ in self?.beginRename(i) }
                }
                return
            }
            let d = hypot(e.locationInWindow.x - start.x, e.locationInWindow.y - start.y)
            if d > 4 {
                beginDrag(event)
                return
            }
        }
    }

    private func rubberBand(_ event: NSEvent, additive: Bool) {
        let base = additive ? selected : []
        if !additive {
            selected = []
            ctrl?.selectionChanged()
        }
        let start = convert(event.locationInWindow, from: nil)
        needsDisplay = true
        while let e = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if e.type == .leftMouseUp { break }
            if e.type == .leftMouseDragged { autoscroll(with: e) }
            let mouse = window?.mouseLocationOutsideOfEventStream ?? e.locationInWindow
            let p = convert(mouse, from: nil)
            let r = NSRect(x: min(start.x, p.x), y: min(start.y, p.y), width: abs(p.x - start.x), height: abs(p.y - start.y))
            rubber = r
            var s = base
            for idx in items.indices where frames[idx].intersects(r) {
                if additive && base.contains(idx) { s.remove(idx) } else { s.insert(idx) }
            }
            if s != selected {
                selected = s
                ctrl?.selectionChanged()
            }
            needsDisplay = true
        }
        rubber = nil
        anchor = selected.min()
        focusIndex = anchor
        needsDisplay = true
    }

    override func rightMouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let p = convert(event.locationInWindow, from: nil)
        let i = index(at: p)
        if i >= 0 {
            if !selected.contains(i) {
                selected = [i]
                anchor = i
                focusIndex = i
                ctrl?.selectionChanged()
            }
        } else {
            selected = []
            ctrl?.selectionChanged()
        }
        needsDisplay = true
        ctrl?.showContextMenu(onItems: i >= 0, event: event)
    }

    // MARK: drag source

    private func beginDrag(_ event: NSEvent) {
        let sel = selectedItems.filter { $0.volume == nil || true }
        guard !sel.isEmpty else { return }
        var dragItems: [NSDraggingItem] = []
        for (k, it) in sel.enumerated() {
            guard let idx = items.firstIndex(where: { $0 === it }) else { continue }
            let di = NSDraggingItem(pasteboardWriter: it.url as NSURL)
            let f = frames[idx]
            let sz: CGFloat = mode.isGrid ? metrics.icon : 32
            let r = mode.isGrid ? NSRect(x: f.midX - sz / 2, y: f.minY + 4, width: sz, height: sz) : NSRect(x: f.minX + 6 + CGFloat(k) * 2, y: f.minY - 6, width: 32, height: 32)
            di.setDraggingFrame(r, contents: it.icon(sz))
            dragItems.append(di)
        }
        let s = beginDraggingSession(with: dragItems, event: event, source: self)
        s.animatesToStartingPositionsOnCancelOrFail = true
        s.draggingFormation = .stack
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .move, .link, .generic] : [.copy, .move, .link, .generic]
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        ctrl?.refreshSoon()
    }

    // MARK: drag destination

    private func dropInfo(_ sender: NSDraggingInfo) -> (target: URL?, op: NSDragOperation) {
        let p = convert(sender.draggingLocation, from: nil)
        let i = index(at: p)
        let urls = (sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        guard !urls.isEmpty else { return (nil, []) }
        var target: URL? = ctrl?.location.url
        dropTarget = -1
        if i >= 0 {
            let it = items[i]
            let draggedPaths = Set(urls.map { $0.standardizedFileURL.path })
            if (it.isDir || it.isApp) && !draggedPaths.contains(it.url.standardizedFileURL.path) {
                target = it.url
                dropTarget = i
            }
        }
        guard let t = target else { return (nil, []) }
        if dropTarget >= 0 && items[dropTarget].isApp { return (t, .copy) }
        if dropTarget < 0, let first = urls.first, Places.same(first.deletingLastPathComponent(), t) {
            return (nil, [])
        }
        let mask = sender.draggingSourceOperationMask
        let flags = NSEvent.modifierFlags
        if flags.contains(.option) && mask.contains(.copy) { return (t, .copy) }
        if flags.contains(.command) && mask.contains(.move) { return (t, .move) }
        let kind = FileOps.shared.defaultKind(for: urls, to: t)
        if kind == .move && mask.contains(.move) { return (t, .move) }
        if mask.contains(.copy) { return (t, .copy) }
        return (t, .generic)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { dropInfo(sender).op }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        autoscroll(with: NSApp.currentEvent ?? NSEvent())
        return dropInfo(sender).op
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { dropTarget = -1 }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let info = dropInfo(sender)
        let target = dropTarget >= 0 ? items[dropTarget] : nil
        dropTarget = -1
        guard let t = info.target else { return false }
        let urls = (sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        if let app = target, app.isApp {
            NSWorkspace.shared.open(urls, withApplicationAt: app.url, configuration: NSWorkspace.OpenConfiguration())
            return true
        }
        ctrl?.transfer(urls, to: t, kind: info.op == .move ? .move : .copy)
        return true
    }

    // MARK: keyboard

    override func keyDown(with event: NSEvent) {
        if ctrl?.handleKey(event) == true { return }
        let shift = event.modifierFlags.contains(.shift)
        guard !items.isEmpty else { super.keyDown(with: event); return }
        let cur = focusIndex ?? -1
        var next: Int?
        switch event.keyCode {
        case 125: next = move(cur, "d")
        case 126: next = move(cur, "u")
        case 123: next = move(cur, "l")
        case 124: next = move(cur, "r")
        case 115: next = 0
        case 119: next = items.count - 1
        case 116: next = max(0, cur - max(1, Int(visibleSize.height / max(metrics.cellH, rowH))) * (mode == .details || mode == .content ? 1 : cols))
        case 121: next = min(items.count - 1, cur + max(1, Int(visibleSize.height / max(metrics.cellH, rowH))) * (mode == .details || mode == .content ? 1 : cols))
        default:
            if let chars = event.charactersIgnoringModifiers, !chars.isEmpty, event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
                let ch = chars.unicodeScalars.first!
                if CharacterSet.alphanumerics.contains(ch) || CharacterSet.punctuationCharacters.contains(ch) || chars == " " && !typeAhead.isEmpty {
                    typeSelect(chars)
                    return
                }
            }
            super.keyDown(with: event)
            return
        }
        guard var n = next else { return }
        n = max(0, min(items.count - 1, n))
        if shift {
            let a = anchor ?? cur
            selected = Set(min(a, n)...max(a, n))
            if anchor == nil { anchor = n }
        } else {
            selected = [n]
            anchor = n
        }
        focusIndex = n
        scrollToItem(n)
        needsDisplay = true
        ctrl?.selectionChanged()
    }

    private func move(_ cur: Int, _ dir: Character) -> Int {
        if cur < 0 { return 0 }
        switch mode {
        case .details, .content:
            if dir == "d" { return cur + 1 }
            if dir == "u" { return cur - 1 }
            return cur
        case .list:
            switch dir {
            case "d": return cur + 1
            case "u": return cur - 1
            case "r": return cur + listRows < items.count ? cur + listRows : cur
            default: return cur - listRows >= 0 ? cur - listRows : cur
            }
        default:
            if dir == "r" { return cur + 1 }
            if dir == "l" { return cur - 1 }
            let f = frames[cur]
            var best = -1
            var bestScore = CGFloat.greatestFiniteMagnitude
            for (i, g) in frames.enumerated() where i != cur {
                let ok = dir == "d" ? g.minY >= f.maxY - 1 : g.maxY <= f.minY + 1
                guard ok else { continue }
                let dy = abs(g.midY - f.midY), dx = abs(g.midX - f.midX)
                let score = dy * 10 + dx
                if score < bestScore { bestScore = score; best = i }
            }
            return best >= 0 ? best : cur
        }
    }

    private func typeSelect(_ chars: String) {
        if Date().timeIntervalSince(typeAheadTime) > 1 { typeAhead = "" }
        typeAheadTime = Date()
        typeAhead += chars.lowercased()
        let start = (focusIndex ?? -1) + (typeAhead.count == 1 ? 1 : 0)
        let order = Array(items.indices[max(0, min(start, items.count))...]) + Array(items.indices[0..<max(0, min(start, items.count))])
        if let i = order.first(where: { items[$0].name.lowercased().hasPrefix(typeAhead) }) {
            selected = [i]
            anchor = i
            focusIndex = i
            scrollToItem(i)
            needsDisplay = true
            ctrl?.selectionChanged()
        }
    }

    // MARK: inline rename

    func beginRename(_ i: Int) {
        guard i >= 0, i < items.count, items[i].volume == nil else { return }
        cancelRename(commit: false)
        selected = [i]
        focusIndex = i
        scrollToItem(i)
        let it = items[i]
        var r = nameRect(i)
        let multiline = mode.isGrid
        let tf = RenameField(frame: .zero)
        tf.stringValue = Settings.shared.showExtensions || it.isDir ? it.fileName : it.name
        tf.font = W10.ui
        tf.isBordered = true
        tf.isBezeled = false
        tf.drawsBackground = true
        tf.backgroundColor = W10.bg
        tf.focusRingType = .none
        tf.delegate = self
        tf.alignment = multiline ? .center : .left
        tf.cell?.wraps = multiline
        tf.cell?.isScrollable = !multiline
        tf.cell?.usesSingleLineMode = !multiline
        let w = min(max(tf.stringValue.width() + 16, 60), multiline ? r.width + 20 : max(r.width, 120))
        if multiline {
            r = NSRect(x: frames[i].midX - w / 2, y: r.minY, width: w, height: max(20, tf.stringValue.wrappedHeight(width: w - 6, maxLines: 5) + 6))
        } else {
            r = NSRect(x: r.minX - 2, y: frames[i].minY + 1, width: w, height: frames[i].height - 2)
        }
        tf.frame = r
        addSubview(tf)
        renameField = tf
        renameIndex = i
        window?.makeFirstResponder(tf)
        if let ed = tf.currentEditor() {
            let full = tf.stringValue as NSString
            let ext = full.pathExtension
            let len = (!it.isDir && !ext.isEmpty && (Settings.shared.showExtensions)) ? full.length - ext.count - 1 : full.length
            ed.selectedRange = NSRange(location: 0, length: max(0, len))
        }
        needsDisplay = true
    }

    func cancelRename(commit: Bool) {
        guard let tf = renameField, let i = renameIndex else { return }
        renameField = nil
        renameIndex = nil
        let newName = tf.stringValue
        tf.delegate = nil
        tf.removeFromSuperview()
        window?.makeFirstResponder(self)
        if commit, i < items.count {
            ctrl?.performRename(items[i], to: newName, rawName: false)
        }
    }

    var isRenaming: Bool { renameField != nil }

    // Quick Look panel control
    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }
    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = self
        panel.delegate = self
    }
    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = nil
        panel.delegate = nil
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if sel == #selector(NSResponder.insertNewline(_:)) { cancelRename(commit: true); return true }
        if sel == #selector(NSResponder.cancelOperation(_:)) { cancelRename(commit: false); return true }
        return false
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        if renameField != nil { cancelRename(commit: true) }
    }
}

final class RenameField: NSTextField {
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        strokeRect(bounds, W10.control)
    }
}

// MARK: - Column header

final class ColumnHeaderView: FlippedView {
    weak var list: FileListView?
    weak var ctrl: ExplorerWindowController?
    var offsetX: CGFloat = 0 { didSet { needsDisplay = true } }
    private var hover = -1 { didSet { if oldValue != hover { needsDisplay = true } } }
    private var pressed = -1
    private var area: NSTrackingArea?

    private func colRects() -> [NSRect] {
        guard let list else { return [] }
        var x: CGFloat = -offsetX
        return list.columns.map { c in
            defer { x += c.width }
            return NSRect(x: x, y: 0, width: c.width, height: bounds.height)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        fillRect(bounds, W10.bg)
        guard let list, let ctrl else { return }
        let vs = ctrl.viewState
        for (i, r) in colRects().enumerated() {
            let c = list.columns[i]
            if i == pressed { drawHighlight(r, fill: W10.headerHoverBorder, border: W10.headerHoverBorder) }
            else if i == hover { drawHighlight(r, fill: W10.headerHoverFill, border: W10.headerHoverBorder) }
            vline(r.maxX - 1, 0, bounds.height, W10.headerDivider)
            var tx = r.minX + 6
            if c.key == .name && list.showCheckboxes {
                let cb = NSRect(x: r.minX + 6, y: 6, width: 13, height: 13)
                fillRect(cb, W10.controlBox)
                let all = !list.items.isEmpty && list.selected.count == list.items.count
                strokeRect(cb, W10.boxBorder)
                if all { Glyph.check(cb.insetBy(dx: 1.5, dy: 1.5), color: W10.accent) }
                tx += 19
            }
            c.title.draw(in: NSRect(x: tx, y: 1, width: r.width - (tx - r.minX) - 8, height: bounds.height), color: W10.headerText, align: .left)
            if vs.sortKey == c.key {
                Glyph.chevron(NSRect(x: r.midX - 5, y: 0, width: 10, height: 7), dir: vs.ascending ? "u" : "d", color: W10.boxBorder, size: 3.5, width: 1)
            }
        }
        hline(0, bounds.width, bounds.height - 1, W10.lightLine)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let a = area { removeTrackingArea(a) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect, .cursorUpdate], owner: self, userInfo: nil)
        addTrackingArea(a)
        area = a
    }

    private func divider(at p: NSPoint) -> Int {
        for (i, r) in colRects().enumerated() where abs(p.x - r.maxX) <= 4 { return i }
        return -1
    }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if divider(at: p) >= 0 { NSCursor.resizeLeftRight.set(); hover = -1; return }
        NSCursor.arrow.set()
        hover = colRects().firstIndex { $0.contains(p) } ?? -1
    }
    override func mouseExited(with event: NSEvent) { hover = -1; NSCursor.arrow.set() }

    override func mouseDown(with event: NSEvent) {
        guard let list, let ctrl else { return }
        let p = convert(event.locationInWindow, from: nil)
        let d = divider(at: p)
        if d >= 0 {
            if event.clickCount == 2 { ctrl.autoSizeColumn(d); return }
            var last = event.locationInWindow.x
            while let e = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
                let dx = e.locationInWindow.x - last
                last = e.locationInWindow.x
                list.columns[d].width = max(40, list.columns[d].width + dx)
                list.relayout()
                needsDisplay = true
                if e.type == .leftMouseUp { break }
            }
            ctrl.saveColumnWidths()
            return
        }
        guard let i = colRects().firstIndex(where: { $0.contains(p) }) else { return }
        if list.columns[i].key == .name && list.showCheckboxes && p.x < colRects()[i].minX + 24 {
            if list.selected.count == list.items.count { list.selectNone() } else { list.selectAll() }
            needsDisplay = true
            return
        }
        pressed = i
        needsDisplay = true
        var inside = true
        while let e = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            inside = colRects()[i].contains(convert(e.locationInWindow, from: nil))
            if e.type == .leftMouseUp { break }
        }
        pressed = -1
        needsDisplay = true
        if inside { ctrl.sortBy(list.columns[i].key, toggle: true) }
    }

    override func rightMouseDown(with event: NSEvent) {
        ctrl?.showColumnsMenu(event: event)
    }
}

/// Header + scrolling list.
final class FileListContainer: FlippedView {
    let header = ColumnHeaderView()
    let list = FileListView(frame: .zero)
    let scroll: NSScrollView
    var showHeader = true { didSet { needsLayout = true } }
    private var lastClipWidth: CGFloat = 0

    override init(frame: NSRect) {
        scroll = NSScrollView.w10(document: list, horizontal: true)
        super.init(frame: frame)
        header.list = list
        addSubview(scroll)
        addSubview(header)
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.header.offsetX = self.scroll.contentView.bounds.minX
        }
        scroll.contentView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: scroll.contentView, queue: .main) { [weak self] _ in
            guard let self else { return }
            let w = self.scroll.contentView.bounds.width
            if abs(w - self.lastClipWidth) > 0.5 { self.lastClipWidth = w; self.list.relayout() }
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let wantsH = list.mode == .details || list.mode == .list
        if scroll.hasHorizontalScroller != wantsH { scroll.hasHorizontalScroller = wantsH }
        let hh: CGFloat = showHeader ? 25 : 0
        header.isHidden = !showHeader
        header.frame = NSRect(x: 0, y: 0, width: bounds.width, height: hh)
        scroll.frame = NSRect(x: 0, y: hh, width: bounds.width, height: bounds.height - hh)
        list.relayout()
    }
}
