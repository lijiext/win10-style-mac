import AppKit
import Quartz

final class ExplorerWindowController: NSObject, NSWindowDelegate {
    let window: ExplorerWindow
    let root = ExplorerRootView()
    let titleBar = TitleBarView()
    let ribbon = RibbonView()
    let addressBar = AddressBarView()
    let nav = NavTreeView(frame: .zero)
    let navScroll: NSScrollView
    let listC = FileListContainer()
    let status = StatusBarView()
    let side = SidePane()
    let navSplitter = Splitter()
    let sideSplitter = Splitter()
    var list: FileListView { listC.list }

    private(set) var location: Location = .quickAccess
    private var backStack: [Location] = []
    private var fwdStack: [Location] = []
    /// Scroll position and selection of each place this window left, to come back to it the same way.
    private var viewMemory: [String: FileListView.Memory] = [:]
    var viewState = ViewState()
    private var allItems: [FileItem] = []
    private var collapsedGroups = Set<String>()
    private var watcher: DirWatcher?
    private var searchTask: SearchTask?
    private var recentQuery: RecentFilesQuery?
    private var spotlightRecent: [URL] = []
    private(set) var isMaximized = false
    private var savedFrame: NSRect?
    private var observers: [Any] = []
    private var refreshPending: DispatchWorkItem?
    var onClose: ((ExplorerWindowController) -> Void)?

    var canGoBack: Bool { !backStack.isEmpty }
    var canGoForward: Bool { !fwdStack.isEmpty }
    var s: Settings { .shared }

    init(location start: Location?, frame: NSRect? = nil) {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = NSSize(width: min(1180, screen.width - 80), height: min(760, screen.height - 60))
        let f = frame ?? NSRect(x: screen.midX - size.width / 2 + CGFloat.random(in: -30...30), y: screen.midY - size.height / 2 + CGFloat.random(in: -20...20), width: size.width, height: size.height)
        window = ExplorerWindow(contentRect: f, styleMask: [.borderless, .resizable, .miniaturizable], backing: .buffered, defer: false)
        navScroll = NSScrollView.w10(document: nav)
        super.init()
        window.ctrl = self
        window.hasShadow = true
        window.backgroundColor = W10.bg
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.minSize = NSSize(width: 560, height: 360)
        window.collectionBehavior = [.managed, .participatesInCycle, .fullScreenNone]
        root.ctrl = self
        window.contentView = root
        titleBar.ctrl = self
        ribbon.ctrl = self
        addressBar.ctrl = self
        nav.ctrl = self
        listC.list.ctrl = self
        listC.header.ctrl = self
        status.ctrl = self
        navScroll.hasHorizontalScroller = false
        sideSplitter.line = W10.paneLine
        navSplitter.onDrag = { [weak self] dx in
            guard let self else { return }
            self.s.navWidth = max(120, min(500, self.s.navWidth + dx))
            self.layoutChrome()
        }
        sideSplitter.onDrag = { [weak self] dx in
            guard let self else { return }
            self.s.previewWidth = max(160, min(700, self.s.previewWidth - dx))
            self.layoutChrome()
        }
        for v in [titleBar, ribbon, addressBar, navScroll, navSplitter, listC, sideSplitter, side, status] as [NSView] { root.addSubview(v) }
        ribbon.minimized = s.ribbonMinimized

        observers.append(NotificationCenter.default.addObserver(forName: Settings.changed, object: nil, queue: .main) { [weak self] n in
            self?.settingsChanged(n.object as? String)
        })
        observers.append(NotificationCenter.default.addObserver(forName: FileClipboard.changed, object: nil, queue: .main) { [weak self] _ in
            self?.ribbon.refresh()
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { [weak self] _ in self?.volumesChanged() })
        observers.append(NotificationCenter.default.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { [weak self] _ in self?.volumesChanged() })

        nav.rebuild()
        let loc = start ?? (s.startAtThisPC ? .thisPC : .quickAccess)
        navigate(to: loc, addHistory: false)
    }

    deinit { observers.forEach { NotificationCenter.default.removeObserver($0) } }

    func show() {
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(list)
    }

    // MARK: layout

    func layoutChrome() {
        let W = root.bounds.width, H = root.bounds.height
        guard W > 0 else { return }
        var y: CGFloat = 0
        titleBar.frame = NSRect(x: 0, y: 0, width: W, height: 31)
        y = 31
        ribbon.frame = NSRect(x: 0, y: y, width: W, height: ribbon.preferredHeight)
        ribbon.needsLayout = true
        y += ribbon.preferredHeight
        addressBar.frame = NSRect(x: 0, y: y, width: W, height: 34)
        y += 34
        let statusH: CGFloat = 22
        let ch = max(0, H - y - statusH)
        let navW = s.navPane ? min(s.navWidth, W * 0.5) : 0
        navScroll.isHidden = !s.navPane
        navSplitter.isHidden = !s.navPane
        navScroll.frame = NSRect(x: 0, y: y, width: navW, height: ch)
        navSplitter.frame = NSRect(x: navW, y: y, width: 5, height: ch)
        let sideOn = s.previewPane || s.detailsPane
        let sideW = sideOn ? min(s.previewWidth, W * 0.5) : 0
        side.isHidden = !sideOn
        sideSplitter.isHidden = !sideOn
        side.frame = NSRect(x: W - sideW, y: y, width: sideW, height: ch)
        sideSplitter.frame = NSRect(x: W - sideW - 5, y: y, width: 5, height: ch)
        let lx = navW + (s.navPane ? 5 : 0)
        listC.frame = NSRect(x: lx, y: y, width: max(50, W - lx - sideW - (sideOn ? 5 : 0)), height: ch)
        status.frame = NSRect(x: 0, y: H - statusH, width: W, height: statusH)
        nav.flatten()
        root.window?.invalidateCursorRects(for: root)
    }

    // MARK: navigation

    func navigate(to loc: Location, addHistory: Bool = true) {
        if loc == location && addHistory && !loc.isSearch {
            refresh()
            return
        }
        if !loc.isSearch {
            searchTask?.cancel()
            searchTask = nil
            addressBar.addr.searching = false
            if !location.isSearch || addHistory { addressBar.search.field.stringValue = "" }
        }
        if addHistory {
            backStack.append(location)
            if backStack.count > 50 { backStack.removeFirst() }
            fwdStack.removeAll()
        }
        let from = location
        rememberView()
        location = loc
        if case .folder(let u) = loc { s.recordVisit(u) }
        viewState = s.viewState(for: loc)
        collapsedGroups = []
        load()
        restoreView(arrivingFrom: from)
        updateChrome()
        afterCommand()
    }

    private func rememberView() {
        guard !location.isSearch, !list.items.isEmpty else { return }
        if viewMemory.count > 300, let k = viewMemory.keys.first { viewMemory[k] = nil }
        viewMemory[location.key] = list.captureMemory()
    }

    /// Back, Forward, Up, a breadcrumb or the navigation pane: a place this window already showed comes
    /// back scrolled and selected as it was left. Reaching a parent for the first time (Up from a folder
    /// opened by path) selects and centers the folder you came out of.
    private func restoreView(arrivingFrom from: Location) {
        guard !location.isSearch else { return }
        listC.layoutSubtreeIfNeeded()   // the list's size depends on the view mode just applied
        if let m = viewMemory[location.key] {
            list.restore(m)
            return
        }
        guard let here = location.url?.standardizedFileURL.path, let came = from.url?.standardizedFileURL.path else { return }
        let prefix = here == "/" ? "/" : here + "/"
        guard came.hasPrefix(prefix), let child = came.dropFirst(prefix.count).split(separator: "/").first else { return }
        list.reveal(URL(fileURLWithPath: prefix + child))
    }

    func goBack() {
        guard let prev = backStack.popLast() else { return }
        fwdStack.append(location)
        navigate(to: prev, addHistory: false)
    }

    func goForward() {
        guard let next = fwdStack.popLast() else { return }
        backStack.append(location)
        navigate(to: next, addHistory: false)
    }

    func goUp() {
        guard let p = location.parent else { return }
        navigate(to: p)   // restoreView selects the folder we came out of
    }

    func navigate(text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { focusList(); return }
        var typed = s.typedPaths.filter { $0 != t }
        typed.insert(t, at: 0)
        s.typedPaths = typed
        switch t.lowercased() {
        case "此电脑", "计算机", "this pc", "computer": navigate(to: .thisPC); return
        case "快速访问", "quick access": navigate(to: .quickAccess); return
        case "网络", "network": navigate(to: .network); return
        case "回收站", "recycle bin", "trash": navigate(to: .folder(Places.trash)); return
        default: break
        }
        if t.hasPrefix("http://") || t.hasPrefix("https://"), let u = URL(string: t) {
            NSWorkspace.shared.open(u)
            return
        }
        let expanded = (t as NSString).expandingTildeInPath
        let path = expanded.hasPrefix("/") ? expanded : (location.url?.appendingPathComponent(expanded).path ?? expanded)
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: path, isDirectory: &isDir) {
            let u = URL(fileURLWithPath: path).standardizedFileURL
            if isDir.boolValue && (try? u.resourceValues(forKeys: [.isPackageKey]).isPackage) != true {
                navigate(to: .folder(u))
            } else {
                navigate(to: .folder(u.deletingLastPathComponent()))
                list.select(urls: [u])
            }
            focusList()
        } else {
            _ = MessageBox.run(L("文件资源管理器"), Lf("找不到“%@”。请检查拼写并重试。", "\(t)"), icon: .error, parent: window)
            addressBar.addr.beginEditing()
        }
    }

    var addressText: String {
        switch location {
        case .folder(let u): return u.path
        case .search(let sc, _): return sc.url?.path ?? sc.title
        default: return location.title
        }
    }

    func crumbs(for loc: Location) -> [Crumb] {
        switch loc {
        case .quickAccess, .thisPC, .network: return [Crumb(title: loc.title, location: loc)]
        case .search(let sc, let q): return crumbs(for: sc) + [Crumb(title: Lf("“%@”的搜索结果", "\(q)"), location: loc)]
        case .folder(let u):
            let p = u.standardizedFileURL.path
            func chain(from base: URL, baseCrumbs: [Crumb]) -> [Crumb] {
                var out = baseCrumbs
                let rest = String(p.dropFirst(base.path.count)).split(separator: "/").map(String.init)
                var cur = base
                for c in rest {
                    cur = cur.appendingPathComponent(c)
                    out.append(Crumb(title: Places.displayName(cur), location: .folder(cur)))
                }
                return out
            }
            if let ic = Places.iCloud, p == ic.path || p.hasPrefix(ic.path + "/") {
                return chain(from: ic, baseCrumbs: [Crumb(title: L("iCloud 云盘"), location: .folder(ic))])
            }
            if p == Places.trash.path { return [Crumb(title: L("回收站"), location: loc)] }
            for sp in Places.specials where p == sp.url.path || p.hasPrefix(sp.url.path + "/") {
                return chain(from: sp.url, baseCrumbs: [Crumb(title: L("此电脑"), location: .thisPC), Crumb(title: sp.name, location: .folder(sp.url))])
            }
            let v = Places.volumeRoot(containing: u)
            let base = [Crumb(title: L("此电脑"), location: .thisPC), Crumb(title: v.name, location: .folder(v.url))]
            if p == v.url.path { return base }
            return chain(from: v.url, baseCrumbs: base)
        }
    }

    // MARK: loading

    private func load() {
        watcher = nil
        list.emptyText = L("此文件夹为空。")
        switch location {
        case .quickAccess:
            var folders: [FileItem] = []
            for u in s.pins where FileManager.default.fileExists(atPath: u.path) {
                folders.append(FileItem(folder: u, name: Places.displayName(u), icon: Places.folderIcon(u), type: parentTitle(u)))
            }
            for u in s.frequentFolders(limit: 10) {
                folders.append(FileItem(folder: u, name: Places.displayName(u), icon: Places.folderIcon(u), type: parentTitle(u)))
            }
            allItems = folders
            list.emptyText = L("固定一些常用文件夹后，它们将显示在此处。")
            if s.showRecentFiles {
                let rq = RecentFilesQuery()
                recentQuery = rq
                rq.run { [weak self] urls in
                    guard let self, self.location == .quickAccess else { return }
                    self.spotlightRecent = urls
                    self.applyItems()
                }
            }
        case .thisPC:
            allItems = Places.specials.filter { FileManager.default.fileExists(atPath: $0.url.path) }.map { FileItem(folder: $0.url, name: $0.name, icon: $0.icon, type: L("系统文件夹")) }
            allItems += Places.volumes().map { FileItem(volume: $0) }
        case .network:
            allItems = Places.volumes().filter { !$0.isLocal }.map { FileItem(volume: $0) }
            list.emptyText = L("未发现网络位置。可在“计算机”选项卡中使用“映射网络驱动器”连接到服务器。")
        case .folder(let u):
            do {
                allItems = try DirLoader.load(u, showHidden: s.showHidden, showExt: s.showExtensions)
            } catch {
                allItems = []
                if Places.same(u, Places.trash) {
                    list.emptyText = L("无法读取回收站。请在“系统设置 › 隐私与安全性 › 完全磁盘访问权限”中允许本程序。")
                } else {
                    list.emptyText = L("你当前无权访问该文件夹。")
                }
            }
            watcher = DirWatcher(url: u) { [weak self] in self?.reloadKeepingSelection() }
        case .search(let scope, let q):
            allItems = []
            list.emptyText = L("正在搜索...")
            searchTask?.cancel()
            let roots: [URL] = scope.url.map { [$0] } ?? [Places.home, Places.applications]
            addressBar.addr.searching = true
            let task = SearchTask(roots: roots, query: q, showHidden: s.showHidden, showExt: s.showExtensions, onBatch: { [weak self] batch in
                guard let self else { return }
                self.allItems += batch
                self.applyItems()
            }, onDone: { [weak self] in
                guard let self else { return }
                self.addressBar.addr.searching = false
                self.list.emptyText = L("没有与搜索条件匹配的项。")
                self.applyItems()
            })
            searchTask = task
        }
        applyViewState()
        applyItems(keepSelection: false)
    }

    private func parentTitle(_ u: URL) -> String {
        if Places.special(for: u) != nil { return L("此电脑") }
        return Places.displayName(u.deletingLastPathComponent())
    }

    private func reloadKeepingSelection() {
        guard case .folder(let u) = location else { return }
        allItems = (try? DirLoader.load(u, showHidden: s.showHidden, showExt: s.showExtensions)) ?? []
        applyItems()
        nav.needsDisplay = true
    }

    func refresh(select urls: [URL]? = nil) {
        switch location {
        case .folder: reloadKeepingSelection()
        case .search: break
        default:
            load()
        }
        if let urls { list.select(urls: urls) }
    }

    func refreshSoon() {
        refreshPending?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.refresh() }
        refreshPending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
    }

    private func volumesChanged() {
        nav.rebuild()
        if location == .thisPC || location == .network { load() }
    }

    private func settingsChanged(_ key: String?) {
        ribbon.minimized = s.ribbonMinimized
        if key == "showHidden" || key == "showExtensions" || key == "history" || key == "pins" || key == "showRecentFiles" || key == "showFrequentFolders" {
            nav.rebuild()
            nav.reveal(location, expand: s.expandToOpenFolder)
            switch location {
            case .search: break
            default: load()
            }
        }
        applyViewState()
        layoutChrome()
        updateChrome()
        selectionChanged()
    }

    func applyViewState() {
        list.mode = viewState.mode
        list.showCheckboxes = s.showCheckboxes
        let widths = s.columnWidths
        let defaults: [SortKey: CGFloat] = [.name: 250, .date: 150, .type: 120, .size: 90, .created: 150, .folder: 300]
        var cols = viewState.columns
        if case .search = location, !cols.contains(.folder) { cols.append(.folder) }
        list.columns = cols.map { Column(key: $0, width: widths[$0.rawValue] ?? defaults[$0] ?? 120) }
        listC.showHeader = viewState.mode == .details
        listC.needsLayout = true
        listC.header.needsDisplay = true
    }

    private func sortItems(_ items: [FileItem]) -> [FileItem] {
        let key = viewState.sortKey, asc = viewState.ascending
        func cmp(_ a: FileItem, _ b: FileItem) -> ComparisonResult {
            if a.isDir != b.isDir { return a.isDir ? .orderedAscending : .orderedDescending }
            var r: ComparisonResult = .orderedSame
            switch key {
            case .name: r = a.name.localizedStandardCompare(b.name)
            case .date: r = (a.modified ?? .distantPast).compare(b.modified ?? .distantPast)
            case .created: r = (a.created ?? .distantPast).compare(b.created ?? .distantPast)
            case .type: r = a.typeName.localizedStandardCompare(b.typeName)
            case .size:
                let x = a.size ?? -1, y = b.size ?? -1
                r = x == y ? .orderedSame : (x < y ? .orderedAscending : .orderedDescending)
            case .folder: r = a.parentPath.localizedStandardCompare(b.parentPath)
            }
            if r == .orderedSame { r = a.name.localizedStandardCompare(b.name) }
            return r
        }
        return items.sorted { a, b in
            let r = cmp(a, b)
            return asc ? r == .orderedAscending : r == .orderedDescending
        }
    }

    private func groupInfo(_ it: FileItem) -> (String, Int) {
        switch viewState.groupBy {
        case .none: return ("", 0)
        case .type: return (it.typeName, 0)
        case .name:
            let latin = (it.name.applyingTransform(.toLatin, reverse: false) ?? it.name).folding(options: .diacriticInsensitive, locale: nil).uppercased()
            guard let c = latin.first else { return (L("其他"), 9) }
            if c.isNumber { return ("0 - 9", 0) }
            if ("A"..."H").contains(c) { return ("A - H", 1) }
            if ("I"..."P").contains(c) { return ("I - P", 2) }
            if ("Q"..."Z").contains(c) { return ("Q - Z", 3) }
            return (L("其他"), 9)
        case .date:
            guard let d = it.modified else { return (L("未知"), 99) }
            let cal = Calendar.current
            let now = Date()
            if cal.isDateInToday(d) { return (L("今天"), 0) }
            if cal.isDateInYesterday(d) { return (L("昨天"), 1) }
            if cal.isDate(d, equalTo: now, toGranularity: .weekOfYear) { return (L("本周早些时候"), 2) }
            if let lw = cal.date(byAdding: .weekOfYear, value: -1, to: now), cal.isDate(d, equalTo: lw, toGranularity: .weekOfYear) { return (L("上周"), 3) }
            if cal.isDate(d, equalTo: now, toGranularity: .month) { return (L("本月早些时候"), 4) }
            if let lm = cal.date(byAdding: .month, value: -1, to: now), cal.isDate(d, equalTo: lm, toGranularity: .month) { return (L("上个月"), 5) }
            if cal.isDate(d, equalTo: now, toGranularity: .year) { return (L("今年早些时候"), 6) }
            return (L("很久以前"), 7)
        case .size:
            guard !it.isDir, let sz = it.size else { return (L("未指定"), 9) }
            let K: Int64 = 1024, M = K * K, G = M * K
            if sz == 0 { return (L("空"), 0) }
            if sz < 16 * K { return (L("微小 (0 - 16 KB)"), 1) }
            if sz < M { return (L("小 (16 KB - 1 MB)"), 2) }
            if sz < 128 * M { return (L("中 (1 - 128 MB)"), 3) }
            if sz < G { return (L("大 (128 MB - 1 GB)"), 4) }
            if sz < 4 * G { return (L("巨大 (1 - 4 GB)"), 5) }
            return (L("极大 (> 4 GB)"), 6)
        }
    }

    func applyItems(keepSelection: Bool = true) {
        var groups: [ListGroup] = []
        switch location {
        case .quickAccess:
            var recentItems: [FileItem] = []
            if s.showRecentFiles {
                var seen = Set<String>()
                for u in s.recentFiles + spotlightRecent where !seen.contains(u.path) && FileManager.default.fileExists(atPath: u.path) {
                    seen.insert(u.path)
                    recentItems.append(FileItem(url: u, showExt: s.showExtensions))
                    if recentItems.count >= 20 { break }
                }
            }
            groups = [ListGroup(title: L("常用文件夹"), items: allItems, collapsed: collapsedGroups.contains(L("常用文件夹")))]
            if s.showRecentFiles { groups.append(ListGroup(title: L("最近使用的文件"), items: recentItems, collapsed: collapsedGroups.contains(L("最近使用的文件")))) }
        case .thisPC:
            let folders = allItems.filter { $0.volume == nil }
            let drives = allItems.filter { $0.volume?.isLocal == true }
            let net = allItems.filter { $0.volume?.isLocal == false }
            groups = [ListGroup(title: L("文件夹"), items: folders, collapsed: collapsedGroups.contains(L("文件夹"))),
                      ListGroup(title: L("设备和驱动器"), items: drives, collapsed: collapsedGroups.contains(L("设备和驱动器")))]
            if !net.isEmpty { groups.append(ListGroup(title: L("网络位置"), items: net, collapsed: collapsedGroups.contains(L("网络位置")))) }
        default:
            let sorted = sortItems(allItems)
            if viewState.groupBy == .none {
                groups = [ListGroup(title: nil, items: sorted)]
            } else {
                var dict: [String: (Int, [FileItem])] = [:]
                var order: [String] = []
                for it in sorted {
                    let (t, o) = groupInfo(it)
                    if dict[t] == nil { dict[t] = (o, []); order.append(t) }
                    dict[t]!.1.append(it)
                }
                let asc = viewState.ascending
                order.sort { a, b in
                    let oa = dict[a]!.0, ob = dict[b]!.0
                    if oa != ob { return asc ? oa < ob : oa > ob }
                    let r = a.localizedStandardCompare(b)
                    return asc ? r == .orderedAscending : r == .orderedDescending
                }
                groups = order.map { ListGroup(title: $0, items: dict[$0]!.1, collapsed: collapsedGroups.contains($0)) }
            }
        }
        list.setGroups(groups, keepSelection: keepSelection)
        updateStatus()
    }

    func toggleGroup(_ title: String?) {
        guard let t = title else { return }
        if collapsedGroups.contains(t) { collapsedGroups.remove(t) } else { collapsedGroups.insert(t) }
        applyItems()
    }

    // MARK: chrome updates

    func updateChrome() {
        let title = s.fullPathInTitle ? addressText : location.title
        titleBar.title = title
        titleBar.icon = Icons.img(location.iconName, 16)
        window.title = title
        addressBar.addr.crumbs = crumbs(for: location)
        addressBar.addr.icon = Icons.img(location.iconName, 16)
        let scopeTitle: String
        if case .search(let sc, _) = location { scopeTitle = sc.title } else { scopeTitle = location.title }
        addressBar.search.placeholder = Lf("搜索“%@”", "\(scopeTitle)")
        addressBar.refreshButtons()
        buildRibbon()
        nav.reveal(location, expand: s.expandToOpenFolder)
        status.needsDisplay = true
    }

    func updateStatus() {
        let n = list.items.count
        status.left = Lf("%@ 个项目", "\(n)")
        let sel = list.selectedItems
        if sel.isEmpty {
            status.mid = ""
        } else {
            var t = Lf("选中 %@ 个项目", "\(sel.count)")
            if sel.allSatisfy({ !$0.isDir }) {
                t += "  " + Fmt.size(sel.compactMap { $0.size }.reduce(0, +))
            }
            status.mid = t
        }
    }

    func selectionChanged() {
        updateStatus()
        ribbon.refresh()
        let sel = list.selectedItems
        if !side.isHidden {
            side.mode = s.detailsPane ? .details : .preview
            side.update(sel, location: location, count: list.items.count)
        }
        if QLPreviewPanel.sharedPreviewPanelExists(), QLPreviewPanel.shared().isVisible {
            QLPreviewPanel.shared().reloadData()
        }
        listC.header.needsDisplay = true
    }

    func focusList() { window.makeFirstResponder(list) }

    // MARK: ribbon

    private var sel: [FileItem] { list.selectedItems }
    private var hasSel: Bool { !list.selected.isEmpty }
    private var realSel: Bool { hasSel && sel.allSatisfy { $0.volume == nil } }
    private var inFolder: Bool { location.url != nil }
    private var canPaste: Bool { inFolder && FileClipboard.shared.hasFiles }

    func buildRibbon() {
        let home = RibbonTab(title: L("主页"), groups: [
            RibbonGroup(title: L("剪贴板"), controls: [
                .large(RibbonCmd(L("固定到“快\n速访问”"), "cmdPin", enabled: { [weak self] in self?.canPin ?? false }) { [weak self] _ in self?.cmdPin() }),
                .large(RibbonCmd(L("复制"), "cmdCopy", enabled: { [weak self] in self?.realSel ?? false }) { [weak self] _ in self?.cmdCopy(cut: false) }),
                .large(RibbonCmd(L("粘贴"), "cmdPaste", enabled: { [weak self] in self?.canPaste ?? false }) { [weak self] _ in self?.cmdPaste() }),
                .small([
                    RibbonCmd(L("剪切"), "cmdCut", enabled: { [weak self] in self?.realSel ?? false }) { [weak self] _ in self?.cmdCopy(cut: true) },
                    RibbonCmd(L("复制路径"), "cmdCopyPath", enabled: { [weak self] in (self?.hasSel ?? false) || (self?.inFolder ?? false) }) { [weak self] _ in self?.cmdCopyPath() },
                    RibbonCmd(L("粘贴快捷方式"), "cmdPasteShortcut", enabled: { [weak self] in self?.canPaste ?? false }) { [weak self] _ in self?.cmdPasteShortcut() },
                ]),
            ]),
            RibbonGroup(title: L("组织"), controls: [
                .large(RibbonCmd(L("移动到"), "cmdMoveTo", dropdown: true, enabled: { [weak self] in self?.realSel ?? false }) { [weak self] v in self?.cmdTransferMenu(.move, anchor: v) }),
                .large(RibbonCmd(L("复制到"), "cmdCopyTo", dropdown: true, enabled: { [weak self] in self?.realSel ?? false }) { [weak self] v in self?.cmdTransferMenu(.copy, anchor: v) }),
                .large(RibbonCmd(L("删除"), "cmdDelete", dropdown: true, enabled: { [weak self] in self?.realSel ?? false }) { [weak self] v in self?.cmdDeleteMenu(anchor: v) }),
                .large(RibbonCmd(L("重命名"), "cmdRename", enabled: { [weak self] in self?.realSel ?? false }) { [weak self] _ in self?.cmdRename() }),
            ]),
            RibbonGroup(title: L("新建"), controls: [
                .large(RibbonCmd(L("新建\n文件夹"), "cmdNewFolder", enabled: { [weak self] in self?.inFolder ?? false }) { [weak self] _ in self?.cmdNewFolder() }),
                .small([
                    RibbonCmd(L("新建项目"), "cmdNewItem", dropdown: true, enabled: { [weak self] in self?.inFolder ?? false }) { [weak self] v in self?.showNewItemMenu(anchor: v) },
                    RibbonCmd(L("轻松访问"), "cmdEasyAccess", dropdown: true) { [weak self] v in self?.showEasyAccessMenu(anchor: v) },
                ]),
            ]),
            RibbonGroup(title: L("打开"), controls: [
                .large(RibbonCmd(L("属性"), "cmdProperties") { [weak self] _ in self?.cmdProperties() }),
                .small([
                    RibbonCmd(L("打开"), "cmdOpen", dropdown: true, enabled: { [weak self] in self?.hasSel ?? false }) { [weak self] v in self?.showOpenMenu(anchor: v) },
                    RibbonCmd(L("编辑"), "cmdEdit", enabled: { [weak self] in self?.canEdit ?? false }) { [weak self] _ in self?.cmdEdit() },
                    RibbonCmd(L("历史记录"), "cmdHistory", enabled: { false }) { _ in },
                ]),
            ]),
            RibbonGroup(title: L("选择"), controls: [
                .small([
                    RibbonCmd(L("全部选择"), "cmdSelectAll") { [weak self] _ in self?.list.selectAll() },
                    RibbonCmd(L("全部取消"), "cmdSelectNone") { [weak self] _ in self?.list.selectNone() },
                    RibbonCmd(L("反向选择"), "cmdInvert") { [weak self] _ in self?.list.invertSelection() },
                ]),
            ]),
        ])
        let share = RibbonTab(title: L("共享"), groups: [
            RibbonGroup(title: L("发送"), controls: [
                .large(RibbonCmd(L("共享"), "cmdShare", enabled: { [weak self] in self?.realSel ?? false }) { [weak self] v in self?.cmdShare(anchor: v) }),
                .large(RibbonCmd(L("电子邮件"), "cmdEmail", enabled: { [weak self] in self?.realSel ?? false }) { [weak self] _ in self?.cmdService(.composeEmail) }),
                .large(RibbonCmd(L("压缩"), "cmdZip", enabled: { [weak self] in self?.realSel ?? false }) { [weak self] _ in self?.cmdZip() }),
                .small([
                    RibbonCmd(L("刻录到光盘"), "cmdBurn", enabled: { false }) { _ in },
                    RibbonCmd(L("打印"), "cmdPrint", enabled: { [weak self] in self?.canPrint ?? false }) { [weak self] _ in self?.cmdPrint() },
                    RibbonCmd(L("传真"), "cmdFax", enabled: { false }) { _ in },
                ]),
            ]),
            RibbonGroup(title: L("共享"), controls: [
                .listBox([
                    RibbonCmd(L("隔空投送 (AirDrop)"), "cmdAirDrop", enabled: { [weak self] in self?.realSel ?? false }) { [weak self] _ in self?.cmdService(.sendViaAirDrop) },
                    RibbonCmd(L("特定用户..."), "cmdUsers", enabled: { false }) { _ in },
                ]),
                .large(RibbonCmd(L("停止\n共享"), "cmdStopShare", enabled: { false }) { _ in }),
            ]),
            RibbonGroup(title: " ", controls: [
                .large(RibbonCmd(L("高级\n安全"), "cmdSecurity", enabled: { false }) { _ in }),
            ]),
        ])
        let view = RibbonTab(title: L("查看"), groups: [
            RibbonGroup(title: L("窗格"), controls: [
                .large(RibbonCmd(L("导航\n窗格"), "cmdNavPane", dropdown: true) { [weak self] v in self?.showNavPaneMenu(anchor: v) }),
                .small([
                    RibbonCmd(L("预览窗格"), "cmdPreviewPane", checked: { [weak self] in self?.s.previewPane ?? false }) { [weak self] _ in self?.togglePane(preview: true) },
                    RibbonCmd(L("详细信息窗格"), "cmdDetailsPane", checked: { [weak self] in self?.s.detailsPane ?? false }) { [weak self] _ in self?.togglePane(preview: false) },
                ]),
            ]),
            RibbonGroup(title: L("布局"), controls: [.gallery]),
            RibbonGroup(title: L("当前视图"), controls: [
                .large(RibbonCmd(L("排序方式"), "cmdSortBy", dropdown: true) { [weak self] v in self?.showSortMenu(anchor: v) }),
                .small([
                    RibbonCmd(L("分组依据"), "cmdGroupBy", dropdown: true) { [weak self] v in self?.showGroupMenu(anchor: v) },
                    RibbonCmd(L("添加列"), "cmdAddColumns", dropdown: true, enabled: { [weak self] in self?.viewState.mode == .details }) { [weak self] v in self?.showAddColumnsMenu(anchor: v) },
                    RibbonCmd(L("将所有列调整为合适的大小"), "cmdSizeColumns", enabled: { [weak self] in self?.viewState.mode == .details }) { [weak self] _ in self?.autoSizeAllColumns() },
                ]),
            ]),
            RibbonGroup(title: L("显示/隐藏"), controls: [
                .checks([
                    RibbonCheck(title: L("项目复选框"), get: { Settings.shared.showCheckboxes }, set: { Settings.shared.showCheckboxes = $0 }),
                    RibbonCheck(title: L("文件扩展名"), get: { Settings.shared.showExtensions }, set: { Settings.shared.showExtensions = $0 }),
                    RibbonCheck(title: L("隐藏的项目"), get: { Settings.shared.showHidden }, set: { Settings.shared.showHidden = $0 }),
                ]),
                .large(RibbonCmd(L("隐藏\n所选项目"), "cmdHideSelected", enabled: { [weak self] in self?.realSel ?? false }) { [weak self] _ in self?.cmdHideSelected() }),
            ]),
            RibbonGroup(title: " ", controls: [
                .large(RibbonCmd(L("选项"), "cmdOptions") { [weak self] _ in self?.showFolderOptions() }),
            ]),
        ])
        let computer = RibbonTab(title: L("计算机"), groups: [
            RibbonGroup(title: L("位置"), controls: [
                .large(RibbonCmd(L("属性"), "cmdProperties") { [weak self] _ in self?.cmdProperties() }),
                .large(RibbonCmd(L("打开"), "cmdOpenLocation", enabled: { [weak self] in self?.hasSel ?? false }) { [weak self] _ in self?.openSelection() }),
                .large(RibbonCmd(L("重命名"), "cmdRename", enabled: { false }) { _ in }),
            ]),
            RibbonGroup(title: L("网络"), controls: [
                .large(RibbonCmd(L("访问\n媒体"), "cmdMedia", dropdown: true, enabled: { false }) { _ in }),
                .large(RibbonCmd(L("映射网络\n驱动器"), "cmdMapDrive", dropdown: true) { [weak self] v in
                    MenuView.show([MenuItem(L("映射网络驱动器(M)"), icon: "cmdMapDrive") { [weak self] in self?.cmdConnectServer() },
                                   MenuItem(L("断开网络驱动器的连接(I)"), enabled: false)], below: v)
                }),
                .large(RibbonCmd(L("添加一个\n网络位置"), "cmdAddNetLoc") { [weak self] _ in self?.cmdConnectServer() }),
            ]),
            RibbonGroup(title: L("系统"), controls: [
                .large(RibbonCmd(L("打开\n设置"), "cmdSettings") { _ in Self.openApp("/System/Applications/System Settings.app") }),
                .small([
                    RibbonCmd(L("卸载或更改程序"), "cmdUninstall") { [weak self] _ in self?.navigate(to: .folder(Places.applications)) },
                    RibbonCmd(L("系统属性"), "cmdSysProps") { _ in Self.openApp("/System/Applications/Utilities/System Information.app") },
                    RibbonCmd(L("管理"), "cmdManage") { _ in Self.openApp("/System/Applications/Utilities/Disk Utility.app") },
                ]),
            ]),
        ])
        var tabs: [RibbonTab]
        switch location {
        case .thisPC: tabs = [computer, view]
        case .search:
            let search = RibbonTab(title: L("搜索"), groups: [
                RibbonGroup(title: L("位置"), controls: [
                    .large(RibbonCmd(L("此电脑"), "thisPC") { [weak self] _ in self?.rescope(.thisPC) }),
                    .small([
                        RibbonCmd(L("当前文件夹"), "cmdCurrentFolder") { _ in },
                        RibbonCmd(L("所有子文件夹"), "cmdSubfolders", checked: { true }) { _ in },
                    ]),
                ]),
                RibbonGroup(title: L("选项"), controls: [
                    .small([
                        RibbonCmd(L("最近的搜索"), "cmdHistory", dropdown: true, enabled: { false }) { _ in },
                        RibbonCmd(L("高级选项"), "cmdSearchFilter", dropdown: true, enabled: { false }) { _ in },
                        RibbonCmd(L("保存搜索"), "cmdCopyPath", enabled: { false }) { _ in },
                    ]),
                    .large(RibbonCmd(L("打开文件\n位置"), "cmdOpenLocation", enabled: { [weak self] in self?.list.selected.count == 1 }) { [weak self] _ in self?.cmdOpenFileLocation() }),
                ]),
                RibbonGroup(title: L("关闭"), controls: [
                    .large(RibbonCmd(L("关闭\n搜索"), "cmdCloseSearch") { [weak self] _ in self?.endSearch() }),
                ]),
            ], contextual: L("搜索工具"))
            tabs = [home, share, view, search]
        default: tabs = [home, share, view]
        }
        let oldTitle = ribbon.tabs.indices.contains(ribbon.selectedTab) ? ribbon.tabs[ribbon.selectedTab].title : L("主页")
        ribbon.tabs = tabs
        if location.isSearch, let i = tabs.firstIndex(where: { $0.title == L("搜索") }) {
            ribbon.selectedTab = i
        } else {
            ribbon.selectedTab = tabs.firstIndex { $0.title == oldTitle } ?? 0
        }
        ribbon.rebuildBody()
        ribbon.needsDisplay = true
    }

    func toggleRibbon() {
        s.ribbonMinimized.toggle()
        ribbon.tempOpen = false
        ribbon.minimized = s.ribbonMinimized
        layoutChrome()
    }

    func afterCommand() {
        if ribbon.tempOpen {
            ribbon.tempOpen = false
            layoutChrome()
        }
    }

    // MARK: commands

    private var canPin: Bool {
        if hasSel { return sel.allSatisfy { $0.isDir && $0.volume == nil } }
        return inFolder
    }

    private var canEdit: Bool {
        guard sel.count == 1, !sel[0].isDir else { return false }
        return ["fileText", "fileCode", "fileWeb", "fileScript"].contains(sel[0].iconName)
    }

    private var canPrint: Bool {
        guard realSel else { return false }
        return sel.allSatisfy { ["filePDF", "fileImage", "fileText"].contains($0.iconName) }
    }

    func cmdPin() {
        let targets = hasSel ? sel.map { $0.url } : (location.url.map { [$0] } ?? [])
        for u in targets { s.pin(u) }
        afterCommand()
    }

    func cmdCopy(cut: Bool) {
        guard realSel else { return }
        FileClipboard.shared.write(sel.map { $0.url }, cut: cut)
        list.needsDisplay = true
        afterCommand()
    }

    func cmdPaste() {
        guard let dest = location.url else { return }
        let (urls, isCut) = FileClipboard.shared.read()
        guard !urls.isEmpty else { return }
        transfer(urls, to: dest, kind: isCut ? .move : .copy)
        if isCut { FileClipboard.shared.clearCut() }
        afterCommand()
    }

    func cmdPasteShortcut() {
        guard let dest = location.url else { return }
        var made: [URL] = []
        for u in FileClipboard.shared.read().urls {
            if let m = try? FileOps.shared.makeShortcut(to: u, in: dest) { made.append(m) }
        }
        refresh(select: made)
        afterCommand()
    }

    func cmdCopyPath() {
        let urls = hasSel ? sel.map { $0.url } : (location.url.map { [$0] } ?? [])
        FileClipboard.shared.writeText(urls.map { "\"\($0.path)\"" }.joined(separator: "\n"))
        afterCommand()
    }

    func transfer(_ urls: [URL], to dest: URL, kind: TransferKind) {
        // Dropping on the Recycle Bin is a delete: same confirmation, and a real trash (with Put Back
        // information) rather than a plain move into ~/.Trash.
        if Places.same(dest, Places.trash) && kind == .move {
            let items = urls.map { FileItem(url: $0, showExt: s.showExtensions) }
            if s.confirmTrash {
                guard ConfirmDeleteDialog(items: items, permanent: false, parent: window).runModal() == 1 else { return }
            }
            let r = FileOps.shared.trash(urls)
            if !r.errors.isEmpty {
                _ = MessageBox.run(L("删除文件"), L("无法删除部分项目:\n\n") + r.errors.joined(separator: "\n"), icon: .error, parent: window)
            }
            refresh()
            return
        }
        FileOps.shared.transfer(urls, to: dest, kind: kind, parent: window) { [weak self] created in
            guard let self else { return }
            if let cur = self.location.url, Places.same(cur, dest) { self.refresh(select: created) } else { self.refresh() }
            self.nav.rebuild()
            self.nav.reveal(self.location, expand: false)
        }
    }

    private func destinationItems(_ kind: TransferKind) -> [MenuItem] {
        var urls: [URL] = s.pins + Places.specials.map { $0.url }
        var seen = Set<String>()
        urls = urls.filter { seen.insert($0.path).inserted && FileManager.default.fileExists(atPath: $0.path) }
        var items = urls.map { u in
            MenuItem(Places.displayName(u), icon: Places.folderIcon(u)) { [weak self] in self?.transferSelection(to: u, kind: kind) }
        }
        items.append(.separator)
        items.append(MenuItem(L("选择位置..."), action: { [weak self] in self?.chooseDestination(kind) }))
        return items
    }

    func cmdTransferMenu(_ kind: TransferKind, anchor: NSView) {
        MenuView.show(destinationItems(kind), below: anchor, minWidth: 200)
    }

    private func transferSelection(to dest: URL, kind: TransferKind) {
        let urls = sel.map { $0.url }
        guard !urls.isEmpty else { return }
        transfer(urls, to: dest, kind: kind)
        afterCommand()
    }

    private func chooseDestination(_ kind: TransferKind) {
        let urls = sel.map { $0.url }
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.canCreateDirectories = true
        p.prompt = kind == .copy ? L("复制") : L("移动")
        p.message = kind == .copy ? L("选择你想将这些项目复制到的位置") : L("选择你想将这些项目移动到的位置")
        p.directoryURL = location.url
        p.beginSheetModal(for: window) { [weak self] r in
            if r == .OK, let d = p.url { self?.transfer(urls, to: d, kind: kind) }
        }
    }

    func cmdDeleteMenu(anchor: NSView) {
        MenuView.show([
            MenuItem(L("回收(R)"), icon: "trash") { [weak self] in self?.cmdDelete(permanent: false) },
            MenuItem(L("永久删除(D)"), icon: "cmdDelete") { [weak self] in self?.cmdDelete(permanent: true) },
        ], below: anchor, minWidth: 160)
    }

    func cmdDelete(permanent: Bool) {
        let items = sel.filter { $0.volume == nil }
        guard !items.isEmpty else { return }
        let urls = items.map { $0.url }
        let inTrash = location.url.map { Places.same($0, Places.trash) } ?? false
        if permanent || inTrash {
            let d = ConfirmDeleteDialog(items: items, parent: window)
            guard d.runModal() == 1 else { return }
            FileOps.shared.deletePermanently(urls) { [weak self] errs in
                if !errs.isEmpty { _ = MessageBox.run(L("删除文件"), errs.joined(separator: "\n"), icon: .error, parent: self?.window) }
                self?.refresh()
            }
        } else {
            if s.confirmTrash {
                guard ConfirmDeleteDialog(items: items, permanent: false, parent: window).runModal() == 1 else { return }
            }
            let r = FileOps.shared.trash(urls)
            if !r.errors.isEmpty {
                _ = MessageBox.run(L("删除文件"), L("无法删除部分项目:\n\n") + r.errors.joined(separator: "\n"), icon: .error, parent: window)
            }
            refresh()
        }
        afterCommand()
    }

    func cmdRename() {
        guard realSel else { return }
        let i = list.focusIndex.flatMap { list.selected.contains($0) ? $0 : nil } ?? list.selected.min()!
        list.beginRename(i)
        afterCommand()
    }

    func performRename(_ item: FileItem, to raw: String, rawName: Bool) {
        let name = raw.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        var final = name
        if !rawName && !s.showExtensions && !item.isDir && !item.ext.isEmpty && !item.fileName.hasPrefix(".") {
            final = name + "." + item.ext
        }
        guard final != item.fileName else { return }
        if final.contains("/") || final.contains(":") || final == "." || final == ".." {
            _ = MessageBox.run(L("重命名"), L("文件名不能包含下列任何字符:\n/ :"), icon: .error, parent: window)
            return
        }
        if !item.isDir && (s.showExtensions || rawName) && (final as NSString).pathExtension.lowercased() != item.ext.lowercased() {
            let r = MessageBox.run(L("重命名"), L("如果改变文件扩展名，可能会导致文件不可用。\n\n确实要更改吗?"), icon: .warning, buttons: [L("是(Y)"), L("否(N)")], defaultIndex: 1, parent: window)
            if r != 0 { return }
        }
        let dst = item.url.deletingLastPathComponent().appendingPathComponent(final)
        if FileManager.default.fileExists(atPath: dst.path) && final.lowercased() != item.fileName.lowercased() {
            _ = MessageBox.run(L("重命名文件"), Lf("此位置已经包含同名文件“%@”。", "\(final)"), icon: .warning, parent: window)
            return
        }
        do {
            let u = try FileOps.shared.rename(item.url, to: final)
            if s.isPinned(item.url) { s.unpin(item.url); s.pin(u) }
            refresh(select: [u])
            nav.rebuild()
            nav.reveal(location, expand: false)
        } catch {
            _ = MessageBox.run(L("重命名"), error.localizedDescription, icon: .error, parent: window)
        }
    }

    func cmdNewFolder() {
        guard let dir = location.url else { return }
        do {
            let u = try FileOps.shared.newFolder(in: dir)
            refresh(select: [u])
            if let i = list.items.firstIndex(where: { Places.same($0.url, u) }) { list.beginRename(i) }
        } catch {
            _ = MessageBox.run(L("新建文件夹"), error.localizedDescription, icon: .error, parent: window)
        }
        afterCommand()
    }

    func newFile(base: String, ext: String, data: Data) {
        guard let dir = location.url else { return }
        do {
            let u = try FileOps.shared.newFile(in: dir, base: base, ext: ext, data: data)
            refresh(select: [u])
            if let i = list.items.firstIndex(where: { Places.same($0.url, u) }) { list.beginRename(i) }
        } catch {
            _ = MessageBox.run(L("新建"), error.localizedDescription, icon: .error, parent: window)
        }
    }

    func newItemMenuItems() -> [MenuItem] {
        let rtf = "{\\rtf1\\ansi\\ansicpg936\\cocoartf2\n}".data(using: .utf8)!
        let zip = Data([0x50, 0x4B, 0x05, 0x06] + Array(repeating: 0, count: 18))
        return [
            MenuItem(L("文件夹§1"), icon: "folder") { [weak self] in self?.cmdNewFolder() },
            MenuItem(L("快捷方式"), icon: "shortcutOverlay") { [weak self] in self?.cmdNewShortcut() },
            .separator,
            MenuItem(L("文本文档"), icon: "fileText") { [weak self] in self?.newFile(base: L("新建 文本文档"), ext: "txt", data: Data()) },
            MenuItem(L("RTF 格式"), icon: "fileDoc") { [weak self] in self?.newFile(base: L("新建 RTF 格式"), ext: "rtf", data: rtf) },
            MenuItem(L("Markdown 文档"), icon: "fileText") { [weak self] in self?.newFile(base: L("新建 Markdown 文档"), ext: "md", data: Data()) },
            MenuItem(L("压缩(zipped)文件夹"), icon: "zip") { [weak self] in self?.newFile(base: L("新建 压缩(zipped)文件夹"), ext: "zip", data: zip) },
        ]
    }

    func showNewItemMenu(anchor: NSView) { MenuView.show(newItemMenuItems(), below: anchor, minWidth: 180) }

    func cmdNewShortcut() {
        guard let dir = location.url else { return }
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = true
        p.message = L("选择要为其创建快捷方式的项目")
        p.prompt = L("创建快捷方式")
        p.beginSheetModal(for: window) { [weak self] r in
            guard r == .OK, let t = p.url, let u = try? FileOps.shared.makeShortcut(to: t, in: dir) else { return }
            self?.refresh(select: [u])
        }
    }

    func showEasyAccessMenu(anchor: NSView) {
        MenuView.show([
            MenuItem(L("固定到“快速访问”"), icon: "cmdPin", enabled: canPin) { [weak self] in self?.cmdPin() },
            MenuItem(L("包含到库中"), enabled: false),
            MenuItem(L("映射为驱动器"), enabled: false),
            MenuItem(L("始终脱机可用"), enabled: false),
        ], below: anchor, minWidth: 180)
    }

    func cmdProperties() {
        var items = sel
        if items.isEmpty {
            switch location {
            case .folder(let u): items = [FileItem(url: u, showExt: true)]
            case .thisPC:
                Self.openApp("/System/Applications/Utilities/System Information.app")
                return
            default: return
            }
        }
        let d = PropertiesDialog(items: items, parent: window, controller: self)
        d.show()
        afterCommand()
    }

    func showOpenMenu(anchor: NSView) {
        guard let first = sel.first else { return }
        var items: [MenuItem] = [MenuItem(L("打开"), icon: nil, bold: true) { [weak self] in self?.openSelection() }]
        if !first.isDir {
            items.append(.separator)
            items += openWithItems(first)
        }
        MenuView.show(items, below: anchor, minWidth: 180)
    }

    func openWithItems(_ item: FileItem) -> [MenuItem] {
        var out: [MenuItem] = []
        let def = NSWorkspace.shared.urlForApplication(toOpen: item.url)
        var apps = NSWorkspace.shared.urlsForApplications(toOpen: item.url)
        if let d = def { apps.removeAll { $0 == d }; apps.insert(d, at: 0) }
        var seen = Set<String>()
        for a in apps.prefix(14) {
            let name = FileManager.default.displayName(atPath: a.path).replacingOccurrences(of: ".app", with: "")
            guard seen.insert(name).inserted else { continue }
            let icon = NSWorkspace.shared.icon(forFile: a.path)
            icon.size = NSSize(width: 16, height: 16)
            let urls = sel.map { $0.url }
            out.append(MenuItem(image: icon, title: name + (a == def ? L("（默认）") : "")) {
                NSWorkspace.shared.open(urls, withApplicationAt: a, configuration: NSWorkspace.OpenConfiguration())
            })
        }
        out.append(.separator)
        out.append(MenuItem(L("选择其他应用"), action: { [weak self] in self?.chooseOtherApp() }))
        return out
    }

    private func chooseOtherApp() {
        guard let first = sel.first, !first.isDir else { return }
        OpenWithDialog(files: sel.map { $0.url }, mode: .open, parent: window).show()
    }

    func cmdEdit() {
        guard let it = sel.first else { return }
        NSWorkspace.shared.open([it.url], withApplicationAt: URL(fileURLWithPath: "/System/Applications/TextEdit.app"), configuration: NSWorkspace.OpenConfiguration())
    }

    func openSelection() { openItems(sel, event: nil) }

    func openItems(_ items: [FileItem], event: NSEvent?) {
        guard !items.isEmpty else { return }
        let newWin = s.openInNewWindow || (event?.modifierFlags.contains(.command) ?? false)
        var files: [URL] = []
        var folders: [URL] = []
        for it in items {
            if it.isDir || it.volume != nil {
                folders.append(it.url)
            } else if it.isShortcut, let t = it.aliasTarget, (try? t.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]).isDirectory) == true, (try? t.resourceValues(forKeys: [.isPackageKey]).isPackage) != true {
                folders.append(t)
            } else {
                files.append(it.url)
            }
        }
        if let f = folders.first {
            if folders.count == 1 && !newWin && files.isEmpty {
                navigate(to: .folder(f))
            } else {
                for u in folders { AppDelegate.shared.newWindow(at: .folder(u)) }
            }
        }
        for u in files {
            NSWorkspace.shared.open(u)
            s.recordOpen(u)
        }
    }

    func cmdShare(anchor: NSView) {
        let picker = NSSharingServicePicker(items: sel.map { $0.url })
        picker.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
    }

    func cmdService(_ name: NSSharingService.Name) {
        NSSharingService(named: name)?.perform(withItems: sel.map { $0.url })
    }

    func cmdZip() {
        let urls = sel.map { $0.url }
        guard !urls.isEmpty else { return }
        FileOps.shared.zip(urls) { [weak self] dst, err in
            if let dst {
                self?.refresh(select: [dst])
                if let i = self?.list.items.firstIndex(where: { Places.same($0.url, dst) }) { self?.list.beginRename(i) }
            } else {
                _ = MessageBox.run(L("压缩(zipped)文件夹"), err ?? L("压缩失败。"), icon: .error, parent: self?.window)
            }
        }
        afterCommand()
    }

    func cmdExtract(_ item: FileItem) {
        FileOps.shared.extract(item.url) { [weak self] dst, err in
            if let dst { self?.refresh(select: [dst]) }
            else { _ = MessageBox.run(L("提取压缩(zipped)文件夹"), err ?? "", icon: .error, parent: self?.window) }
        }
    }

    func cmdPrint() {
        // Folders can't be printed; lp would only fail on them.
        let paths = sel.filter { !$0.isDir }.map { $0.url.path }
        guard !paths.isEmpty else { return }
        // lp waits for the print spooler, so it runs off the main thread. Paths are absolute, and "--" also
        // stops lp from reading anything after it as an option.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/lp")
            p.arguments = ["--"] + paths
            let pipe = Pipe()
            p.standardError = pipe
            p.standardOutput = FileHandle.nullDevice
            var result: (ok: Bool, msg: String)
            do {
                try p.run()
                let err = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                result = (p.terminationStatus == 0, String(data: err, encoding: .utf8) ?? "")
            } catch {
                result = (false, error.localizedDescription)
            }
            DispatchQueue.main.async {
                guard let self else { return }
                if result.ok {
                    _ = MessageBox.run(L("打印"), Lf("已将 %@ 个项目发送到默认打印机。", "\(paths.count)"), icon: .info, parent: self.window)
                } else {
                    _ = MessageBox.run(L("打印"), Lf("无法打印: %@", "\(result.msg)"), icon: .error, parent: self.window)
                }
            }
        }
    }

    func cmdHideSelected() {
        let items = sel.filter { $0.volume == nil }
        let hide = !items.allSatisfy { $0.isHidden }
        for it in items {
            var u = it.url
            var v = URLResourceValues()
            v.isHidden = hide
            try? u.setResourceValues(v)
        }
        refresh()
    }

    func cmdConnectServer() {
        guard let addr = InputBox.run(L("映射网络驱动器"), prompt: L("请输入服务器地址，例如 smb://server/share 或 afp://server:"), value: "smb://", parent: window), !addr.isEmpty, let u = URL(string: addr) else { return }
        NSWorkspace.shared.open(u)
    }

    func cmdOpenFileLocation() {
        guard let it = sel.first else { return }
        navigate(to: .folder(it.url.deletingLastPathComponent()))
        list.select(urls: [it.url])
    }

    func cmdUndo() {
        let um = FileOps.shared.undo
        guard um.canUndo else { return }
        um.undo()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.refresh() }
    }

    func cmdRedo() {
        let um = FileOps.shared.undo
        guard um.canRedo else { return }
        um.redo()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.refresh() }
    }

    func openTerminal(at url: URL?) {
        guard let u = url ?? location.url else { return }
        TerminalApps.open(folder: u, parent: window)
    }

    static func openApp(_ path: String) {
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: view commands

    func saveViewState() { s.setViewState(viewState, for: location) }

    func setViewMode(_ m: ViewMode) {
        viewState.mode = m
        saveViewState()
        applyViewState()
        list.relayout()
        ribbon.refresh()
        status.needsDisplay = true
        afterCommand()
    }

    func sortBy(_ key: SortKey, toggle: Bool) {
        if viewState.sortKey == key && toggle { viewState.ascending.toggle() }
        else { viewState.sortKey = key; viewState.ascending = !(key == .date || key == .size || key == .created) }
        saveViewState()
        applyItems()
        listC.header.needsDisplay = true
    }

    func setGroup(_ g: GroupKey) {
        viewState.groupBy = g
        saveViewState()
        collapsedGroups = []
        applyItems()
    }

    func showSortMenu(anchor: NSView) {
        MenuView.show(sortMenuItems(), below: anchor, minWidth: 160)
    }

    func sortMenuItems() -> [MenuItem] {
        var items = SortKey.allCases.filter { $0 != .folder || location.isSearch }.map { k in
            MenuItem(k.title, checked: viewState.sortKey == k, radio: true) { [weak self] in self?.sortBy(k, toggle: false) }
        }
        items.append(.separator)
        items.append(MenuItem(L("递增(A)"), checked: viewState.ascending, radio: true) { [weak self] in self?.viewState.ascending = true; self?.saveViewState(); self?.applyItems() })
        items.append(MenuItem(L("递减(D)"), checked: !viewState.ascending, radio: true) { [weak self] in self?.viewState.ascending = false; self?.saveViewState(); self?.applyItems() })
        return items
    }

    func groupMenuItems() -> [MenuItem] {
        var items = GroupKey.allCases.filter { $0 != .none }.map { g in
            MenuItem(g.title, checked: viewState.groupBy == g, radio: true) { [weak self] in self?.setGroup(g) }
        }
        items.append(.separator)
        items.append(MenuItem(L("(无)(N)"), checked: viewState.groupBy == .none, radio: true) { [weak self] in self?.setGroup(.none) })
        return items
    }

    func showGroupMenu(anchor: NSView) { MenuView.show(groupMenuItems(), below: anchor, minWidth: 160) }

    func columnMenuItems() -> [MenuItem] {
        var items = SortKey.allCases.map { k in
            MenuItem(k.title, enabled: k != .name, checked: viewState.columns.contains(k)) { [weak self] in self?.toggleColumn(k) }
        }
        items.append(.separator)
        items.append(MenuItem(L("将所有列调整为合适的大小"), icon: "cmdSizeColumns") { [weak self] in self?.autoSizeAllColumns() })
        return items
    }

    func showAddColumnsMenu(anchor: NSView) { MenuView.show(columnMenuItems(), below: anchor, minWidth: 160) }
    func showColumnsMenu(event: NSEvent) { MenuView.show(columnMenuItems(), for: event) }

    func toggleColumn(_ k: SortKey) {
        if let i = viewState.columns.firstIndex(of: k) { viewState.columns.remove(at: i) } else { viewState.columns.append(k) }
        saveViewState()
        applyViewState()
        list.relayout()
    }

    func saveColumnWidths() {
        var w = s.columnWidths
        for c in list.columns { w[c.key.rawValue] = c.width }
        s.columnWidths = w
    }

    func autoSizeColumn(_ i: Int) {
        guard i < list.columns.count else { return }
        let key = list.columns[i].key
        var maxW = key.title.width() + 24
        for it in list.items.prefix(3000) {
            let v: String
            switch key {
            case .name: v = it.name
            case .date: v = Fmt.date(it.modified)
            case .type: v = it.typeName
            case .size: v = it.isDir ? "" : Fmt.kb(it.size)
            case .created: v = Fmt.date(it.created)
            case .folder: v = it.parentPath
            }
            maxW = max(maxW, v.width() + (key == .name ? 50 + (list.showCheckboxes ? 19 : 0) : 16))
        }
        list.columns[i].width = min(maxW, 800)
        list.relayout()
        listC.header.needsDisplay = true
        saveColumnWidths()
    }

    func autoSizeAllColumns() {
        for i in list.columns.indices { autoSizeColumn(i) }
    }

    func togglePane(preview: Bool) {
        if preview {
            s.previewPane.toggle()
            if s.previewPane { s.detailsPane = false }
        } else {
            s.detailsPane.toggle()
            if s.detailsPane { s.previewPane = false }
        }
        layoutChrome()
        selectionChanged()
    }

    func showNavPaneMenu(anchor: NSView) {
        MenuView.show([
            MenuItem(L("导航窗格(N)"), checked: s.navPane) { Settings.shared.navPane.toggle() },
            MenuItem(L("展开到打开的文件夹(E)"), checked: s.expandToOpenFolder) { Settings.shared.expandToOpenFolder.toggle() },
            MenuItem(L("显示所有文件夹(F)"), enabled: false),
            MenuItem(L("显示库(L)"), enabled: false),
        ], below: anchor, minWidth: 180)
    }

    func showFolderOptions() {
        FolderOptionsDialog(parent: window).show()
        afterCommand()
    }

    func showHelp() {
        let text = Lang.isEnglish ? """
        WinFinder — manage files on your Mac with the Windows 10 File Explorer interface

        Common shortcuts (⌘ and Ctrl both work):
        ⌘C / ⌘X / ⌘V   Copy / Cut / Paste
        ⌘Z / ⌘Y   Undo / Redo
        ⌘⇧N   New folder       F2   Rename
        Delete(fn+⌫) / ⌘⌫   Move to Recycle Bin     ⇧Delete   Delete permanently
        Enter   Open       Backspace   Back
        ⌥← / ⌥→ / ⌥↑   Back / Forward / Up
        ⌘L / F4   Address bar     ⌘F / F3   Search
        ⌥Enter / ⌘I   Properties     Space   Quick Look
        ⌘⇧1–8   Change view
        """ : """
        WinFinder —— 在 Mac 上用 Windows 10 资源管理器的界面管理文件

        常用快捷键（⌘ 与 Ctrl 均可）:
        ⌘C / ⌘X / ⌘V   复制 / 剪切 / 粘贴
        ⌘Z / ⌘Y   撤销 / 重做
        ⌘⇧N   新建文件夹       F2   重命名
        Delete(fn+⌫) / ⌘⌫   删除到回收站     ⇧Delete   永久删除
        Enter   打开       Backspace   返回
        ⌥← / ⌥→ / ⌥↑   返回 / 前进 / 上一级
        ⌘L / F4   地址栏     ⌘F / F3   搜索
        ⌥Enter / ⌘I   属性     空格   快速预览
        ⌘⇧1–8   切换视图
        """
        _ = MessageBox.run(L("文件资源管理器 帮助"), text, icon: .info, parent: window)
    }

    // MARK: search

    func search(_ q: String) {
        let scope: Location
        if case .search(let sc, _) = location { scope = sc } else { scope = location }
        let target = Location.search(scope: scope, query: q)
        if location.isSearch {
            location = target
            load()
            updateChrome()
        } else {
            navigate(to: target)
        }
    }

    func rescope(_ scope: Location) {
        guard case .search(_, let q) = location else { return }
        location = .search(scope: scope, query: q)
        load()
        updateChrome()
    }

    func stopSearch() {
        searchTask?.cancel()
        addressBar.addr.searching = false
        list.emptyText = L("没有与搜索条件匹配的项。")
        list.needsDisplay = true
    }

    func endSearch() {
        guard case .search(let scope, _) = location else { return }
        searchTask?.cancel()
        searchTask = nil
        addressBar.addr.searching = false
        addressBar.search.field.stringValue = ""
        // return to where the search started without adding a new history step
        location = scope
        viewState = s.viewState(for: scope)
        load()
        updateChrome()
    }

    // MARK: menus

    func showContextMenu(onItems: Bool, event: NSEvent) {
        var items: [MenuItem] = []
        if onItems {
            let sl = sel
            let first = sl[0]
            let allDirs = sl.allSatisfy { $0.isDir }
            items.append(MenuItem(L("打开(O)"), bold: true) { [weak self] in self?.openSelection() })
            if allDirs {
                items.append(MenuItem(L("在新窗口中打开(E)")) { sl.forEach { AppDelegate.shared.newWindow(at: .folder($0.url)) } })
                if sl.allSatisfy({ $0.volume == nil }) {
                    if sl.count == 1 && s.isPinned(first.url) {
                        items.append(MenuItem(L("从“快速访问”取消固定"), icon: "cmdPin") { Settings.shared.unpin(first.url) })
                    } else {
                        items.append(MenuItem(L("固定到“快速访问”"), icon: "cmdPin") { sl.forEach { Settings.shared.pin($0.url) } })
                    }
                }
                if sl.count == 1 { items.append(MenuItem(L("在终端中打开"), icon: "cmdTerminal") { [weak self] in self?.openTerminal(at: first.url) }) }
            } else if sl.count == 1 {
                if first.ext.lowercased() == "zip" {
                    items.append(MenuItem(L("全部解压缩(T)..."), icon: "cmdExtract") { [weak self] in self?.cmdExtract(first) })
                }
                if canEdit { items.append(MenuItem(L("编辑(E)")) { [weak self] in self?.cmdEdit() }) }
                items.append(MenuItem(L("打开方式(H)"), submenu: { [weak self] in self?.openWithItems(first) ?? [] }))
            }
            if first.volume != nil {
                items.append(.separator)
                items.append(MenuItem(L("属性(R)")) { [weak self] in self?.cmdProperties() })
                MenuView.show(items, for: event)
                return
            }
            items.append(.separator)
            items.append(MenuItem(L("共享"), icon: "cmdShare@16") { [weak self] in
                guard let self else { return }
                let p = NSSharingServicePicker(items: sl.map { $0.url })
                let pt = self.list.convert(event.locationInWindow, from: nil)
                p.show(relativeTo: NSRect(origin: pt, size: NSSize(width: 1, height: 1)), of: self.list, preferredEdge: .maxY)
            })
            items.append(MenuItem(L("发送到(N)"), submenu: { [weak self] in
                guard let self else { return [] }
                return [
                    MenuItem(L("压缩(zipped)文件夹"), icon: "zip") { [weak self] in self?.cmdZip() },
                    MenuItem(L("桌面快捷方式"), icon: "desktop") { sl.forEach { _ = try? FileOps.shared.makeShortcut(to: $0.url, in: Places.desktop) } },
                    MenuItem(L("邮件收件人"), icon: "cmdEmail") { [weak self] in self?.cmdService(.composeEmail) },
                    MenuItem(L("隔空投送"), icon: "cmdAirDrop") { [weak self] in self?.cmdService(.sendViaAirDrop) },
                    MenuItem(L("文档"), icon: "folderDocuments") { [weak self] in self?.transfer(sl.map { $0.url }, to: Places.documents, kind: .copy) },
                ]
            }))
            items.append(.separator)
            items.append(MenuItem(L("剪切(T)"), shortcut: "⌘X") { [weak self] in self?.cmdCopy(cut: true) })
            items.append(MenuItem(L("复制(C)"), shortcut: "⌘C") { [weak self] in self?.cmdCopy(cut: false) })
            if allDirs && sl.count == 1 && FileClipboard.shared.hasFiles {
                items.append(MenuItem(L("粘贴(P)"), shortcut: "⌘V") { [weak self] in
                    let (urls, cut) = FileClipboard.shared.read()
                    self?.transfer(urls, to: first.url, kind: cut ? .move : .copy)
                    if cut { FileClipboard.shared.clearCut() }
                })
            }
            items.append(.separator)
            items.append(MenuItem(L("创建快捷方式(S)")) { [weak self] in
                guard let self, let dir = self.location.url else { return }
                let made = sl.compactMap { try? FileOps.shared.makeShortcut(to: $0.url, in: dir) }
                self.refresh(select: made)
            })
            items.append(MenuItem(L("删除(D)"), icon: "cmdDelete") { [weak self] in self?.cmdDelete(permanent: false) })
            items.append(MenuItem(L("重命名(M)"), shortcut: "F2") { [weak self] in self?.cmdRename() })
            items.append(.separator)
            items.append(MenuItem(L("属性(R)"), shortcut: "⌘I") { [weak self] in self?.cmdProperties() })
        } else {
            items.append(MenuItem(L("查看(V)"), submenu: { [weak self] in
                guard let self else { return [] }
                return ViewMode.allCases.map { m in MenuItem(m.title, icon: m.icon, checked: self.viewState.mode == m, radio: true) { [weak self] in self?.setViewMode(m) } }
            }))
            if location != .thisPC && location != .quickAccess {
                items.append(MenuItem(L("排序方式(O)"), submenu: { [weak self] in self?.sortMenuItems() ?? [] }))
                items.append(MenuItem(L("分组依据(P)"), submenu: { [weak self] in self?.groupMenuItems() ?? [] }))
            }
            items.append(MenuItem(L("刷新(E)"), shortcut: "F5") { [weak self] in self?.refresh() })
            items.append(.separator)
            if location == .thisPC {
                items.append(MenuItem(L("映射网络驱动器(N)...")) { [weak self] in self?.cmdConnectServer() })
                items.append(MenuItem(L("添加一个网络位置(L)")) { [weak self] in self?.cmdConnectServer() })
            } else if inFolder {
                items.append(MenuItem(L("粘贴(P)"), enabled: canPaste, shortcut: "⌘V") { [weak self] in self?.cmdPaste() })
                items.append(MenuItem(L("粘贴快捷方式(S)"), enabled: canPaste) { [weak self] in self?.cmdPasteShortcut() })
                let um = FileOps.shared.undo
                if um.canUndo {
                    items.append(MenuItem(Lf("撤销 %@(U)", "\(um.undoActionName)"), shortcut: "⌘Z") { [weak self] in self?.cmdUndo() })
                }
                items.append(.separator)
                items.append(MenuItem(L("在终端中打开"), icon: "cmdTerminal") { [weak self] in self?.openTerminal(at: nil) })
                items.append(.separator)
                items.append(MenuItem(L("新建(W)"), submenu: { [weak self] in self?.newItemMenuItems() ?? [] }))
            }
            items.append(.separator)
            items.append(MenuItem(L("属性(R)")) { [weak self] in self?.cmdProperties() })
        }
        MenuView.show(items, for: event)
    }

    func showNavMenu(_ node: TreeNode, event: NSEvent, tree: NavTreeView) {
        var items: [MenuItem] = []
        if node.expandable {
            items.append(MenuItem(node.expanded ? L("折叠") : L("展开"), bold: true) { tree.toggle(node) })
        }
        items.append(MenuItem(L("在新窗口中打开(E)")) { AppDelegate.shared.newWindow(at: node.location) })
        if let u = node.location.url {
            if s.isPinned(u) {
                items.append(MenuItem(L("从“快速访问”取消固定"), icon: "cmdPin") { Settings.shared.unpin(u) })
            } else {
                items.append(MenuItem(L("固定到“快速访问”"), icon: "cmdPin") { Settings.shared.pin(u) })
            }
            items.append(MenuItem(L("在终端中打开"), icon: "cmdTerminal") { [weak self] in self?.openTerminal(at: u) })
            items.append(.separator)
            items.append(MenuItem(L("复制路径")) { FileClipboard.shared.writeText("\"\(u.path)\"") })
            if FileClipboard.shared.hasFiles {
                items.append(MenuItem(L("粘贴(P)")) { [weak self] in
                    let (urls, cut) = FileClipboard.shared.read()
                    self?.transfer(urls, to: u, kind: cut ? .move : .copy)
                })
            }
            items.append(.separator)
            items.append(MenuItem(L("属性(R)")) { [weak self] in
                guard let self else { return }
                PropertiesDialog(items: [FileItem(url: u, showExt: true)], parent: self.window, controller: self).show()
            })
        } else if node.location == .thisPC {
            items.append(.separator)
            items.append(MenuItem(L("映射网络驱动器(N)...")) { [weak self] in self?.cmdConnectServer() })
            items.append(MenuItem(L("属性(R)")) { Self.openApp("/System/Applications/Utilities/System Information.app") })
        }
        MenuView.show(items, for: event)
    }

    func showCrumbMenu(index: Int, hidden: [Crumb], anchor: NSView, x: CGFloat, onClose: @escaping () -> Void) {
        var items: [MenuItem] = []
        if index < 0 {
            for c in hidden { items.append(MenuItem(c.title, icon: c.location.iconName) { [weak self] in self?.navigate(to: c.location) }) }
            if !hidden.isEmpty { items.append(.separator) }
            var roots: [Location] = [.quickAccess]
            if let ic = Places.iCloud { roots.append(.folder(ic)) }
            roots += [.thisPC, .folder(Places.desktop), .network, .folder(Places.trash)]
            for r in roots {
                items.append(MenuItem(r == .folder(Places.trash) ? L("回收站") : r.title, icon: r.iconName) { [weak self] in self?.navigate(to: r) })
            }
        } else {
            let cs = addressBar.addr.crumbs
            let loc = cs[index].location
            let next = index + 1 < cs.count ? cs[index + 1].location : nil
            var children: [Location] = []
            switch loc {
            case .quickAccess: children = s.pins.map { .folder($0) }
            case .thisPC: children = Places.specials.map { .folder($0.url) } + Places.volumes().map { .folder($0.url) }
            case .network: children = Places.volumes().filter { !$0.isLocal }.map { .folder($0.url) }
            case .folder(let u): children = DirLoader.subfolders(u, showHidden: s.showHidden).map { .folder($0) }
            case .search: children = []
            }
            for c in children {
                items.append(MenuItem(c.title, icon: c.iconName, bold: next.map { $0 == c } ?? false) { [weak self] in self?.navigate(to: c) })
            }
            if items.isEmpty { items.append(MenuItem(L("(空)"), enabled: false)) }
        }
        let p = anchor.window!.convertPoint(toScreen: anchor.convert(NSPoint(x: x, y: anchor.bounds.maxY), to: nil))
        MenuView.show(items, at: p, in: window, minWidth: 180, onDismiss: onClose)
    }

    func showAddressHistory(anchor: NSView) {
        var items: [MenuItem] = []
        var seen = Set<String>()
        for t in s.typedPaths where seen.insert(t).inserted {
            items.append(MenuItem(t) { [weak self] in self?.navigate(text: t) })
        }
        for l in backStack.reversed() where seen.insert(l.title).inserted {
            items.append(MenuItem(l.title, icon: l.iconName) { [weak self] in self?.navigate(to: l) })
        }
        if items.isEmpty { items.append(MenuItem(L("(无历史记录)"), enabled: false)) }
        MenuView.show(Array(items.prefix(20)), below: anchor, minWidth: anchor.bounds.width)
    }

    func showRecentLocations(anchor: NSView) {
        var items: [MenuItem] = []
        let fw = Array(fwdStack.enumerated())
        for (i, l) in fw where true {
            items.append(MenuItem(l.title, icon: l.iconName) { [weak self] in self?.jumpForward(fw.count - i) })
        }
        items.append(MenuItem(location.title, icon: location.iconName, checked: true) { })
        for (i, l) in backStack.reversed().enumerated() {
            items.append(MenuItem(l.title, icon: l.iconName) { [weak self] in self?.jumpBack(i + 1) })
        }
        MenuView.show(Array(items.prefix(25)), below: anchor, minWidth: 200)
    }

    private func jumpBack(_ n: Int) {
        var target = location
        for _ in 0..<n { if let p = backStack.popLast() { fwdStack.append(target); target = p } }
        navigate(to: target, addHistory: false)
    }
    private func jumpForward(_ n: Int) {
        var target = location
        for _ in 0..<n { if let p = fwdStack.popLast() { backStack.append(target); target = p } }
        navigate(to: target, addHistory: false)
    }

    func showFileMenu(anchor: NSView, tabRect: NSRect) {
        let v = FileMenuView(ctrl: self)
        let p = anchor.window!.convertPoint(toScreen: anchor.convert(NSPoint(x: 0, y: tabRect.maxY), to: nil))
        PopupManager.shared.dismissAll()
        let panel = PopupManager.shared.push(v, at: NSPoint(x: p.x, y: p.y - v.frame.height), parent: window)
        v.panel = panel
    }

    func showQATMenu(anchor: NSView) {
        MenuView.show([
            MenuItem(L("撤销"), icon: "cmdUndo", enabled: FileOps.shared.undo.canUndo) { [weak self] in self?.cmdUndo() },
            MenuItem(L("重做"), enabled: FileOps.shared.undo.canRedo) { [weak self] in self?.cmdRedo() },
            MenuItem(L("删除"), icon: "cmdDelete", enabled: realSel) { [weak self] in self?.cmdDelete(permanent: false) },
            MenuItem(L("属性"), icon: "cmdProperties", checked: true) { [weak self] in self?.cmdProperties() },
            MenuItem(L("新建文件夹"), icon: "cmdNewFolder", checked: true) { [weak self] in self?.cmdNewFolder() },
            MenuItem(L("重命名"), icon: "cmdRename", enabled: realSel) { [weak self] in self?.cmdRename() },
            .separator,
            MenuItem(s.ribbonMinimized ? L("展开功能区(N)") : L("最小化功能区(N)")) { [weak self] in self?.toggleRibbon() },
        ], below: anchor, minWidth: 200)
    }

    func showSystemMenu(event: NSEvent) {
        MenuView.show([
            MenuItem(L("还原(R)"), enabled: isMaximized) { [weak self] in self?.toggleMaximize() },
            MenuItem(L("移动(M)"), enabled: false),
            MenuItem(L("大小(S)"), enabled: false),
            MenuItem(L("最小化(N)")) { [weak self] in self?.window.miniaturize(nil) },
            MenuItem(L("最大化(X)"), enabled: !isMaximized) { [weak self] in self?.toggleMaximize() },
            .separator,
            MenuItem(L("关闭(C)"), bold: true, shortcut: "⌘W") { [weak self] in self?.closeWindow() },
        ], for: event)
    }

    // MARK: window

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

    func closeWindow() {
        window.close()
    }

    func windowWillClose(_ notification: Notification) {
        searchTask?.cancel()
        side.teardown()
        onClose?(self)
    }

    func windowDidResize(_ notification: Notification) {
        if isMaximized, let vf = window.screen?.visibleFrame, window.frame != vf, !window.inLiveResize {
            // moved/resized by system (e.g. dragged) -> no longer maximized
        }
    }

    func windowDidBecomeKey(_ notification: Notification) { redrawActiveState() }
    func windowDidResignKey(_ notification: Notification) { redrawActiveState() }
    private func redrawActiveState() {
        titleBar.needsDisplay = true
        root.border.needsDisplay = true
        list.needsDisplay = true
        nav.needsDisplay = true
    }

    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? { FileOps.shared.undo }

    // MARK: keyboard

    func handleKey(_ e: NSEvent) -> Bool { false }

    func handleGlobalKey(_ e: NSEvent) -> Bool {
        if PopupManager.shared.isActive { return false }
        let fr = window.firstResponder
        let editingText = fr is NSTextView
        let flags = e.modifierFlags.intersection([.command, .control, .option, .shift])
        let cmd = flags.contains(.command) || flags.contains(.control)
        let shift = flags.contains(.shift)
        let opt = flags.contains(.option)
        let ch = e.charactersIgnoringModifiers?.lowercased() ?? ""
        let code = e.keyCode
        if code == 53 && flags == [.control, .shift] { AppDelegate.shared.openTaskManager(); return true }
        if editingText {
            if cmd && ch == "w" { closeWindow(); return true }
            return false
        }
        let listFocused = fr === list
        switch code {
        case 120: cmdRename(); return true                       // F2
        case 96: refresh(); return true                           // F5
        case 99: window.makeFirstResponder(addressBar.search.field); return true // F3
        case 118: addressBar.addr.beginEditing(); return true     // F4
        case 103: toggleMaximize(); return true                   // F11
        default: break
        }
        if cmd {
            if shift {
                switch ch {
                case "n": cmdNewFolder(); return true
                case ".", ">": s.showHidden.toggle(); return true
                default: break
                }
                if let d = Int(e.charactersIgnoringModifiers ?? "") ?? ["!": 1, "@": 2, "#": 3, "$": 4, "%": 5, "^": 6, "&": 7, "*": 8][e.charactersIgnoringModifiers ?? ""], (1...8).contains(d) {
                    setViewMode(ViewMode(rawValue: d - 1)!)
                    return true
                }
            }
            switch code {
            case 126: goUp(); return true
            case 125: openSelection(); return true
            case 51: cmdDelete(permanent: opt); return true
            case 123: goBack(); return true
            case 124: goForward(); return true
            default: break
            }
            switch ch {
            case "c": cmdCopy(cut: false); return true
            case "x": cmdCopy(cut: true); return true
            case "v": cmdPaste(); return true
            case "a": list.selectAll(); window.makeFirstResponder(list); return true
            case "z": shift ? cmdRedo() : cmdUndo(); return true
            case "y": cmdRedo(); return true
            case "n": AppDelegate.shared.newWindow(at: location); return true
            case "w": closeWindow(); return true
            case "f", "e": window.makeFirstResponder(addressBar.search.field); return true
            case "l": addressBar.addr.beginEditing(); return true
            case "r": refresh(); return true
            case "i": cmdProperties(); return true
            case "o": openSelection(); return true
            case "[": goBack(); return true
            case "]": goForward(); return true
            case "m": window.miniaturize(nil); return true
            case "q": return false
            default: return false
            }
        }
        if opt && !cmd {
            switch code {
            case 123: goBack(); return true
            case 124: goForward(); return true
            case 126: goUp(); return true
            case 36, 76: cmdProperties(); return true
            default: break
            }
            if ch == "d" { addressBar.addr.beginEditing(); return true }
        }
        if flags.subtracting(.shift).isEmpty {
            switch code {
            case 36, 76:
                if listFocused && list.isRenaming == false { openSelection(); return true }
            case 51:
                if listFocused || fr === nav { goBack(); return true }
            case 117:
                if listFocused { cmdDelete(permanent: shift); return true }
            case 49:
                if listFocused && !shift { toggleQuickLook(); return true }
            case 53:
                if listFocused { FileClipboard.shared.clearCut(); return true }
            default: break
            }
        }
        return false
    }

    func toggleQuickLook() {
        guard !sel.isEmpty else { return }
        let p = QLPreviewPanel.shared()!
        if p.isVisible { p.orderOut(nil) } else { p.makeKeyAndOrderFront(nil) }
    }
}

// MARK: - File menu (blue "文件" tab)

final class FileMenuView: FlippedView {
    weak var ctrl: ExplorerWindowController?
    weak var panel: PopupPanel?
    private var hover = -1 { didSet { if oldValue != hover { needsDisplay = true } } }
    private var area: NSTrackingArea?
    private let left: [(String, String, Bool)] = [(L("打开新窗口(N)"), "cmdNewWindow", true), (L("打开终端(R)"), "cmdTerminal", true), (L("更改文件夹和搜索选项(O)"), "cmdFolderOptions", false), (L("帮助(H)"), "cmdHelp", true), (L("关闭(C)"), "cmdClose", false)]
    private var places: [URL] = []
    private let leftW: CGFloat = Lang.isEnglish ? 276 : 220

    init(ctrl: ExplorerWindowController) {
        self.ctrl = ctrl
        super.init(frame: NSRect(x: 0, y: 0, width: Lang.isEnglish ? 616 : 560, height: 330))
        var seen = Set<String>()
        places = (Settings.shared.pins + Settings.shared.frequentFolders(limit: 10)).filter { seen.insert($0.path).inserted }.prefix(10).map { $0 }
    }
    required init?(coder: NSCoder) { fatalError() }

    private func leftRect(_ i: Int) -> NSRect { NSRect(x: 4, y: 6 + CGFloat(i) * 46, width: leftW - 8, height: 44) }
    private func placeRect(_ i: Int) -> NSRect { NSRect(x: leftW + 8, y: 34 + CGFloat(i) * 28, width: bounds.width - leftW - 16, height: 26) }

    override func draw(_ dirtyRect: NSRect) {
        fillRect(bounds, W10.bg)
        fillRect(NSRect(x: 0, y: 0, width: leftW, height: bounds.height), W10.detailsLeft)
        vline(leftW, 0, bounds.height, W10.ribbonBorder)
        for (i, it) in left.enumerated() {
            let r = leftRect(i)
            if hover == i { drawHighlight(r, fill: W10.hoverFill, border: W10.hoverBorder) }
            Icons.img(it.1, 32).drawW10(in: NSRect(x: r.minX + 6, y: r.minY + 6, width: 32, height: 32))
            it.0.draw(in: NSRect(x: r.minX + 48, y: r.minY, width: r.width - 64, height: r.height))
            if it.2 { Glyph.chevron(NSRect(x: r.maxX - 16, y: r.minY, width: 12, height: r.height), dir: "r", color: W10.glyph, size: 3.5, width: 1) }
        }
        L("常用位置").draw(in: NSRect(x: leftW + 12, y: 6, width: 200, height: 22), font: W10.font(12, .semibold), color: W10.text)
        hline(leftW + 12, bounds.width - 12, 29, W10.ribbonBorder)
        for (i, u) in places.enumerated() {
            let r = placeRect(i)
            if hover == 100 + i { drawHighlight(r, fill: W10.hoverFill, border: W10.hoverBorder) }
            "\(i + 1)".draw(in: NSRect(x: r.minX + 4, y: r.minY, width: 16, height: r.height), color: W10.textGray)
            Places.displayName(u).draw(in: NSRect(x: r.minX + 24, y: r.minY, width: r.width - 56, height: r.height))
            if Settings.shared.isPinned(u) { Icons.img("cmdPin", 16).drawW10(in: NSRect(x: r.maxX - 22, y: r.minY + 5, width: 16, height: 16), alpha: 0.8) }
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

    private func hit(_ p: NSPoint) -> Int {
        if let i = left.indices.first(where: { leftRect($0).contains(p) }) { return i }
        if let i = places.indices.first(where: { placeRect($0).contains(p) }) { return 100 + i }
        return -1
    }

    override func mouseMoved(with event: NSEvent) { hover = hit(convert(event.locationInWindow, from: nil)) }
    override func mouseExited(with event: NSEvent) { hover = -1 }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {
        let h = hit(convert(event.locationInWindow, from: nil))
        guard h >= 0, let ctrl else { return }
        PopupManager.shared.dismissAll()
        switch h {
        case 0: AppDelegate.shared.newWindow(at: ctrl.location)
        case 1: ctrl.openTerminal(at: nil)
        case 2: ctrl.showFolderOptions()
        case 3: ctrl.showHelp()
        case 4: ctrl.closeWindow()
        default: ctrl.navigate(to: .folder(places[h - 100]))
        }
    }
}

// Quick Look support on the list
extension FileListView: QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { selectedItems.count }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        selectedItems[index].url as NSURL
    }
}
