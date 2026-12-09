import AppKit

// MARK: - Chrome pieces

final class TMWindow: NSWindow {
    weak var ctrl: TaskManagerController?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, let c = ctrl, c.handleKey(event) { return }
        super.sendEvent(event)
    }
}

final class TMRootView: FlippedView {
    weak var ctrl: TaskManagerController?
    let border = BorderOverlay()
    private let edge: CGFloat = 5

    override func draw(_ dirtyRect: NSRect) { fillRect(dirtyRect, W10.bg) }

    override func layout() {
        super.layout()
        ctrl?.layoutAll()
        border.frame = bounds
        if border.superview == nil { addSubview(border) }
    }

    private func edges(at p: NSPoint) -> (l: Bool, r: Bool, t: Bool, b: Bool)? {
        guard !(ctrl?.isMaximized ?? false) else { return nil }
        let l = p.x < edge, r = p.x > bounds.width - edge, t = p.y < 3, b = p.y > bounds.height - edge
        return (l || r || t || b) ? (l, r, t, b) : nil
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        if edges(at: convert(point, from: superview)) != nil { return self }
        return super.hitTest(point)
    }

    override func resetCursorRects() {
        guard !(ctrl?.isMaximized ?? false) else { return }
        let w = bounds.width, h = bounds.height
        addCursorRect(NSRect(x: 0, y: 0, width: edge, height: h), cursor: .resizeLeftRight)
        addCursorRect(NSRect(x: w - edge, y: 0, width: edge, height: h), cursor: .resizeLeftRight)
        addCursorRect(NSRect(x: 0, y: h - edge, width: w, height: edge), cursor: .resizeUpDown)
    }

    override func mouseDown(with event: NSEvent) {
        guard let w = window, let e = edges(at: convert(event.locationInWindow, from: nil)) else { return }
        let start = NSEvent.mouseLocation
        let f0 = w.frame
        let minS = w.minSize
        while let ev = w.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let m = NSEvent.mouseLocation
            let dx = m.x - start.x, dy = m.y - start.y
            var f = f0
            if e.r { f.size.width = max(minS.width, f0.width + dx) }
            if e.l { let nw = max(minS.width, f0.width - dx); f.origin.x = f0.maxX - nw; f.size.width = nw }
            if e.b { let nh = max(minS.height, f0.height - dy); f.origin.y = f0.maxY - nh; f.size.height = nh }
            if e.t { f.size.height = max(minS.height, f0.height + dy) }
            w.setFrame(f, display: true)
            if ev.type == .leftMouseUp { break }
        }
    }
}

final class TMTitleBar: FlippedView {
    weak var ctrl: TaskManagerController?
    let minBtn = GlyphButton(), maxBtn = GlyphButton(), closeBtn = GlyphButton()

    override init(frame: NSRect) {
        super.init(frame: frame)
        minBtn.style = .caption
        minBtn.drawGlyph = { r, c in hline(r.midX - 5, r.midX + 5, round(r.midY), c) }
        maxBtn.style = .caption
        maxBtn.drawGlyph = { [weak self] r, c in
            if self?.ctrl?.isMaximized == true {
                strokeRect(NSRect(x: r.midX - 3, y: r.midY - 5, width: 8, height: 8), c)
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
        closeBtn.onClick = { [weak self] _ in self?.window?.close() }
        [minBtn, maxBtn, closeBtn].forEach(addSubview)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let h = bounds.height
        closeBtn.frame = NSRect(x: bounds.width - 46, y: 0, width: 46, height: h)
        maxBtn.frame = NSRect(x: bounds.width - 92, y: 0, width: 46, height: h)
        minBtn.frame = NSRect(x: bounds.width - 138, y: 0, width: 46, height: h)
    }

    override func draw(_ dirtyRect: NSRect) {
        fillRect(bounds, W10.chromeBG)
        Icons.img("taskmgr", 16).drawW10(in: NSRect(x: 8, y: round((bounds.height - 16) / 2), width: 16, height: 16))
        let active = window?.isKeyWindow ?? true
        L("任务管理器").draw(in: NSRect(x: 32, y: 0, width: bounds.width - 180, height: bounds.height), color: active ? W10.text : W10.titleInactive)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { ctrl?.toggleMaximize(); return }
        if ctrl?.isMaximized == true { return }
        window?.performDrag(with: event)
    }
}

/// Classic in-window menu bar: 文件(F) 选项(O) 查看(V).
final class TMMenuStrip: FlippedView {
    var items: [(String, () -> [MenuItem])] = []
    private var hover: Int?
    private var open: Int?
    private var area: NSTrackingArea?

    private func rects() -> [NSRect] {
        var x: CGFloat = 2
        return items.map { it in
            let w = it.0.width() + 14
            defer { x += w }
            return NSRect(x: x, y: 0, width: w, height: bounds.height)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let a = area { removeTrackingArea(a) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(a)
        area = a
    }

    private func index(at p: NSPoint) -> Int? { rects().firstIndex { $0.contains(p) } }

    override func mouseMoved(with event: NSEvent) {
        let h = index(at: convert(event.locationInWindow, from: nil))
        if h != hover { hover = h; needsDisplay = true }
    }
    override func mouseExited(with event: NSEvent) { hover = nil; needsDisplay = true }

    override func mouseDown(with event: NSEvent) {
        guard let i = index(at: convert(event.locationInWindow, from: nil)) else { return }
        openMenu(i)
    }

    func openMenu(_ i: Int) {
        let r = rects()[i]
        open = i
        needsDisplay = true
        _ = MenuView.show(items[i].1(), below: self, xOffset: r.minX, minWidth: 0) { [weak self] in
            self?.open = nil
            self?.needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        fillRect(bounds, W10.chromeBG)
        for (i, r) in rects().enumerated() {
            if open == i { drawHighlight(r.insetBy(dx: 0, dy: 1), fill: W10.selFill, border: W10.selBorder) }
            else if hover == i { drawHighlight(r.insetBy(dx: 0, dy: 1), fill: W10.hoverFill, border: W10.hoverBorder) }
            items[i].0.draw(in: r, align: .center)
        }
    }
}

final class TMTabs: FlippedView {
    let titles: [String]
    var selected = 0 { didSet { needsDisplay = true } }
    var onSelect: ((Int) -> Void)?
    private var hover: Int?
    private var area: NSTrackingArea?

    init(titles: [String]) { self.titles = titles; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }

    func rects() -> [NSRect] {
        var x: CGFloat = 2
        return titles.map { t in
            let w = t.width() + 22
            defer { x += w }
            return NSRect(x: x, y: 2, width: w, height: bounds.height - 2)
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
        let h = rects().firstIndex { $0.contains(p) }
        if h != hover { hover = h; needsDisplay = true }
    }
    override func mouseExited(with event: NSEvent) { hover = nil; needsDisplay = true }
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let i = rects().firstIndex(where: { $0.contains(p) }) { onSelect?(i) }
    }

    override func draw(_ dirtyRect: NSRect) {
        fillRect(bounds, W10.chromeBG)
        hline(0, bounds.width, bounds.height - 1, W10.tabStroke)
        for (i, r) in rects().enumerated() {
            if i == selected {
                let rr = NSRect(x: r.minX, y: 0, width: r.width, height: bounds.height)
                fillRect(rr, W10.bg)
                W10.tabStroke.setStroke()
                let p = NSBezierPath()
                p.move(to: NSPoint(x: rr.minX + 0.5, y: rr.maxY))
                p.line(to: NSPoint(x: rr.minX + 0.5, y: rr.minY + 0.5))
                p.line(to: NSPoint(x: rr.maxX - 0.5, y: rr.minY + 0.5))
                p.line(to: NSPoint(x: rr.maxX - 0.5, y: rr.maxY))
                p.stroke()
                titles[i].draw(in: rr, align: .center)
            } else {
                if hover == i { fillRect(r.insetBy(dx: 1, dy: 0).offsetBy(dx: 0, dy: -1), W10.hoverFill) }
                titles[i].draw(in: r, align: .center)
            }
        }
    }
}

/// "简略信息(D)" / "详细信息(D)" style link.
final class TMLink: HoverView {
    enum Style { case up, down, plain }
    var style: Style
    var title: String { didSet { needsDisplay = true } }
    init(_ title: String, style: Style, action: @escaping () -> Void) {
        self.title = title
        self.style = style
        super.init(frame: .zero)
        onClick = { _ in action() }
    }
    required init?(coder: NSCoder) { fatalError() }

    var preferredWidth: CGFloat { title.width() + (style == .plain ? 4 : 26) }

    override func draw(_ dirtyRect: NSRect) {
        var x: CGFloat = 0
        if style != .plain {
            let c = NSRect(x: 0, y: round(bounds.midY - 8), width: 16, height: 16)
            let path = NSBezierPath(ovalIn: c.insetBy(dx: 0.5, dy: 0.5))
            (isHovered ? W10.glyphHover : W10.boxBorder).setStroke()
            path.stroke()
            Glyph.chevron(c, dir: style == .up ? "u" : "d", color: isHovered ? W10.glyphHover : W10.glyph, size: 3, width: 1.2)
            x = 22
        }
        let color: NSColor = style == .plain ? W10.dyn(0x0066CC, 0x4CC2FF) : (isHovered ? W10.glyphHover : W10.text)
        let r = NSRect(x: x, y: 0, width: bounds.width - x, height: bounds.height)
        title.draw(in: r, color: color)
        if isHovered {
            let w = title.width()
            hline(x, x + w, round(bounds.midY + 8), color)
        }
    }
}

// MARK: - Controller

enum TMTarget {
    case app(NSRunningApplication, [Int32])
    case procs([Int32], name: String, path: String)
    case startup(StartupItem)
    case service(ServiceItem)
    case user(String)
}

private struct ProcEntry {
    let id: String
    let name: String
    let icon: NSImage
    let kind: Int           // 0 应用, 1 后台进程, 2 系统进程
    let main: ProcInfo
    var members: [ProcInfo]
    let app: NSRunningApplication?
    var cpu = 0.0, mem: UInt64 = 0, disk = 0.0, net = 0.0
    var accessible = true
}

final class TaskManagerController: NSObject, NSWindowDelegate {
    static var shared: TaskManagerController?
    static let tabTitles = [L("进程"), L("性能"), L("应用历史记录"), L("启动"), L("用户"), L("详细信息"), L("服务")]

    let window: TMWindow
    let root = TMRootView()
    let titleBar = TMTitleBar()
    let menuStrip = TMMenuStrip()
    let tabs = TMTabs(titles: TaskManagerController.tabTitles)
    let bottom = FlippedView()
    private(set) var isMaximized = false
    private var savedFrame: NSRect?
    private let d = UserDefaults.standard

    // Tab views
    let procTable = TMTable()
    let perfView = FlippedView()
    let perfSide = TMPerfSidebar()
    let perfDetail = TMPerfDetail()
    let historyView = FlippedView()
    let historyTable = TMTable()
    let historyLabel = Label("")
    let startupTable = TMTable()
    let usersTable = TMTable()
    let detailsTable = TMTable()
    let servicesTable = TMTable()
    let compactTable = TMTable()

    // Bottom bar controls
    private var fewerLink: TMLink!
    private var moreLink: TMLink!
    private var resmonLink: TMLink!
    private var historyLink: TMLink!
    private var actionBtn: PushButton!

    // State
    var compact: Bool { didSet { d.set(compact, forKey: "tm.compact") } }
    var tab: Int { didSet { d.set(tab, forKey: "tm.tab") } }
    private var collapsedGroups = Set<String>()
    private var expanded = Set<String>()
    private var procSort: (String?, Bool) = (nil, true)
    private var detailsSort: (String, Bool) = ("name", true)
    private var servicesSort: (String, Bool) = ("name", true)
    private var startupSort: (String, Bool) = ("name", true)
    private var groupByType: Bool { get { d.object(forKey: "tm.group") == nil ? true : d.bool(forKey: "tm.group") } set { d.set(newValue, forKey: "tm.group") } }
    private var percentMode: [String: Bool] = [:]
    private var procCols: [String] {
        get { d.stringArray(forKey: "tm.procCols") ?? ["name", "status", "cpu", "mem", "disk", "net"] }
        set { d.set(newValue, forKey: "tm.procCols") }
    }
    private var colWidths: [String: CGFloat] = [:]
    var alwaysOnTop: Bool { get { d.object(forKey: "tm.top") == nil ? true : d.bool(forKey: "tm.top") } set { d.set(newValue, forKey: "tm.top"); window.level = newValue ? .floating : .normal } }
    var minimizeOnUse: Bool { get { d.bool(forKey: "tm.minOnUse") } set { d.set(newValue, forKey: "tm.minOnUse") } }
    var fullNames: Bool { get { d.object(forKey: "tm.fullNames") == nil ? true : d.bool(forKey: "tm.fullNames") } set { d.set(newValue, forKey: "tm.fullNames") } }
    var defaultTab: Int { get { d.integer(forKey: "tm.defaultTab") } set { d.set(newValue, forKey: "tm.defaultTab") } }
    private var startupItems: [StartupItem] = []
    private var services: [ServiceItem] = []
    private var serviceTick = 0
    private var historyBase: [String: (Double, UInt64, UInt64)] = [:]
    private var historySince: Date?

    static let allProcCols: [TMCol] = [
        TMCol(id: "name", title: L("名称"), width: 260),
        TMCol(id: "type", title: L("类型"), width: 90),
        TMCol(id: "status", title: L("状态"), width: 86),
        TMCol(id: "publisher", title: L("发布者"), width: 150),
        TMCol(id: "pid", title: "PID", width: 64, align: .right),
        TMCol(id: "procname", title: L("进程名称"), width: 150),
        TMCol(id: "cpu", title: "CPU", width: 74, align: .right, heat: true),
        TMCol(id: "mem", title: L("内存"), width: 92, align: .right, heat: true),
        TMCol(id: "disk", title: L("磁盘"), width: 92, align: .right, heat: true),
        TMCol(id: "net", title: L("网络"), width: 84, align: .right, heat: true),
    ]

    // MARK: Setup

    static func showShared() {
        if let s = shared {
            s.window.makeKeyAndOrderFront(nil)
            return
        }
        let c = TaskManagerController()
        shared = c
        c.window.makeKeyAndOrderFront(nil)
    }

    override init() {
        compact = UserDefaults.standard.bool(forKey: "tm.compact")
        tab = UserDefaults.standard.integer(forKey: "tm.defaultTab")
        window = TMWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 700), styleMask: [.borderless, .resizable, .miniaturizable], backing: .buffered, defer: false)
        super.init()
        window.ctrl = self
        window.hasShadow = true
        window.backgroundColor = W10.bg
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.title = L("任务管理器")
        window.collectionBehavior = [.managed, .participatesInCycle, .fullScreenNone]
        window.level = alwaysOnTop ? .floating : .normal
        root.ctrl = self
        window.contentView = root
        titleBar.ctrl = self
        for v in [titleBar, menuStrip, tabs, procTable, perfView, historyView, startupTable, usersTable, detailsTable, servicesTable, compactTable, bottom] as [NSView] {
            root.addSubview(v)
        }
        setupMenus()
        setupTables()
        setupPerf()
        setupHistory()
        setupBottom()
        tabs.selected = tab
        tabs.onSelect = { [weak self] i in self?.selectTab(i) }
        if let b = d.dictionary(forKey: "tm.historyBase") as? [String: [Double]] {
            historyBase = b.mapValues { ($0[0], UInt64($0[1]), UInt64($0[2])) }
        }
        historySince = d.object(forKey: "tm.historySince") as? Date
        applyModeFrame(initial: true)
        NotificationCenter.default.addObserver(self, selector: #selector(sampled), name: TMSampler.updated, object: nil)
        NotificationCenter.default.addObserver(forName: AppTheme.changed, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        TMSampler.shared.start()
        selectTab(tab)
    }

    private func applyModeFrame(initial: Bool) {
        let key = compact ? "tm.frame.compact" : "tm.frame.full"
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        window.minSize = compact ? NSSize(width: 300, height: 240) : NSSize(width: 560, height: 420)
        var f: NSRect
        if let s = d.string(forKey: key) { f = NSRectFromString(s) } else {
            let size = compact ? NSSize(width: 380, height: 380) : NSSize(width: 780, height: min(720, screen.height - 40))
            if initial { f = NSRect(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2, width: size.width, height: size.height) }
            else {
                let cur = window.frame
                f = NSRect(x: cur.minX, y: cur.maxY - size.height, width: size.width, height: size.height)
            }
        }
        if !screen.intersects(f) { f.origin = NSPoint(x: screen.midX - f.width / 2, y: screen.midY - f.height / 2) }
        window.setFrame(f, display: true)
        layoutAll()
    }

    private func saveFrame() {
        guard !isMaximized else { return }
        d.set(NSStringFromRect(window.frame), forKey: compact ? "tm.frame.compact" : "tm.frame.full")
    }

    func windowDidMove(_ notification: Notification) { saveFrame() }
    func windowDidEndLiveResize(_ notification: Notification) { saveFrame() }
    func windowDidResize(_ notification: Notification) { if !window.inLiveResize { saveFrame() } }
    func windowDidBecomeKey(_ notification: Notification) { titleBar.needsDisplay = true; root.border.needsDisplay = true }
    func windowDidResignKey(_ notification: Notification) { titleBar.needsDisplay = true; root.border.needsDisplay = true }
    func windowWillClose(_ notification: Notification) {
        saveFrame()
        TMSampler.shared.stop()
        if AppDelegate.isTaskManager { NSApp.terminate(nil) } else { TaskManagerController.shared = nil }
    }

    func toggleMaximize() {
        guard let screen = window.screen ?? NSScreen.main else { return }
        if isMaximized, let f = savedFrame {
            isMaximized = false
            window.setFrame(f, display: true, animate: true)
        } else {
            savedFrame = window.frame
            isMaximized = true
            window.setFrame(screen.visibleFrame, display: true, animate: true)
        }
        titleBar.maxBtn.needsDisplay = true
        window.invalidateCursorRects(for: root)
    }

    func toggleCompact() {
        saveFrame()
        if isMaximized { isMaximized = false; savedFrame = nil }
        compact.toggle()
        applyModeFrame(initial: false)
        refresh()
    }

    // MARK: Layout

    func layoutAll() {
        let b = root.bounds
        let th: CGFloat = 31
        titleBar.frame = NSRect(x: 0, y: 0, width: b.width, height: th)
        let bh: CGFloat = 46
        bottom.frame = NSRect(x: 0, y: b.height - bh, width: b.width, height: bh)
        let tabViews: [NSView] = [procTable, perfView, historyView, startupTable, usersTable, detailsTable, servicesTable]
        if compact {
            menuStrip.isHidden = true
            tabs.isHidden = true
            tabViews.forEach { $0.isHidden = true }
            compactTable.isHidden = false
            compactTable.frame = NSRect(x: 1, y: th, width: b.width - 2, height: b.height - th - bh)
        } else {
            menuStrip.isHidden = false
            tabs.isHidden = false
            compactTable.isHidden = true
            menuStrip.frame = NSRect(x: 1, y: th, width: b.width - 2, height: 21)
            tabs.frame = NSRect(x: 1, y: th + 21, width: b.width - 2, height: 25)
            let cy = th + 46
            let cr = NSRect(x: 1, y: cy, width: b.width - 2, height: b.height - cy - bh)
            for (i, v) in tabViews.enumerated() {
                v.isHidden = i != tab
                v.frame = cr
            }
            layoutPerf()
            layoutHistory()
        }
        layoutBottom()
    }

    private func layoutPerf() {
        let b = perfView.bounds
        let sw: CGFloat = min(250, max(200, b.width * 0.3))
        perfSide.frame = NSRect(x: 0, y: 0, width: sw, height: b.height)
        perfDetail.frame = NSRect(x: sw, y: 0, width: b.width - sw, height: b.height)
    }

    private func layoutHistory() {
        let b = historyView.bounds
        historyLabel.frame = NSRect(x: 12, y: 8, width: b.width - 24, height: 18)
        historyLink.frame = NSRect(x: 12, y: 28, width: historyLink.preferredWidth, height: 18)
        historyTable.frame = NSRect(x: 0, y: 54, width: b.width, height: b.height - 54)
    }

    private func layoutBottom() {
        let b = bottom.bounds
        let link = compact ? moreLink! : fewerLink!
        moreLink.isHidden = !compact
        fewerLink.isHidden = compact
        link.frame = NSRect(x: 14, y: 12, width: link.preferredWidth, height: 22)
        resmonLink.isHidden = compact || tab != 1
        resmonLink.frame = NSRect(x: link.frame.maxX + 22, y: 12, width: resmonLink.preferredWidth, height: 22)
        actionBtn.frame = NSRect(x: b.width - 14 - actionBtn.frame.width, y: 11, width: actionBtn.frame.width, height: 24)
        updateActionButton()
    }

    // MARK: Bottom bar

    private func setupBottom() {
        bottom.bg = W10.bg
        let line = SeparatorLine()
        line.autoresizingMask = [.width]
        fewerLink = TMLink(L("简略信息(D)"), style: .up) { [weak self] in self?.toggleCompact() }
        moreLink = TMLink(L("详细信息(D)"), style: .down) { [weak self] in self?.toggleCompact() }
        resmonLink = TMLink(L("打开“活动监视器”"), style: .plain) {
            if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor") {
                NSWorkspace.shared.openApplication(at: u, configuration: NSWorkspace.OpenConfiguration())
            }
        }
        actionBtn = PushButton(L("结束任务(E)")) { [weak self] in self?.primaryAction() }
        actionBtn.frame.size.width = 100
        actionBtn.isEnabledCheck = { [weak self] in self?.actionEnabled ?? false }
        for v in [fewerLink!, moreLink!, resmonLink!, actionBtn!] as [NSView] { bottom.addSubview(v) }
    }

    private var currentTable: TMTable? {
        if compact { return compactTable }
        switch tab {
        case 0: return procTable
        case 2: return historyTable
        case 3: return startupTable
        case 4: return usersTable
        case 5: return detailsTable
        case 6: return servicesTable
        default: return nil
        }
    }

    private var actionEnabled: Bool {
        guard let r = currentTable?.selectedRow, let t = r.payload as? TMTarget else { return false }
        switch t {
        case .app, .procs: return true
        case .startup: return true
        case .service, .user: return false
        }
    }

    private func updateActionButton() {
        var title = L("结束任务(E)")
        var visible = true
        if !compact {
            switch tab {
            case 1, 2, 6: visible = false
            case 3:
                if let r = startupTable.selectedRow, case .startup(let it)? = r.payload as? TMTarget, !it.enabled { title = L("启用(A)") } else { title = L("禁用(A)") }
            case 4: title = L("断开连接(I)")
            default: break
            }
        }
        actionBtn.isHidden = !visible
        if actionBtn.title != title { actionBtn.title = title }
        actionBtn.needsDisplay = true
    }

    private func primaryAction() {
        guard let t = currentTable?.selectedRow?.payload as? TMTarget else { return }
        switch t {
        case .startup(let it): toggleStartup(it)
        case .app, .procs: endTask(t, confirm: !compact && tab == 5)
        default: break
        }
    }

    // MARK: Tabs

    func selectTab(_ i: Int) {
        tab = i
        tabs.selected = i
        if i == 3 { loadStartup() }
        if i == 6 { loadServices() }
        layoutAll()
        refresh()
        currentTable?.focus()
    }

    @objc private func sampled() {
        perfDetail.tick += 1
        serviceTick += 1
        if !compact && tab == 6 && serviceTick % 3 == 0 { loadServices() }
        refresh()
    }

    func refresh() {
        if compact { buildCompact(); updateActionButton(); return }
        switch tab {
        case 0: buildProcesses()
        case 1: perfSide.needsDisplay = true; perfDetail.needsDisplay = true; updatePerfKinds()
        case 2: buildHistory()
        case 3: buildStartup()
        case 4: buildUsers()
        case 5: buildDetails()
        case 6: buildServices()
        default: break
        }
        updateActionButton()
    }

    // MARK: Tables setup

    private func setupTables() {
        for t in [procTable, historyTable, startupTable, usersTable, detailsTable, servicesTable, compactTable] {
            t.onSelect = { [weak self] _ in self?.updateActionButton() }
            t.onDelete = { [weak self] in
                guard let self, let tg = t.selectedRow?.payload as? TMTarget else { return }
                switch tg {
                case .app, .procs: self.endTask(tg, confirm: t === self.detailsTable)
                default: break
                }
            }
            t.onWidthsChanged = { [weak self, weak t] in
                guard let t else { return }
                for c in t.columns { self?.colWidths["\(ObjectIdentifier(t).hashValue):\(c.id)"] = c.width }
                t.body.relayout()
                t.header.needsDisplay = true
            }
        }
        procTable.twoLineHeader = true
        usersTable.twoLineHeader = true
        historyTable.twoLineHeader = true
        detailsTable.rowHeight = 22
        servicesTable.rowHeight = 22
        startupTable.rowHeight = 24
        compactTable.showHeader = false
        compactTable.fitWidth = true
        compactTable.rowHeight = 26

        procTable.onToggle = { [weak self] r in self?.toggle(r, in: self?.procTable) }
        usersTable.onToggle = { [weak self] r in self?.toggle(r, in: self?.usersTable) }
        procTable.onActivate = { [weak self] r in
            if case .app(let a, _)? = r.payload as? TMTarget { self?.switchTo(a) } else if r.expandable { self?.toggle(r, in: self?.procTable) }
        }
        compactTable.onActivate = { [weak self] r in if case .app(let a, _)? = r.payload as? TMTarget { self?.switchTo(a) } }
        usersTable.onActivate = { [weak self] r in if r.expandable { self?.toggle(r, in: self?.usersTable) } }
        procTable.onSort = { [weak self] id in
            guard let self else { return }
            if id == "name" || id == "type" || id == "status" || id == "publisher" || id == "procname" {
                self.procSort = (self.procSort.0 == id ? id : id, self.procSort.0 == id ? !self.procSort.1 : true)
            } else {
                self.procSort = (id, self.procSort.0 == id ? !self.procSort.1 : false)
            }
            self.buildProcesses()
        }
        detailsTable.onSort = { [weak self] id in self?.toggleSort(&self!.detailsSort, id); self?.buildDetails() }
        servicesTable.onSort = { [weak self] id in self?.toggleSort(&self!.servicesSort, id); self?.buildServices() }
        startupTable.onSort = { [weak self] id in self?.toggleSort(&self!.startupSort, id); self?.buildStartup() }
        procTable.onHeaderMenu = { [weak self] e in self?.showColumnsMenu(e) }
        procTable.onMenu = { [weak self] r, e in if let r { self?.showProcMenu(r, e) } }
        compactTable.onMenu = { [weak self] r, e in if let r { self?.showProcMenu(r, e) } }
        detailsTable.onMenu = { [weak self] r, e in if let r { self?.showDetailsMenu(r, e) } }
        startupTable.onMenu = { [weak self] r, e in if let r { self?.showStartupMenu(r, e) } }
        servicesTable.onMenu = { [weak self] r, e in if let r { self?.showServicesMenu(r, e) } }
        usersTable.onMenu = { [weak self] r, e in if let r { self?.showUsersMenu(r, e) } }

        detailsTable.columns = [
            TMCol(id: "name", title: L("名称"), width: 200),
            TMCol(id: "pid", title: "PID", width: 64, align: .right),
            TMCol(id: "status", title: L("状态"), width: 80),
            TMCol(id: "user", title: L("用户名"), width: 100),
            TMCol(id: "cpu", title: "CPU", width: 48, align: .right),
            TMCol(id: "mem", title: L("内存(活动的专用工作集)"), width: 170, align: .right),
            TMCol(id: "arch", title: L("体系结构"), width: 76),
            TMCol(id: "desc", title: L("描述"), width: 220),
        ]
        detailsTable.sortCol = "name"
        servicesTable.columns = [
            TMCol(id: "name", title: L("名称"), width: 250),
            TMCol(id: "pid", title: "PID", width: 64, align: .right),
            TMCol(id: "desc", title: L("描述"), width: 220),
            TMCol(id: "status", title: L("状态"), width: 80),
            TMCol(id: "group", title: L("组"), width: 100),
        ]
        servicesTable.sortCol = "name"
        startupTable.columns = [
            TMCol(id: "name", title: L("名称"), width: 260),
            TMCol(id: "publisher", title: L("发布者"), width: 190),
            TMCol(id: "status", title: L("状态"), width: 90),
            TMCol(id: "impact", title: L("启动影响"), width: 100),
        ]
        startupTable.sortCol = "name"
        compactTable.columns = [TMCol(id: "name", title: L("名称"), width: 2000)]
    }

    private func toggleSort(_ s: inout (String, Bool), _ id: String) {
        s = (id, s.0 == id ? !s.1 : true)
    }

    private func toggle(_ r: TMRow, in t: TMTable?) {
        if r.isGroup {
            if collapsedGroups.contains(r.id) { collapsedGroups.remove(r.id) } else { collapsedGroups.insert(r.id) }
        } else if expanded.contains(r.id) { expanded.remove(r.id) } else { expanded.insert(r.id) }
        refresh()
    }

    private func width(_ t: TMTable, _ c: TMCol) -> TMCol {
        var c = c
        if let w = colWidths["\(ObjectIdentifier(t).hashValue):\(c.id)"] { c.width = w }
        return c
    }

    // MARK: Processes

    private func entries() -> [ProcEntry] {
        let s = TMSampler.shared
        let procs = s.procs
        let runApps = NSWorkspace.shared.runningApplications.filter { procs[$0.processIdentifier] != nil }
        var owners: [Int32: NSRunningApplication] = [:]
        var bundleOwner: [String: Int32] = [:]
        for a in runApps where a.bundleURL != nil {
            owners[a.processIdentifier] = a
            let p = a.bundleURL!.path
            if bundleOwner[p] == nil || a.activationPolicy == .regular { bundleOwner[p] = a.processIdentifier }
        }
        var children: [Int32: [ProcInfo]] = [:]
        var assigned = Set<Int32>()
        for p in procs.values where owners[p.pid] == nil {
            var owner: Int32?
            if let bp = p.bundlePath, let o = bundleOwner[bp], procs[o]?.uid == p.uid { owner = o }
            else {
                var cur = p.ppid
                var depth = 0
                while depth < 6, cur > 1, let pp = procs[cur] {
                    if owners[cur] != nil && pp.uid == p.uid { owner = cur; break }
                    cur = pp.ppid
                    depth += 1
                }
            }
            if let o = owner { children[o, default: []].append(p); assigned.insert(p.pid) }
        }
        var out: [ProcEntry] = []
        func make(_ id: String, _ name: String, _ icon: NSImage, _ kind: Int, _ main: ProcInfo, _ members: [ProcInfo], _ app: NSRunningApplication?) -> ProcEntry {
            var e = ProcEntry(id: id, name: name, icon: icon, kind: kind, main: main, members: members, app: app)
            for m in members {
                e.cpu += m.cpu; e.mem += m.mem; e.disk += m.diskRate; e.net += m.netRate
            }
            e.accessible = members.contains { $0.accessible }
            return e
        }
        for (pid, a) in owners {
            guard let main = procs[pid] else { continue }
            let kids = (children[pid] ?? []).sorted { $0.pid < $1.pid }
            let kind = a.activationPolicy == .regular ? 0 : (main.isSystem ? 2 : 1)
            out.append(make("a:\(pid)", a.localizedName ?? main.name, a.icon ?? main.icon, kind, main, [main] + kids, a))
        }
        for p in procs.values where owners[p.pid] == nil && !assigned.contains(p.pid) {
            out.append(make("p:\(p.pid)", p.displayName, p.icon, p.isSystem ? 2 : 1, p, [p], nil))
        }
        return out
    }

    private func procFraction(_ id: String, _ e: ProcEntry) -> Double {
        switch id {
        case "cpu": return e.cpu / 40
        case "mem": return Double(e.mem) / (Double(SysInfo.memTotal) * 0.12)
        case "disk": return e.disk / (40 * 1_048_576)
        case "net": return e.net * 8 / 40e6
        default: return 0
        }
    }

    private func cpuText(_ v: Double) -> String { v < 0.05 ? "0%" : String(format: "%.1f%%", min(100, v)) }

    private func memText(_ v: UInt64) -> String {
        if percentMode["mem"] == true { return String(format: "%.1f%%", Double(v) / Double(SysInfo.memTotal) * 100) }
        return v == 0 ? "0 MB" : Fmt.mb(v)
    }

    private func diskText(_ v: Double) -> String {
        if percentMode["disk"] == true {
            let total = TMSampler.shared.disks.first.map { $0.read + $0.write } ?? 0
            let act = TMSampler.shared.disks.first?.active ?? 0
            return total > 0 ? String(format: "%.0f%%", min(100, v / total * act)) : "0%"
        }
        return v < 52_429 ? L("0 MB/秒") : Fmt.rate(v)
    }

    private func netText(_ v: Double) -> String {
        if percentMode["net"] == true {
            let cap = Double(TMSampler.shared.adapters.reduce(UInt64(0)) { $0 + $1.baud })
            return cap > 0 ? String(format: "%.0f%%", v * 8 / cap * 100) : "0%"
        }
        return v * 8 < 50_000 ? "0 Mbps" : Fmt.mbps(v)
    }

    private func fill(_ r: TMRow, cpu: Double, mem: UInt64, disk: Double, net: Double, accessible: Bool) {
        if accessible {
            r.cells["cpu"] = cpuText(cpu)
            r.cells["mem"] = memText(mem)
            r.cells["disk"] = diskText(disk)
        }
        r.cells["net"] = netText(net)
        r.heat["cpu"] = cpu / 40
        r.heat["mem"] = Double(mem) / (Double(SysInfo.memTotal) * 0.12)
        r.heat["disk"] = disk / (40 * 1_048_576)
        r.heat["net"] = net * 8 / 40e6
    }

    private func headerTotals(_ cols: inout [TMCol]) {
        let s = TMSampler.shared
        let memPct = Double(s.memUsed) / Double(SysInfo.memTotal) * 100
        let diskPct = s.disks.map(\.active).max() ?? 0
        let netPct = s.netUtilization
        for i in cols.indices {
            switch cols[i].id {
            case "cpu": cols[i].top = String(format: "%.0f%%", s.cpu); cols[i].topHeat = s.cpu / 100
            case "mem": cols[i].top = String(format: "%.0f%%", memPct); cols[i].topHeat = memPct / 100
            case "disk": cols[i].top = String(format: "%.0f%%", diskPct); cols[i].topHeat = diskPct / 100
            case "net": cols[i].top = String(format: "%.0f%%", netPct); cols[i].topHeat = netPct / 100
            default: break
            }
        }
    }

    private func sortEntries(_ list: [ProcEntry]) -> [ProcEntry] {
        let (col, asc) = procSort
        return list.sorted { a, b in
            func numeric(_ e: ProcEntry) -> Double? {
                switch col {
                case "cpu": return e.cpu
                case "mem": return Double(e.mem)
                case "disk": return e.disk
                case "net": return e.net
                case "pid": return Double(e.main.pid)
                default: return nil
                }
            }
            if let x = numeric(a), let y = numeric(b), x != y { return asc ? x < y : x > y }
            func text(_ e: ProcEntry) -> String {
                switch col {
                case "type": return [L("应用"), L("后台进程"), L("系统进程")][e.kind]
                case "status": return e.main.stateText
                case "publisher": return e.main.publisher
                case "procname": return e.main.name
                default: return e.name
                }
            }
            let r = text(a).localizedStandardCompare(text(b))
            if r != .orderedSame { return (col == nil || numeric(a) == nil) ? (asc ? r == .orderedAscending : r == .orderedDescending) : r == .orderedAscending }
            return a.main.pid < b.main.pid
        }
    }

    private func entryRow(_ e: ProcEntry) -> TMRow {
        let r = TMRow(id: e.id)
        r.icon = e.icon
        r.cells["name"] = e.members.count > 1 ? "\(e.name) (\(e.members.count))" : e.name
        r.cells["type"] = [L("应用"), L("后台进程"), L("系统进程")][e.kind]
        r.cells["status"] = e.main.stateText
        if procCols.contains("publisher") { r.cells["publisher"] = e.main.publisher }
        r.cells["pid"] = e.members.count > 1 ? "" : "\(e.main.pid)"
        r.cells["procname"] = e.members.count > 1 ? "" : e.main.name
        fill(r, cpu: e.cpu, mem: e.mem, disk: e.disk, net: e.net, accessible: e.accessible)
        r.expandable = e.members.count > 1
        r.expanded = expanded.contains(e.id)
        if let a = e.app { r.payload = TMTarget.app(a, e.members.map(\.pid)) }
        else { r.payload = TMTarget.procs(e.members.map(\.pid), name: e.name, path: e.main.path) }
        return r
    }

    private func memberRow(_ p: ProcInfo, parent: ProcEntry) -> TMRow {
        let r = TMRow(id: "m:\(p.pid)")
        r.level = 1
        r.icon = p.icon
        r.cells["name"] = p.name
        r.cells["type"] = [L("应用"), L("后台进程"), L("系统进程")][parent.kind]
        r.cells["status"] = p.stateText
        r.cells["pid"] = "\(p.pid)"
        r.cells["procname"] = p.name
        if procCols.contains("publisher") { r.cells["publisher"] = p.publisher }
        fill(r, cpu: p.cpu, mem: p.mem, disk: p.diskRate, net: p.netRate, accessible: p.accessible)
        r.payload = TMTarget.procs([p.pid], name: p.name, path: p.path)
        return r
    }

    func buildProcesses() {
        var cols = procCols.compactMap { id in TaskManagerController.allProcCols.first { $0.id == id } }.map { width(procTable, $0) }
        headerTotals(&cols)
        let list = sortEntries(entries())
        var rows: [TMRow] = []
        func emit(_ e: ProcEntry) {
            let r = entryRow(e)
            rows.append(r)
            if r.expanded { for m in e.members { rows.append(memberRow(m, parent: e)) } }
        }
        if groupByType {
            let names = [L("应用"), L("后台进程"), L("系统进程")]
            for k in 0..<3 {
                let g = list.filter { $0.kind == k }
                guard !g.isEmpty else { continue }
                let gr = TMRow(id: "g:\(k)")
                gr.isGroup = true
                gr.expandable = true
                gr.expanded = !collapsedGroups.contains(gr.id)
                gr.cells["name"] = "\(names[k]) (\(g.count))"
                rows.append(gr)
                if gr.expanded { g.forEach(emit) }
            }
        } else {
            list.forEach(emit)
        }
        procTable.columns = cols
        procTable.sortCol = procSort.0
        procTable.ascending = procSort.1
        procTable.rows = rows
    }

    private func buildCompact() {
        let list = entries().filter { $0.kind == 0 }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        compactTable.rows = list.map { e in
            let r = TMRow(id: e.id)
            r.icon = e.icon
            r.cells["name"] = e.name
            if let a = e.app { r.payload = TMTarget.app(a, e.members.map(\.pid)) }
            return r
        }
    }

    // MARK: Details

    func buildDetails() {
        let s = TMSampler.shared
        var list = Array(s.procs.values)
        let (col, asc) = detailsSort
        list.sort { a, b in
            func num(_ p: ProcInfo) -> Double? {
                switch col {
                case "pid": return Double(p.pid)
                case "cpu": return p.cpu
                case "mem": return Double(p.mem)
                default: return nil
                }
            }
            if let x = num(a), let y = num(b) { return x == y ? a.pid < b.pid : (asc ? x < y : x > y) }
            func txt(_ p: ProcInfo) -> String {
                switch col {
                case "status": return p.detailsState
                case "user": return SysInfo.userName(p.uid)
                case "arch": return p.arch
                case "desc": return p.description
                default: return p.name
                }
            }
            let r = txt(a).localizedStandardCompare(txt(b))
            return r == .orderedSame ? a.pid < b.pid : (asc ? r == .orderedAscending : r == .orderedDescending)
        }
        var rows: [TMRow] = []
        let idle = TMRow(id: "d:0")
        idle.icon = Icons.img("exe", 16)
        idle.cells = ["name": L("系统空闲进程"), "pid": "0", "status": L("正在运行"), "user": "SYSTEM",
                      "cpu": String(format: "%02.0f", max(0, 100 - s.cpu)), "mem": "8 K", "arch": "", "desc": L("处理器空闲时间百分比")]
        rows.append(idle)
        for p in list {
            let r = TMRow(id: "d:\(p.pid)")
            r.icon = p.icon
            r.cells["name"] = p.name
            r.cells["pid"] = "\(p.pid)"
            r.cells["status"] = p.detailsState
            r.cells["user"] = SysInfo.userName(p.uid)
            if p.accessible {
                r.cells["cpu"] = String(format: "%02.0f", min(99, p.cpu.rounded()))
                r.cells["mem"] = Fmt.grouped(Int64(p.mem / 1024)) + " K"
            }
            r.cells["arch"] = p.arch
            r.cells["desc"] = p.description
            r.payload = TMTarget.procs([p.pid], name: p.name, path: p.path)
            rows.append(r)
        }
        detailsTable.columns = detailsTable.columns.map { width(detailsTable, $0) }
        detailsTable.sortCol = col
        detailsTable.ascending = asc
        detailsTable.rows = rows
    }

    // MARK: Users

    func buildUsers() {
        let s = TMSampler.shared
        var cols = [
            TMCol(id: "name", title: L("用户§col"), width: 260),
            TMCol(id: "status", title: L("状态"), width: 90),
            TMCol(id: "cpu", title: "CPU", width: 74, align: .right, heat: true),
            TMCol(id: "mem", title: L("内存"), width: 92, align: .right, heat: true),
            TMCol(id: "disk", title: L("磁盘"), width: 92, align: .right, heat: true),
            TMCol(id: "net", title: L("网络"), width: 84, align: .right, heat: true),
        ].map { width(usersTable, $0) }
        headerTotals(&cols)
        var rows: [TMRow] = []
        for u in LoggedInUsers.list() {
            let procs = s.procs.values.filter { $0.uid == u.uid }.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
            let r = TMRow(id: "u:\(u.name)")
            r.icon = Icons.img("cmdUsers", 16)
            let name = fullNames ? LoggedInUsers.fullName(u.name) : u.name
            r.cells["name"] = "\(name) (\(procs.count))"
            fill(r, cpu: procs.reduce(0) { $0 + $1.cpu }, mem: procs.reduce(0) { $0 + $1.mem }, disk: procs.reduce(0) { $0 + $1.diskRate }, net: procs.reduce(0) { $0 + $1.netRate }, accessible: true)
            r.expandable = !procs.isEmpty
            r.expanded = expanded.contains(r.id)
            r.payload = TMTarget.user(u.name)
            rows.append(r)
            if r.expanded {
                for p in procs {
                    let c = TMRow(id: "um:\(p.pid)")
                    c.level = 1
                    c.icon = p.icon
                    c.cells["name"] = p.displayName
                    c.cells["status"] = p.stateText
                    fill(c, cpu: p.cpu, mem: p.mem, disk: p.diskRate, net: p.netRate, accessible: p.accessible)
                    c.payload = TMTarget.procs([p.pid], name: p.name, path: p.path)
                    rows.append(c)
                }
            }
        }
        usersTable.columns = cols
        usersTable.rows = rows
    }

    // MARK: App history

    private func setupHistory() {
        historyLabel.color = W10.text
        historyLink = TMLink(L("删除使用情况历史记录"), style: .plain) { [weak self] in self?.resetHistory() }
        historyView.bg = W10.bg
        [historyLabel, historyLink!, historyTable].forEach { historyView.addSubview($0) }
    }

    typealias AppUsage = (key: String, name: String, icon: NSImage, cpu: Double, net: UInt64, disk: UInt64)
    private func appUsage() -> [AppUsage] {
        entries().filter { $0.kind == 0 }.map { e in
            let cpu = e.members.reduce(0) { $0 + $1.cpuSeconds }
            let net = e.members.reduce(UInt64(0)) { $0 + $1.netTotal }
            let disk = e.members.reduce(UInt64(0)) { $0 + $1.diskTotal }
            return (e.app?.bundleIdentifier ?? e.name, e.name, e.icon, cpu, net, disk)
        }
    }

    private func resetHistory() {
        var base: [String: [Double]] = [:]
        for u in appUsage() { base[u.key] = [u.cpu, Double(u.net), Double(u.disk)] }
        historyBase = base.mapValues { ($0[0], UInt64($0[1]), UInt64($0[2])) }
        historySince = Date()
        d.set(base, forKey: "tm.historyBase")
        d.set(historySince, forKey: "tm.historySince")
        buildHistory()
    }

    func buildHistory() {
        let since = historySince ?? SysInfo.bootTime ?? Date()
        let f = DateFormatter()
        f.locale = Lang.locale
        f.dateFormat = Lang.isEnglish ? "M/d/yyyy" : "yyyy/M/d"
        historyLabel.text = Lf("自 %@ 起，当前正在运行的应用针对当前用户帐户的资源使用情况。", "\(f.string(from: since))")
        var cols = [
            TMCol(id: "name", title: L("名称"), width: 260),
            TMCol(id: "cputime", title: L("CPU 时间"), width: 100, align: .right, heat: true),
            TMCol(id: "net", title: L("网络"), width: 100, align: .right, heat: true),
            TMCol(id: "disk", title: L("磁盘活动"), width: 100, align: .right, heat: true),
        ].map { width(historyTable, $0) }
        let rows: [(u: AppUsage, cpu: Double, net: UInt64, disk: UInt64)] = appUsage().map { u in
            let b = historyBase[u.key]
            return (u, max(0, u.cpu - (b?.0 ?? 0)),
                    u.net > (b?.1 ?? 0) ? u.net - (b?.1 ?? 0) : 0,
                    u.disk > (b?.2 ?? 0) ? u.disk - (b?.2 ?? 0) : 0)
        }
        cols[1].top = Fmt.cpuTime(rows.reduce(0) { $0 + $1.cpu })
        cols[1].topHeat = 0
        cols[2].top = Fmt.mb(rows.reduce(0) { $0 + $1.net })
        cols[2].topHeat = 0
        cols[3].top = Fmt.mb(rows.reduce(0) { $0 + $1.disk })
        cols[3].topHeat = 0
        historyTable.columns = cols
        historyTable.rows = rows.sorted { $0.u.name.localizedStandardCompare($1.u.name) == .orderedAscending }.map { x in
            let r = TMRow(id: "h:\(x.u.key)")
            r.icon = x.u.icon
            r.cells = ["name": x.u.name, "cputime": Fmt.cpuTime(x.cpu), "net": Fmt.mb(x.net), "disk": Fmt.mb(x.disk)]
            r.heat = ["cputime": x.cpu / 1800, "net": Double(x.net) / 1e9, "disk": Double(x.disk) / 4e9]
            return r
        }
    }

    // MARK: Startup

    private func loadStartup() { startupItems = StartupItems.load() }

    func buildStartup() {
        let (col, asc) = startupSort
        let list = startupItems.sorted { a, b in
            func t(_ i: StartupItem) -> String {
                switch col {
                case "publisher": return i.publisher
                case "status": return i.enabled ? L("已启用") : L("已禁用")
                default: return i.name
                }
            }
            let r = t(a).localizedStandardCompare(t(b))
            return asc ? r == .orderedAscending : r == .orderedDescending
        }
        startupTable.columns = startupTable.columns.map { width(startupTable, $0) }
        startupTable.sortCol = col
        startupTable.ascending = asc
        startupTable.rows = list.map { it in
            let r = TMRow(id: "s:\(it.label)")
            r.icon = it.icon
            r.cells = ["name": it.name, "publisher": it.publisher, "status": it.enabled ? L("已启用") : L("已禁用"), "impact": L("未计量")]
            r.payload = TMTarget.startup(it)
            return r
        }
    }

    private func toggleStartup(_ it: StartupItem) {
        if !StartupItems.setEnabled(it, !it.enabled) {
            _ = MessageBox.run(L("任务管理器"), Lf("无法更改“%@”的启动状态。\n\n拒绝访问。", "\(it.name)"), icon: .error, parent: window)
        }
        loadStartup()
        buildStartup()
        updateActionButton()
    }

    // MARK: Services

    private func loadServices() {
        DispatchQueue.global(qos: .userInitiated).async {
            let items = Services.load()
            DispatchQueue.main.async { [weak self] in
                self?.services = items
                if self?.tab == 6 { self?.buildServices() }
            }
        }
    }

    func buildServices() {
        let (col, asc) = servicesSort
        let list = services.sorted { a, b in
            if col == "pid" {
                let x = a.pid ?? -1, y = b.pid ?? -1
                if x != y { return asc ? x < y : x > y }
            }
            func t(_ s: ServiceItem) -> String {
                switch col {
                case "desc": return Services.describe(s.label)
                case "status": return s.running ? L("正在运行") : L("已停止")
                case "group": return Services.group(s.label)
                default: return s.label
                }
            }
            let r = t(a).localizedStandardCompare(t(b))
            return asc ? r != .orderedDescending : r == .orderedDescending
        }
        servicesTable.columns = servicesTable.columns.map { width(servicesTable, $0) }
        servicesTable.sortCol = col
        servicesTable.ascending = asc
        let icon = Icons.img("cmdSettings", 16)
        servicesTable.rows = list.map { s in
            let r = TMRow(id: "v:\(s.label)")
            r.icon = icon
            r.cells = ["name": s.label, "pid": s.pid.map { "\($0)" } ?? "", "desc": Services.describe(s.label),
                       "status": s.running ? L("正在运行") : L("已停止"), "group": Services.group(s.label)]
            r.payload = TMTarget.service(s)
            return r
        }
    }

    // MARK: Performance

    private func setupPerf() {
        perfView.addSubview(perfSide)
        perfView.addSubview(perfDetail)
        perfSide.onSelect = { [weak self] k in self?.perfDetail.kind = k }
        perfDetail.onGraphMenu = { [weak self] e in self?.showPerfMenu(e) }
        perfSide.onMenu = { [weak self] e in self?.showPerfMenu(e) }
        updatePerfKinds()
    }

    private func updatePerfKinds() {
        let s = TMSampler.shared
        var k: [PerfKind] = [.cpu, .mem]
        for i in s.disks.indices { k.append(.disk(i)) }
        for i in s.adapters.indices { k.append(.net(i)) }
        if s.hasGPU { k.append(.gpu) }
        if perfSide.kinds != k { perfSide.kinds = k; perfSide.needsDisplay = true }
    }

    private func showPerfMenu(_ e: NSEvent) {
        var items: [MenuItem] = []
        if perfDetail.kind == .cpu {
            items.append(MenuItem(L("将图形更改为(G)"), submenu: { [weak self] in
                guard let self else { return [] }
                return [MenuItem(L("总体利用率(O)"), radio: true, action: { self.perfDetail.logical = false }).checkedIf(!self.perfDetail.logical),
                        MenuItem(L("逻辑处理器(L)"), radio: true, action: { self.perfDetail.logical = true }).checkedIf(self.perfDetail.logical)]
            }))
            items.append(.separator)
        }
        items.append(MenuItem(L("复制(C)"), shortcut: "⌘C") { [weak self] in self?.copyPerfSummary() })
        _ = MenuView.show(items, for: e)
    }

    private func copyPerfSummary() {
        let s = TMSampler.shared
        var lines: [String] = []
        switch perfDetail.kind {
        case .cpu:
            lines = ["CPU", "\t\(SysInfo.cpuName)", "", Lf("\t利用率\t%@%", "\(Int(s.cpu))"), Lf("\t进程\t%@", "\(s.processCount)"), Lf("\t线程\t%@", "\(s.threadCount)"),
                     Lf("\t句柄\t%@", "\(s.handleCount)"), Lf("\t正常运行时间\t%@", "\(Fmt.uptime(SysInfo.bootTime.map { Date().timeIntervalSince($0) } ?? 0))"),
                     Lf("\t内核\t%@", "\(SysInfo.physicalCPUs)"), Lf("\t逻辑处理器\t%@", "\(SysInfo.logicalCPUs)")]
        case .mem:
            lines = [L("内存"), "\t\(Fmt.gb(SysInfo.memTotal))", "", Lf("\t使用中\t%@", "\(Fmt.gb(s.memUsed))"), Lf("\t可用\t%@", "\(Fmt.gb(s.memFree))"), Lf("\t已缓存\t%@", "\(Fmt.gb(s.memCached))"), Lf("\t已压缩\t%@", "\(Fmt.gb(s.memCompressed))")]
        default:
            let inf = TMPerfSidebar.info(perfDetail.kind)
            lines = [inf.title] + inf.lines.map { "\t" + $0 }
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
    }

    // MARK: Menus

    private func setupMenus() {
        menuStrip.items = [
            (L("文件(F)"), { [weak self] in self?.fileMenu() ?? [] }),
            (L("选项(O)"), { [weak self] in self?.optionsMenu() ?? [] }),
            (L("查看(V)"), { [weak self] in self?.viewMenu() ?? [] }),
        ]
    }

    func fileMenu() -> [MenuItem] {
        [MenuItem(L("运行新任务(N)"), shortcut: "⌘N") { [weak self] in self?.runNewTask() },
         .separator,
         MenuItem(L("退出(X)")) { [weak self] in self?.window.close() }]
    }

    func optionsMenu() -> [MenuItem] {
        [MenuItem(L("置于顶层(A)"), checked: alwaysOnTop) { [weak self] in self?.alwaysOnTop.toggle() },
         MenuItem(L("使用时最小化(M)"), checked: minimizeOnUse) { [weak self] in self?.minimizeOnUse.toggle() },
         .separator,
         MenuItem(L("设置默认选项卡(S)"), submenu: { [weak self] in
             guard let self else { return [] }
             return TaskManagerController.tabTitles.enumerated().map { i, t in
                 MenuItem(t, checked: self.defaultTab == i, radio: true) { self.defaultTab = i }
             }
         }),
         .separator,
         MenuItem(L("显示完整帐户名称(F)"), checked: fullNames) { [weak self] in self?.fullNames.toggle(); self?.refresh() }]
    }

    func viewMenu() -> [MenuItem] {
        var items: [MenuItem] = [
            MenuItem(L("立即刷新(R)"), shortcut: "F5") { [weak self] in self?.refreshNow() },
            MenuItem(L("更新速度(U)"), submenu: {
                UpdateSpeed.allCases.map { sp in
                    MenuItem(sp.title + ["(H)", "(N)", "(L)", "(P)"][sp.rawValue], checked: TMSampler.shared.speed == sp, radio: true) { TMSampler.shared.speed = sp }
                }
            }),
        ]
        if !compact && tab == 0 {
            items += [.separator,
                      MenuItem(L("按类型分组(G)"), checked: groupByType) { [weak self] in self?.groupByType.toggle(); self?.refresh() },
                      MenuItem(L("全部展开(E)")) { [weak self] in self?.expandAll(true) },
                      MenuItem(L("全部折叠(C)")) { [weak self] in self?.expandAll(false) }]
        }
        if !compact && tab == 1 {
            items += [.separator,
                      MenuItem(L("CPU 图形(G)"), submenu: { [weak self] in
                          guard let self else { return [] }
                          return [MenuItem(L("总体利用率(O)"), checked: !self.perfDetail.logical, radio: true) { self.perfDetail.logical = false },
                                  MenuItem(L("逻辑处理器(L)"), checked: self.perfDetail.logical, radio: true) { self.perfDetail.logical = true }]
                      })]
        }
        return items
    }

    private func expandAll(_ on: Bool) {
        if on {
            collapsedGroups.removeAll()
            for r in procTable.rows where r.expandable && !r.isGroup { expanded.insert(r.id) }
        } else {
            expanded = expanded.filter { !$0.hasPrefix("a:") && !$0.hasPrefix("p:") }
        }
        buildProcesses()
    }

    func refreshNow() {
        if tab == 3 { loadStartup() }
        if tab == 6 { loadServices() }
        TMSampler.shared.sample()
    }

    private func showColumnsMenu(_ e: NSEvent) {
        var cols = procCols
        let items = TaskManagerController.allProcCols.filter { $0.id != "name" }.map { c in
            MenuItem(c.title, checked: cols.contains(c.id)) { [weak self] in
                guard let self else { return }
                if let i = cols.firstIndex(of: c.id) { cols.remove(at: i) } else {
                    let order = TaskManagerController.allProcCols.map(\.id)
                    cols.append(c.id)
                    cols.sort { (order.firstIndex(of: $0) ?? 0) < (order.firstIndex(of: $1) ?? 0) }
                }
                self.procCols = cols
                self.buildProcesses()
            }
        }
        _ = MenuView.show(items, for: e)
    }

    private func resourceValuesMenu() -> MenuItem {
        MenuItem(L("资源值(V)"), submenu: { [weak self] in
            guard let self else { return [] }
            return [(L("内存(M)"), "mem"), (L("磁盘(D)"), "disk"), (L("网络(N)"), "net")].map { t, k in
                MenuItem(t, submenu: {
                    [MenuItem(L("值(V)"), checked: self.percentMode[k] != true, radio: true) { self.percentMode[k] = false; self.refresh() },
                     MenuItem(L("百分比(P)"), checked: self.percentMode[k] == true, radio: true) { self.percentMode[k] = true; self.refresh() }]
                })
            }
        })
    }

    private func showProcMenu(_ r: TMRow, _ e: NSEvent) {
        guard let t = r.payload as? TMTarget else { return }
        var items: [MenuItem] = []
        if r.expandable {
            items.append(MenuItem(r.expanded ? L("折叠(P)") : L("展开(P)"), bold: true) { [weak self] in self?.toggle(r, in: self?.procTable) })
        }
        if case .app(let a, _) = t {
            items.append(MenuItem(L("切换到(S)"), bold: !r.expandable) { [weak self] in self?.switchTo(a) })
        }
        items.append(MenuItem(L("结束任务(E)")) { [weak self] in self?.endTask(t, confirm: false) })
        if !compact {
            items += [.separator, resourceValuesMenu()]
        }
        items.append(.separator)
        let path = pathOf(t)
        let pid = pidsOf(t).first
        if !compact, let pid {
            items.append(MenuItem(L("转到详细信息(G)")) { [weak self] in self?.goToDetails(pid) })
        }
        items.append(MenuItem(L("打开文件所在的位置(O)"), enabled: !path.isEmpty) { [weak self] in self?.reveal(path) })
        items.append(MenuItem(L("在线搜索(S)")) { [weak self] in self?.searchOnline(r.cells["name"] ?? "") })
        items.append(MenuItem(L("属性(I)"), enabled: !path.isEmpty) { [weak self] in self?.properties(path) })
        _ = MenuView.show(items, for: e)
    }

    private func showDetailsMenu(_ r: TMRow, _ e: NSEvent) {
        guard let t = r.payload as? TMTarget, case .procs(let pids, let name, let path) = t, let pid = pids.first else { return }
        let cur = getpriority(PRIO_PROCESS, id_t(pid))
        let levels: [(String, Int32)] = [(L("实时(R)"), -20), (L("高(H)"), -10), (L("高于正常(A)"), -5), (L("正常(N)"), 0), (L("低于正常(B)"), 5), (L("低(L)"), 15)]
        let items: [MenuItem] = [
            MenuItem(L("结束任务(E)")) { [weak self] in self?.endTask(t, confirm: true) },
            MenuItem(L("结束进程树(T)")) { [weak self] in self?.endTree(pid, name: name) },
            .separator,
            MenuItem(L("设置优先级(P)"), submenu: {
                levels.map { title, v in
                    let nearest = levels.min { abs($0.1 - cur) < abs($1.1 - cur) }?.1
                    return MenuItem(title, checked: nearest == v, radio: true) { [weak self] in self?.setPriority(pid, v, name: name) }
                }
            }),
            .separator,
            MenuItem(L("打开文件所在的位置(O)"), enabled: !path.isEmpty) { [weak self] in self?.reveal(path) },
            MenuItem(L("在线搜索(N)")) { [weak self] in self?.searchOnline(name) },
            MenuItem(L("属性(R)"), enabled: !path.isEmpty) { [weak self] in self?.properties(path) },
        ]
        _ = MenuView.show(items, for: e)
    }

    private func showStartupMenu(_ r: TMRow, _ e: NSEvent) {
        guard case .startup(let it)? = r.payload as? TMTarget else { return }
        let items: [MenuItem] = [
            MenuItem(it.enabled ? L("禁用(A)") : L("启用(A)")) { [weak self] in self?.toggleStartup(it) },
            MenuItem(L("打开文件所在的位置(O)"), enabled: !it.program.isEmpty) { [weak self] in self?.reveal(it.program) },
            MenuItem(L("在线搜索(S)")) { [weak self] in self?.searchOnline(it.name) },
            MenuItem(L("属性(I)")) { [weak self] in self?.properties(it.plist.path) },
        ]
        _ = MenuView.show(items, for: e)
    }

    private func showServicesMenu(_ r: TMRow, _ e: NSEvent) {
        guard case .service(let s)? = r.payload as? TMTarget else { return }
        let target = "gui/\(SysInfo.me)/\(s.label)"
        let items: [MenuItem] = [
            MenuItem(L("开始(S)"), enabled: !s.running) { [weak self] in self?.serviceCommand(["kickstart", target], s.label) },
            MenuItem(L("停止(O)"), enabled: s.running) { [weak self] in self?.serviceCommand(["kill", "SIGTERM", target], s.label) },
            MenuItem(L("重新启动(R)"), enabled: s.running) { [weak self] in self?.serviceCommand(["kickstart", "-k", target], s.label) },
            .separator,
            MenuItem(L("在线搜索(O)")) { [weak self] in self?.searchOnline(s.label) },
            MenuItem(L("转到详细信息(D)"), enabled: s.running) { [weak self] in if let p = s.pid { self?.goToDetails(p) } },
        ]
        _ = MenuView.show(items, for: e)
    }

    private func showUsersMenu(_ r: TMRow, _ e: NSEvent) {
        var items: [MenuItem] = []
        if r.expandable { items.append(MenuItem(r.expanded ? L("折叠(P)") : L("展开(P)"), bold: true) { [weak self] in self?.toggle(r, in: self?.usersTable) }) }
        if case .procs = r.payload as? TMTarget, let t = r.payload as? TMTarget {
            items.append(MenuItem(L("结束任务(E)")) { [weak self] in self?.endTask(t, confirm: false) })
        } else {
            items.append(MenuItem(L("断开连接(I)"), enabled: false))
            items.append(MenuItem(L("管理用户帐户(M)")) {
                if let u = URL(string: "x-apple.systempreferences:com.apple.Users-Groups-Settings.extension") { NSWorkspace.shared.open(u) }
            })
        }
        _ = MenuView.show(items, for: e)
    }

    // MARK: Actions

    private func pidsOf(_ t: TMTarget) -> [Int32] {
        switch t {
        case .app(_, let p): return p
        case .procs(let p, _, _): return p
        default: return []
        }
    }

    private func pathOf(_ t: TMTarget) -> String {
        switch t {
        case .app(let a, _): return a.bundleURL?.path ?? a.executableURL?.path ?? ""
        case .procs(_, _, let p): return p
        default: return ""
        }
    }

    func switchTo(_ a: NSRunningApplication) {
        a.activate(options: [.activateAllWindows])
        if minimizeOnUse { window.miniaturize(nil) }
    }

    func endTask(_ t: TMTarget, confirm: Bool) {
        switch t {
        case .app(let a, _):
            if a.processIdentifier == getpid() { window.close(); return }
            if !a.terminate() { _ = a.forceTerminate() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { if !a.isTerminated { _ = a.forceTerminate() } }
        case .procs(let pids, let name, _):
            guard let pid = pids.first else { return }
            if confirm {
                let msg = L("如果某个打开的程序与此进程关联，则它会关闭并且将丢失所有未保存的数据。如果结束某个系统进程，则可能导致系统不稳定。确实要继续吗?")
                let r = MessageBox.run(L("任务管理器"), Lf("是否要结束“%@”?\n\n%@", "\(name)", "\(msg)"), icon: .warning, buttons: [L("结束进程"), L("取消")], defaultIndex: 1, parent: window)
                guard r == 0 else { return }
            }
            var failed = false
            for p in pids.reversed() where !Self.canSignal(p) || kill(p, SIGTERM) != 0 { failed = true }
            if failed { _ = MessageBox.run(L("任务管理器"), L("无法完成操作。\n\n拒绝访问。"), icon: .error, parent: window) }
        default: return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { TMSampler.shared.sample() }
    }

    private func endTree(_ pid: Int32, name: String) {
        let msg = L("如果某个打开的程序与此进程树关联，则它会关闭并且将丢失所有未保存的数据。如果结束某个系统进程，则可能导致系统不稳定。确实要继续吗?")
        let r = MessageBox.run(L("任务管理器"), Lf("是否要结束“%@”的进程树?\n\n%@", "\(name)", "\(msg)"), icon: .warning, buttons: [L("结束进程树"), L("取消")], defaultIndex: 1, parent: window)
        guard r == 0 else { return }
        // kernel_task (0) and launchd (1) are the ancestors of everything: their "tree" is every process
        // this user owns, which would amount to a forced logout.
        guard Self.canSignal(pid), pid != 1 else {
            _ = MessageBox.run(L("任务管理器"), L("无法完成操作。\n\n拒绝访问。"), icon: .error, parent: window)
            return
        }
        // Children by parent, built once; `seen` stops a process listed as its own parent from looping forever.
        let children = Dictionary(grouping: TMSampler.shared.procs.values, by: \.ppid)
        var tree: [Int32] = [pid]
        var seen: Set<Int32> = [pid]
        var i = 0
        while i < tree.count {
            for c in children[tree[i]] ?? [] where seen.insert(c.pid).inserted { tree.append(c.pid) }
            i += 1
        }
        var failed = false
        for p in tree.reversed() where !Self.canSignal(p) || kill(p, SIGTERM) != 0 { failed = true }
        if failed { _ = MessageBox.run(L("任务管理器"), L("无法完成操作。\n\n拒绝访问。"), icon: .error, parent: window) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { TMSampler.shared.sample() }
    }

    /// kill() treats 0 as "my process group" and -1 as "every process I may signal", so only real,
    /// ordinary pids may reach it. launchd (1) is never a sensible target either.
    static func canSignal(_ pid: Int32) -> Bool { pid > 1 }

    private func setPriority(_ pid: Int32, _ v: Int32, name: String) {
        if v < 0 {
            let r = MessageBox.run(L("任务管理器"), Lf("是否要更改“%@”的优先级?\n\n更改某些进程的优先级可能导致系统不稳定。", "\(name)"), icon: .warning, buttons: [L("更改优先级"), L("取消")], defaultIndex: 1, parent: window)
            guard r == 0 else { return }
        }
        if setpriority(PRIO_PROCESS, id_t(pid), v) != 0 {
            _ = MessageBox.run(L("任务管理器"), L("无法更改优先级。\n\n拒绝访问。"), icon: .error, parent: window)
        }
    }

    private func serviceCommand(_ args: [String], _ label: String) {
        let ok = Shell.run("/bin/launchctl", args, status: true) == "0"
        if !ok { _ = MessageBox.run(L("任务管理器"), Lf("无法对服务“%@”执行此操作。\n\n拒绝访问。", "\(label)"), icon: .error, parent: window) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.loadServices() }
    }

    func goToDetails(_ pid: Int32) {
        if compact { toggleCompact() }
        selectTab(5)
        detailsTable.select("d:\(pid)")
        detailsTable.focus()
    }

    func reveal(_ path: String) {
        let url = URL(fileURLWithPath: path)
        if AppDelegate.isTaskManager, let fmApp = AppLinks.fileManager {
            NSWorkspace.shared.open([url], withApplicationAt: fmApp, configuration: NSWorkspace.OpenConfiguration())
        } else if !AppDelegate.isTaskManager {
            AppDelegate.shared.openURLs([url])
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    func searchOnline(_ q: String) {
        let clean = q.replacingOccurrences(of: #" \(\d+\)$"#, with: "", options: .regularExpression)
        var c = URLComponents(string: "https://www.bing.com/search")!
        c.queryItems = [URLQueryItem(name: "q", value: clean)]
        if let u = c.url { NSWorkspace.shared.open(u) }
    }

    func properties(_ path: String) {
        let item = FileItem(url: URL(fileURLWithPath: path), showExt: true)
        PropertiesDialog(items: [item], parent: window, controller: nil).show()
    }

    func runNewTask() {
        TMRunDialog(parent: window).show()
    }

    // MARK: Keys

    func handleKey(_ e: NSEvent) -> Bool {
        let mods = e.modifierFlags.intersection([.command, .control, .option, .shift])
        if e.keyCode == 96 { refreshNow(); return true }   // F5
        if (mods == .control || mods == [.control, .shift]) && e.keyCode == 48 {   // Ctrl+Tab
            guard !compact else { return true }
            let n = TaskManagerController.tabTitles.count
            selectTab((tab + (mods.contains(.shift) ? n - 1 : 1)) % n)
            return true
        }
        if mods == .option, let ch = e.charactersIgnoringModifiers?.lowercased() {
            switch ch {
            case "f": if !compact { menuStrip.openMenu(0) }; return true
            case "o": if !compact { menuStrip.openMenu(1) }; return true
            case "v": if !compact { menuStrip.openMenu(2) }; return true
            case "d": toggleCompact(); return true
            case "e": if actionEnabled { primaryAction() }; return true
            default: break
            }
        }
        if mods == .command, e.charactersIgnoringModifiers == "w" { window.close(); return true }
        return false
    }
}

private extension MenuItem {
    func checkedIf(_ on: Bool) -> MenuItem { checked = on; return self }
}

// MARK: - Run new task

final class TMRunDialog: W10Dialog {
    private let box = TextBox()

    init(parent: NSWindow?) {
        super.init(title: L("新建任务"), size: NSSize(width: 400, height: 186), parent: parent, bodyColor: W10.bg)
        let icon = ImageBox(image: Icons.img("cmdOpen", 32))
        icon.frame = NSRect(x: 16, y: 18, width: 32, height: 32)
        body.addSubview(icon)
        let l = Label(L("将根据你所键入的名称，为你打开相应的程序、文件夹、文档或 Internet 资源。"), frame: NSRect(x: 62, y: 16, width: 320, height: 36))
        l.wraps = true
        body.addSubview(l)
        body.addSubview(Label(L("打开(O):"), frame: NSRect(x: 16, y: 72, width: 60, height: 22)))
        box.frame = NSRect(x: 76, y: 71, width: 308, height: 23)
        box.string = UserDefaults.standard.string(forKey: "tm.lastRun") ?? ""
        box.onCommit = { [weak self] _ in self?.defaultAction() }
        body.addSubview(box)
        let admin = CheckBox(L("以系统管理权限创建此任务。"), get: { false }, set: { _ in })
        admin.frame.origin = NSPoint(x: 76, y: 104)
        admin.isEnabledCheck = { false }
        body.addSubview(admin)
        addButtons([PushButton(L("确定"), isDefault: true) { [weak self] in self?.defaultAction() },
                    PushButton(L("取消")) { [weak self] in self?.finish(0) },
                    PushButton(L("浏览(B)...")) { [weak self] in self?.browse() }], strip: true)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.window.makeFirstResponder(self.box.field)
            self.box.field.currentEditor()?.selectAll(nil)
        }
    }

    private func browse() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.directoryURL = URL(fileURLWithPath: "/Applications")
        if p.runModal() == .OK, let u = p.url { box.string = u.path }
    }

    override func defaultAction() {
        let text = box.string.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        if TMRunDialog.open(text) {
            UserDefaults.standard.set(text, forKey: "tm.lastRun")
            finish(1)
        } else {
            _ = MessageBox.run(text, Lf("找不到“%@”。请确定文件名是否正确后，再试一次。", "\(text)"), icon: .error, parent: window)
        }
    }

    /// Opens a path, URL or application name. Common Windows names map to their Mac counterparts.
    static func open(_ text: String) -> Bool {
        if let u = URL(string: text), let s = u.scheme, ["http", "https", "ftp", "mailto"].contains(s.lowercased()) {
            return NSWorkspace.shared.open(u)
        }
        let path = (text as NSString).expandingTildeInPath
        if path.hasPrefix("/"), FileManager.default.fileExists(atPath: path) {
            let url = URL(fileURLWithPath: path)
            var isDir: ObjCBool = false
            FileManager.default.fileExists(atPath: path, isDirectory: &isDir)
            if isDir.boolValue && url.pathExtension != "app" {
                if let fm = AppLinks.fileManager {
                    NSWorkspace.shared.open([url], withApplicationAt: fm, configuration: NSWorkspace.OpenConfiguration())
                    return true
                }
            }
            return NSWorkspace.shared.open(url)
        }
        let aliases: [String: String] = [
            "notepad": "TextEdit", "cmd": "Terminal", "powershell": "Terminal", "calc": "Calculator", "mspaint": "Preview",
            "control": "System Settings", "msedge": "Safari",
            "iexplore": "Safari", "winword": "Microsoft Word", "excel": "Microsoft Excel", "write": "TextEdit", "snippingtool": "Screenshot",
        ]
        var name = text
        if name.lowercased().hasSuffix(".exe") { name = String(name.dropLast(4)) }
        let own: [String: URL?] = ["taskmgr": AppLinks.taskManager, "explorer": AppLinks.fileManager]
        if let hit = own[name.lowercased()] {
            guard let u = hit else { return false }
            NSWorkspace.shared.openApplication(at: u, configuration: NSWorkspace.OpenConfiguration())
            return true
        }
        if let a = aliases[name.lowercased()] { name = a }
        let dirs = ["/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities",
                    FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path,
                    Bundle.main.bundleURL.deletingLastPathComponent().path]
        for dir in dirs {
            let items = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
            if let hit = items.first(where: { $0.lowercased() == name.lowercased() + ".app" }) {
                NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: dir).appendingPathComponent(hit), configuration: NSWorkspace.OpenConfiguration())
                return true
            }
        }
        return false
    }
}
