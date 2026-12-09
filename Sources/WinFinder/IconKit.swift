import AppKit

/// Tiny vector painter working in a design grid (y grows downward).
final class P {
    let ctx: CGContext
    let k: CGFloat

    init(ctx: CGContext, k: CGFloat) {
        self.ctx = ctx
        self.k = k
    }

    private func setFill(_ c: NSColor) { ctx.setFillColor(c.cgColor) }
    private func setStroke(_ c: NSColor, _ lw: CGFloat) {
        ctx.setStrokeColor(c.cgColor)
        ctx.setLineWidth(lw * k)
    }

    private func paint(_ path: CGPath, _ fill: NSColor?, _ stroke: NSColor?, _ lw: CGFloat, cap: CGLineCap = .butt, join: CGLineJoin = .miter) {
        if let f = fill {
            setFill(f)
            ctx.addPath(path)
            ctx.fillPath()
        }
        if let s = stroke {
            setStroke(s, lw)
            ctx.setLineCap(cap)
            ctx.setLineJoin(join)
            ctx.addPath(path)
            ctx.strokePath()
        }
    }

    func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ fill: NSColor?, stroke: NSColor? = nil, lw: CGFloat = 1, radius: CGFloat = 0) {
        let r = CGRect(x: x * k, y: y * k, width: w * k, height: h * k)
        let path = radius > 0 ? CGPath(roundedRect: r, cornerWidth: radius * k, cornerHeight: radius * k, transform: nil) : CGPath(rect: r, transform: nil)
        paint(path, fill, stroke, lw)
    }

    func poly(_ pts: [CGFloat], _ fill: NSColor?, stroke: NSColor? = nil, lw: CGFloat = 1, close: Bool = true, round: Bool = false) {
        let p = CGMutablePath()
        var i = 0
        while i + 1 < pts.count {
            let pt = CGPoint(x: pts[i] * k, y: pts[i + 1] * k)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
            i += 2
        }
        if close { p.closeSubpath() }
        paint(p, fill, stroke, lw, cap: round ? .round : .butt, join: round ? .round : .miter)
    }

    func line(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ c: NSColor, lw: CGFloat = 1, round: Bool = false) {
        poly([x1, y1, x2, y2], nil, stroke: c, lw: lw, close: false, round: round)
    }

    func lines(_ pts: [CGFloat], _ c: NSColor, lw: CGFloat = 1, round: Bool = true) {
        poly(pts, nil, stroke: c, lw: lw, close: false, round: round)
    }

    func circle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ fill: NSColor?, stroke: NSColor? = nil, lw: CGFloat = 1) {
        let path = CGPath(ellipseIn: CGRect(x: (cx - r) * k, y: (cy - r) * k, width: 2 * r * k, height: 2 * r * k), transform: nil)
        paint(path, fill, stroke, lw)
    }

    func ellipse(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ fill: NSColor?, stroke: NSColor? = nil, lw: CGFloat = 1) {
        let path = CGPath(ellipseIn: CGRect(x: x * k, y: y * k, width: w * k, height: h * k), transform: nil)
        paint(path, fill, stroke, lw)
    }

    func arc(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, from a0: CGFloat, to a1: CGFloat, _ c: NSColor, lw: CGFloat = 1) {
        let p = CGMutablePath()
        p.addArc(center: CGPoint(x: cx * k, y: cy * k), radius: r * k, startAngle: a0 * .pi / 180, endAngle: a1 * .pi / 180, clockwise: false)
        paint(p, nil, c, lw, cap: .round)
    }

    func path(_ d: String, _ fill: NSColor?, stroke: NSColor? = nil, lw: CGFloat = 1, round: Bool = false) {
        paint(SVGPath.parse(d, scale: k), fill, stroke, lw, cap: round ? .round : .butt, join: round ? .round : .miter)
    }

    func text(_ s: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, size: CGFloat, color: NSColor, bold: Bool = true) {
        let ps = NSMutableParagraphStyle()
        ps.alignment = .center
        let font = NSFont.systemFont(ofSize: size * k, weight: bold ? .bold : .regular)
        let a: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: ps]
        NSGraphicsContext.saveGraphicsState()
        (s as NSString).draw(with: NSRect(x: x * k, y: y * k, width: w * k, height: size * k * 1.4), options: [.usesLineFragmentOrigin], attributes: a)
        NSGraphicsContext.restoreGraphicsState()
    }

    /// Draws `body` translated by (dx,dy) and scaled by s (in design units).
    func sub(_ dx: CGFloat, _ dy: CGFloat, _ s: CGFloat, _ body: (P) -> Void) {
        ctx.saveGState()
        ctx.translateBy(x: dx * k, y: dy * k)
        ctx.scaleBy(x: s, y: s)
        body(self)
        ctx.restoreGState()
    }

    func alpha(_ a: CGFloat, _ body: (P) -> Void) {
        ctx.saveGState()
        ctx.setAlpha(a)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        body(self)
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }
}

/// Minimal SVG path-data parser (M L H V C S Q Z, absolute + relative).
enum SVGPath {
    static func parse(_ d: String, scale k: CGFloat) -> CGPath {
        var tokens: [Any] = []
        var i = d.startIndex
        while i < d.endIndex {
            let ch = d[i]
            if ch.isLetter {
                tokens.append(ch)
                i = d.index(after: i)
            } else if ch == "-" || ch == "+" || ch == "." || ch.isNumber {
                var j = i
                var s = ""
                var seenDot = false
                var seenExp = false
                if d[j] == "-" || d[j] == "+" { s.append(d[j]); j = d.index(after: j) }
                while j < d.endIndex {
                    let c = d[j]
                    if c.isNumber { s.append(c) }
                    else if c == "." && !seenDot && !seenExp { seenDot = true; s.append(c) }
                    else if (c == "e" || c == "E") && !seenExp { seenExp = true; s.append(c) }
                    else if (c == "-" || c == "+") && (s.last == "e" || s.last == "E") { s.append(c) }
                    else { break }
                    j = d.index(after: j)
                }
                tokens.append(CGFloat(Double(s) ?? 0))
                i = j
            } else {
                i = d.index(after: i)
            }
        }

        let p = CGMutablePath()
        var cur = CGPoint.zero, start = CGPoint.zero, lastCtrl: CGPoint? = nil
        var cmd: Character = "M"
        var idx = 0
        func num() -> CGFloat {
            guard idx < tokens.count, let v = tokens[idx] as? CGFloat else { return 0 }
            idx += 1
            return v
        }
        func hasNum() -> Bool { idx < tokens.count && tokens[idx] is CGFloat }
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) }

        while idx < tokens.count {
            if let c = tokens[idx] as? Character { cmd = c; idx += 1 }
            let rel = cmd.isLowercase
            let base = rel ? cur : .zero
            switch cmd.uppercased().first! {
            case "M":
                let x = num() + base.x, y = num() + base.y
                cur = CGPoint(x: x, y: y); start = cur
                p.move(to: pt(x, y))
                cmd = rel ? "l" : "L"
                lastCtrl = nil
            case "L":
                let x = num() + base.x, y = num() + base.y
                cur = CGPoint(x: x, y: y)
                p.addLine(to: pt(x, y))
                lastCtrl = nil
            case "H":
                let x = num() + (rel ? cur.x : 0)
                cur.x = x
                p.addLine(to: pt(cur.x, cur.y))
                lastCtrl = nil
            case "V":
                let y = num() + (rel ? cur.y : 0)
                cur.y = y
                p.addLine(to: pt(cur.x, cur.y))
                lastCtrl = nil
            case "C":
                let x1 = num() + base.x, y1 = num() + base.y
                let x2 = num() + base.x, y2 = num() + base.y
                let x = num() + base.x, y = num() + base.y
                p.addCurve(to: pt(x, y), control1: pt(x1, y1), control2: pt(x2, y2))
                lastCtrl = CGPoint(x: x2, y: y2)
                cur = CGPoint(x: x, y: y)
            case "S":
                let c1 = lastCtrl.map { CGPoint(x: 2 * cur.x - $0.x, y: 2 * cur.y - $0.y) } ?? cur
                let x2 = num() + base.x, y2 = num() + base.y
                let x = num() + base.x, y = num() + base.y
                p.addCurve(to: pt(x, y), control1: pt(c1.x, c1.y), control2: pt(x2, y2))
                lastCtrl = CGPoint(x: x2, y: y2)
                cur = CGPoint(x: x, y: y)
            case "Q":
                let x1 = num() + base.x, y1 = num() + base.y
                let x = num() + base.x, y = num() + base.y
                p.addQuadCurve(to: pt(x, y), control: pt(x1, y1))
                lastCtrl = nil
                cur = CGPoint(x: x, y: y)
            case "Z":
                p.closeSubpath()
                cur = start
                lastCtrl = nil
                // a number directly after Z would be malformed; skip
                while hasNum() { idx += 1 }
            default:
                idx += 1
            }
        }
        return p
    }
}

struct IconDef {
    let grid: CGFloat
    let draw: (P) -> Void
}

enum Icons {
    static var defs: [String: IconDef] = {
        var d: [String: IconDef] = [:]
        FileIconSet.register(&d)
        CommandIconSet.register(&d)
        return d
    }()

    private static var cache: [String: NSImage] = [:]

    static func has(_ name: String) -> Bool { defs[name] != nil }

    /// Drops rendered icons so they are drawn again for a new appearance.
    static func flush() { cache.removeAll() }

    /// Returns a resolution independent image. A "<name>@16" variant is preferred for small sizes.
    static func img(_ name: String, _ size: CGFloat) -> NSImage {
        let key = "\(name)#\(size)"
        if let c = cache[key] { return c }
        var def = defs[name] ?? defs["file"]!
        if size <= 20, let small = defs[name + "@16"] { def = small }
        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            def.draw(P(ctx: ctx, k: size / def.grid))
            return true
        }
        cache[key] = image
        return image
    }

    /// Composes an icon with the shortcut arrow overlay.
    static func withOverlay(_ base: NSImage, size: CGFloat) -> NSImage {
        let overlay = img("shortcutOverlay", size)
        return NSImage(size: NSSize(width: size, height: size), flipped: true) { r in
            base.drawW10(in: r)
            overlay.drawW10(in: r)
            return true
        }
    }
}

// Shared palette for icons
enum IC {
    static let folderBack = NSColor(hex: 0xE3A43A)
    static let folderFront = NSColor(hex: 0xFFCA54)
    static let folderHi = NSColor(hex: 0xFFE29A)
    static let folderShade = NSColor(hex: 0xE9B246)
    static let paper = NSColor.white
    static let paperLine = NSColor(hex: 0xD9D9D9)
    static let pageStroke = NSColor(hex: 0x8F8F8F)
    static let fold = NSColor(hex: 0xEDEDED)
    static let blue = NSColor(hex: 0x2B88D8)
    static let blueDark = NSColor(hex: 0x16609F)
    static let blueLight = NSColor(hex: 0x9ED4F6)
    static let sky = NSColor(hex: 0x8FD0F5)
    static let green = NSColor(hex: 0x3AA655)
    static let greenDark = NSColor(hex: 0x2B7F40)
    static let red = NSColor(hex: 0xD13438)
    static let orange = NSColor(hex: 0xE8762B)
    static let yellow = NSColor(hex: 0xF7C325)
    static let gray = NSColor(hex: 0x7A7A7A)
    static let grayDark = NSColor(hex: 0x4A4A4A)
    static let grayLight = NSColor(hex: 0xC8C8C8)
    static let silver = NSColor(hex: 0xE4E4E4)
    static let ink = W10.dyn(0x3C3C3C, 0xD6D6D6)
}
