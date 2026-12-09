import AppKit

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }
}

/// Windows 10 palette (light and dark app mode) and metrics.
enum W10 {
    static let accent = dyn(0x0078D7, 0x0078D7)
    static let text = dyn(0x000000, 0xFFFFFF)
    static let textGray = dyn(0x6D6D6D, 0xA6A6A6)
    static let textDisabled = dyn(0xA0A0A0, 0x6D6D6D)
    static let hoverFill = dyn(0xE5F3FF, 0x4D4D4D)
    static let hoverBorder = dyn(0xCCE8FF, 0x4D4D4D)
    static let selFill = dyn(0xCCE8FF, 0x777777)
    static let selBorder = dyn(0x99D1FF, 0x999999)
    static let selInactive = dyn(0xD9D9D9, 0x5A5A5A)
    static let ribbonBG = dyn(0xF5F6F7, 0x2B2B2B)
    static let ribbonBorder = dyn(0xDADBDC, 0x3F3F3F)
    static let ribbonSep = dyn(0xE2E3E4, 0x464646)
    static let groupLabel = dyn(0x6D6D6D, 0xA6A6A6)
    static let fileTab = dyn(0x1979CA, 0x1979CA)
    static let fileTabHover = dyn(0x2B8AD6, 0x2B8AD6)
    static let fileTabPressed = dyn(0x0E5CA0, 0x0E5CA0)
    static let tabText = dyn(0x444444, 0xDEDEDE)
    static let headerText = dyn(0x4C607A, 0xDEDEDE)
    static let headerDivider = dyn(0xE5E5E5, 0x3F3F3F)
    static let headerHoverFill = dyn(0xD9EBF9, 0x4D4D4D)
    static let headerHoverBorder = dyn(0xBCDCF4, 0x5A5A5A)
    static let groupHeaderText = dyn(0x1E3287, 0x9FD3FF)
    static let lineGray = dyn(0xE2E2E2, 0x3F3F3F)
    static let menuBG = dyn(0xF2F2F2, 0x2B2B2B)
    static let menuBorder = dyn(0xCCCCCC, 0x5A5A5A)
    static let menuHover = dyn(0x91C9F7, 0x414141)
    static let dialogBG = dyn(0xF0F0F0, 0x202020)
    static let buttonFill = dyn(0xE1E1E1, 0x333333)
    static let buttonBorder = dyn(0xADADAD, 0x7A7A7A)
    static let buttonHoverFill = dyn(0xE5F1FB, 0x454545)
    static let buttonPressFill = dyn(0xCCE4F7, 0x666666)
    static let buttonPressBorder = dyn(0x005499, 0x0078D7)
    static let fieldBorder = dyn(0x7A7A7A, 0x8A8A8A)
    static let addrBorder = dyn(0xD9D9D9, 0x474747)
    static let progressGreen = dyn(0x06B025, 0x06B025)
    static let progressTrack = dyn(0xE6E6E6, 0x3C3C3C)
    static let progressBorder = dyn(0xBCBCBC, 0x5A5A5A)
    static let barBlue = dyn(0x26A0DA, 0x26A0DA)
    static let barRed = dyn(0xDA2626, 0xDA2626)
    static let closeRed = dyn(0xE81123, 0xE81123)
    static let closeRedPressed = dyn(0xF1707A, 0xF1707A)
    static let captionHover = dyn(0xE5E5E5, 0x3A3A3A)
    static let captionPressed = dyn(0xCACACA, 0x505050)
    static let windowBorder = dyn(0x000000, 0x5A5A5A, alpha: 0.35, darkAlpha: 1)
    static let windowBorderInactive = dyn(0x000000, 0x3F3F3F, alpha: 0.2, darkAlpha: 1)
    static let rubberFill = dyn(0x0066CC, 0x3399FF, alpha: 0.2, darkAlpha: 0.25)

    // Surfaces
    /// File list, nav pane, address row.
    static let bg = dyn(0xFFFFFF, 0x191919)
    /// Title bar and ribbon tab strip.
    static let chromeBG = dyn(0xFFFFFF, 0x202020)
    /// Hover fill for an inactive ribbon tab.
    static let tabHover = dyn(0xF3F3F3, 0x333333)
    static let titleInactive = dyn(0x999999, 0x7A7A7A)
    static let sepGray = dyn(0x999999, 0x5A5A5A)
    static let paneLine = dyn(0xE5E5E5, 0x3F3F3F)
    static let lightLine = dyn(0xEBEBEB, 0x2E2E2E)
    static let detailsLeft = dyn(0xF5F6F7, 0x202020)
    static let control = dyn(0x333333, 0xDEDEDE)
    static let controlBox = dyn(0xFFFFFF, 0x191919)
    static let controlPressed = dyn(0xCCE4F7, 0x3A3A3A)
    static let controlDisabled = dyn(0xCCCCCC, 0x4A4A4A)
    static let boxBorder = dyn(0x8A8A8A, 0x8A8A8A)
    static let tabStroke = dyn(0xD9D9D9, 0x3F3F3F)
    static let inputBorder = dyn(0xABADB3, 0x5A5A5A)
    static let searchFill = dyn(0xC6F0CE, 0x1E4D2B)
    static let menuDisabledHover = dyn(0xE5E5E5, 0x353535)
    static let buttonDisabledFill = dyn(0xCCCCCC, 0x2B2B2B)
    static let buttonDisabledBorder = dyn(0xBFBFBF, 0x3F3F3F)
    static let scrollArrow = dyn(0x606060, 0xA6A6A6)
    static let scrollArrowDisabled = dyn(0xC0C0C0, 0x4A4A4A)
    static let pieFree = dyn(0xC9C9C9, 0x5A5A5A)
    static let pieFreeSide = dyn(0x9A9A9A, 0x3C3C3C)
    static let pieStroke = dyn(0x6A6A6A, 0x8A8A8A)
    static let swatchBorder = dyn(0x7A7A7A, 0x8A8A8A)

    /// A color that resolves against the appearance it is drawn in.
    static func dyn(_ light: UInt32, _ dark: UInt32, alpha: CGFloat = 1, darkAlpha: CGFloat? = nil) -> NSColor {
        let l = NSColor(hex: light, alpha: alpha), d = NSColor(hex: dark, alpha: darkAlpha ?? alpha)
        return NSColor(name: nil) { ap in ap.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? d : l }
    }
    static let rubberBorder = dyn(0x0078D7, 0x0078D7)
    static let glyph = dyn(0x3C3C3C, 0xDEDEDE)
    static let glyphHover = dyn(0x1C97EA, 0x4CC2FF)
    static let glyphDisabled = dyn(0xBFBFBF, 0x5A5A5A)
    static let scrollTrack = dyn(0xF0F0F0, 0x171717)
    static let scrollThumb = dyn(0xCDCDCD, 0x4D4D4D)
    static let scrollThumbHover = dyn(0xA6A6A6, 0x7A7A7A)
    static let scrollThumbPressed = dyn(0x606060, 0xA6A6A6)

    static func font(_ size: CGFloat = 12, _ weight: NSFont.Weight = .regular) -> NSFont {
        .systemFont(ofSize: size, weight: weight)
    }
    static let ui = font(12)
    static let uiBold = font(12, .semibold)
}

// MARK: - Text drawing helpers

extension String {
    func attrs(_ font: NSFont, _ color: NSColor, align: NSTextAlignment = .left, wrap: Bool = false) -> [NSAttributedString.Key: Any] {
        let ps = NSMutableParagraphStyle()
        ps.alignment = align
        ps.lineBreakMode = wrap ? .byWordWrapping : .byTruncatingTail
        return [.font: font, .foregroundColor: color, .paragraphStyle: ps]
    }

    /// Draws a single line, vertically centred in `rect`, truncated with an ellipsis.
    func draw(in rect: NSRect, font: NSFont = W10.ui, color: NSColor = W10.text, align: NSTextAlignment = .left) {
        let a = attrs(font, color, align: align)
        let h = ceil(font.ascender - font.descender + font.leading)
        let r = NSRect(x: rect.minX, y: rect.midY - h / 2, width: rect.width, height: h + 1)
        (self as NSString).draw(with: r, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: a)
    }

    /// Draws wrapped text starting at the top of `rect`, limited to `maxLines` lines.
    func drawWrapped(in rect: NSRect, font: NSFont = W10.ui, color: NSColor = W10.text, align: NSTextAlignment = .left, maxLines: Int = 2) {
        let a = attrs(font, color, align: align, wrap: true)
        let lineH = ceil(font.ascender - font.descender + font.leading)
        let h = min(rect.height, lineH * CGFloat(maxLines) + 1)
        let r = NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: h)
        (self as NSString).draw(with: r, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: a)
    }

    func width(_ font: NSFont = W10.ui) -> CGFloat {
        ceil((self as NSString).size(withAttributes: [.font: font]).width)
    }

    func wrappedHeight(width: CGFloat, font: NSFont = W10.ui, maxLines: Int = 2) -> CGFloat {
        let a = attrs(font, W10.text, wrap: true)
        let r = (self as NSString).boundingRect(with: NSSize(width: width, height: 1000), options: [.usesLineFragmentOrigin], attributes: a)
        let lineH = ceil(font.ascender - font.descender + font.leading)
        return min(ceil(r.height), lineH * CGFloat(maxLines))
    }
}

extension NSImage {
    func drawW10(in rect: NSRect, alpha: CGFloat = 1) {
        draw(in: rect, from: .zero, operation: .sourceOver, fraction: alpha, respectFlipped: true, hints: [.interpolation: NSNumber(value: NSImageInterpolation.high.rawValue)])
    }
}

extension NSRect {
    var pixelInset: NSRect { insetBy(dx: 0.5, dy: 0.5) }
    func centered(size: NSSize) -> NSRect {
        NSRect(x: round(midX - size.width / 2), y: round(midY - size.height / 2), width: size.width, height: size.height)
    }
}

func fillRect(_ r: NSRect, _ c: NSColor) {
    c.setFill()
    r.fill()
}

func strokeRect(_ r: NSRect, _ c: NSColor, width: CGFloat = 1) {
    c.setStroke()
    let p = NSBezierPath(rect: r.insetBy(dx: width / 2, dy: width / 2))
    p.lineWidth = width
    p.stroke()
}

func hline(_ x1: CGFloat, _ x2: CGFloat, _ y: CGFloat, _ c: NSColor) {
    fillRect(NSRect(x: x1, y: y, width: x2 - x1, height: 1), c)
}

func vline(_ x: CGFloat, _ y1: CGFloat, _ y2: CGFloat, _ c: NSColor) {
    fillRect(NSRect(x: x, y: y1, width: 1, height: y2 - y1), c)
}

/// Hover/selection box used throughout Explorer (fill + 1px border).
func drawHighlight(_ r: NSRect, fill: NSColor, border: NSColor?) {
    fillRect(r, fill)
    if let b = border { strokeRect(r, b) }
}

// MARK: - Line glyphs (arrows, chevrons...) drawn directly in the current context

enum Glyph {
    static func stroke(_ pts: [CGPoint], _ color: NSColor, _ w: CGFloat = 1, round: Bool = false) {
        guard pts.count > 1 else { return }
        let p = NSBezierPath()
        p.move(to: pts[0])
        for q in pts.dropFirst() { p.line(to: q) }
        p.lineWidth = w
        if round { p.lineCapStyle = .round; p.lineJoinStyle = .round }
        color.setStroke()
        p.stroke()
    }

    /// Chevron pointing right/down/left/up centred in rect. size = half-extent.
    static func chevron(_ r: NSRect, dir: Character, color: NSColor, size s: CGFloat = 3, width: CGFloat = 1) {
        let c = CGPoint(x: r.midX, y: r.midY)
        switch dir {
        case "r": stroke([CGPoint(x: c.x - s / 2, y: c.y - s), CGPoint(x: c.x + s / 2, y: c.y), CGPoint(x: c.x - s / 2, y: c.y + s)], color, width)
        case "l": stroke([CGPoint(x: c.x + s / 2, y: c.y - s), CGPoint(x: c.x - s / 2, y: c.y), CGPoint(x: c.x + s / 2, y: c.y + s)], color, width)
        case "u": stroke([CGPoint(x: c.x - s, y: c.y + s / 2), CGPoint(x: c.x, y: c.y - s / 2), CGPoint(x: c.x + s, y: c.y + s / 2)], color, width)
        default: stroke([CGPoint(x: c.x - s, y: c.y - s / 2), CGPoint(x: c.x, y: c.y + s / 2), CGPoint(x: c.x + s, y: c.y - s / 2)], color, width)
        }
    }

    /// Small filled triangle (dropdown arrow in ribbon).
    static func dropTriangle(_ r: NSRect, color: NSColor) {
        let c = CGPoint(x: r.midX, y: r.midY)
        let p = NSBezierPath()
        p.move(to: CGPoint(x: c.x - 3, y: c.y - 1.5))
        p.line(to: CGPoint(x: c.x + 3, y: c.y - 1.5))
        p.line(to: CGPoint(x: c.x, y: c.y + 1.5))
        p.close()
        color.setFill()
        p.fill()
    }

    static func arrow(_ r: NSRect, dir: Character, color: NSColor) {
        let c = CGPoint(x: r.midX, y: r.midY)
        let L: CGFloat = 6.5, H: CGFloat = 4.5
        switch dir {
        case "l":
            stroke([CGPoint(x: c.x + L, y: c.y), CGPoint(x: c.x - L, y: c.y)], color, 1.2)
            stroke([CGPoint(x: c.x - L + H, y: c.y - H), CGPoint(x: c.x - L, y: c.y), CGPoint(x: c.x - L + H, y: c.y + H)], color, 1.2)
        case "r":
            stroke([CGPoint(x: c.x - L, y: c.y), CGPoint(x: c.x + L, y: c.y)], color, 1.2)
            stroke([CGPoint(x: c.x + L - H, y: c.y - H), CGPoint(x: c.x + L, y: c.y), CGPoint(x: c.x + L - H, y: c.y + H)], color, 1.2)
        default: // up
            stroke([CGPoint(x: c.x, y: c.y + L), CGPoint(x: c.x, y: c.y - L)], color, 1.2)
            stroke([CGPoint(x: c.x - H, y: c.y - L + H), CGPoint(x: c.x, y: c.y - L), CGPoint(x: c.x + H, y: c.y - L + H)], color, 1.2)
        }
    }

    static func cross(_ r: NSRect, color: NSColor, size s: CGFloat = 5, width: CGFloat = 1) {
        let c = CGPoint(x: r.midX, y: r.midY)
        stroke([CGPoint(x: c.x - s, y: c.y - s), CGPoint(x: c.x + s, y: c.y + s)], color, width)
        stroke([CGPoint(x: c.x + s, y: c.y - s), CGPoint(x: c.x - s, y: c.y + s)], color, width)
    }

    static func refresh(_ r: NSRect, color: NSColor) {
        let c = CGPoint(x: r.midX, y: r.midY)
        let p = NSBezierPath()
        // flipped view: angles measured clockwise visually
        p.appendArc(withCenter: c, radius: 5, startAngle: -60, endAngle: 250, clockwise: false)
        p.lineWidth = 1.2
        color.setStroke()
        p.stroke()
        // arrow head at end (angle -60 => top right)
        let a = CGFloat(-60) * .pi / 180
        let e = CGPoint(x: c.x + 5 * cos(a), y: c.y + 5 * sin(a))
        let t = NSBezierPath()
        t.move(to: CGPoint(x: e.x - 3.5, y: e.y - 1))
        t.line(to: CGPoint(x: e.x + 1.5, y: e.y - 2.5))
        t.line(to: CGPoint(x: e.x + 0.5, y: e.y + 2.5))
        t.close()
        color.setFill()
        t.fill()
    }

    static func magnifier(_ r: NSRect, color: NSColor) {
        let c = CGPoint(x: r.midX + 1, y: r.midY - 1)
        let circ = NSBezierPath(ovalIn: NSRect(x: c.x - 4.5, y: c.y - 4.5, width: 9, height: 9))
        circ.lineWidth = 1.2
        color.setStroke()
        circ.stroke()
        stroke([CGPoint(x: c.x - 3.2, y: c.y + 3.2), CGPoint(x: c.x - 7, y: c.y + 7)], color, 1.5)
    }

    static func check(_ r: NSRect, color: NSColor, width: CGFloat = 1.5) {
        let x = r.minX, y = r.minY, w = r.width, h = r.height
        stroke([CGPoint(x: x + w * 0.2, y: y + h * 0.52), CGPoint(x: x + w * 0.42, y: y + h * 0.74), CGPoint(x: x + w * 0.82, y: y + h * 0.28)], color, width)
    }
}

// MARK: - Formatting

enum Fmt {
    static let shortDate: DateFormatter = {
        let f = DateFormatter()
        f.locale = Lang.locale
        f.dateFormat = Lang.isEnglish ? "M/d/yyyy h:mm a" : "yyyy/M/d H:mm"
        return f
    }()

    static let longDate: DateFormatter = {
        let f = DateFormatter()
        f.locale = Lang.locale
        f.dateFormat = L("yyyy年M月d日，H:mm:ss")
        return f
    }()

    static func date(_ d: Date?) -> String { d.map { shortDate.string(from: $0) } ?? "" }
    static func longDateString(_ d: Date?) -> String { d.map { longDate.string(from: $0) } ?? "" }

    static func grouped(_ n: Int64) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = ","
        f.usesGroupingSeparator = true
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    /// Details-view size column: whole KB (rounded up) for small files,
    /// then MB / GB / TB with 3 significant digits.
    static func kb(_ bytes: Int64?) -> String {
        guard let b = bytes else { return "" }
        if b < 1000 * 1024 {
            let kb = b == 0 ? 0 : (b + 1023) / 1024
            return "\(kb) KB"
        }
        return size(b)
    }

    /// Shell style: 3 significant digits, truncated (StrFormatByteSize).
    static func size(_ bytes: Int64) -> String {
        if bytes < 1024 { return Lf("%@ 字节", "\(bytes)") }
        let units = ["KB", "MB", "GB", "TB", "PB"]
        var v = Double(bytes) / 1024
        var i = 0
        while v >= 1000 && i < units.count - 1 { v /= 1024; i += 1 }
        let s: String
        if v < 10 { s = String(format: "%.2f", floor(v * 100) / 100) }
        else if v < 100 { s = String(format: "%.1f", floor(v * 10) / 10) }
        else { s = String(format: "%.0f", floor(v)) }
        return "\(s) \(units[i])"
    }

    static func sizeWithBytes(_ bytes: Int64) -> String {
        Lf("%@ (%@ 字节)", "\(size(bytes))", "\(grouped(bytes))")
    }

    static func duration(_ seconds: Double) -> String {
        if seconds.isNaN || seconds.isInfinite { return L("正在计算...") }
        let s = Int(seconds.rounded(.up))
        if s < 60 { return Lf("约 %@ 秒", "\(max(1, s))") }
        if s < 3600 { return Lf("约 %@ 分钟", "\(s / 60)") }
        return Lf("约 %@ 小时 %@ 分钟", "\(s / 3600)", "\(s % 3600 / 60)")
    }
}

// MARK: - App mode (light / dark)

/// Windows 10 "默认应用模式": light, dark or following macOS.
enum AppMode: String, CaseIterable {
    case system, light, dark
    var title: String {
        switch self {
        case .system: return L("跟随系统")
        case .light: return L("亮")
        case .dark: return L("暗")
        }
    }
}

enum AppTheme {
    static let changed = Notification.Name("REThemeChanged")
    private static var observation: NSKeyValueObservation?
    private static var lastDark: Bool?

    static var isDark: Bool { NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }

    /// Applies the saved mode and starts following macOS appearance changes.
    static func start() {
        apply(Settings.shared.appMode, save: false)
        observation = NSApp.observe(\.effectiveAppearance, options: [.new]) { _, _ in
            DispatchQueue.main.async { refreshIfNeeded() }
        }
    }

    static func apply(_ mode: AppMode, save: Bool = true) {
        if save { Settings.shared.appMode = mode }
        switch mode {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
        refreshIfNeeded()
    }

    private static func refreshIfNeeded() {
        let dark = isDark
        guard dark != lastDark else { return }
        lastDark = dark
        Icons.flush()
        for w in NSApp.windows {
            w.invalidateShadow()
            if let v = w.contentView { redraw(v) }
        }
        NotificationCenter.default.post(name: changed, object: nil)
    }

    private static func redraw(_ v: NSView) {
        v.needsDisplay = true
        v.subviews.forEach(redraw)
    }
}
