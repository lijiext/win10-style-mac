import AppKit

final class RibbonCmd {
    let title: String
    let icon: String
    let dropdown: Bool
    var enabled: () -> Bool
    var checked: () -> Bool
    let action: (NSView) -> Void

    init(_ title: String, _ icon: String, dropdown: Bool = false, enabled: @escaping () -> Bool = { true }, checked: @escaping () -> Bool = { false }, action: @escaping (NSView) -> Void) {
        self.title = title
        self.icon = icon
        self.dropdown = dropdown
        self.enabled = enabled
        self.checked = checked
        self.action = action
    }
}

struct RibbonCheck {
    let title: String
    let get: () -> Bool
    let set: (Bool) -> Void
}

enum RibbonCtl {
    case large(RibbonCmd)
    case small([RibbonCmd])
    case checks([RibbonCheck])
    case gallery
    case listBox([RibbonCmd])
}

struct RibbonGroup {
    let title: String
    let controls: [RibbonCtl]
}

struct RibbonTab {
    let title: String
    let groups: [RibbonGroup]
    var contextual: String? = nil
}

final class RibbonButton: HoverView {
    let cmd: RibbonCmd
    let large: Bool

    init(_ cmd: RibbonCmd, large: Bool) {
        self.cmd = cmd
        self.large = large
        super.init(frame: .zero)
        isEnabledCheck = { cmd.enabled() }
        fireOnMouseDown = cmd.dropdown
        onClick = { v in cmd.action(v) }
        let w: CGFloat
        if large {
            let lines = cmd.title.components(separatedBy: "\n")
            let tw = lines.enumerated().map { i, l in l.width() + (cmd.dropdown && i == lines.count - 1 && lines.count > 1 ? 12 : 0) }.max() ?? 0
            w = max(42, tw + 10)
            frame.size = NSSize(width: w, height: 66)
        } else {
            w = 16 + 8 + cmd.title.width() + (cmd.dropdown ? 14 : 0) + 6
            frame.size = NSSize(width: w, height: 22)
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let en = enabled
        if en && (isPressed || cmd.checked()) { drawHighlight(bounds, fill: W10.selFill, border: W10.selBorder) }
        else if en && isHovered { drawHighlight(bounds, fill: W10.hoverFill, border: W10.hoverBorder) }
        let color = en ? W10.text : W10.textDisabled
        if large {
            Icons.img(cmd.icon, 32).drawW10(in: NSRect(x: round(bounds.midX - 16), y: 3, width: 32, height: 32), alpha: en ? 1 : 0.35)
            let lines = cmd.title.components(separatedBy: "\n")
            for (i, l) in lines.enumerated() {
                let y = 37 + CGFloat(i) * 14
                let isLast = i == lines.count - 1
                let extra: CGFloat = cmd.dropdown && isLast && lines.count > 1 ? 12 : 0
                let w = l.width() + extra
                let x = round(bounds.midX - w / 2)
                l.draw(in: NSRect(x: x, y: y, width: l.width() + 2, height: 14), color: color)
                if extra > 0 { Glyph.dropTriangle(NSRect(x: x + l.width() + 2, y: y, width: 10, height: 14), color: color) }
            }
            if cmd.dropdown && lines.count == 1 {
                Glyph.dropTriangle(NSRect(x: bounds.midX - 5, y: 51, width: 10, height: 14), color: color)
            }
        } else {
            Icons.img(cmd.icon, 16).drawW10(in: NSRect(x: 4, y: 3, width: 16, height: 16), alpha: en ? 1 : 0.35)
            cmd.title.draw(in: NSRect(x: 24, y: 0, width: bounds.width - 24, height: bounds.height), color: color)
            if cmd.dropdown { Glyph.dropTriangle(NSRect(x: bounds.width - 14, y: 0, width: 10, height: bounds.height), color: color) }
        }
    }
}

final class LayoutGallery: FlippedView {
    weak var ctrl: ExplorerWindowController?
    private var hover = -1 { didSet { if oldValue != hover { needsDisplay = true } } }
    private var area: NSTrackingArea?
    static let itemW: CGFloat = Lang.isEnglish ? 122 : 90
    let itemW = LayoutGallery.itemW

    private func rect(_ i: Int) -> NSRect {
        NSRect(x: 1 + CGFloat(i % 3) * itemW, y: 1 + CGFloat(i / 3) * 21, width: itemW, height: 21)
    }

    override func draw(_ dirtyRect: NSRect) {
        fillRect(bounds, W10.bg)
        strokeRect(bounds, W10.ribbonBorder)
        let cur = ctrl?.viewState.mode
        for m in ViewMode.allCases {
            let r = rect(m.rawValue)
            if m == cur { drawHighlight(r, fill: W10.selFill, border: W10.selBorder) }
            else if m.rawValue == hover { drawHighlight(r, fill: W10.hoverFill, border: W10.hoverBorder) }
            Icons.img(m.icon, 16).drawW10(in: NSRect(x: r.minX + 4, y: r.minY + 2.5, width: 16, height: 16))
            m.title.draw(in: NSRect(x: r.minX + 24, y: r.minY, width: r.width - 26, height: r.height))
        }
        // scroll strip
        let sx = bounds.width - 15
        vline(sx, 1, bounds.height - 1, W10.ribbonBorder)
        let third = (bounds.height - 2) / 3
        Glyph.chevron(NSRect(x: sx, y: 1, width: 15, height: third), dir: "u", color: W10.glyphDisabled, size: 3, width: 1)
        Glyph.chevron(NSRect(x: sx, y: 1 + third, width: 15, height: third), dir: "d", color: W10.glyph, size: 3, width: 1)
        hline(sx + 3, sx + 12, 1 + third * 2 + 5, W10.glyph)
        Glyph.chevron(NSRect(x: sx, y: 3 + third * 2, width: 15, height: third), dir: "d", color: W10.glyph, size: 3, width: 1)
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
        hover = ViewMode.allCases.firstIndex { rect($0.rawValue).contains(p) } ?? -1
    }
    override func mouseExited(with event: NSEvent) { hover = -1 }
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let m = ViewMode.allCases.first(where: { rect($0.rawValue).contains(p) }) {
            ctrl?.setViewMode(m)
            needsDisplay = true
        }
    }
}

final class RibbonListBox: FlippedView {
    let cmds: [RibbonCmd]
    init(cmds: [RibbonCmd]) {
        self.cmds = cmds
        super.init(frame: NSRect(x: 0, y: 0, width: 180, height: 66))
        for (i, c) in cmds.enumerated() {
            let b = RibbonButton(c, large: false)
            b.frame = NSRect(x: 1, y: 1 + CGFloat(i) * 22, width: 162, height: 22)
            addSubview(b)
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        fillRect(bounds, W10.bg)
        strokeRect(bounds, W10.ribbonBorder)
        vline(bounds.width - 16, 1, bounds.height - 1, W10.ribbonBorder)
        Glyph.chevron(NSRect(x: bounds.width - 16, y: 0, width: 16, height: 22), dir: "u", color: W10.glyphDisabled, size: 3, width: 1)
        Glyph.chevron(NSRect(x: bounds.width - 16, y: 22, width: 16, height: 22), dir: "d", color: W10.glyphDisabled, size: 3, width: 1)
    }
}

final class RibbonView: FlippedView {
    weak var ctrl: ExplorerWindowController?
    var tabs: [RibbonTab] = [] { didSet { if selectedTab >= tabs.count { selectedTab = 0 }; rebuildBody() } }
    var selectedTab = 0
    var minimized = false { didSet { needsDisplay = true } }
    var tempOpen = false
    let tabH: CGFloat = 24
    let bodyH: CGFloat = 93
    private let body = FlippedView()
    private var groupFrames: [(NSRect, String)] = []
    private var hoverTab = -2 { didSet { if oldValue != hoverTab { needsDisplay = true } } }
    private var area: NSTrackingArea?
    let collapseBtn = GlyphButton()
    let helpBtn = GlyphButton()

    var bodyVisible: Bool { !minimized || tempOpen }
    var preferredHeight: CGFloat { tabH + (bodyVisible ? bodyH : 0) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        body.bg = W10.ribbonBG
        addSubview(body)
        collapseBtn.style = .flat
        collapseBtn.drawGlyph = { [weak self] r, c in
            Glyph.chevron(r, dir: (self?.minimized ?? false) ? "d" : "u", color: c, size: 4, width: 1)
        }
        collapseBtn.onClick = { [weak self] _ in self?.ctrl?.toggleRibbon() }
        helpBtn.style = .flat
        helpBtn.drawGlyph = { r, _ in
            let c = NSBezierPath(ovalIn: r.centered(size: NSSize(width: 15, height: 15)))
            W10.accent.setFill(); c.fill()
            "?".draw(in: r.offsetBy(dx: 0, dy: 0), font: W10.font(11, .bold), color: .white, align: .center)
        }
        helpBtn.onClick = { [weak self] _ in self?.ctrl?.showHelp() }
        addSubview(collapseBtn)
        addSubview(helpBtn)
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: tab strip

    private func tabRects() -> [NSRect] {
        var x: CGFloat = 56
        var out = [NSRect(x: 0, y: 0, width: 56, height: tabH)]
        for t in tabs {
            let w = t.title.width() + 26
            out.append(NSRect(x: x, y: 0, width: w, height: tabH))
            x += w
        }
        return out
    }

    override func layout() {
        super.layout()
        body.frame = NSRect(x: 0, y: tabH, width: bounds.width, height: bodyH)
        body.isHidden = !bodyVisible
        collapseBtn.frame = NSRect(x: bounds.width - 46, y: 2, width: 22, height: 20)
        helpBtn.frame = NSRect(x: bounds.width - 24, y: 2, width: 22, height: 20)
    }

    override func draw(_ dirtyRect: NSRect) {
        fillRect(bounds, W10.chromeBG)
        let rs = tabRects()
        // body borders
        if bodyVisible {
            hline(0, bounds.width, tabH - 1, W10.ribbonBorder)
            hline(0, bounds.width, bounds.height - 1, W10.ribbonBorder)
        } else {
            hline(0, bounds.width, bounds.height - 1, W10.ribbonBorder)
        }
        // file tab
        let f = rs[0]
        fillRect(f, hoverTab == -1 ? W10.fileTabHover : W10.fileTab)
        L("文件").draw(in: f, color: .white, align: .center)
        for (i, t) in tabs.enumerated() {
            let r = rs[i + 1]
            if i == selectedTab && bodyVisible {
                fillRect(NSRect(x: r.minX, y: 2, width: r.width, height: tabH - 1), W10.ribbonBG)
                vline(r.minX, 2, tabH, W10.ribbonBorder)
                vline(r.maxX - 1, 2, tabH, W10.ribbonBorder)
                hline(r.minX, r.maxX, 2, W10.ribbonBorder)
            } else if i == hoverTab {
                fillRect(NSRect(x: r.minX + 1, y: 3, width: r.width - 2, height: tabH - 4), W10.tabHover)
            }
            if let ctx = t.contextual {
                fillRect(NSRect(x: r.minX, y: 0, width: r.width, height: 3), NSColor(hex: 0xF7D774))
                _ = ctx
            }
            t.title.draw(in: r.offsetBy(dx: 0, dy: 1), color: W10.tabText, align: .center)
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
        guard p.y < tabH else { hoverTab = -2; return }
        let rs = tabRects()
        if let i = rs.firstIndex(where: { $0.contains(p) }) { hoverTab = i - 1 } else { hoverTab = -2 }
    }
    override func mouseExited(with event: NSEvent) { hoverTab = -2 }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let rs = tabRects()
        guard p.y < tabH, let i = rs.firstIndex(where: { $0.contains(p) }) else {
            if p.y < tabH { window?.performDrag(with: event) }
            return
        }
        if i == 0 {
            ctrl?.showFileMenu(anchor: self, tabRect: rs[0])
            return
        }
        if event.clickCount == 2 {
            ctrl?.toggleRibbon()
            return
        }
        selectedTab = i - 1
        if minimized {
            tempOpen = true
            ctrl?.layoutChrome()
        }
        rebuildBody()
        needsDisplay = true
    }

    // MARK: body

    func refresh() {
        body.subviews.forEach { $0.needsDisplay = true }
        needsDisplay = true
    }

    func rebuildBody() {
        body.subviews.forEach { $0.removeFromSuperview() }
        groupFrames = []
        guard selectedTab < tabs.count else { return }
        var x: CGFloat = 4
        let top: CGFloat = 3
        for g in tabs[selectedTab].groups {
            let gx = x
            var cx = x + 2
            for ctl in g.controls {
                switch ctl {
                case .large(let c):
                    let b = RibbonButton(c, large: true)
                    b.frame.origin = NSPoint(x: cx, y: top)
                    body.addSubview(b)
                    cx += b.frame.width + 2
                case .small(let cs):
                    var w: CGFloat = 0
                    var bs: [RibbonButton] = []
                    for (k, c) in cs.enumerated() {
                        let b = RibbonButton(c, large: false)
                        b.frame.origin = NSPoint(x: cx, y: top + CGFloat(k) * 22)
                        w = max(w, b.frame.width)
                        bs.append(b)
                        body.addSubview(b)
                    }
                    bs.forEach { $0.frame.size.width = w }
                    cx += w + 2
                case .checks(let cs):
                    var w: CGFloat = 0
                    for (k, c) in cs.enumerated() {
                        let cb = CheckBox(c.title, get: c.get, set: c.set)
                        cb.frame = NSRect(x: cx + 4, y: top + 1 + CGFloat(k) * 22, width: cb.frame.width, height: 20)
                        w = max(w, cb.frame.width + 8)
                        body.addSubview(cb)
                    }
                    cx += w
                case .gallery:
                    let gview = LayoutGallery(frame: NSRect(x: cx + 2, y: top, width: 3 * LayoutGallery.itemW + 18, height: 65))
                    gview.ctrl = ctrl
                    body.addSubview(gview)
                    cx += gview.frame.width + 6
                case .listBox(let cs):
                    let lb = RibbonListBox(cmds: cs)
                    lb.frame.origin = NSPoint(x: cx + 2, y: top)
                    body.addSubview(lb)
                    cx += lb.frame.width + 6
                }
            }
            let labelW = g.title.width() + 12
            let gw = max(cx - gx + 2, labelW)
            groupFrames.append((NSRect(x: gx, y: 0, width: gw, height: bodyH), g.title))
            x = gx + gw + 1
        }
        let labels = GroupLabels(frames: groupFrames)
        labels.frame = NSRect(x: 0, y: 0, width: 4000, height: bodyH)
        body.addSubview(labels, positioned: .below, relativeTo: nil)
    }
}

final class GroupLabels: FlippedView {
    let frames: [(NSRect, String)]
    init(frames: [(NSRect, String)]) { self.frames = frames; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        for (r, t) in frames {
            t.draw(in: NSRect(x: r.minX, y: r.height - 21, width: r.width, height: 16), color: W10.groupLabel, align: .center)
            vline(r.maxX, 4, r.height - 5, W10.ribbonSep)
        }
    }
}
