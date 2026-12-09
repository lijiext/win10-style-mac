import AppKit

final class DialogWindow: NSWindow {
    var onEnter: (() -> Void)?
    var onEscape: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onEscape?(); return }
        if event.keyCode == 36 || event.keyCode == 76 { onEnter?(); return }
        super.keyDown(with: event)
    }
    override func cancelOperation(_ sender: Any?) { onEscape?() }
}

/// Title bar of Win10 dialogs: title on the left, close button on the right.
final class DialogTitleBar: FlippedView {
    var title: String { didSet { needsDisplay = true } }
    var icon: NSImage?
    let close = GlyphButton()
    var onClose: (() -> Void)?

    init(title: String) {
        self.title = title
        super.init(frame: .zero)
        close.style = .captionClose
        close.drawGlyph = { r, c in Glyph.cross(r, color: c, size: 5, width: 1) }
        close.onClick = { [weak self] _ in self?.onClose?() }
        addSubview(close)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        close.frame = NSRect(x: bounds.width - 46, y: 0, width: 46, height: bounds.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        fillRect(bounds, W10.chromeBG)
        var x: CGFloat = 10
        if let icon {
            icon.drawW10(in: NSRect(x: 8, y: round((bounds.height - 16) / 2), width: 16, height: 16))
            x = 32
        }
        let active = window?.isKeyWindow ?? true
        title.draw(in: NSRect(x: x, y: 0, width: bounds.width - x - 50, height: bounds.height), color: active ? W10.text : W10.titleInactive)
    }

    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
}

final class BorderOverlay: FlippedView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        // Dark mode: no outline, the window shadow marks the edge.
        if effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua { return }
        let active = window?.isKeyWindow ?? true
        strokeRect(bounds, active ? W10.accent.withAlphaComponent(0.85) : W10.windowBorderInactive)
    }
}

/// Base for all Win10 dialogs.
class W10Dialog: NSObject, NSWindowDelegate {
    let window: DialogWindow
    let titleBar: DialogTitleBar
    let body = FlippedView()
    private let root = FlippedView()
    private let border = BorderOverlay()
    var result = 0
    private var modal = false
    var onClosed: (() -> Void)?
    static var open: [W10Dialog] = []

    init(title: String, size: NSSize, parent: NSWindow?, bodyColor: NSColor = W10.dialogBG) {
        let th: CGFloat = 30
        let frame = NSRect(x: 0, y: 0, width: size.width, height: size.height + th)
        window = DialogWindow(contentRect: frame, styleMask: [.borderless, .miniaturizable], backing: .buffered, defer: false)
        titleBar = DialogTitleBar(title: title)
        super.init()
        window.isReleasedWhenClosed = false
        window.hasShadow = true
        window.backgroundColor = W10.bg
        window.title = title
        window.delegate = self
        root.frame = frame
        window.contentView = root
        titleBar.frame = NSRect(x: 0, y: 0, width: size.width, height: th)
        body.frame = NSRect(x: 0, y: th, width: size.width, height: size.height)
        body.bg = bodyColor
        root.addSubview(titleBar)
        root.addSubview(body)
        border.frame = root.bounds
        root.addSubview(border)
        titleBar.onClose = { [weak self] in self?.cancel() }
        window.onEscape = { [weak self] in self?.cancel() }
        window.onEnter = { [weak self] in self?.defaultAction() }
        if let p = parent {
            let pf = p.frame
            window.setFrameOrigin(NSPoint(x: pf.midX - frame.width / 2, y: pf.midY - frame.height / 2 + 40))
        } else {
            window.center()
        }
    }

    func defaultAction() { finish(1) }
    func cancel() { finish(0) }

    func finish(_ code: Int) {
        result = code
        if modal { NSApp.stopModal() }
        window.orderOut(nil)
        W10Dialog.open.removeAll { $0 === self }
        onClosed?()
    }

    @discardableResult
    func runModal() -> Int {
        modal = true
        window.makeKeyAndOrderFront(nil)
        NSApp.runModal(for: window)
        modal = false
        return result
    }

    func show() {
        W10Dialog.open.append(self)
        window.makeKeyAndOrderFront(nil)
    }

    func windowDidBecomeKey(_ notification: Notification) { titleBar.needsDisplay = true; border.needsDisplay = true }
    func windowDidResignKey(_ notification: Notification) { titleBar.needsDisplay = true; border.needsDisplay = true }

    /// Adds a gray button strip at the bottom of the body and returns it.
    @discardableResult
    func addButtons(_ buttons: [PushButton], stripHeight: CGFloat = 44, strip: Bool = true) -> FlippedView {
        let s = FlippedView(frame: NSRect(x: 0, y: body.bounds.height - stripHeight, width: body.bounds.width, height: stripHeight))
        if strip { s.bg = W10.dialogBG }
        var x = body.bounds.width - 12
        for b in buttons.reversed() {
            x -= b.frame.width
            b.frame.origin = NSPoint(x: x, y: round((stripHeight - b.frame.height) / 2))
            s.addSubview(b)
            x -= 8
        }
        body.addSubview(s)
        return s
    }
}

// MARK: - Message box

enum MsgIcon { case warning, error, question, info, none }

final class MessageBox: W10Dialog {
    let icon: MsgIcon
    let message: String

    init(title: String, message: String, icon: MsgIcon, buttons: [String], defaultIndex: Int = 0, parent: NSWindow?) {
        self.icon = icon
        self.message = message
        let textW: CGFloat = 320
        let th = message.wrappedHeight(width: textW, maxLines: 20)
        let h = max(th, 32) + 40 + 44
        super.init(title: title, size: NSSize(width: textW + 90, height: h), parent: parent, bodyColor: W10.bg)
        let iconView = MsgIconView(icon: icon)
        iconView.frame = NSRect(x: 22, y: 20, width: 32, height: 32)
        body.addSubview(iconView)
        let l = Label(message, frame: NSRect(x: icon == .none ? 22 : 68, y: max(20, 36 - th / 2), width: textW, height: th + 4))
        l.wraps = true
        body.addSubview(l)
        var btns: [PushButton] = []
        for (i, t) in buttons.enumerated() {
            let b = PushButton(t, isDefault: i == defaultIndex) { [weak self] in self?.finish(i + 1) }
            btns.append(b)
        }
        addButtons(btns)
        self.defIdx = defaultIndex
    }
    private var defIdx = 0

    override func defaultAction() { finish(defIdx + 1) }

    /// Returns index of pressed button (0-based) or -1 when closed.
    static func run(_ title: String, _ message: String, icon: MsgIcon = .info, buttons: [String] = [L("确定")], defaultIndex: Int = 0, parent: NSWindow?) -> Int {
        let m = MessageBox(title: title, message: message, icon: icon, buttons: buttons, defaultIndex: defaultIndex, parent: parent)
        return m.runModal() - 1
    }
}

final class MsgIconView: FlippedView {
    let icon: MsgIcon
    init(icon: MsgIcon) { self.icon = icon; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 1, dy: 1)
        switch icon {
        case .warning:
            let p = NSBezierPath()
            p.move(to: NSPoint(x: r.midX, y: r.minY + 1))
            p.line(to: NSPoint(x: r.maxX, y: r.maxY - 2))
            p.line(to: NSPoint(x: r.minX, y: r.maxY - 2))
            p.close()
            NSColor(hex: 0xFFC83D).setFill(); p.fill()
            "!".draw(in: NSRect(x: r.minX, y: r.minY + 8, width: r.width, height: r.height - 8), font: W10.font(18, .bold), color: .black, align: .center)
        case .error:
            let c = NSBezierPath(ovalIn: r)
            NSColor(hex: 0xE81123).setFill(); c.fill()
            Glyph.cross(r, color: .white, size: 7, width: 2.4)
        case .question, .info:
            let c = NSBezierPath(ovalIn: r)
            W10.accent.setFill(); c.fill()
            (icon == .question ? "?" : "i").draw(in: r, font: W10.font(19, .bold), color: .white, align: .center)
        case .none: break
        }
    }
}

// MARK: - Input box

final class InputBox: W10Dialog {
    let box = TextBox()
    init(title: String, prompt: String, value: String, parent: NSWindow?) {
        super.init(title: title, size: NSSize(width: 420, height: 150), parent: parent, bodyColor: W10.bg)
        let l = Label(prompt, frame: NSRect(x: 20, y: 16, width: 380, height: 36))
        l.wraps = true
        body.addSubview(l)
        box.frame = NSRect(x: 20, y: 58, width: 380, height: 24)
        box.string = value
        box.onCommit = { [weak self] _ in self?.finish(1) }
        body.addSubview(box)
        addButtons([PushButton(L("确定"), isDefault: true) { [weak self] in self?.finish(1) },
                    PushButton(L("取消")) { [weak self] in self?.finish(0) }])
    }

    static func run(_ title: String, prompt: String, value: String = "", parent: NSWindow?) -> String? {
        let d = InputBox(title: title, prompt: prompt, value: value, parent: parent)
        d.window.makeKeyAndOrderFront(nil)
        d.window.makeFirstResponder(d.box.field)
        return d.runModal() == 1 ? d.box.string : nil
    }
}

// MARK: - Permanent delete confirmation

final class ConfirmDeleteDialog: W10Dialog {
    private let permanent: Bool

    /// `permanent: false` asks before moving to the Recycle Bin. For a permanent delete "No" is the default
    /// button, so a stray Return never deletes anything.
    init(items: [FileItem], permanent: Bool = true, parent: NSWindow?) {
        self.permanent = permanent
        let single = items.count == 1
        super.init(title: single ? (items[0].isDir ? L("删除文件夹") : L("删除文件")) : L("删除多个项目"), size: NSSize(width: 440, height: single ? 190 : 120), parent: parent, bodyColor: W10.bg)
        let iconView = MsgIconView(icon: .warning)
        iconView.frame = NSRect(x: 20, y: 20, width: 32, height: 32)
        body.addSubview(iconView)
        let q: String
        if permanent {
            q = single ? (items[0].isDir ? L("你确定要永久删除此文件夹吗?") : L("你确定要永久删除此文件吗?")) : Lf("你确定要永久删除这 %@ 项吗?", "\(items.count)")
        } else {
            q = single ? (items[0].isDir ? L("确实要把此文件夹放入回收站吗?") : L("确实要把此文件放入回收站吗?")) : Lf("确实要将这 %@ 项移动到回收站吗?", "\(items.count)")
        }
        body.addSubview(Label(q, frame: NSRect(x: 66, y: 26, width: 360, height: 20)))
        if single {
            let it = items[0]
            let iv = ImageBox(image: it.icon(48))
            iv.frame = NSRect(x: 66, y: 58, width: 48, height: 48)
            body.addSubview(iv)
            var lines = [it.name, Lf("类型: %@", "\(it.typeName)")]
            if let s = it.size { lines.append(Lf("大小: %@", "\(Fmt.size(s))")) }
            if let m = it.modified { lines.append(Lf("修改日期: %@", "\(Fmt.date(m))")) }
            for (i, t) in lines.enumerated() {
                body.addSubview(Label(t, frame: NSRect(x: 124, y: 56 + CGFloat(i) * 18, width: 300, height: 18)))
            }
        }
        addButtons([PushButton(L("是(Y)"), isDefault: !permanent) { [weak self] in self?.finish(1) },
                    PushButton(L("否(N)"), isDefault: permanent) { [weak self] in self?.finish(0) }])
    }

    override func defaultAction() { finish(permanent ? 0 : 1) }
}

final class ImageBox: FlippedView {
    var image: NSImage? { didSet { needsDisplay = true } }
    init(image: NSImage?) { self.image = image; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        guard let image else { return }
        let s = image.size
        let k = min(bounds.width / max(s.width, 1), bounds.height / max(s.height, 1), 1e6)
        let sz = NSSize(width: s.width * k, height: s.height * k)
        image.drawW10(in: bounds.centered(size: sz))
    }
}

// MARK: - Progress dialog

final class ProgressDialog: W10Dialog {
    let job: TransferJob
    private let header = Label("")
    private let percent = Label("")
    private let bar = ProgressBar()
    private let nameL = Label("")
    private let timeL = Label("")
    private let leftL = Label("")
    private var timer: Timer?

    init(job: TransferJob, parent: NSWindow?) {
        self.job = job
        super.init(title: "", size: NSSize(width: 440, height: 176), parent: parent, bodyColor: W10.bg)
        header.frame = NSRect(x: 18, y: 12, width: 404, height: 20)
        percent.frame = NSRect(x: 18, y: 38, width: 404, height: 26)
        percent.font = W10.font(16)
        percent.color = W10.groupHeaderText
        bar.frame = NSRect(x: 18, y: 72, width: 370, height: 20)
        let cancelB = GlyphButton(frame: NSRect(x: 396, y: 70, width: 26, height: 24))
        cancelB.style = .boxed
        cancelB.drawGlyph = { r, c in Glyph.cross(r, color: W10.closeRed, size: 4.5, width: 1.5) }
        cancelB.onClick = { [weak self] _ in self?.job.cancelled = true }
        nameL.frame = NSRect(x: 18, y: 104, width: 404, height: 18)
        timeL.frame = NSRect(x: 18, y: 122, width: 404, height: 18)
        leftL.frame = NSRect(x: 18, y: 140, width: 404, height: 18)
        for v in [header, percent, bar, cancelB, nameL, timeL, leftL] as [NSView] { body.addSubview(v) }
        window.level = .floating
        update()
        timer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in self?.update() }
    }

    override func cancel() { job.cancelled = true }

    func update() {
        let verb = job.kind == .copy ? L("复制§ing") : L("移动§ing")
        let frac = min(1, job.totalBytes > 0 ? Double(job.doneBytes) / Double(job.totalBytes) : (job.totalItems > 0 ? Double(job.doneItems) / Double(job.totalItems) : 0))
        let pct = Int(frac * 100)
        titleBar.title = job.scanning ? L("正在计算...") : Lf("已完成 %@%", "\(pct)")
        header.text = Lf("正在将 %@ 个项目从 %@ %@到 %@", "\(job.totalItems)", "\(job.srcName)", "\(verb)", "\(job.dstName)")
        percent.text = job.scanning ? L("正在计算...") : Lf("已完成 %@%", "\(pct)")
        bar.value = frac
        nameL.text = Lf("名称: %@", "\(job.currentName)")
        let elapsed = Date().timeIntervalSince(job.start)
        let rate = elapsed > 0.5 ? Double(job.doneBytes) / elapsed : 0
        let remain = rate > 0 ? Double(job.totalBytes - job.doneBytes) / rate : .nan
        timeL.text = Lf("剩余时间: %@", "\(job.scanning ? L("正在计算...") : Fmt.duration(remain))")
        leftL.text = Lf("剩余项目: %@ (%@)", "\(max(0, job.totalItems - job.doneItems))", "\(Fmt.size(max(0, job.totalBytes - job.doneBytes)))")
    }

    func close() {
        timer?.invalidate()
        timer = nil
        finish(0)
    }
}

// MARK: - Conflict dialog

enum ConflictChoice { case replace, skip, keepBoth, cancel }

final class ConflictDialog: W10Dialog {
    var choice: ConflictChoice = .cancel
    var applyAll = false

    init(name: String, srcName: String, dstName: String, remaining: Int, kind: TransferKind, parent: NSWindow?) {
        super.init(title: L("替换或跳过文件"), size: NSSize(width: 460, height: 300), parent: parent, bodyColor: W10.bg)
        let verb = kind == .copy ? L("复制§ing") : L("移动§ing")
        body.addSubview(Label(Lf("正在将 %@ 个项目从 %@ %@到 %@", "\(remaining)", "\(srcName)", "\(verb)", "\(dstName)"), frame: NSRect(x: 18, y: 12, width: 424, height: 18)))
        let h = Label(Lf("目标已包含一个名为“%@”的文件", "\(name)"), frame: NSRect(x: 18, y: 38, width: 424, height: 46))
        h.font = W10.font(15)
        h.color = W10.groupHeaderText
        h.wraps = true
        body.addSubview(h)
        let opts: [(String, String, ConflictChoice)] = [("✓", L("替换目标中的文件"), .replace), ("↷", L("跳过该文件"), .skip), ("⧉", L("保留两个文件"), .keepBoth)]
        for (i, o) in opts.enumerated() {
            let row = OptionRow(glyph: o.0, title: o.1)
            row.frame = NSRect(x: 14, y: 94 + CGFloat(i) * 44, width: 432, height: 40)
            row.onClick = { [weak self] _ in self?.choice = o.2; self?.finish(1) }
            body.addSubview(row)
        }
        if remaining > 1 {
            let cb = CheckBox(L("为所有冲突执行此操作"), get: { [weak self] in self?.applyAll ?? false }, set: { [weak self] v in self?.applyAll = v })
            cb.frame.origin = NSPoint(x: 18, y: 236)
            body.addSubview(cb)
        }
        addButtons([PushButton(L("取消")) { [weak self] in self?.finish(0) }], stripHeight: 40)
    }

    override func defaultAction() {}
    override func cancel() { choice = .cancel; finish(0) }
}

final class OptionRow: HoverView {
    let glyph: String
    let title: String
    init(glyph: String, title: String) { self.glyph = glyph; self.title = title; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        if isPressed { drawHighlight(bounds, fill: W10.selFill, border: W10.selBorder) }
        else if isHovered { drawHighlight(bounds, fill: W10.hoverFill, border: W10.hoverBorder) }
        glyph.draw(in: NSRect(x: 8, y: 0, width: 26, height: bounds.height), font: W10.font(17), color: W10.accent, align: .center)
        title.draw(in: NSRect(x: 42, y: 0, width: bounds.width - 50, height: bounds.height), font: W10.font(14), color: W10.groupHeaderText)
    }
}

// MARK: - Tab strip used in property sheets

final class TabStrip: FlippedView {
    var tabs: [String]
    var selected = 0 { didSet { needsDisplay = true; onSelect?(selected) } }
    var onSelect: ((Int) -> Void)?
    init(tabs: [String]) { self.tabs = tabs; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }

    private func rects() -> [NSRect] {
        var x: CGFloat = 0
        // Tabs shrink their padding when the labels (e.g. English) would not fit the strip.
        let text = tabs.reduce(CGFloat(0)) { $0 + $1.width() }
        let pad = bounds.width > 0 ? min(18, max(6, (bounds.width - 1 - text) / CGFloat(max(1, tabs.count)))) : 18
        return tabs.map { t in
            let w = t.width() + pad
            defer { x += w }
            return NSRect(x: x, y: 2, width: w, height: bounds.height - 2)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let rs = rects()
        hline(0, bounds.width, bounds.height - 1, W10.tabStroke)
        for (i, r) in rs.enumerated() {
            var rr = r
            if i == selected { rr = NSRect(x: r.minX, y: 0, width: r.width, height: bounds.height) }
            fillRect(rr, i == selected ? W10.bg : W10.dialogBG)
            W10.tabStroke.setStroke()
            let p = NSBezierPath()
            p.move(to: NSPoint(x: rr.minX + 0.5, y: rr.maxY))
            p.line(to: NSPoint(x: rr.minX + 0.5, y: rr.minY + 0.5))
            p.line(to: NSPoint(x: rr.maxX - 0.5, y: rr.minY + 0.5))
            p.line(to: NSPoint(x: rr.maxX - 0.5, y: rr.maxY))
            p.stroke()
            tabs[i].draw(in: rr, align: .center)
        }
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        for (i, r) in rects().enumerated() where r.contains(p) { selected = i }
    }
}

// MARK: - Properties dialog

final class PropertiesDialog: W10Dialog {
    let items: [FileItem]
    private let page = FlippedView()
    private var nameBox: TextBox?
    private var readOnly = false
    private var hidden = false
    private var sizeL = Label(""), diskL = Label(""), containsL = Label("")
    private var calc: FolderSizeCalc?
    weak var controller: ExplorerWindowController?

    init(items: [FileItem], parent: NSWindow?, controller: ExplorerWindowController?) {
        self.items = items
        self.controller = controller
        let t = items.count == 1 ? Lf("%@ 属性", "\(items[0].name)") : Lf("%@, ... 属性", "\(items[0].name)")
        super.init(title: t, size: NSSize(width: 380, height: 500), parent: parent)
        titleBar.icon = items[0].icon(16)
        let tabs = TabStrip(tabs: items[0].volume != nil ? [L("常规"), L("工具"), L("硬件"), L("共享§tab"), L("安全")] : (items[0].isDir ? [L("常规"), L("共享§tab"), L("安全"), L("以前的版本"), L("自定义")] : [L("常规"), L("安全"), L("详细信息"), L("以前的版本")]))
        tabs.frame = NSRect(x: 8, y: 8, width: 364, height: 22)
        body.addSubview(tabs)
        page.frame = NSRect(x: 8, y: 29, width: 364, height: 420)
        page.bg = W10.bg
        body.addSubview(page)
        let border = FramedBox()
        border.frame = page.frame
        body.addSubview(border)
        tabs.onSelect = { [weak self] i in self?.showTab(i) }
        showTab(0)
        addButtons([PushButton(L("确定"), isDefault: true) { [weak self] in self?.apply(); self?.finish(1) },
                    PushButton(L("取消")) { [weak self] in self?.finish(0) },
                    PushButton(L("应用(A)")) { [weak self] in self?.apply() }], stripHeight: 44, strip: false)
    }

    override func finish(_ code: Int) {
        calc?.cancel()
        super.finish(code)
    }

    private func row(_ y: inout CGFloat, _ k: String, _ v: String, valueLabel: Label? = nil) {
        page.addSubview(Label(k, frame: NSRect(x: 14, y: y, width: 90, height: 18)))
        let l = valueLabel ?? Label(v)
        l.text = v
        l.frame = NSRect(x: 104, y: y, width: 250, height: 18)
        page.addSubview(l)
        y += 22
    }

    private func sep(_ y: inout CGFloat) {
        let s = SeparatorLine(frame: NSRect(x: 14, y: y + 3, width: 336, height: 1))
        page.addSubview(s)
        y += 10
    }

    private func showTab(_ i: Int) {
        page.subviews.forEach { $0.removeFromSuperview() }
        guard i == 0 else {
            let l = Label(L("此选项卡在 macOS 上不可用。"), frame: NSRect(x: 14, y: 16, width: 330, height: 18))
            l.color = W10.textGray
            page.addSubview(l)
            return
        }
        if let v = items[0].volume, items.count == 1 { driveTab(v); return }
        var y: CGFloat = 14
        let first = items[0]
        let iv = ImageBox(image: items.count == 1 ? first.icon(32) : Icons.img("cmdCopy", 32))
        iv.frame = NSRect(x: 14, y: y, width: 32, height: 32)
        page.addSubview(iv)
        if items.count == 1 {
            let nb = TextBox(frame: NSRect(x: 104, y: y + 5, width: 246, height: 22))
            nb.string = first.isDir ? first.fileName : first.fileName
            nb.borderColor = W10.inputBorder
            page.addSubview(nb)
            nameBox = nb
        } else {
            page.addSubview(Label(Lf("%@ 个项目", "\(items.count)"), frame: NSRect(x: 104, y: y + 7, width: 246, height: 18)))
        }
        y += 44
        sep(&y)
        if items.count == 1 {
            let ext = first.ext.isEmpty ? "" : " (.\(first.ext))"
            row(&y, L("文件类型:"), first.isDir ? L("文件夹§type") : first.typeName + ext)
            if !first.isDir && !first.isApp {
                let appName = { (u: URL) in
                    NSWorkspace.shared.urlForApplication(toOpen: u).map { FileManager.default.displayName(atPath: $0.path) } ?? L("未指定")
                }
                let appL = Label("")
                row(&y, L("打开方式:"), appName(first.url), valueLabel: appL)
                appL.frame.size.width = 160
                let change = PushButton(L("更改(C)...")) { [weak self] in
                    guard let self else { return }
                    let d = OpenWithDialog(files: [first.url], mode: .changeDefault, parent: self.window)
                    d.onChanged = { appL.text = appName(first.url) }
                    d.show()
                }
                change.frame.origin = NSPoint(x: 350 - change.frame.width, y: y - 25)
                page.addSubview(change)
            }
            sep(&y)
            row(&y, L("位置:"), first.parentPath)
        } else {
            row(&y, L("类型:"), L("多种类型"))
            row(&y, L("位置:"), Lf("全部位于 %@", "\(first.parentPath)"))
        }
        row(&y, L("大小:"), L("正在计算..."), valueLabel: sizeL)
        row(&y, L("占用空间:"), L("正在计算..."), valueLabel: diskL)
        if items.contains(where: { $0.isDir }) { row(&y, L("包含:"), L("正在计算..."), valueLabel: containsL) }
        sep(&y)
        if items.count == 1 {
            let v = try? first.url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey, .contentAccessDateKey])
            row(&y, L("创建时间:"), Fmt.longDateString(v?.creationDate))
            row(&y, L("修改时间:"), Fmt.longDateString(v?.contentModificationDate))
            row(&y, L("访问时间:"), Fmt.longDateString(v?.contentAccessDate))
            sep(&y)
        }
        let rv = try? first.url.resourceValues(forKeys: [.isUserImmutableKey, .isHiddenKey])
        readOnly = rv?.isUserImmutable ?? false
        hidden = rv?.isHidden ?? first.isHidden
        page.addSubview(Label(L("属性:"), frame: NSRect(x: 14, y: y, width: 90, height: 20)))
        let ro = CheckBox(L("只读"), get: { [weak self] in self?.readOnly ?? false }, set: { [weak self] v in self?.readOnly = v })
        ro.frame.origin = NSPoint(x: 104, y: y)
        page.addSubview(ro)
        let hd = CheckBox(L("隐藏"), get: { [weak self] in self?.hidden ?? false }, set: { [weak self] v in self?.hidden = v })
        hd.frame.origin = NSPoint(x: 104, y: y + 24)
        page.addSubview(hd)

        calc?.cancel()
        calc = FolderSizeCalc(urls: items.map { $0.url }) { [weak self] r in
            guard let self else { return }
            self.sizeL.text = Fmt.sizeWithBytes(r.bytes)
            self.diskL.text = Fmt.sizeWithBytes(r.allocated)
            self.containsL.text = Lf("%@ 个文件，%@ 个文件夹", "\(Fmt.grouped(Int64(r.files)))", "\(Fmt.grouped(Int64(r.folders)))")
        }
    }

    private func driveTab(_ v: VolumeInfo) {
        var y: CGFloat = 14
        let iv = ImageBox(image: Icons.img(v.iconName, 32))
        iv.frame = NSRect(x: 14, y: y, width: 32, height: 32)
        page.addSubview(iv)
        let nb = TextBox(frame: NSRect(x: 104, y: y + 5, width: 246, height: 22))
        nb.string = v.name
        nb.borderColor = W10.inputBorder
        nb.field.isEditable = false
        page.addSubview(nb)
        y += 44
        sep(&y)
        row(&y, L("类型:"), v.typeName)
        row(&y, L("文件系统:"), v.format)
        sep(&y)
        let used = Label(""), free = Label("")
        page.addSubview(SwatchView(color: NSColor(hex: 0x2683D7), frame: NSRect(x: 14, y: y + 3, width: 12, height: 12)))
        page.addSubview(Label(L("已用空间:"), frame: NSRect(x: 32, y: y, width: 80, height: 18)))
        used.text = Lf("%@ 字节", "\(Fmt.grouped(v.used))")
        used.frame = NSRect(x: 112, y: y, width: 150, height: 18)
        used.align = .right
        page.addSubview(used)
        page.addSubview(Label(Fmt.size(v.used), frame: NSRect(x: 280, y: y, width: 70, height: 18)))
        y += 22
        page.addSubview(SwatchView(color: W10.pieFree, frame: NSRect(x: 14, y: y + 3, width: 12, height: 12)))
        page.addSubview(Label(L("可用空间:"), frame: NSRect(x: 32, y: y, width: 80, height: 18)))
        free.text = Lf("%@ 字节", "\(Fmt.grouped(v.free))")
        free.frame = NSRect(x: 112, y: y, width: 150, height: 18)
        free.align = .right
        page.addSubview(free)
        page.addSubview(Label(Fmt.size(v.free), frame: NSRect(x: 280, y: y, width: 70, height: 18)))
        y += 22
        sep(&y)
        page.addSubview(Label(L("容量:"), frame: NSRect(x: 32, y: y, width: 80, height: 18)))
        let cap = Label(Lf("%@ 字节", "\(Fmt.grouped(v.total))"), frame: NSRect(x: 112, y: y, width: 150, height: 18))
        cap.align = .right
        page.addSubview(cap)
        page.addSubview(Label(Fmt.size(v.total), frame: NSRect(x: 280, y: y, width: 70, height: 18)))
        y += 30
        let pie = PieView(fraction: v.total > 0 ? Double(v.used) / Double(v.total) : 0)
        pie.frame = NSRect(x: 112, y: y, width: 140, height: 110)
        page.addSubview(pie)
        page.addSubview(Label(v.name, frame: NSRect(x: 112, y: y + 116, width: 140, height: 18)))
        (page.subviews.last as? Label)?.align = .center
    }

    private func apply() {
        guard items.count >= 1 else { return }
        for it in items where it.volume == nil {
            var url = it.url
            var vals = URLResourceValues()
            vals.isHidden = hidden
            try? url.setResourceValues(vals)
            var v2 = URLResourceValues()
            v2.isUserImmutable = readOnly
            try? url.setResourceValues(v2)
        }
        if items.count == 1, let nb = nameBox, items[0].volume == nil, nb.string != items[0].fileName, !nb.string.isEmpty {
            controller?.performRename(items[0], to: nb.string, rawName: true)
        }
        controller?.refresh()
    }
}

final class FramedBox: FlippedView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) { strokeRect(bounds, W10.tabStroke) }
}

final class SwatchView: FlippedView {
    let color: NSColor
    init(color: NSColor, frame: NSRect) { self.color = color; super.init(frame: frame) }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) { fillRect(bounds, color); strokeRect(bounds, W10.swatchBorder) }
}

final class PieView: FlippedView {
    let fraction: Double
    init(fraction: Double) { self.fraction = fraction; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        let depth: CGFloat = 14
        let r = NSRect(x: 4, y: 4, width: bounds.width - 8, height: bounds.height - 8 - depth)
        // 3D side
        for i in stride(from: depth, to: 0, by: -1) {
            let rr = r.offsetBy(dx: 0, dy: i)
            W10.pieFreeSide.setFill()
            NSBezierPath(ovalIn: rr).fill()
        }
        W10.pieFree.setFill()
        NSBezierPath(ovalIn: r).fill()
        let c = NSPoint(x: r.midX, y: r.midY)
        let p = NSBezierPath()
        p.move(to: c)
        let start: CGFloat = 0
        let end = start + CGFloat(fraction) * 360
        // flipped: build arc manually with transform on ellipse
        let steps = max(2, Int(fraction * 120))
        for s in 0...steps {
            let a = (start + (end - start) * CGFloat(s) / CGFloat(steps)) * .pi / 180
            p.line(to: NSPoint(x: c.x + r.width / 2 * cos(a), y: c.y + r.height / 2 * sin(a)))
        }
        p.close()
        NSColor(hex: 0x2683D7).setFill()
        p.fill()
        W10.pieStroke.setStroke()
        NSBezierPath(ovalIn: r).stroke()
    }
}

/// Computes recursive size of a set of URLs off the main thread.
final class FolderSizeCalc {
    struct Result { var bytes: Int64 = 0; var allocated: Int64 = 0; var files = 0; var folders = 0 }
    private var cancelled = false

    init(urls: [URL], update: @escaping (Result) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var r = Result()
            var last = Date()
            let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .totalFileAllocatedSizeKey, .isPackageKey]
            for u in urls {
                let v = try? u.resourceValues(forKeys: Set(keys))
                if v?.isDirectory == true {
                    if let en = FileManager.default.enumerator(at: u, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true }) {
                        for case let f as URL in en {
                            if self?.cancelled ?? true { return }
                            let fv = try? f.resourceValues(forKeys: Set(keys))
                            if fv?.isDirectory == true { r.folders += 1 } else {
                                r.files += 1
                                r.bytes += Int64(fv?.fileSize ?? 0)
                                r.allocated += Int64(fv?.totalFileAllocatedSize ?? 0)
                            }
                            if Date().timeIntervalSince(last) > 0.25 {
                                last = Date()
                                let snap = r
                                DispatchQueue.main.async { if self?.cancelled == false { update(snap) } }
                            }
                        }
                    }
                } else {
                    r.files += 1
                    r.bytes += Int64(v?.fileSize ?? 0)
                    r.allocated += Int64(v?.totalFileAllocatedSize ?? 0)
                }
            }
            let snap = r
            DispatchQueue.main.async { if self?.cancelled == false { update(snap) } }
        }
    }

    func cancel() { cancelled = true }
}

// MARK: - Folder options

final class FolderOptionsDialog: W10Dialog {
    private let s = Settings.shared
    private var startPC: Bool
    private var newWindow: Bool
    private var single: Bool
    private var recent: Bool
    private var frequent: Bool
    private var hiddenFiles: Bool
    private var hideExt: Bool
    private var fullPath: Bool
    private var expand: Bool
    private var noThumbs: Bool
    private var checkboxes: Bool
    private var mode: AppMode
    private var terminal: URL
    private var confirmTrash: Bool
    private var confirmReplace: Bool
    private var confirmMove: Bool
    private let page = FlippedView()

    init(parent: NSWindow?, tab: Int = 0) {
        startPC = s.startAtThisPC
        newWindow = s.openInNewWindow
        single = s.singleClick
        recent = s.showRecentFiles
        frequent = s.showFrequentFolders
        hiddenFiles = s.showHidden
        hideExt = !s.showExtensions
        fullPath = s.fullPathInTitle
        expand = s.expandToOpenFolder
        noThumbs = !s.showThumbnails
        checkboxes = s.showCheckboxes
        mode = s.appMode
        terminal = TerminalApps.current
        confirmTrash = s.confirmTrash
        confirmReplace = s.confirmReplace
        confirmMove = s.confirmLargeMove
        super.init(title: L("文件夹选项"), size: NSSize(width: 400, height: 470), parent: parent)
        titleBar.icon = Icons.img("cmdFolderOptions", 16)
        let tabs = TabStrip(tabs: [L("常规"), L("查看"), L("搜索"), L("颜色"), L("操作")])
        tabs.frame = NSRect(x: 8, y: 8, width: 384, height: 22)
        body.addSubview(tabs)
        page.frame = NSRect(x: 8, y: 29, width: 384, height: 390)
        page.bg = W10.bg
        body.addSubview(page)
        let fb = FramedBox()
        fb.frame = page.frame
        body.addSubview(fb)
        tabs.onSelect = { [weak self] i in self?.showTab(i) }
        tabs.selected = tab   // also shows that tab through onSelect
        addButtons([PushButton(L("确定"), isDefault: true) { [weak self] in self?.apply(); self?.finish(1) },
                    PushButton(L("取消")) { [weak self] in self?.finish(0) },
                    PushButton(L("应用(A)")) { [weak self] in self?.apply() }], stripHeight: 44, strip: false)
    }

    private func groupLabel(_ t: String, _ y: CGFloat) {
        page.addSubview(Label(t, frame: NSRect(x: 14, y: y, width: 340, height: 18)))
    }

    private func radio(_ t: String, _ y: CGFloat, on: @escaping () -> Bool, set: @escaping () -> Void) {
        let r = RadioButton(t, isOn: on, action: set)
        r.frame.origin = NSPoint(x: 48, y: y)
        page.addSubview(r)
    }

    private func check(_ t: String, _ x: CGFloat, _ y: CGFloat, get: @escaping () -> Bool, set: @escaping (Bool) -> Void) {
        let c = CheckBox(t, get: get, set: set)
        c.frame.origin = NSPoint(x: x, y: y)
        page.addSubview(c)
    }

    private func showTab(_ i: Int) {
        page.subviews.forEach { $0.removeFromSuperview() }
        switch i {
        case 0:
            page.addSubview(Label(L("打开文件资源管理器时打开:"), frame: NSRect(x: 14, y: 16, width: 170, height: 22)))
            let combo = ComboBox(options: [L("快速访问"), L("此电脑")], selected: startPC ? 1 : 0) { [weak self] idx in self?.startPC = idx == 1 }
            combo.frame = NSRect(x: 184, y: 16, width: 184, height: 22)
            page.addSubview(combo)
            groupLabel(L("浏览文件夹"), 52)
            radio(L("在同一窗口中打开每个文件夹"), 74, on: { [weak self] in !(self?.newWindow ?? false) }, set: { [weak self] in self?.newWindow = false })
            radio(L("在不同窗口中打开不同的文件夹"), 96, on: { [weak self] in self?.newWindow ?? false }, set: { [weak self] in self?.newWindow = true })
            groupLabel(L("按如下方式单击项目"), 128)
            radio(L("通过单击打开项目(指向时选定)"), 150, on: { [weak self] in self?.single ?? false }, set: { [weak self] in self?.single = true })
            radio(L("通过双击打开项目(单击时选定)"), 172, on: { [weak self] in !(self?.single ?? false) }, set: { [weak self] in self?.single = false })
            groupLabel(L("隐私"), 206)
            check(L("在“快速访问”中显示最近使用的文件"), 48, 228, get: { [weak self] in self?.recent ?? true }, set: { [weak self] v in self?.recent = v })
            check(L("在“快速访问”中显示常用文件夹"), 48, 250, get: { [weak self] in self?.frequent ?? true }, set: { [weak self] v in self?.frequent = v })
            page.addSubview(Label(L("清除文件资源管理器历史记录"), frame: NSRect(x: 48, y: 280, width: 220, height: 22)))
            let clear = PushButton(L("清除(C)")) { Settings.shared.clearHistory() }
            clear.frame.origin = NSPoint(x: 290, y: 279)
            page.addSubview(clear)
            groupLabel(L("默认文件管理器 (macOS)"), 316)
            let def = PushButton(L("将本程序设为默认文件夹查看器")) { [weak self] in self?.setDefault(true) }
            def.frame = NSRect(x: 48, y: 340, width: 200, height: 23)
            page.addSubview(def)
            let restore = PushButton(L("还原为访达")) { [weak self] in self?.setDefault(false) }
            restore.frame = NSRect(x: 256, y: 340, width: 100, height: 23)
            page.addSubview(restore)
        case 1:
            groupLabel(L("高级设置:"), 14)
            let rows: [(String, () -> Bool, (Bool) -> Void)] = [
                (L("始终显示图标，从不显示缩略图"), { [weak self] in self?.noThumbs ?? false }, { [weak self] v in self?.noThumbs = v }),
                (L("使用复选框以选择项"), { [weak self] in self?.checkboxes ?? false }, { [weak self] v in self?.checkboxes = v }),
                (L("显示隐藏的文件、文件夹和驱动器"), { [weak self] in self?.hiddenFiles ?? false }, { [weak self] v in self?.hiddenFiles = v }),
                (L("隐藏已知文件类型的扩展名"), { [weak self] in self?.hideExt ?? true }, { [weak self] v in self?.hideExt = v }),
                (L("在标题栏中显示完整路径"), { [weak self] in self?.fullPath ?? false }, { [weak self] v in self?.fullPath = v }),
                (L("导航窗格 - 展开到打开的文件夹"), { [weak self] in self?.expand ?? false }, { [weak self] v in self?.expand = v }),
            ]
            for (i, r) in rows.enumerated() { check(r.0, 24, 40 + CGFloat(i) * 24, get: r.1, set: r.2) }
            let reset = PushButton(L("还原为默认值(D)")) { [weak self] in
                guard let self else { return }
                self.noThumbs = false; self.checkboxes = false; self.hiddenFiles = false; self.hideExt = true; self.fullPath = false; self.expand = false
                self.showTab(1)
            }
            reset.frame = NSRect(x: 254, y: 350, width: 116, height: 23)
            page.addSubview(reset)
        case 3:
            groupLabel(L("选择默认应用模式"), 14)
            for (i, m) in AppMode.allCases.enumerated() {
                radio(m == .system ? L("跟随 macOS 外观") : m.title, 40 + CGFloat(i) * 24, on: { [weak self] in self?.mode == m }, set: { [weak self] in self?.mode = m })
            }
            let l = Label(L("“暗”模式与 Windows 10 的深色文件资源管理器一致。"), frame: NSRect(x: 24, y: 124, width: 340, height: 18))
            l.color = W10.textGray
            page.addSubview(l)
        case 4:
            groupLabel(L("“在终端中打开”使用的应用"), 14)
            let terms = TerminalApps.installed(including: terminal)
            let sel = terms.firstIndex { $0.url.standardizedFileURL == terminal.standardizedFileURL } ?? 0
            let combo = ComboBox(options: terms.map(\.name), selected: sel) { [weak self] i in self?.terminal = terms[i].url }
            combo.frame = NSRect(x: 24, y: 40, width: 240, height: 22)
            page.addSubview(combo)
            let browse = PushButton(L("浏览(B)...")) { [weak self] in self?.chooseTerminal() }
            browse.frame.origin = NSPoint(x: 272, y: 39)
            page.addSubview(browse)
            let hint = Label(L("列表只显示已安装的终端。其他终端可通过“浏览”选择。"), frame: NSRect(x: 24, y: 68, width: 340, height: 18))
            hint.color = W10.textGray
            page.addSubview(hint)

            groupLabel(L("确认"), 104)
            check(L("删除到回收站前确认"), 24, 128, get: { [weak self] in self?.confirmTrash ?? true }, set: { [weak self] v in self?.confirmTrash = v })
            check(L("替换文件前再次确认"), 24, 152, get: { [weak self] in self?.confirmReplace ?? true }, set: { [weak self] v in self?.confirmReplace = v })
            check(L("移动大量项目前确认"), 24, 176, get: { [weak self] in self?.confirmMove ?? true }, set: { [weak self] v in self?.confirmMove = v })
            let note = Label(L("“大量”指一次移动 20 个以上的项目，或移动到其他磁盘时超过 100 个文件或 1 GB。永久删除始终需要确认。被替换的旧文件会移到回收站。"), frame: NSRect(x: 24, y: 206, width: 340, height: 54))
            note.wraps = true
            note.color = W10.textGray
            page.addSubview(note)
        default:
            groupLabel(L("搜索方式"), 14)
            let l = Label(L("在当前文件夹及其所有子文件夹中按文件名搜索。"), frame: NSRect(x: 24, y: 40, width: 340, height: 18))
            l.color = W10.textGray
            page.addSubview(l)
        }
    }

    private func chooseTerminal() {
        let p = NSOpenPanel()
        p.directoryURL = Places.applications
        p.allowedContentTypes = [.application]
        p.prompt = L("选择")
        guard p.runModal() == .OK, let a = p.url else { return }
        terminal = a
        showTab(4)
    }

    private func setDefault(_ on: Bool) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        if on {
            p.arguments = ["write", "-g", "NSFileViewer", "-string", Bundle.main.bundleIdentifier ?? "com.win10style.filemanager"]
        } else {
            p.arguments = ["delete", "-g", "NSFileViewer"]
        }
        try? p.run()
        p.waitUntilExit()
        _ = MessageBox.run(L("文件夹选项"), on ? L("已设为默认文件夹查看器。其他应用中的“在访达中显示”将尽可能使用本程序打开（注销后完全生效）。桌面和废纸篓仍由访达管理。") : L("已还原为访达。"), icon: .info, parent: window)
    }

    private func apply() {
        s.startAtThisPC = startPC
        s.openInNewWindow = newWindow
        s.singleClick = single
        s.showRecentFiles = recent
        s.showFrequentFolders = frequent
        s.showHidden = hiddenFiles
        s.showExtensions = !hideExt
        s.fullPathInTitle = fullPath
        s.expandToOpenFolder = expand
        s.showThumbnails = !noThumbs
        s.showCheckboxes = checkboxes
        s.terminalApp = terminal.standardizedFileURL == TerminalApps.systemTerminal.standardizedFileURL ? nil : terminal.path
        s.confirmTrash = confirmTrash
        s.confirmReplace = confirmReplace
        s.confirmLargeMove = confirmMove
        if s.appMode != mode { AppTheme.apply(mode) }
    }
}

/// Win10 drop-down list.
final class ComboBox: HoverView {
    let options: [String]
    var selected: Int
    let onChange: (Int) -> Void
    init(options: [String], selected: Int, onChange: @escaping (Int) -> Void) {
        self.options = options
        self.selected = selected
        self.onChange = onChange
        super.init(frame: .zero)
        fireOnMouseDown = true
        onClick = { [weak self] v in
            guard let self else { return }
            let items = self.options.enumerated().map { i, t in MenuItem(t, checked: i == self.selected, radio: true) { [weak self] in
                self?.selected = i
                self?.needsDisplay = true
                self?.onChange(i)
            } }
            MenuView.show(items, below: v, minWidth: v.bounds.width)
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        fillRect(bounds, isHovered ? W10.buttonHoverFill : W10.buttonFill)
        strokeRect(bounds, isHovered ? W10.accent : W10.buttonBorder)
        options[selected].draw(in: NSRect(x: 6, y: 0, width: bounds.width - 26, height: bounds.height))
        Glyph.chevron(NSRect(x: bounds.width - 18, y: 0, width: 14, height: bounds.height), dir: "d", color: W10.glyph, size: 3.5, width: 1.1)
    }
}
