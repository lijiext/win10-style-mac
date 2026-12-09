import AppKit
import Quartz

// MARK: - Window

final class ExplorerWindow: NSWindow {
    weak var ctrl: ExplorerWindowController?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, let c = ctrl, c.handleGlobalKey(event) { return }
        super.sendEvent(event)
    }
}

/// Root content view: lays out children via controller and implements edge resizing.
final class ExplorerRootView: FlippedView {
    weak var ctrl: ExplorerWindowController?
    let border = BorderOverlay()
    private let edge: CGFloat = 5

    override func draw(_ dirtyRect: NSRect) { fillRect(dirtyRect, W10.bg) }

    override func layout() {
        super.layout()
        ctrl?.layoutChrome()
        border.frame = bounds
        if border.superview == nil { addSubview(border) }
    }

    private func edges(at p: NSPoint) -> (l: Bool, r: Bool, t: Bool, b: Bool)? {
        guard let w = window, !(ctrl?.isMaximized ?? false), !w.styleMask.contains(.fullScreen) else { return nil }
        let l = p.x < edge, r = p.x > bounds.width - edge, t = p.y < 3, b = p.y > bounds.height - edge
        return (l || r || t || b) ? (l, r, t, b) : nil
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let p = convert(point, from: superview)
        if edges(at: p) != nil { return self }
        return super.hitTest(point)
    }

    override func resetCursorRects() {
        guard !(ctrl?.isMaximized ?? false) else { return }
        let w = bounds.width, h = bounds.height
        addCursorRect(NSRect(x: 0, y: 0, width: edge, height: h), cursor: .resizeLeftRight)
        addCursorRect(NSRect(x: w - edge, y: 0, width: edge, height: h), cursor: .resizeLeftRight)
        addCursorRect(NSRect(x: 0, y: h - edge, width: w, height: edge), cursor: .resizeUpDown)
        addCursorRect(NSRect(x: 0, y: 0, width: w, height: 3), cursor: .resizeUpDown)
    }

    override func mouseDown(with event: NSEvent) {
        guard let w = window, let e = edges(at: convert(event.locationInWindow, from: nil)) else { return }
        let start = NSEvent.mouseLocation
        let f0 = w.frame
        let minW: CGFloat = 560, minH: CGFloat = 360
        while let ev = w.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let m = NSEvent.mouseLocation
            let dx = m.x - start.x, dy = m.y - start.y
            var f = f0
            if e.r { f.size.width = max(minW, f0.width + dx) }
            if e.l { let nw = max(minW, f0.width - dx); f.origin.x = f0.maxX - nw; f.size.width = nw }
            if e.b { let nh = max(minH, f0.height - dy); f.origin.y = f0.maxY - nh; f.size.height = nh }
            if e.t { f.size.height = max(minH, f0.height + dy) }
            w.setFrame(f, display: true)
            if ev.type == .leftMouseUp { break }
        }
    }
}

// MARK: - Title bar

final class TitleBarView: FlippedView {
    weak var ctrl: ExplorerWindowController?
    var title = "" { didSet { needsDisplay = true } }
    var icon: NSImage? { didSet { needsDisplay = true } }
    let minBtn = GlyphButton(), maxBtn = GlyphButton(), closeBtn = GlyphButton()
    let qatProps = GlyphButton(), qatNewFolder = GlyphButton(), qatMore = GlyphButton()

    override init(frame: NSRect) {
        super.init(frame: frame)
        minBtn.style = .caption
        minBtn.drawGlyph = { r, c in hline(r.midX - 5, r.midX + 5, round(r.midY), c) }
        maxBtn.style = .caption
        maxBtn.drawGlyph = { [weak self] r, c in
            if self?.ctrl?.isMaximized == true {
                strokeRect(NSRect(x: r.midX - 3, y: r.midY - 5, width: 8, height: 8), c)
                fillRect(NSRect(x: r.midX - 5, y: r.midY - 3, width: 8, height: 8), r.width > 0 ? NSColor.clear : c)
                let inner = NSRect(x: r.midX - 5, y: r.midY - 3, width: 8, height: 8)
                fillRect(inner.insetBy(dx: 1, dy: 1), self?.maxBtn.isHovered == true ? W10.captionHover : W10.chromeBG)
                strokeRect(inner, c)
            } else {
                strokeRect(NSRect(x: r.midX - 5, y: r.midY - 5, width: 10, height: 10), c)
            }
        }
        closeBtn.style = .captionClose
        closeBtn.drawGlyph = { r, c in Glyph.cross(r, color: c, size: 5, width: 1) }
        minBtn.onClick = { [weak self] _ in self?.window?.miniaturize(nil) }
        maxBtn.onClick = { [weak self] _ in self?.ctrl?.toggleMaximize() }
        closeBtn.onClick = { [weak self] _ in self?.ctrl?.closeWindow() }
        for (b, name) in [(qatProps, "cmdProperties"), (qatNewFolder, "cmdNewFolder")] {
            b.style = .boxed
            b.drawGlyph = { r, _ in Icons.img(name, 16).drawW10(in: r.centered(size: NSSize(width: 16, height: 16))) }
        }
        qatProps.onClick = { [weak self] _ in self?.ctrl?.cmdProperties() }
        qatNewFolder.onClick = { [weak self] _ in self?.ctrl?.cmdNewFolder() }
        qatMore.style = .boxed
        qatMore.fireOnMouseDown = true
        qatMore.drawGlyph = { r, _ in Icons.img("cmdQATDropdown", 16).drawW10(in: r.centered(size: NSSize(width: 16, height: 16))) }
        qatMore.onClick = { [weak self] v in self?.ctrl?.showQATMenu(anchor: v) }
        for v in [minBtn, maxBtn, closeBtn, qatProps, qatNewFolder, qatMore] { addSubview(v) }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let h = bounds.height
        closeBtn.frame = NSRect(x: bounds.width - 46, y: 0, width: 46, height: h)
        maxBtn.frame = NSRect(x: bounds.width - 92, y: 0, width: 46, height: h)
        minBtn.frame = NSRect(x: bounds.width - 138, y: 0, width: 46, height: h)
        qatProps.frame = NSRect(x: 30, y: 5, width: 22, height: 22)
        qatNewFolder.frame = NSRect(x: 54, y: 5, width: 22, height: 22)
        qatMore.frame = NSRect(x: 78, y: 5, width: 16, height: 22)
    }

    override func draw(_ dirtyRect: NSRect) {
        fillRect(bounds, W10.chromeBG)
        icon?.drawW10(in: NSRect(x: 8, y: round((bounds.height - 16) / 2), width: 16, height: 16))
        vline(100, 9, bounds.height - 8, W10.sepGray)
        let active = window?.isKeyWindow ?? true
        title.draw(in: NSRect(x: 110, y: 0, width: bounds.width - 110 - 150, height: bounds.height), color: active ? W10.text : W10.titleInactive)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { ctrl?.toggleMaximize(); return }
        if ctrl?.isMaximized == true { return }
        window?.performDrag(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        ctrl?.showSystemMenu(event: event)
    }
}

// MARK: - Address bar

struct Crumb {
    let title: String
    let location: Location
}

final class AddressBox: FlippedView {
    weak var ctrl: ExplorerWindowController?
    var crumbs: [Crumb] = [] { didSet { needsDisplay = true } }
    var icon: NSImage? { didSet { needsDisplay = true } }
    let edit = NSTextField()
    var editing = false { didSet { edit.isHidden = !editing; needsDisplay = true } }
    var searching = false { didSet { if searching { startAnim() } else { stopAnim() }; needsDisplay = true } }
    private var animPhase: CGFloat = 0
    private var animTimer: Timer?
    private var hoverPart: (Int, Bool)? { didSet { needsDisplay = true } }   // (crumb index (-1 root), isChevron)
    private var hoverRight = -1 { didSet { if oldValue != hoverRight { needsDisplay = true } } }
    private var openChevron: Int? { didSet { needsDisplay = true } }
    private var area: NSTrackingArea?
    private var hiddenCount = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        edit.isBordered = false
        edit.drawsBackground = false
        edit.focusRingType = .none
        edit.font = W10.ui
        edit.isHidden = true
        edit.cell?.isScrollable = true
        edit.cell?.wraps = false
        addSubview(edit)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        edit.frame = NSRect(x: 26, y: round((bounds.height - 16) / 2), width: bounds.width - 26 - 48, height: 16)
    }

    private func startAnim() {
        animTimer?.invalidate()
        animTimer = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.animPhase += 0.012
            if self.animPhase > 1 { self.animPhase = 0 }
            self.needsDisplay = true
        }
    }
    private func stopAnim() { animTimer?.invalidate(); animTimer = nil; animPhase = 0 }

    struct Part { let rect: NSRect; let index: Int; let chevron: Bool }

    private func parts() -> [Part] {
        var out: [Part] = []
        let maxX = bounds.width - 48
        var widths: [(CGFloat, CGFloat)] = crumbs.map { ($0.title.width() + 10, 15) }
        var start = 0
        let rootW: CGFloat = 17
        while start < crumbs.count - 1 && 24 + rootW + widths[start...].reduce(0, { $0 + $1.0 + $1.1 }) > maxX { start += 1 }
        hiddenCount = start
        var x: CGFloat = 23
        out.append(Part(rect: NSRect(x: x, y: 1, width: rootW, height: bounds.height - 2), index: -1, chevron: true))
        x += rootW
        for i in start..<crumbs.count {
            let w = min(widths[i].0, maxX - x - 15)
            widths[i].0 = w
            out.append(Part(rect: NSRect(x: x, y: 1, width: w, height: bounds.height - 2), index: i, chevron: false))
            x += w
            out.append(Part(rect: NSRect(x: x, y: 1, width: 15, height: bounds.height - 2), index: i, chevron: true))
            x += 15
        }
        return out
    }

    private var rightRects: (history: NSRect, refresh: NSRect) {
        (NSRect(x: bounds.width - 46, y: 1, width: 20, height: bounds.height - 2), NSRect(x: bounds.width - 25, y: 1, width: 24, height: bounds.height - 2))
    }

    override func draw(_ dirtyRect: NSRect) {
        fillRect(bounds, W10.bg)
        if searching {
            let w = bounds.width * animPhase
            fillRect(NSRect(x: 1, y: 1, width: w, height: bounds.height - 2), W10.searchFill)
        }
        let focused = editing
        strokeRect(bounds, focused ? W10.accent : W10.addrBorder)
        icon?.drawW10(in: NSRect(x: 5, y: round((bounds.height - 16) / 2), width: 16, height: 16))
        if !editing {
            for p in parts() {
                let isHover = hoverPart.map { $0.0 == p.index } ?? false
                let isOpen = openChevron == p.index && p.chevron
                if isOpen {
                    drawHighlight(p.rect, fill: W10.selFill, border: W10.selBorder)
                } else if isHover && p.index >= 0 {
                    let partHover = hoverPart!.1 == p.chevron
                    drawHighlight(p.rect, fill: partHover ? W10.hoverFill : W10.bg, border: W10.hoverBorder)
                } else if isHover && p.index == -1 {
                    drawHighlight(p.rect, fill: W10.hoverFill, border: W10.hoverBorder)
                }
                if p.chevron {
                    if p.index == -1 && hiddenCount > 0 {
                        "«".draw(in: p.rect, font: W10.font(12), color: W10.glyph, align: .center)
                    } else {
                        Glyph.chevron(p.rect, dir: isOpen ? "d" : "r", color: W10.glyph, size: 3, width: 1)
                    }
                } else {
                    crumbs[p.index].title.draw(in: p.rect.insetBy(dx: 5, dy: 0), color: W10.text)
                }
            }
        }
        let rr = rightRects
        if hoverRight == 0 { drawHighlight(rr.history, fill: W10.hoverFill, border: W10.hoverBorder) }
        if hoverRight == 1 { drawHighlight(rr.refresh, fill: W10.hoverFill, border: W10.hoverBorder) }
        Glyph.chevron(rr.history, dir: "d", color: W10.glyph, size: 3.5, width: 1)
        vline(rr.refresh.minX - 1, 1, bounds.height - 1, W10.addrBorder)
        if searching {
            Glyph.cross(rr.refresh, color: W10.glyph, size: 4.5, width: 1.1)
        } else {
            Glyph.refresh(rr.refresh, color: W10.glyph)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let a = area { removeTrackingArea(a) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(a)
        area = a
    }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let rr = rightRects
        hoverRight = rr.history.contains(p) ? 0 : (rr.refresh.contains(p) ? 1 : -1)
        if editing { hoverPart = nil; return }
        if let part = parts().first(where: { $0.rect.contains(p) }) { hoverPart = (part.index, part.chevron) } else { hoverPart = nil }
    }
    override func mouseExited(with event: NSEvent) { hoverPart = nil; hoverRight = -1 }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let rr = rightRects
        if rr.refresh.contains(p) {
            if searching { ctrl?.stopSearch() } else { ctrl?.refresh() }
            return
        }
        if rr.history.contains(p) {
            ctrl?.showAddressHistory(anchor: self)
            return
        }
        if !editing, let part = parts().first(where: { $0.rect.contains(p) }) {
            if part.chevron {
                openChevron = part.index
                let hidden = Array(crumbs.prefix(hiddenCount))
                ctrl?.showCrumbMenu(index: part.index, hidden: hidden, anchor: self, x: part.rect.minX) { [weak self] in self?.openChevron = nil }
            } else {
                ctrl?.navigate(to: crumbs[part.index].location)
            }
            return
        }
        beginEditing()
    }

    func beginEditing() {
        guard let ctrl else { return }
        editing = true
        edit.stringValue = ctrl.addressText
        window?.makeFirstResponder(edit)
        edit.currentEditor()?.selectAll(nil)
    }
}

final class SearchBox: FlippedView, NSTextFieldDelegate {
    weak var ctrl: ExplorerWindowController?
    let field = NSTextField()
    var placeholder = "" {
        didSet {
            field.placeholderAttributedString = NSAttributedString(string: placeholder, attributes: [.font: W10.ui, .foregroundColor: W10.textGray])
        }
    }
    private var focused = false { didSet { needsDisplay = true } }
    private var debounce: DispatchWorkItem?
    private var hoverBtn = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = W10.ui
        field.delegate = self
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        addSubview(field)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        placeField()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        placeField()
    }

    private func placeField() {
        field.frame = NSRect(x: 6, y: round((bounds.height - 16) / 2), width: max(0, bounds.width - 32), height: 16)
    }

    private var btnRect: NSRect { NSRect(x: bounds.width - 25, y: 1, width: 24, height: bounds.height - 2) }

    override func draw(_ dirtyRect: NSRect) {
        fillRect(bounds, W10.bg)
        strokeRect(bounds, focused ? W10.accent : W10.addrBorder)
        if field.stringValue.isEmpty { Glyph.magnifier(btnRect, color: W10.textGray) }
        else { Glyph.cross(btnRect, color: W10.glyph, size: 4.5, width: 1.1) }
    }

    override func mouseDown(with event: NSEvent) {
        if btnRect.contains(convert(event.locationInWindow, from: nil)) && !field.stringValue.isEmpty {
            clear()
            return
        }
        window?.makeFirstResponder(field)
    }

    func clear() {
        field.stringValue = ""
        needsDisplay = true
        ctrl?.endSearch()
    }

    func controlTextDidBeginEditing(_ obj: Notification) { focused = true }
    func controlTextDidEndEditing(_ obj: Notification) { focused = false }
    func controlTextDidChange(_ obj: Notification) {
        needsDisplay = true
        debounce?.cancel()
        let q = field.stringValue
        let w = DispatchWorkItem { [weak self] in
            if q.isEmpty { self?.ctrl?.endSearch() } else { self?.ctrl?.search(q) }
        }
        debounce = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: w)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if sel == #selector(NSResponder.insertNewline(_:)) {
            debounce?.cancel()
            if !field.stringValue.isEmpty { ctrl?.search(field.stringValue) }
            return true
        }
        if sel == #selector(NSResponder.cancelOperation(_:)) {
            clear()
            ctrl?.focusList()
            return true
        }
        return false
    }

    // focus ring tracking
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.addObserver(forName: NSWindow.didUpdateNotification, object: window, queue: .main) { [weak self] _ in
            guard let self else { return }
            let f = self.field.currentEditor() != nil
            if f != self.focused { self.focused = f }
        }
    }
}

final class AddressBarView: FlippedView, NSTextFieldDelegate {
    weak var ctrl: ExplorerWindowController? { didSet { addr.ctrl = ctrl; search.ctrl = ctrl } }
    let back = GlyphButton(), fwd = GlyphButton(), recent = GlyphButton(), up = GlyphButton()
    let addr = AddressBox()
    let search = SearchBox()
    var searchWidth: CGFloat = 230

    override init(frame: NSRect) {
        super.init(frame: frame)
        for b in [back, fwd, up] { b.style = .flat }
        recent.style = .flat
        back.drawGlyph = { r, c in Glyph.arrow(r, dir: "l", color: c) }
        fwd.drawGlyph = { r, c in Glyph.arrow(r, dir: "r", color: c) }
        up.drawGlyph = { r, c in Glyph.arrow(r, dir: "u", color: c) }
        recent.drawGlyph = { r, c in Glyph.chevron(r, dir: "d", color: c, size: 3, width: 1) }
        recent.fireOnMouseDown = true
        back.onClick = { [weak self] _ in self?.ctrl?.goBack() }
        fwd.onClick = { [weak self] _ in self?.ctrl?.goForward() }
        up.onClick = { [weak self] _ in self?.ctrl?.goUp() }
        recent.onClick = { [weak self] v in self?.ctrl?.showRecentLocations(anchor: v) }
        back.isEnabledCheck = { [weak self] in self?.ctrl?.canGoBack ?? false }
        fwd.isEnabledCheck = { [weak self] in self?.ctrl?.canGoForward ?? false }
        recent.isEnabledCheck = { [weak self] in (self?.ctrl?.canGoBack ?? false) || (self?.ctrl?.canGoForward ?? false) }
        up.isEnabledCheck = { [weak self] in self?.ctrl?.location.parent != nil }
        back.toolTip = L("返回 (Alt + 向左键)")
        fwd.toolTip = L("前进 (Alt + 向右键)")
        up.toolTip = L("上移到上一级 (Alt + 向上键)")
        for v in [back, fwd, recent, up, addr, search] as [NSView] { addSubview(v) }
        addr.edit.delegate = self
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let h: CGFloat = 24, y: CGFloat = 5
        back.frame = NSRect(x: 4, y: y, width: 26, height: h)
        fwd.frame = NSRect(x: 30, y: y, width: 26, height: h)
        recent.frame = NSRect(x: 56, y: y, width: 14, height: h)
        up.frame = NSRect(x: 72, y: y, width: 26, height: h)
        let sw = min(searchWidth, max(120, bounds.width * 0.28))
        search.frame = NSRect(x: bounds.width - sw - 10, y: y, width: sw, height: h)
        addr.frame = NSRect(x: 104, y: y, width: search.frame.minX - 104 - 12, height: h)
    }

    func refreshButtons() { [back, fwd, recent, up].forEach { $0.needsDisplay = true } }

    // address edit delegate
    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if sel == #selector(NSResponder.insertNewline(_:)) {
            let t = addr.edit.stringValue
            addr.editing = false
            ctrl?.navigate(text: t)
            return true
        }
        if sel == #selector(NSResponder.cancelOperation(_:)) {
            addr.editing = false
            ctrl?.focusList()
            return true
        }
        return false
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        addr.editing = false
    }

    override func draw(_ dirtyRect: NSRect) {
        fillRect(bounds, W10.bg)
    }
}

// MARK: - Status bar

final class StatusBarView: FlippedView {
    weak var ctrl: ExplorerWindowController?
    var left = "" { didSet { needsDisplay = true } }
    var mid = "" { didSet { needsDisplay = true } }
    let detailsBtn = GlyphButton(), iconsBtn = GlyphButton()

    override init(frame: NSRect) {
        super.init(frame: frame)
        for (b, icon, mode) in [(detailsBtn, "layout_details", ViewMode.details), (iconsBtn, "layout_l", ViewMode.large)] {
            b.style = .boxed
            b.drawGlyph = { [weak self] r, _ in
                if self?.ctrl?.viewState.mode == mode { drawHighlight(r, fill: W10.selFill, border: W10.selBorder) }
                Icons.img(icon, 16).drawW10(in: r.centered(size: NSSize(width: 16, height: 16)))
            }
            b.onClick = { [weak self] _ in self?.ctrl?.setViewMode(mode) }
            addSubview(b)
        }
        detailsBtn.toolTip = L("在窗口中显示每一项的相关信息。")
        iconsBtn.toolTip = L("使用大缩略图显示项。")
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        iconsBtn.frame = NSRect(x: bounds.width - 26, y: 1, width: 22, height: bounds.height - 2)
        detailsBtn.frame = NSRect(x: bounds.width - 50, y: 1, width: 22, height: bounds.height - 2)
    }

    override func draw(_ dirtyRect: NSRect) {
        fillRect(bounds, W10.bg)
        let lw = left.width()
        left.draw(in: NSRect(x: 14, y: 0, width: lw + 4, height: bounds.height), color: W10.text)
        if !mid.isEmpty {
            vline(14 + lw + 12, 5, bounds.height - 5, W10.sepGray)
            mid.draw(in: NSRect(x: 14 + lw + 24, y: 0, width: bounds.width - lw - 100, height: bounds.height), color: W10.text)
        }
        detailsBtn.needsDisplay = true
        iconsBtn.needsDisplay = true
    }
}

// MARK: - Preview / Details pane

final class SidePane: FlippedView {
    enum Mode { case preview, details }
    var mode: Mode = .preview { didSet { update(items) } }
    private var items: [FileItem] = []
    private var ql: QLPreviewView?
    private let message = Label("")
    private let detailsView = DetailsPaneView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        bg = W10.bg
        message.color = W10.textGray
        message.align = .center
        addSubview(message)
        addSubview(detailsView)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let inner = NSRect(x: 8, y: 0, width: bounds.width - 8, height: bounds.height)
        ql?.frame = inner.insetBy(dx: 6, dy: 10)
        message.frame = NSRect(x: 8, y: bounds.height / 2 - 10, width: bounds.width - 16, height: 20)
        detailsView.frame = inner
    }

    override func draw(_ dirtyRect: NSRect) {
        fillRect(bounds, W10.bg)
    }

    func update(_ items: [FileItem], location: Location? = nil, count: Int = 0) {
        self.items = items
        detailsView.isHidden = mode != .details
        if mode == .details {
            ql?.isHidden = true
            message.isHidden = true
            detailsView.show(items: items, location: location, count: count)
            return
        }
        if items.count == 1, !items[0].isDir || items[0].isApp {
            if ql == nil {
                let v = QLPreviewView(frame: bounds, style: .compact)!
                v.shouldCloseWithWindow = false
                addSubview(v)
                ql = v
                needsLayout = true
            }
            ql?.isHidden = false
            ql?.previewItem = items[0].url as NSURL
            message.isHidden = true
        } else {
            ql?.previewItem = nil
            ql?.isHidden = true
            message.isHidden = false
            message.text = items.isEmpty ? L("选择要预览的文件。") : (items.count == 1 ? L("没有预览。") : L("选择要预览的文件。"))
        }
    }

    func teardown() {
        ql?.close()
    }
}

final class DetailsPaneView: FlippedView {
    private var lines: [(String, String)] = []
    private var title = ""
    private var subtitle = ""
    private var image: NSImage?

    func show(items: [FileItem], location: Location?, count: Int) {
        lines = []
        if items.count == 1 {
            let it = items[0]
            title = it.name
            subtitle = it.typeName
            image = Thumbnails.shared.image(for: it, size: 256) ?? it.icon(128)
            if let m = it.modified { lines.append((L("修改日期:"), Fmt.date(m))) }
            if let s = it.size { lines.append((L("大小:"), Fmt.size(s))) }
            if let c = it.created { lines.append((L("创建日期:"), Fmt.date(c))) }
            if let v = it.volume {
                lines.append((L("可用空间:"), Fmt.size(v.free)))
                lines.append((L("总大小:"), Fmt.size(v.total)))
                lines.append((L("文件系统:"), v.format))
            }
        } else if items.count > 1 {
            title = Lf("已选择 %@ 个项目", "\(items.count)")
            subtitle = ""
            image = Icons.img("cmdCopy", 128)
            let total = items.compactMap { $0.size }.reduce(0, +)
            lines.append((L("大小:"), Fmt.size(total)))
            let dates = items.compactMap { $0.modified }
            if let a = dates.min(), let b = dates.max() { lines.append((L("修改日期:"), "\(Fmt.date(a)) - \(Fmt.date(b))")) }
        } else {
            title = location?.title ?? ""
            subtitle = Lf("%@ 个项目", "\(count)")
            image = location.map { Icons.img($0.iconName, 128) }
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        fillRect(bounds, W10.bg)
        let isz = min(128, bounds.width - 40)
        if let image {
            let s = image.size
            let k = min(isz / max(s.width, 1), isz / max(s.height, 1))
            image.drawW10(in: NSRect(x: bounds.midX - s.width * k / 2, y: 30 + (isz - s.height * k), width: s.width * k, height: s.height * k))
        }
        var y = 30 + isz + 16
        title.drawWrapped(in: NSRect(x: 16, y: y, width: bounds.width - 32, height: 40), font: W10.font(15), color: W10.text, maxLines: 2)
        y += title.wrappedHeight(width: bounds.width - 32, font: W10.font(15)) + 2
        subtitle.draw(in: NSRect(x: 16, y: y, width: bounds.width - 32, height: 18), color: W10.textGray)
        y += 30
        for (k, v) in lines {
            k.draw(in: NSRect(x: 16, y: y, width: 80, height: 18), color: W10.textGray)
            v.draw(in: NSRect(x: 96, y: y, width: bounds.width - 106, height: 18), color: W10.text)
            y += 22
        }
    }
}
