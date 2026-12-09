import AppKit

final class MenuItem {
    var title: String
    var icon: NSImage?
    var enabled: Bool
    var checked: Bool
    var radio: Bool
    var bold: Bool
    var shortcut: String?
    var submenu: (() -> [MenuItem])?
    var action: (() -> Void)?
    let isSeparator: Bool

    init(_ title: String, icon: String? = nil, enabled: Bool = true, checked: Bool = false, radio: Bool = false, bold: Bool = false, shortcut: String? = nil, submenu: (() -> [MenuItem])? = nil, action: (() -> Void)? = nil) {
        self.title = title
        self.icon = icon.map { Icons.img($0, 16) }
        self.enabled = enabled
        self.checked = checked
        self.radio = radio
        self.bold = bold
        self.shortcut = shortcut
        self.submenu = submenu
        self.action = action
        self.isSeparator = false
    }

    init(image: NSImage?, title: String, bold: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.icon = image
        self.enabled = true
        self.checked = false
        self.radio = false
        self.bold = bold
        self.isSeparator = false
        self.action = action
    }

    private init(separator: Bool) {
        title = ""
        enabled = false
        checked = false
        radio = false
        bold = false
        isSeparator = true
    }

    static var separator: MenuItem { MenuItem(separator: true) }
}

final class PopupPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Manages a stack of popups: dismisses on outside click / Esc / deactivation.
final class PopupManager {
    static let shared = PopupManager()
    private(set) var panels: [PopupPanel] = []
    private var monitors: [Any] = []
    var keyHandler: ((NSEvent) -> Bool)?
    var onDismissAll: [() -> Void] = []

    var isActive: Bool { !panels.isEmpty }

    func push(_ view: NSView, at origin: NSPoint, parent: NSWindow?, onDismiss: (() -> Void)? = nil) -> PopupPanel {
        let panel = PopupPanel(contentRect: NSRect(origin: origin, size: view.frame.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .popUpMenu
        panel.hasShadow = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.contentView = view
        panel.isReleasedWhenClosed = false
        if let screen = (parent?.screen ?? NSScreen.main) {
            var f = panel.frame
            let vf = screen.visibleFrame
            if f.maxX > vf.maxX { f.origin.x = vf.maxX - f.width }
            if f.minX < vf.minX { f.origin.x = vf.minX }
            if f.minY < vf.minY { f.origin.y = min(vf.maxY - f.height, f.origin.y + f.height + 24) }
            if f.minY < vf.minY { f.origin.y = vf.minY }
            panel.setFrame(f, display: false)
        }
        panel.orderFront(nil)
        if panels.isEmpty { installMonitors() }
        panels.append(panel)
        if let onDismiss { onDismissAll.append(onDismiss) }
        return panel
    }

    func pop(to panel: PopupPanel) {
        while let last = panels.last, last !== panel {
            last.orderOut(nil)
            panels.removeLast()
        }
    }

    func dismissAll() {
        for p in panels { p.orderOut(nil) }
        panels.removeAll()
        for m in monitors { NSEvent.removeMonitor(m) }
        monitors.removeAll()
        keyHandler = nil
        let cbs = onDismissAll
        onDismissAll.removeAll()
        cbs.forEach { $0() }
    }

    private func installMonitors() {
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown], handler: { [weak self] e in
            guard let self else { return e }
            if let w = e.window, self.panels.contains(where: { $0 === w }) { return e }
            self.dismissAll()
            return nil
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            self?.dismissAll()
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.keyDown], handler: { [weak self] e in
            guard let self else { return e }
            if e.keyCode == 53 { self.dismissAll(); return nil }
            if let h = self.keyHandler, h(e) { return nil }
            return nil
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel], handler: { [weak self] e in
            guard let self else { return e }
            if let w = e.window, self.panels.contains(where: { $0 === w }) { return e }
            self.dismissAll()
            return e
        }) { monitors.append(m) }
    }

    init() {
        NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            if self?.isActive == true { self?.dismissAll() }
        }
    }
}

/// Win10-style context / dropdown menu.
final class MenuView: FlippedView {
    let items: [MenuItem]
    var hover: Int = -1 { didSet { if oldValue != hover { needsDisplay = true } } }
    weak var panel: PopupPanel?
    private var subTimer: Timer?
    private var openSub: Int = -1
    private var area: NSTrackingArea?
    let itemH: CGFloat = 24
    let sepH: CGFloat = 9
    let iconCol: CGFloat = 30
    var scrollOffset: CGFloat = 0
    var maxHeight: CGFloat = 600
    var contentHeight: CGFloat = 0

    init(items: [MenuItem], minWidth: CGFloat = 0) {
        self.items = items
        var w: CGFloat = 0
        var h: CGFloat = 4
        for it in items {
            if it.isSeparator { h += 9; continue }
            let tw = it.title.width(it.bold ? W10.uiBold : W10.ui)
            let sw = it.shortcut.map { $0.width() + 30 } ?? 0
            w = max(w, 30 + 6 + tw + sw + 40)
            h += 24
        }
        h += 4
        contentHeight = h
        let screenH = (NSScreen.main?.visibleFrame.height ?? 800) - 20
        maxHeight = min(screenH, 640)
        super.init(frame: NSRect(x: 0, y: 0, width: max(w, minWidth, 140), height: min(h, maxHeight)))
    }
    required init?(coder: NSCoder) { fatalError() }

    func rowRect(_ i: Int) -> NSRect {
        var y: CGFloat = 4 - scrollOffset
        for j in 0..<i { y += items[j].isSeparator ? sepH : itemH }
        return NSRect(x: 2, y: y, width: bounds.width - 4, height: items[i].isSeparator ? sepH : itemH)
    }

    func index(at p: NSPoint) -> Int {
        for i in items.indices where rowRect(i).contains(p) { return items[i].isSeparator ? -1 : i }
        return -1
    }

    override func draw(_ dirtyRect: NSRect) {
        fillRect(bounds, W10.menuBG)
        for i in items.indices {
            let r = rowRect(i)
            guard r.maxY >= 0, r.minY <= bounds.height else { continue }
            let it = items[i]
            if it.isSeparator {
                hline(r.minX + iconCol + 1, r.maxX - 1, floor(r.midY), W10.menuBorder)
                continue
            }
            if i == hover || i == openSub {
                fillRect(r, it.enabled ? W10.menuHover : W10.menuDisabledHover)
            }
            let color = it.enabled ? W10.text : W10.textGray
            if it.checked {
                let cr = NSRect(x: r.minX + 4, y: r.minY + 2, width: 22, height: 20)
                if it.radio {
                    let d = NSBezierPath(ovalIn: cr.centered(size: NSSize(width: 6, height: 6)))
                    color.setFill(); d.fill()
                } else {
                    Glyph.check(cr.centered(size: NSSize(width: 11, height: 11)), color: color, width: 1.3)
                }
            } else if let ic = it.icon {
                ic.drawW10(in: NSRect(x: r.minX + 6, y: r.minY + 4, width: 16, height: 16), alpha: it.enabled ? 1 : 0.4)
            }
            let tr = NSRect(x: r.minX + iconCol + 6, y: r.minY, width: r.width - iconCol - 30, height: r.height)
            it.title.draw(in: tr, font: it.bold ? W10.uiBold : W10.ui, color: color)
            if let s = it.shortcut {
                s.draw(in: NSRect(x: r.maxX - 24 - s.width(), y: r.minY, width: s.width() + 2, height: r.height), color: color)
            }
            if it.submenu != nil {
                Glyph.chevron(NSRect(x: r.maxX - 18, y: r.minY, width: 12, height: r.height), dir: "r", color: color, size: 3.5, width: 1.1)
            }
        }
        strokeRect(bounds, W10.menuBorder)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let a = area { removeTrackingArea(a) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(a)
        area = a
    }

    override func mouseMoved(with event: NSEvent) {
        let i = index(at: convert(event.locationInWindow, from: nil))
        guard i != hover else { return }
        hover = i
        subTimer?.invalidate()
        if i >= 0, items[i].submenu != nil, items[i].enabled {
            subTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { [weak self] _ in self?.openSubmenu(i) }
        } else if openSub >= 0 {
            subTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in self?.closeSubmenu() }
        }
    }

    override func mouseExited(with event: NSEvent) {
        if openSub < 0 { hover = -1 }
    }

    override func scrollWheel(with event: NSEvent) {
        guard contentHeight > bounds.height else { return }
        scrollOffset = max(0, min(contentHeight - bounds.height, scrollOffset - scrollingDeltaYValue(event)))
        needsDisplay = true
    }

    private func scrollingDeltaYValue(_ e: NSEvent) -> CGFloat { e.hasPreciseScrollingDeltas ? e.scrollingDeltaY : e.scrollingDeltaY * 10 }

    override func mouseUp(with event: NSEvent) {
        let i = index(at: convert(event.locationInWindow, from: nil))
        activate(i)
    }
    override func mouseDown(with event: NSEvent) {}
    override func rightMouseUp(with event: NSEvent) { mouseUp(with: event) }

    func activate(_ i: Int) {
        guard i >= 0, i < items.count, items[i].enabled, !items[i].isSeparator else { return }
        if items[i].submenu != nil { openSubmenu(i); return }
        let a = items[i].action
        PopupManager.shared.dismissAll()
        a?()
    }

    func openSubmenu(_ i: Int) {
        guard let panel, let make = items[i].submenu else { return }
        PopupManager.shared.pop(to: panel)
        openSub = i
        needsDisplay = true
        let r = rowRect(i)
        let sub = MenuView(items: make())
        let topLeft = panel.convertPoint(toScreen: convert(NSPoint(x: bounds.width - 3, y: r.minY - 4), to: nil))
        var origin = NSPoint(x: topLeft.x, y: topLeft.y - sub.frame.height)
        if let vf = panel.screen?.visibleFrame, origin.x + sub.frame.width > vf.maxX {
            origin.x = panel.frame.minX - sub.frame.width + 3
        }
        let sp = PopupManager.shared.push(sub, at: origin, parent: panel)
        sub.panel = sp
        sub.parentMenu = self
        installKeys(for: sub)
    }

    weak var parentMenu: MenuView?

    func closeSubmenu() {
        guard let panel else { return }
        PopupManager.shared.pop(to: panel)
        openSub = -1
        needsDisplay = true
        installKeys(for: self)
    }

    func installKeys(for menu: MenuView) {
        PopupManager.shared.keyHandler = { [weak menu] e in
            guard let menu else { return false }
            return menu.handleKey(e)
        }
    }

    func handleKey(_ e: NSEvent) -> Bool {
        let selectable = items.indices.filter { !items[$0].isSeparator }
        guard !selectable.isEmpty else { return false }
        switch e.keyCode {
        case 125: // down
            let next = selectable.first(where: { $0 > hover }) ?? selectable[0]
            hover = next
        case 126: // up
            let prev = selectable.last(where: { $0 < hover }) ?? selectable.last!
            hover = prev
        case 124: // right
            if hover >= 0, items[hover].submenu != nil { openSubmenu(hover); (PopupManager.shared.panels.last?.contentView as? MenuView)?.hover = 0 }
        case 123: // left
            if let p = parentMenu { p.closeSubmenu() }
        case 36, 76: // return
            activate(hover)
        default:
            return false
        }
        return true
    }

    // MARK: presenting

    /// Shows a menu with its top-left corner at `screenPoint`.
    @discardableResult
    static func show(_ items: [MenuItem], at screenPoint: NSPoint, in window: NSWindow?, minWidth: CGFloat = 0, onDismiss: (() -> Void)? = nil) -> MenuView {
        PopupManager.shared.dismissAll()
        let v = MenuView(items: items, minWidth: minWidth)
        let origin = NSPoint(x: screenPoint.x, y: screenPoint.y - v.frame.height)
        let panel = PopupManager.shared.push(v, at: origin, parent: window, onDismiss: onDismiss)
        v.panel = panel
        v.installKeys(for: v)
        return v
    }

    /// Shows a menu below a view (dropdown).
    @discardableResult
    static func show(_ items: [MenuItem], below view: NSView, xOffset: CGFloat = 0, minWidth: CGFloat = 0, onDismiss: (() -> Void)? = nil) -> MenuView? {
        guard let w = view.window else { return nil }
        let bl = view.convert(NSPoint(x: xOffset, y: view.isFlipped ? view.bounds.maxY : 0), to: nil)
        let p = w.convertPoint(toScreen: bl)
        return show(items, at: p, in: w, minWidth: minWidth, onDismiss: onDismiss)
    }

    /// Context menu at mouse location.
    @discardableResult
    static func show(_ items: [MenuItem], for event: NSEvent) -> MenuView? {
        guard let w = event.window else { return nil }
        let p = w.convertPoint(toScreen: event.locationInWindow)
        return show(items, at: NSPoint(x: p.x + 1, y: p.y - 1), in: w)
    }
}
