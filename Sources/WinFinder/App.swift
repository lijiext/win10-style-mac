import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    static var shared: AppDelegate!
    private(set) var controllers: [ExplorerWindowController] = []
    private var pendingOpen: [URL] = []
    private var launched = false

    var current: ExplorerWindowController? {
        if let w = NSApp.keyWindow as? ExplorerWindow { return w.ctrl }
        if let w = NSApp.mainWindow as? ExplorerWindow { return w.ctrl }
        return controllers.last
    }

    /// The same binary runs as the task manager when bundled as one (or with --taskmgr).
    static let isTaskManager: Bool = Bundle.main.bundleIdentifier == "com.win10style.taskmanager" || CommandLine.arguments.contains("--taskmgr")

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppTheme.start()
        let args = CommandLine.arguments
        if AppDelegate.isTaskManager {
            NSApp.applicationIconImage = Icons.img("tmAppIcon", 512)
            buildTaskManagerMenu()
            if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
                Snapshot.runTaskManager(args: args, out: args[i + 1])
                return
            }
            if let i = args.firstIndex(of: "--export-icon"), i + 1 < args.count {
                Snapshot.exportIcon(dir: args[i + 1], name: "tmAppIcon")
                exit(0)
            }
            TaskManagerController.showShared()
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        buildMenu()
        NSApp.applicationIconImage = Icons.img("appIcon", 512)
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            Snapshot.run(args: args, out: args[i + 1])
            return
        }
        if let i = args.firstIndex(of: "--export-icon"), i + 1 < args.count {
            Snapshot.exportIcon(dir: args[i + 1])
            exit(0)
        }
        launched = true
        if args.contains("--open-taskmgr") { openTaskManager() }   // used to test the nested task manager
        if pendingOpen.isEmpty {
            newWindow(at: nil)
        } else {
            open(pendingOpen)
            pendingOpen = []
        }
        NSApp.activate(ignoringOtherApps: true)
        Permissions.askAtLaunchIfNeeded(parent: current?.window)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if AppDelegate.isTaskManager { return }
        if launched { open(urls) } else { pendingOpen += urls }
    }

    func openURLs(_ urls: [URL]) { open(urls) }

    func applicationWillTerminate(_ notification: Notification) { TMSampler.shared.stop() }

    /// Ctrl+Shift+Esc: launch the bundled task manager app, or show it in-process.
    @objc func openTaskManager() {
        if let tm = AppLinks.taskManager {
            NSWorkspace.shared.openApplication(at: tm, configuration: NSWorkspace.OpenConfiguration())
        } else {
            TaskManagerController.showShared()
        }
    }

    private func open(_ urls: [URL]) {
        for u in urls {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: u.path, isDirectory: &isDir) else { continue }
            let isPkg = (try? u.resourceValues(forKeys: [.isPackageKey]).isPackage) ?? false
            if isDir.boolValue && !isPkg {
                newWindow(at: .folder(u))
            } else {
                let c = newWindow(at: .folder(u.deletingLastPathComponent()))
                c.list.select(urls: [u])
            }
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    @discardableResult
    func newWindow(at loc: Location?) -> ExplorerWindowController {
        var frame: NSRect?
        if let cur = current?.window.frame {
            frame = cur.offsetBy(dx: 26, dy: -26)
        }
        let c = ExplorerWindowController(location: loc, frame: frame)
        c.onClose = { [weak self] ctrl in
            DispatchQueue.main.async { self?.controllers.removeAll { $0 === ctrl } }
        }
        controllers.append(c)
        c.show()
        return c
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if AppDelegate.isTaskManager { TaskManagerController.showShared(); return true }
        if controllers.isEmpty || !flag { newWindow(at: nil) }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        if AppDelegate.isTaskManager { return nil }
        let m = NSMenu()
        m.addItem(withTitle: L("新建窗口"), action: #selector(newWindowAction(_:)), keyEquivalent: "")
        // The task manager has no icon of its own in /Applications: it lives inside this app.
        m.addItem(withTitle: L("任务管理器"), action: #selector(openTaskManager), keyEquivalent: "")
        return m
    }

    // MARK: menu

    @objc func newWindowAction(_ sender: Any?) { newWindow(at: current?.location) }
    @objc func permissionsAction(_ sender: Any?) { PermissionsDialog(parent: current?.window).show() }
    @objc func aboutAction(_ sender: Any?) {
        _ = MessageBox.run(L("关于 WinFinder"), L("WinFinder 1.4\n\n一个 Windows 10 风格的 macOS 文件管理器。\n界面图标为原创绘制，与 Microsoft 无关。"), icon: .info, parent: current?.window)
    }
    @objc func folderOptionsAction(_ sender: Any?) {
        FolderOptionsDialog(parent: current?.window).show()
    }

    private func buildMenu() {
        let main = NSMenu()
        func sub(_ title: String, _ items: [NSMenuItem]) {
            let it = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let m = NSMenu(title: title)
            items.forEach { m.addItem($0) }
            it.submenu = m
            main.addItem(it)
        }
        func item(_ t: String, _ a: Selector?, _ k: String = "", _ mods: NSEvent.ModifierFlags = .command, tag: Int = 0, target: AnyObject? = nil) -> NSMenuItem {
            let i = NSMenuItem(title: t, action: a, keyEquivalent: k)
            i.keyEquivalentModifierMask = mods
            i.tag = tag
            i.target = target
            return i
        }
        let up = String(Character(UnicodeScalar(NSUpArrowFunctionKey)!))
        let down = String(Character(UnicodeScalar(NSDownArrowFunctionKey)!))
        let bs = String(Character(UnicodeScalar(8)))
        sub(L("WinFinder"), [
            item(L("关于 WinFinder"), #selector(aboutAction(_:)), target: self),
            item(L("权限..."), #selector(permissionsAction(_:)), target: self),
            .separator(),
            item(L("文件夹选项..."), #selector(folderOptionsAction(_:)), ",", target: self),
            .separator(),
            item(L("隐藏 WinFinder"), #selector(NSApplication.hide(_:)), "h"),
            item(L("隐藏其他"), #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item(L("显示全部"), #selector(NSApplication.unhideAllApplications(_:))),
            .separator(),
            item(L("退出 WinFinder"), #selector(NSApplication.terminate(_:)), "q"),
        ])
        sub(L("文件"), [
            item(L("新建窗口"), #selector(newWindowAction(_:)), "n", target: self),
            item(L("新建文件夹"), #selector(ExplorerWindowController.newFolderAction(_:)), "n", [.command, .shift]),
            .separator(),
            item(L("打开"), #selector(ExplorerWindowController.openAction(_:)), down),
            item(L("属性"), #selector(ExplorerWindowController.propertiesAction(_:)), "i"),
            .separator(),
            item(L("关闭窗口"), #selector(ExplorerWindowController.closeWindowAction(_:)), "w"),
        ])
        sub(L("编辑"), [
            item(L("撤销"), #selector(ExplorerWindowController.undoAction(_:)), "z"),
            item(L("重做"), #selector(ExplorerWindowController.redoAction(_:)), "z", [.command, .shift]),
            .separator(),
            item(L("剪切"), #selector(NSText.cut(_:)), "x"),
            item(L("复制"), #selector(NSText.copy(_:)), "c"),
            item(L("粘贴"), #selector(NSText.paste(_:)), "v"),
            item(L("删除"), #selector(ExplorerWindowController.deleteAction(_:)), bs),
            item(L("全选"), #selector(NSText.selectAll(_:)), "a"),
        ])
        var viewItems = ViewMode.allCases.map { m in
            item(m.title, #selector(ExplorerWindowController.viewModeAction(_:)), "\(m.rawValue + 1)", [.command, .shift], tag: m.rawValue)
        }
        viewItems += [
            .separator(),
            item(L("显示/隐藏 隐藏的项目"), #selector(ExplorerWindowController.toggleHiddenAction(_:)), ".", [.command, .shift]),
            item(L("显示/隐藏 文件扩展名"), #selector(ExplorerWindowController.toggleExtAction(_:))),
            item(L("预览窗格"), #selector(ExplorerWindowController.previewPaneAction(_:)), "p", [.command, .option]),
            .separator(),
            {
                let it = NSMenuItem(title: L("应用模式"), action: nil, keyEquivalent: "")
                let m = NSMenu(title: L("应用模式"))
                for (i, mode) in AppMode.allCases.enumerated() {
                    m.addItem(item(mode == .system ? L("跟随系统") : (mode == .light ? L("亮色") : L("暗色")), #selector(appModeAction(_:)), mode == .dark ? "d" : "", [.command, .option], tag: i, target: self))
                }
                it.submenu = m
                return it
            }(),
            Lang.menuItem(),
            .separator(),
            item(L("刷新"), #selector(ExplorerWindowController.refreshAction(_:)), "r"),
        ]
        sub(L("查看"), viewItems)
        sub(L("前往"), [
            item(L("返回"), #selector(ExplorerWindowController.goBackAction(_:)), "["),
            item(L("前进"), #selector(ExplorerWindowController.goForwardAction(_:)), "]"),
            item(L("上一级"), #selector(ExplorerWindowController.goUpAction(_:)), up),
            .separator(),
            item(L("快速访问"), #selector(ExplorerWindowController.goPlaceAction(_:)), tag: 0),
            item(L("此电脑"), #selector(ExplorerWindowController.goPlaceAction(_:)), tag: 1),
            item(L("桌面"), #selector(ExplorerWindowController.goPlaceAction(_:)), "d", [.command, .shift], tag: 2),
            item(L("文档"), #selector(ExplorerWindowController.goPlaceAction(_:)), "o", [.command, .shift], tag: 3),
            item(L("下载"), #selector(ExplorerWindowController.goPlaceAction(_:)), "l", [.command, .option], tag: 4),
            item(L("应用程序"), #selector(ExplorerWindowController.goPlaceAction(_:)), "a", [.command, .shift], tag: 5),
            item(L("回收站"), #selector(ExplorerWindowController.goPlaceAction(_:)), tag: 6),
            .separator(),
            item(L("前往文件夹..."), #selector(ExplorerWindowController.goToFolderAction(_:)), "g", [.command, .shift]),
        ])
        let winMenu = NSMenu(title: L("窗口"))
        winMenu.addItem(item(L("最小化"), #selector(ExplorerWindowController.minimizeAction(_:)), "m"))
        winMenu.addItem(item(L("最大化/还原"), #selector(ExplorerWindowController.zoomAction(_:))))
        winMenu.addItem(.separator())
        winMenu.addItem(item(L("任务管理器"), #selector(openTaskManager), "\u{1b}", [.control, .shift], target: self))
        let wi = NSMenuItem(title: L("窗口"), action: nil, keyEquivalent: "")
        wi.submenu = winMenu
        main.addItem(wi)
        NSApp.windowsMenu = winMenu
        sub(L("帮助"), [item(L("键盘快捷方式"), #selector(ExplorerWindowController.helpAction(_:)), "?")])
        NSApp.mainMenu = main
    }
}

extension AppDelegate: NSMenuItemValidation {
    @objc func appModeAction(_ sender: NSMenuItem) {
        AppTheme.apply(AppMode.allCases[sender.tag])
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(appModeAction(_:)) {
            item.state = Settings.shared.appMode == AppMode.allCases[item.tag] ? .on : .off
        }
        return true
    }
}

// Responder-chain actions (the controller is the window delegate, so it receives them).
extension ExplorerWindowController {
    @objc func copy(_ sender: Any?) { cmdCopy(cut: false) }
    @objc func cut(_ sender: Any?) { cmdCopy(cut: true) }
    @objc func paste(_ sender: Any?) { cmdPaste() }
    @objc func selectAll(_ sender: Any?) { list.selectAll(); focusList() }
    @objc func deleteAction(_ sender: Any?) { cmdDelete(permanent: false) }
    @objc func newFolderAction(_ sender: Any?) { cmdNewFolder() }
    @objc func openAction(_ sender: Any?) { openSelection() }
    @objc func propertiesAction(_ sender: Any?) { cmdProperties() }
    @objc func closeWindowAction(_ sender: Any?) { closeWindow() }
    @objc func undoAction(_ sender: Any?) { cmdUndo() }
    @objc func redoAction(_ sender: Any?) { cmdRedo() }
    @objc func viewModeAction(_ sender: NSMenuItem) { setViewMode(ViewMode(rawValue: sender.tag) ?? .details) }
    @objc func toggleHiddenAction(_ sender: Any?) { Settings.shared.showHidden.toggle() }
    @objc func toggleExtAction(_ sender: Any?) { Settings.shared.showExtensions.toggle() }
    @objc func previewPaneAction(_ sender: Any?) { togglePane(preview: true) }
    @objc func refreshAction(_ sender: Any?) { refresh() }
    @objc func goBackAction(_ sender: Any?) { goBack() }
    @objc func goForwardAction(_ sender: Any?) { goForward() }
    @objc func goUpAction(_ sender: Any?) { goUp() }
    @objc func goToFolderAction(_ sender: Any?) { addressBar.addr.beginEditing() }
    @objc func minimizeAction(_ sender: Any?) { window.miniaturize(nil) }
    @objc func zoomAction(_ sender: Any?) { toggleMaximize() }
    @objc func helpAction(_ sender: Any?) { showHelp() }
    @objc func goPlaceAction(_ sender: NSMenuItem) {
        let locs: [Location] = [.quickAccess, .thisPC, .folder(Places.desktop), .folder(Places.documents), .folder(Places.downloads), .folder(Places.applications), .folder(Places.trash)]
        if sender.tag < locs.count { navigate(to: locs[sender.tag]) }
    }
}

// MARK: - Snapshot / icon export (used for automated visual checks and packaging)

enum Snapshot {
    static func render(_ view: NSView, to path: String) {
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    static func arg(_ args: [String], _ k: String) -> String? {
        guard let i = args.firstIndex(of: k), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    static func run(args: [String], out: String) {
        var loc: Location = .quickAccess
        if let p = arg(args, "--path") {
            switch p {
            case "pc": loc = .thisPC
            case "qa": loc = .quickAccess
            case "net": loc = .network
            default: loc = .folder(URL(fileURLWithPath: (p as NSString).expandingTildeInPath))
            }
        }
        if let demo = Places.demoHome {
            // Demo screenshots: pins point into the demo home, and no history of the real user shows.
            let d = UserDefaults.standard
            var vol = d.volatileDomain(forName: UserDefaults.argumentDomain)
            vol["pins"] = ["Desktop", "Downloads", "Documents", "Pictures"].map { demo.appendingPathComponent($0).path }
            vol["visits"] = [String: Int]()
            vol["recentFiles"] = [String]()
            vol["typedPaths"] = [String]()
            vol["viewStates"] = [String: Any]()
            vol["columnWidths"] = [String: Double]()
            d.setVolatileDomain(vol, forName: UserDefaults.argumentDomain)
        }
        let w = CGFloat(Double(arg(args, "--w") ?? "") ?? 1180)
        let h = CGFloat(Double(arg(args, "--h") ?? "") ?? 760)
        if args.contains("--dark") { AppTheme.apply(.dark, save: false) }
        if args.contains("--light") { AppTheme.apply(.light, save: false) }
        let c = ExplorerWindowController(location: loc, frame: NSRect(x: 100, y: 100, width: w, height: h))
        c.window.orderFront(nil)
        if let m = arg(args, "--mode"), let mi = Int(m), let vm = ViewMode(rawValue: mi) { c.setViewMode(vm) }
        if let t = arg(args, "--tab"), let i = c.ribbon.tabs.firstIndex(where: { $0.title == t }) {
            c.ribbon.selectedTab = i
            c.ribbon.rebuildBody()
        }
        if let g = arg(args, "--group"), let gk = GroupKey(rawValue: g) { c.setGroup(gk) }
        if let q = arg(args, "--search") { c.search(q) }
        let delay = Double(arg(args, "--delay") ?? "") ?? 1.2
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            if let sname = arg(args, "--select") {
                let names = sname.split(separator: ",").map(String.init)
                let urls = c.list.items.filter { names.contains($0.fileName) || names.contains($0.name) }.map { $0.url }
                c.list.select(urls: urls)
                c.window.makeFirstResponder(c.list)
            }
            if args.contains("--rename"), let f = c.list.selected.min() { c.list.beginRename(f) }
            if args.contains("--switch-dark") { AppTheme.apply(.dark, save: false) }
            c.root.needsDisplay = true
            render(c.root, to: out)
            if let menu = arg(args, "--menu") {
                let ev = NSEvent.mouseEvent(with: .rightMouseDown, location: NSPoint(x: 600, y: 300), modifierFlags: [], timestamp: 0, windowNumber: c.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
                switch menu {
                case "item": c.showContextMenu(onItems: !c.list.selected.isEmpty, event: ev)
                case "bg": c.showContextMenu(onItems: false, event: ev)
                case "file": c.showFileMenu(anchor: c.ribbon, tabRect: NSRect(x: 0, y: 0, width: 56, height: 24))
                case "crumb": c.showCrumbMenu(index: 0, hidden: [], anchor: c.addressBar.addr, x: 40) {}
                default: break
                }
                if let p = PopupManager.shared.panels.last?.contentView {
                    render(p, to: out.replacingOccurrences(of: ".png", with: "-menu.png"))
                }
            }
            if let dlg = arg(args, "--dialog") {
                var d: W10Dialog?
                switch dlg {
                case "props": d = PropertiesDialog(items: c.list.selectedItems.isEmpty ? [FileItem(url: Places.documents, showExt: true)] : c.list.selectedItems, parent: c.window, controller: c)
                case "drive": d = PropertiesDialog(items: [FileItem(volume: Places.volumes()[0])], parent: c.window, controller: c)
                case "options": d = FolderOptionsDialog(parent: c.window, tab: Int(arg(args, "--opttab") ?? "") ?? 0)
                case "trash": d = ConfirmDeleteDialog(items: c.list.selectedItems.isEmpty ? [FileItem(url: Places.documents, showExt: true)] : c.list.selectedItems, permanent: false, parent: c.window)
                case "openwith":
                    if let f = c.list.selectedItems.first { d = OpenWithDialog(files: [f.url], mode: .open, parent: c.window) }
                case "msg": d = MessageBox(title: L("重命名"), message: L("如果改变文件扩展名，可能会导致文件不可用。\n\n确实要更改吗?"), icon: .warning, buttons: [L("是(Y)"), L("否(N)")], defaultIndex: 1, parent: c.window)
                case "conflict": d = ConflictDialog(name: L("报告.docx"), srcName: L("下载"), dstName: L("文档"), remaining: 3, kind: .copy, parent: c.window)
                case "delete": d = ConfirmDeleteDialog(items: c.list.selectedItems.isEmpty ? [FileItem(url: Places.documents, showExt: true)] : c.list.selectedItems, parent: c.window)
                case "progress":
                    let job = TransferJob(kind: .copy)
                    job.totalItems = 12; job.doneItems = 4; job.totalBytes = 1_200_000_000; job.doneBytes = 410_000_000; job.scanning = false
                    job.srcName = L("下载"); job.dstName = L("文档"); job.currentName = "IMG_2024.MOV"
                    d = ProgressDialog(job: job, parent: c.window)
                default: break
                }
                if let d {
                    d.window.orderFront(nil)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                        render(d.window.contentView!, to: out.replacingOccurrences(of: ".png", with: "-dialog.png"))
                        exit(0)
                    }
                    return
                }
            }
            exit(0)
        }
    }

    static func exportIcon(dir: String, name: String = "appIcon") {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let sizes: [(String, CGFloat)] = [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)]
        for (file, px) in sizes {
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(px), pixelsHigh: Int(px), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            rep.size = NSSize(width: px, height: px)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            // leave Apple-style margin around the squircle
            let inset = px * 0.09
            Icons.img(name, px - 2 * inset).draw(in: NSRect(x: inset, y: inset, width: px - 2 * inset, height: px - 2 * inset))
            NSGraphicsContext.restoreGraphicsState()
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/icon_\(file).png"))
        }
    }
}

// MARK: - Task manager menu bar

/// NSMenuItem that runs a closure and refreshes its check state when shown.
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void
    var isOn: (() -> Bool)?

    init(_ title: String, key: String = "", mods: NSEvent.ModifierFlags = .command, isOn: (() -> Bool)? = nil, handler: @escaping () -> Void) {
        self.handler = handler
        self.isOn = isOn
        super.init(title: title, action: #selector(fire), keyEquivalent: key)
        keyEquivalentModifierMask = mods
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { handler() }
}

final class MenuStateUpdater: NSObject, NSMenuDelegate {
    static let shared = MenuStateUpdater()
    func menuNeedsUpdate(_ menu: NSMenu) {
        for it in menu.items {
            if let c = it as? ClosureMenuItem, let f = c.isOn { c.state = f() ? .on : .off }
        }
    }
}

extension AppDelegate {
    func buildTaskManagerMenu() {
        let main = NSMenu()
        func sub(_ title: String, _ items: [NSMenuItem]) {
            let m = NSMenu(title: title)
            m.delegate = MenuStateUpdater.shared
            items.forEach { m.addItem($0) }
            let it = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            it.submenu = m
            main.addItem(it)
        }
        func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
            let m = NSMenu(title: title)
            m.delegate = MenuStateUpdater.shared
            items.forEach { m.addItem($0) }
            let it = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            it.submenu = m
            return it
        }
        var tm: TaskManagerController? { TaskManagerController.shared }
        let name = L("WinFinder 任务管理器")
        let hideOthers = NSMenuItem(title: L("隐藏其他"), action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        sub(name, [
            ClosureMenuItem(Lf("关于 %@", "\(name)")) {
                _ = MessageBox.run(Lf("关于 %@", "\(name)"), Lf("%@ 1.4\n\n在 Mac 上使用 Windows 10“任务管理器”界面查看进程和系统性能。\n界面图标为原创绘制，与 Microsoft 无关。", "\(name)"), icon: .info, parent: tm?.window)
            },
            .separator(),
            NSMenuItem(title: Lf("隐藏 %@", "\(name)"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"),
            hideOthers,
            NSMenuItem(title: L("显示全部"), action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: ""),
            .separator(),
            NSMenuItem(title: Lf("退出 %@", "\(name)"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"),
        ])
        sub(L("文件"), [
            ClosureMenuItem(L("运行新任务..."), key: "n") { tm?.runNewTask() },
            .separator(),
            ClosureMenuItem(L("关闭窗口"), key: "w") { tm?.window.close() },
        ])
        sub(L("编辑"), [
            NSMenuItem(title: L("剪切"), action: #selector(NSText.cut(_:)), keyEquivalent: "x"),
            NSMenuItem(title: L("复制"), action: #selector(NSText.copy(_:)), keyEquivalent: "c"),
            NSMenuItem(title: L("粘贴"), action: #selector(NSText.paste(_:)), keyEquivalent: "v"),
            NSMenuItem(title: L("全选"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"),
        ])
        sub(L("选项"), [
            ClosureMenuItem(L("置于顶层"), isOn: { tm?.alwaysOnTop ?? false }) { tm?.alwaysOnTop.toggle() },
            ClosureMenuItem(L("使用时最小化"), isOn: { tm?.minimizeOnUse ?? false }) { tm?.minimizeOnUse.toggle() },
            ClosureMenuItem(L("显示完整帐户名称"), isOn: { tm?.fullNames ?? false }) { tm?.fullNames.toggle(); tm?.refresh() },
        ])
        var viewItems: [NSMenuItem] = [
            ClosureMenuItem(L("立即刷新"), key: "r") { tm?.refreshNow() },
            submenu(L("更新速度"), UpdateSpeed.allCases.map { sp in
                ClosureMenuItem(sp.title, isOn: { TMSampler.shared.speed == sp }) { TMSampler.shared.speed = sp }
            }),
            ClosureMenuItem(L("简略信息/详细信息"), key: "d") { tm?.toggleCompact() },
            .separator(),
        ]
        for (i, t) in TaskManagerController.tabTitles.enumerated() {
            viewItems.append(ClosureMenuItem(t, key: "\(i + 1)", isOn: { tm?.compact == false && tm?.tab == i }) {
                if tm?.compact == true { tm?.toggleCompact() }
                tm?.selectTab(i)
            })
        }
        viewItems.append(.separator())
        viewItems.append(submenu(L("应用模式"), AppMode.allCases.map { mode in
            ClosureMenuItem(mode == .system ? L("跟随系统") : (mode == .light ? L("亮色") : L("暗色")), isOn: { Settings.shared.appMode == mode }) { AppTheme.apply(mode) }
        }))
        viewItems.append(Lang.menuItem())
        sub(L("查看"), viewItems)
        let winMenu = NSMenu(title: L("窗口"))
        winMenu.addItem(NSMenuItem(title: L("最小化"), action: #selector(NSWindow.miniaturize(_:)), keyEquivalent: "m"))
        let wi = NSMenuItem(title: L("窗口"), action: nil, keyEquivalent: "")
        wi.submenu = winMenu
        main.addItem(wi)
        NSApp.windowsMenu = winMenu
        NSApp.mainMenu = main
    }
}

extension Snapshot {
    /// Headless render of the task manager: --tab N --compact --perf cpu|mem|disk|net|gpu --logical --menu file|options|view|row --select text --expand text --dialog run
    static func runTaskManager(args: [String], out: String) {
        if args.contains("--dark") { AppTheme.apply(.dark, save: false) }
        if args.contains("--light") { AppTheme.apply(.light, save: false) }
        // Per-process argument domain: parallel snapshot runs must not race on shared defaults.
        let d = UserDefaults.standard
        var vol = d.volatileDomain(forName: UserDefaults.argumentDomain)
        vol["tm.compact"] = args.contains("--compact")
        vol["tm.defaultTab"] = Int(arg(args, "--tab") ?? "0") ?? 0
        vol["tm.cpuLogical"] = args.contains("--logical")
        d.setVolatileDomain(vol, forName: UserDefaults.argumentDomain)
        let w = CGFloat(Double(arg(args, "--w") ?? "") ?? (args.contains("--compact") ? 380 : 820))
        let h = CGFloat(Double(arg(args, "--h") ?? "") ?? (args.contains("--compact") ? 380 : 700))
        let c = TaskManagerController()
        TaskManagerController.shared = c
        c.window.setFrame(NSRect(x: 100, y: 100, width: w, height: h), display: true)
        c.window.orderFront(nil)
        if let p = arg(args, "--perf") {
            let s = TMSampler.shared
            switch p {
            case "mem": c.perfSide.selected = .mem
            case "disk": c.perfSide.selected = .disk(0)
            case "net": if !s.adapters.isEmpty { c.perfSide.selected = .net(0) }
            case "gpu": c.perfSide.selected = .gpu
            default: c.perfSide.selected = .cpu
            }
        }
        let delay = Double(arg(args, "--delay") ?? "") ?? 3.3
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            let table: TMTable? = c.compact ? c.compactTable : [0: c.procTable, 3: c.startupTable, 4: c.usersTable, 5: c.detailsTable, 6: c.servicesTable, 2: c.historyTable][c.tab]
            if let e = arg(args, "--expand"), let t = table, let r = t.rows.first(where: { ($0.cells["name"] ?? "").contains(e) && $0.expandable }) {
                t.onToggle?(r)
            }
            if let sel = arg(args, "--select"), let t = table, let r = t.rows.first(where: { !$0.isGroup && ($0.cells["name"] ?? "").contains(sel) }) {
                t.select(r.id)
                t.focus()
            }
            c.window.makeKey()
            c.refresh()
            c.root.needsDisplay = true
            render(c.root, to: out)
            if let m = arg(args, "--menu") {
                switch m {
                case "file": c.menuStrip.openMenu(0)
                case "options": c.menuStrip.openMenu(1)
                case "view": c.menuStrip.openMenu(2)
                default:
                    if let t = table, let r = t.selectedRow {
                        let ev = NSEvent.mouseEvent(with: .rightMouseDown, location: NSPoint(x: 300, y: 300), modifierFlags: [], timestamp: 0, windowNumber: c.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
                        t.onMenu?(r, ev)
                    }
                }
                if let p = PopupManager.shared.panels.first?.contentView {
                    render(p, to: out.replacingOccurrences(of: ".png", with: "-menu.png"))
                }
            }
            if arg(args, "--dialog") == "run" {
                let dlg = TMRunDialog(parent: c.window)
                dlg.window.orderFront(nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    render(dlg.window.contentView!, to: out.replacingOccurrences(of: ".png", with: "-dialog.png"))
                    exit(0)
                }
                return
            }
            exit(0)
        }
    }
}

/// Where the two apps live. The task manager ships inside the file manager:
/// WinFinder.app/Contents/Helpers/WinFinder 任务管理器.app
enum AppLinks {
    static let fileManagerName = "WinFinder.app"
    static let taskManagerName = "WinFinder 任务管理器.app"

    private static func exists(_ u: URL) -> Bool { FileManager.default.fileExists(atPath: u.path) }

    static var fileManager: URL? {
        let me = Bundle.main.bundleURL
        guard AppDelegate.isTaskManager else { return me.pathExtension == "app" ? me : nil }
        let outer = me.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        if outer.pathExtension == "app", exists(outer) { return outer }
        let sibling = me.deletingLastPathComponent().appendingPathComponent(fileManagerName)
        if exists(sibling) { return sibling }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.win10style.filemanager")
    }

    static var taskManager: URL? {
        let me = Bundle.main.bundleURL
        if AppDelegate.isTaskManager { return me.pathExtension == "app" ? me : nil }
        let nested = me.appendingPathComponent("Contents/Helpers").appendingPathComponent(taskManagerName)
        if exists(nested) { return nested }
        let sibling = me.deletingLastPathComponent().appendingPathComponent(taskManagerName)
        if exists(sibling) { return sibling }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.win10style.taskmanager")
    }
}
