import AppKit
import UniformTypeIdentifiers

// MARK: - Terminal for "Open in Terminal"

enum TerminalApps {
    /// Terminals WinFinder knows. `cwdArgs` is for apps that don't accept a folder as a document and
    /// instead take the working directory on their command line.
    private struct Known { let id: String; let name: String; let cwdArgs: ((String) -> [String])? }
    private static let known: [Known] = [
        Known(id: "com.apple.Terminal", name: L("终端"), cwdArgs: nil),
        Known(id: "com.googlecode.iterm2", name: "iTerm2", cwdArgs: nil),
        Known(id: "com.mitchellh.ghostty", name: "Ghostty", cwdArgs: nil),
        Known(id: "dev.warp.Warp-Stable", name: "Warp", cwdArgs: nil),
        Known(id: "net.kovidgoyal.kitty", name: "kitty", cwdArgs: { ["--directory", $0] }),
        Known(id: "org.alacritty", name: "Alacritty", cwdArgs: { ["--working-directory", $0] }),
        Known(id: "com.github.wez.wezterm", name: "WezTerm", cwdArgs: { ["start", "--cwd", $0] }),
    ]
    static let systemTerminal = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")

    /// Known terminals that are installed, plus `extra` (a custom choice) when it isn't one of them.
    static func installed(including extra: URL? = nil) -> [(name: String, url: URL)] {
        var out: [(String, URL)] = known.compactMap { k in
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: k.id).map { (k.name, $0) }
        }
        if let e = extra, !out.contains(where: { $0.1.standardizedFileURL == e.standardizedFileURL }) {
            out.append((name(of: e), e))
        }
        return out
    }

    static func name(of app: URL) -> String {
        if let id = Bundle(url: app)?.bundleIdentifier, let k = known.first(where: { $0.id == id }) { return k.name }
        return FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: "")
    }

    /// The chosen terminal, or Terminal when none is chosen or the chosen one was removed.
    static var current: URL {
        if let p = Settings.shared.terminalApp, FileManager.default.fileExists(atPath: p) { return URL(fileURLWithPath: p) }
        return systemTerminal
    }

    static func open(folder: URL, parent: NSWindow?) {
        let app = current
        let report: (Error?) -> Void = { err in
            guard let err else { return }
            DispatchQueue.main.async {
                _ = MessageBox.run(L("在终端中打开"), Lf("无法用 %@ 打开此文件夹:\n%@", name(of: app), err.localizedDescription), icon: .error, parent: parent)
            }
        }
        let id = Bundle(url: app)?.bundleIdentifier
        if !acceptsFolders(app), let args = known.first(where: { $0.id == id })?.cwdArgs {
            let c = NSWorkspace.OpenConfiguration()
            c.arguments = args(folder.path)
            c.createsNewApplicationInstance = true
            NSWorkspace.shared.openApplication(at: app, configuration: c) { _, e in report(e) }
        } else {
            // Terminal, iTerm2 and most others open a folder handed to them in a new window there.
            NSWorkspace.shared.open([folder], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) { _, e in report(e) }
        }
    }

    /// Whether the app's Info.plist says it opens folders as documents.
    private static func acceptsFolders(_ app: URL) -> Bool {
        guard let types = Bundle(url: app)?.infoDictionary?["CFBundleDocumentTypes"] as? [[String: Any]] else { return false }
        return types.contains { t in
            let uti = t["LSItemContentTypes"] as? [String] ?? []
            let os = t["CFBundleTypeOSTypes"] as? [String] ?? []
            return uti.contains { ["public.folder", "public.directory", "public.item"].contains($0) } || os.contains("fold") || os.contains("****")
        }
    }
}

// MARK: - Open with / change the default app

enum OpenWithMode {
    case open            // open the files now, optionally make the app the default
    case changeDefault   // only change the default app for this file type
}

/// Win10 "How do you want to open this file?": candidate apps, "Look for another app on this Mac",
/// and "Always use this app to open .ext files".
final class OpenWithDialog: W10Dialog {
    private let files: [URL]
    private let mode: OpenWithMode
    private let type: UTType?
    private var apps: [URL] = []
    private var selected = 0 { didSet { rows.forEach { $0.needsDisplay = true } } }
    private var rows: [AppRow] = []
    private var always: Bool
    private let list = FlippedView()
    private let scroll = NSScrollView()
    private let defaultApp: URL?
    var onChanged: (() -> Void)?

    init(files: [URL], mode: OpenWithMode, parent: NSWindow?) {
        self.files = files
        self.mode = mode
        let first = files[0]
        type = (try? first.resourceValues(forKeys: [.contentTypeKey]))?.contentType
        defaultApp = NSWorkspace.shared.urlForApplication(toOpen: first)
        always = mode == .changeDefault
        let W: CGFloat = 400
        super.init(title: mode == .open ? L("打开方式") : L("更改打开方式"), size: NSSize(width: W, height: 420), parent: parent, bodyColor: W10.bg)

        let ext = first.pathExtension.isEmpty ? first.lastPathComponent : "." + first.pathExtension
        let head = Label(mode == .open ? L("你要如何打开这个文件?") : Lf("今后要如何打开 %@ 文件?", ext), frame: NSRect(x: 20, y: 16, width: W - 40, height: 24))
        head.font = W10.font(16)
        body.addSubview(head)

        var cands = NSWorkspace.shared.urlsForApplications(toOpen: first)
        if let d = defaultApp { cands.removeAll { $0 == d }; cands.insert(d, at: 0) }
        var seen = Set<String>()
        apps = cands.filter { seen.insert($0.standardizedFileURL.path).inserted }

        scroll.frame = NSRect(x: 20, y: 52, width: W - 40, height: 240)
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.documentView = list
        body.addSubview(scroll)
        rebuildRows()

        let more = LinkLabel(L("在这台 Mac 上查找其他应用"), frame: NSRect(x: 24, y: 300, width: W - 48, height: 20)) { [weak self] in self?.lookForApp() }
        body.addSubview(more)

        if mode == .open {
            let cb = CheckBox(Lf("始终使用此应用打开 %@ 文件", ext), get: { [weak self] in self?.always ?? false }, set: { [weak self] v in self?.always = v })
            cb.frame = NSRect(x: 20, y: 332, width: W - 40, height: 20)
            body.addSubview(cb)
        }
        addButtons([PushButton(L("确定"), isDefault: true) { [weak self] in self?.confirm() },
                    PushButton(L("取消")) { [weak self] in self?.finish(0) }])
    }

    private func rebuildRows() {
        rows.forEach { $0.removeFromSuperview() }
        rows = []
        let w = scroll.contentSize.width
        for (i, a) in apps.enumerated() {
            let r = AppRow(app: a, isDefault: a == defaultApp, index: i, owner: self)
            r.frame = NSRect(x: 0, y: CGFloat(i) * 36, width: w, height: 36)
            list.addSubview(r)
            rows.append(r)
        }
        list.frame = NSRect(x: 0, y: 0, width: w, height: max(CGFloat(apps.count) * 36, scroll.contentSize.height))
    }

    fileprivate func isSelected(_ i: Int) -> Bool { i == selected }
    fileprivate func select(_ i: Int, confirm: Bool) {
        selected = i
        if confirm { self.confirm() }
    }

    private func lookForApp() {
        let p = NSOpenPanel()
        p.directoryURL = Places.applications
        p.allowedContentTypes = [.application]
        p.prompt = L("选择")
        guard p.runModal() == .OK, let a = p.url else { return }
        if let i = apps.firstIndex(where: { $0.standardizedFileURL == a.standardizedFileURL }) {
            selected = i
        } else {
            apps.append(a)
            rebuildRows()
            selected = apps.count - 1
        }
        rows[selected].scrollToVisible(rows[selected].bounds)
    }

    override func defaultAction() { confirm() }

    private func confirm() {
        guard selected < apps.count else { return }
        let app = apps[selected]
        if always && app != defaultApp {
            guard let t = type else {
                _ = MessageBox.run(title, L("无法确定此文件的类型，不能更改默认应用。"), icon: .error, parent: window)
                return
            }
            NSWorkspace.shared.setDefaultApplication(at: app, toOpen: t) { [weak self] err in
                DispatchQueue.main.async {
                    if let err {
                        _ = MessageBox.run(L("更改打开方式"), Lf("无法更改默认应用:\n%@", err.localizedDescription), icon: .error, parent: self?.window)
                    }
                    self?.onChanged?()
                }
            }
        }
        if mode == .open {
            NSWorkspace.shared.open(files, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        }
        finish(1)
    }

    private var title: String { mode == .open ? L("打开方式") : L("更改打开方式") }
}

private final class AppRow: FlippedView {
    let app: URL
    let isDefault: Bool
    let index: Int
    weak var owner: OpenWithDialog?
    private var hovered = false { didSet { needsDisplay = true } }
    private let icon: NSImage
    private let name: String

    init(app: URL, isDefault: Bool, index: Int, owner: OpenWithDialog) {
        self.app = app
        self.isDefault = isDefault
        self.index = index
        self.owner = owner
        icon = NSWorkspace.shared.icon(forFile: app.path)
        name = FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: "")
        super.init(frame: .zero)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
    }
    required init?(coder: NSCoder) { fatalError() }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    override func mouseDown(with event: NSEvent) { owner?.select(index, confirm: event.clickCount == 2) }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 1, dy: 1)
        if owner?.isSelected(index) == true { drawHighlight(r, fill: W10.selFill, border: W10.selBorder) }
        else if hovered { drawHighlight(r, fill: W10.hoverFill, border: W10.hoverBorder) }
        icon.draw(in: NSRect(x: 8, y: 4, width: 28, height: 28))
        name.draw(in: NSRect(x: 44, y: isDefault ? 2 : 9, width: bounds.width - 52, height: 18), color: W10.text)
        if isDefault {
            L("当前默认").draw(in: NSRect(x: 44, y: 18, width: bounds.width - 52, height: 16), font: W10.font(11), color: W10.textGray)
        }
    }
}

/// Blue text that acts as a link.
private final class LinkLabel: HoverView {
    let text: String
    init(_ text: String, frame: NSRect, action: @escaping () -> Void) {
        self.text = text
        super.init(frame: frame)
        onClick = { _ in action() }
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        text.draw(in: bounds, color: isHovered ? W10.accent.blended(withFraction: 0.3, of: .black) ?? W10.accent : W10.accent)
    }
}
