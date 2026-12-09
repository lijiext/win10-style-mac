import AppKit

/// The macOS permissions WinFinder depends on. Only Full Disk Access is worth asking for: it covers the
/// Desktop, Documents and Downloads folders, removable and network volumes and the Trash, each of which
/// macOS would otherwise ask about one by one. No API can request it; an app can only check whether it
/// has it and send the user to System Settings.
enum Permissions {
    static var hasFullDiskAccess: Bool {
        // The real home, not the demo one: TCC protects the user's own Library.
        let home = FileManager.default.homeDirectoryForCurrentUser
        // Opening the TCC database for reading only succeeds with Full Disk Access. Nothing is read.
        let fd = open(home.appendingPathComponent("Library/Application Support/com.apple.TCC/TCC.db").path, O_RDONLY)
        if fd >= 0 { close(fd); return true }
        if errno != ENOENT { return false }
        // No database to try: fall back on another folder that only Full Disk Access can list.
        return (try? FileManager.default.contentsOfDirectory(atPath: home.appendingPathComponent("Library/Safari").path)) != nil
    }

    static func openFullDiskAccessSettings() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(u)
        }
    }

    /// At launch: asks while access is missing, until the user ticks "don't remind me".
    static func askAtLaunchIfNeeded(parent: NSWindow?) {
        guard !Settings.shared.skipPermissionPrompt, !hasFullDiskAccess else { return }
        PermissionsDialog(parent: parent).show()
    }
}

final class PermissionsDialog: W10Dialog {
    private let statusL = Label("", frame: .zero)
    private let statusIcon = StatusMark()
    private let restartBtn: PushButton
    private var timer: Timer?
    private var granted = Permissions.hasFullDiskAccess

    init(parent: NSWindow?) {
        restartBtn = PushButton(L("重新启动 WinFinder")) { Lang.relaunch() }
        let W: CGFloat = 480
        super.init(title: L("WinFinder 需要的权限"), size: NSSize(width: W, height: 372), parent: parent, bodyColor: W10.bg)

        var y: CGFloat = 18
        let intro = L("WinFinder 是文件管理器，需要读取你 Mac 上的文件。macOS 不允许 App 自行获得下面的权限，需要你在“系统设置”中手动授予。")
        y = addText(intro, y: y, x: 20, width: W - 40, font: W10.ui, color: W10.text) + 16

        // Permission row
        statusIcon.frame = NSRect(x: 20, y: y, width: 20, height: 20)
        body.addSubview(statusIcon)
        let name = Label(L("完全磁盘访问权限"), frame: NSRect(x: 48, y: y + 1, width: 200, height: 18))
        name.font = W10.font(13, .semibold)
        body.addSubview(name)
        statusL.frame = NSRect(x: 48, y: y + 21, width: 200, height: 16)
        body.addSubview(statusL)
        let open = PushButton(L("打开系统设置")) { [weak self] in self?.openSettings() }
        open.frame.origin = NSPoint(x: W - 20 - open.frame.width, y: y + 4)
        body.addSubview(open)
        y += 44
        let why = L("用于浏览回收站、外接磁盘和网络磁盘，并免去 macOS 对桌面、文稿、下载等文件夹逐个弹窗询问。没有它，WinFinder 仍可使用，但这些位置可能无法打开或反复询问。")
        y = addText(why, y: y, x: 48, width: W - 68, font: W10.font(12), color: W10.textGray) + 14

        let steps = L("1. 点“打开系统设置”。\n2. 在列表中打开 WinFinder 的开关。如果列表里没有，点 + 号，在“应用程序”中选择 WinFinder.app。\n3. 授权后重新启动 WinFinder 才会生效。")
        y = addText(steps, y: y, x: 48, width: W - 68, font: W10.font(12), color: W10.text) + 14

        let skip = CheckBox(L("启动时不再提醒"), get: { Settings.shared.skipPermissionPrompt }, set: { Settings.shared.skipPermissionPrompt = $0 })
        skip.frame = NSRect(x: 20, y: y, width: 240, height: 20)
        body.addSubview(skip)

        let close = PushButton(L("稍后"), isDefault: true) { [weak self] in self?.finish(0) }
        addButtons([restartBtn, close])
        restartBtn.isHidden = !granted
        update()
        // System Settings applies the change while WinFinder keeps running, so watch for it.
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.poll() }
    }

    private func addText(_ s: String, y: CGFloat, x: CGFloat, width: CGFloat, font: NSFont, color: NSColor) -> CGFloat {
        let h = s.wrappedHeight(width: width, font: font, maxLines: 10)
        let l = Label(s, frame: NSRect(x: x, y: y, width: width, height: h + 2))
        l.wraps = true
        l.font = font
        l.color = color
        body.addSubview(l)
        return y + h
    }

    private func openSettings() {
        Permissions.openFullDiskAccessSettings()
        restartBtn.isHidden = false   // the grant is often only seen by a fresh process
    }

    private func poll() {
        let now = Permissions.hasFullDiskAccess
        guard now != granted else { return }
        granted = now
        update()
    }

    private func update() {
        statusIcon.ok = granted
        statusL.text = granted ? L("已授予") : L("未授予")
        statusL.color = granted ? NSColor(hex: 0x107C10) : NSColor(hex: 0xC42B1C)
        if granted { restartBtn.isHidden = false }
    }

    override func finish(_ code: Int) {
        timer?.invalidate()
        timer = nil
        super.finish(code)
    }
}

/// Green check when granted, yellow warning otherwise.
private final class StatusMark: FlippedView {
    var ok = false { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 1, dy: 1)
        if ok {
            NSColor(hex: 0x107C10).setFill()
            NSBezierPath(ovalIn: r).fill()
            Glyph.check(r.insetBy(dx: 4, dy: 5), color: .white, width: 2)
        } else {
            let p = NSBezierPath()
            p.move(to: NSPoint(x: r.midX, y: r.minY + 1))
            p.line(to: NSPoint(x: r.maxX, y: r.maxY - 1))
            p.line(to: NSPoint(x: r.minX, y: r.maxY - 1))
            p.close()
            NSColor(hex: 0xFFC83D).setFill()
            p.fill()
            "!".draw(in: NSRect(x: r.minX, y: r.minY + 4, width: r.width, height: r.height - 4), font: W10.font(12, .bold), color: .black, align: .center)
        }
    }
}
