import AppKit

final class TreeNode {
    let title: String
    let icon: String
    let location: Location
    var children: [TreeNode]?
    var expandable: Bool
    var expanded = false
    var level = 0
    var pinned = false
    var isRoot = false
    var parentKey: String = ""
    var loader: (() -> [TreeNode])?

    init(_ title: String, icon: String, location: Location, expandable: Bool = true, loader: (() -> [TreeNode])? = nil) {
        self.title = title
        self.icon = icon
        self.location = location
        self.expandable = expandable
        self.loader = loader
    }

    var id: String { parentKey + "/" + location.key }

    func loadChildren() {
        guard children == nil else { return }
        children = loader?() ?? []
        for c in children! {
            c.level = level + 1
            c.parentKey = id
        }
        if children!.isEmpty { expandable = false }
    }

    static func folder(_ url: URL, title: String? = nil) -> TreeNode {
        TreeNode(title ?? Places.displayName(url), icon: Places.folderIcon(url), location: .folder(url)) {
            DirLoader.subfolders(url, showHidden: Settings.shared.showHidden).map { TreeNode.folder($0) }
        }
    }
}

final class NavTreeView: FlippedView {
    weak var ctrl: ExplorerWindowController?
    private(set) var roots: [TreeNode] = []
    private var rows: [TreeNode] = []
    private var rowY: [CGFloat] = []
    private var hover = -1 { didSet { if oldValue != hover { needsDisplay = true } } }
    private var paneHover = false { didSet { if oldValue != paneHover { needsDisplay = true } } }
    var selectedID: String?
    private var dropRow = -1 { didSet { if oldValue != dropRow { needsDisplay = true } } }
    private var area: NSTrackingArea?
    private var expandedIDs: Set<String> = ["/::quick", "/::pc"]
    let rowH: CGFloat = 22

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
    }
    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func rebuild() {
        // remember expansion
        func collect(_ n: TreeNode) {
            if n.expanded { expandedIDs.insert(n.id) } else { expandedIDs.remove(n.id) }
            n.children?.forEach(collect)
        }
        roots.forEach(collect)

        let qa = TreeNode(L("快速访问"), icon: "quickAccess", location: .quickAccess) {
            let s = Settings.shared
            var out: [TreeNode] = s.pins.filter { FileManager.default.fileExists(atPath: $0.path) }.map { u in
                let n = TreeNode.folder(u)
                n.pinned = true
                return n
            }
            out += s.frequentFolders(limit: 6).map { TreeNode.folder($0) }
            return out
        }
        var rs: [TreeNode] = [qa]
        if let ic = Places.iCloud { rs.append(TreeNode.folder(ic, title: L("iCloud 云盘"))) }
        let pc = TreeNode(L("此电脑"), icon: "thisPC", location: .thisPC) {
            var out = Places.specials.filter { FileManager.default.fileExists(atPath: $0.url.path) }.map { s -> TreeNode in
                TreeNode.folder(s.url, title: s.name)
            }
            out += Places.volumes().filter { $0.isLocal }.map { v in
                TreeNode(v.name, icon: v.iconName, location: .folder(v.url)) {
                    DirLoader.subfolders(v.url, showHidden: Settings.shared.showHidden).map { TreeNode.folder($0) }
                }
            }
            return out
        }
        rs.append(pc)
        let net = TreeNode(L("网络"), icon: "network", location: .network) {
            Places.volumes().filter { !$0.isLocal }.map { v in
                TreeNode(v.name, icon: v.iconName, location: .folder(v.url)) {
                    DirLoader.subfolders(v.url, showHidden: false).map { TreeNode.folder($0) }
                }
            }
        }
        rs.append(net)
        rs.append(TreeNode(L("回收站"), icon: "trash", location: .folder(Places.trash), expandable: false))
        for r in rs { r.isRoot = true }
        roots = rs
        func restore(_ n: TreeNode) {
            if expandedIDs.contains(n.id) && n.expandable {
                n.loadChildren()
                n.expanded = n.expandable
                n.children?.forEach(restore)
            }
        }
        roots.forEach(restore)
        flatten()
    }

    func flatten() {
        rows = []
        rowY = []
        var y: CGFloat = 4
        func add(_ n: TreeNode) {
            if n.isRoot && !rows.isEmpty { y += 8 }
            rows.append(n)
            rowY.append(y)
            y += rowH
            if n.expanded { n.children?.forEach(add) }
        }
        roots.forEach(add)
        let vis = enclosingScrollView?.contentView.bounds.size ?? bounds.size
        setFrameSize(NSSize(width: vis.width, height: max(vis.height, y + 8)))
        needsDisplay = true
    }

    func rowRect(_ i: Int) -> NSRect { NSRect(x: 0, y: rowY[i], width: bounds.width, height: rowH) }

    func row(at p: NSPoint) -> Int {
        for i in rows.indices where rowRect(i).contains(p) { return i }
        return -1
    }

    /// Select the node matching a location, optionally expanding the tree to it.
    func reveal(_ loc: Location, expand: Bool) {
        if let sid = selectedID, let n = rows.first(where: { $0.id == sid }), n.location == loc {
            needsDisplay = true
            return
        }
        if expand, case .folder(let u) = loc {
            expandPath(to: u)
        }
        // prefer nodes outside quick access, else any
        let matches = rows.enumerated().filter { $0.element.location == loc }
        let pick = matches.first { !$0.element.id.hasPrefix("/::quick/") } ?? matches.first
        selectedID = pick?.element.id
        if let i = pick?.offset { scrollToVisible(rowRect(i)) }
        needsDisplay = true
    }

    private func expandPath(to url: URL) {
        guard let pc = roots.first(where: { $0.location == .thisPC }) else { return }
        let target = url.standardizedFileURL.path
        var node: TreeNode? = pc
        var guardCount = 0
        while let n = node, guardCount < 64 {
            guardCount += 1
            if n.location == .folder(url) { break }
            n.loadChildren()
            n.expanded = true
            let next = n.children?.filter { c in
                guard let p = c.location.url?.standardizedFileURL.path else { return false }
                return target == p || target.hasPrefix(p == "/" ? "/" : p + "/")
            }.max { ($0.location.url?.path.count ?? 0) < ($1.location.url?.path.count ?? 0) }
            node = next
        }
        flatten()
    }

    override func draw(_ dirtyRect: NSRect) {
        fillRect(dirtyRect, W10.bg)
        let focused = window?.firstResponder === self && (window?.isKeyWindow ?? false)
        for (i, n) in rows.enumerated() {
            let r = rowRect(i)
            guard r.intersects(dirtyRect) else { continue }
            let sel = n.id == selectedID
            if i == dropRow { drawHighlight(r, fill: W10.selFill, border: W10.selBorder) }
            else if sel { drawHighlight(r, fill: focused ? W10.selFill : W10.selInactive, border: nil) }
            else if i == hover { drawHighlight(r, fill: W10.hoverFill, border: nil) }
            let x = 6 + CGFloat(n.level) * 16
            if n.expandable && (paneHover || focused) {
                let cr = NSRect(x: x, y: r.minY, width: 14, height: rowH)
                let chevColor = i == hover ? W10.glyphHover : W10.boxBorder
                if n.expanded { Glyph.chevron(cr, dir: "d", color: n.expanded && i != hover ? W10.textGray : chevColor, size: 3.5, width: 1) }
                else { Glyph.chevron(cr, dir: "r", color: chevColor, size: 3.5, width: 1) }
            }
            Icons.img(n.icon, 16).drawW10(in: NSRect(x: x + 18, y: r.minY + 3, width: 16, height: 16))
            let tw = r.width - x - 40 - (n.pinned ? 22 : 0)
            n.title.draw(in: NSRect(x: x + 40, y: r.minY, width: tw, height: rowH))
            if n.pinned {
                Icons.img("cmdPin", 16).drawW10(in: NSRect(x: r.maxX - 22, y: r.minY + 3, width: 16, height: 16), alpha: 0.8)
            }
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let a = area { removeTrackingArea(a) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(a)
        area = a
    }

    override func mouseEntered(with event: NSEvent) { paneHover = true }
    override func mouseMoved(with event: NSEvent) {
        paneHover = true
        hover = row(at: convert(event.locationInWindow, from: nil))
    }
    override func mouseExited(with event: NSEvent) { hover = -1; paneHover = false }

    func toggle(_ n: TreeNode) {
        if n.expanded { n.expanded = false } else {
            n.loadChildren()
            n.expanded = n.expandable
        }
        flatten()
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { rightMouseDown(with: event); return }
        window?.makeFirstResponder(self)
        let p = convert(event.locationInWindow, from: nil)
        let i = row(at: p)
        guard i >= 0 else { return }
        let n = rows[i]
        let x = 6 + CGFloat(n.level) * 16
        if n.expandable && p.x >= x - 2 && p.x <= x + 16 {
            toggle(n)
            return
        }
        if event.clickCount == 2 && n.expandable {
            toggle(n)
            return
        }
        selectedID = n.id
        needsDisplay = true
        ctrl?.navigate(to: n.location)
    }

    override func rightMouseDown(with event: NSEvent) {
        let i = row(at: convert(event.locationInWindow, from: nil))
        guard i >= 0 else { return }
        ctrl?.showNavMenu(rows[i], event: event, tree: self)
    }

    override func keyDown(with event: NSEvent) {
        guard let cur = rows.firstIndex(where: { $0.id == selectedID }) ?? (rows.isEmpty ? nil : 0) else { return }
        var next = cur
        switch event.keyCode {
        case 125: next = min(rows.count - 1, cur + 1)
        case 126: next = max(0, cur - 1)
        case 124:
            let n = rows[cur]
            if n.expandable && !n.expanded { toggle(n); return }
            next = min(rows.count - 1, cur + 1)
        case 123:
            let n = rows[cur]
            if n.expanded { toggle(n); return }
            if let pi = rows[..<cur].lastIndex(where: { $0.level < n.level }) { next = pi }
        default:
            if ctrl?.handleKey(event) == true { return }
            super.keyDown(with: event)
            return
        }
        selectedID = rows[next].id
        scrollToVisible(rowRect(next))
        needsDisplay = true
        ctrl?.navigate(to: rows[next].location)
    }

    // MARK: drop

    private func dropOp(_ sender: NSDraggingInfo) -> (Int, NSDragOperation) {
        let i = row(at: convert(sender.draggingLocation, from: nil))
        guard i >= 0 else { return (-1, []) }
        let n = rows[i]
        let urls = (sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        if n.location == .quickAccess {
            return urls.allSatisfy({ (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }) ? (i, .link) : (-1, [])
        }
        guard let t = n.location.url, !urls.contains(where: { Places.same($0, t) }) else { return (-1, []) }
        let flags = NSEvent.modifierFlags
        if flags.contains(.option) { return (i, .copy) }
        if flags.contains(.command) { return (i, .move) }
        return (i, FileOps.shared.defaultKind(for: urls, to: t) == .move ? .move : .copy)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        let (i, op) = dropOp(sender)
        dropRow = i
        return op
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { dropRow = -1 }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let (i, op) = dropOp(sender)
        dropRow = -1
        guard i >= 0 else { return false }
        let urls = (sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        let n = rows[i]
        if n.location == .quickAccess {
            urls.forEach { Settings.shared.pin($0) }
            return true
        }
        guard let t = n.location.url else { return false }
        ctrl?.transfer(urls, to: t, kind: op == .move ? .move : .copy)
        return true
    }
}
