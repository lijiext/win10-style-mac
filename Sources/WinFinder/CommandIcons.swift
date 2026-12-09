import AppKit

/// Ribbon / toolbar command icons (original drawings in a Win10 flat style).
enum CommandIconSet {
    typealias F = FileIconSet

    static func smallPage(_ p: P, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, lines: Bool = true) {
        let f = min(w, h) * 0.3
        p.path("M\(x + 0.5) \(y + 0.5) H\(x + w - f - 0.5) L\(x + w - 0.5) \(y + f + 0.5) V\(y + h - 0.5) H\(x + 0.5) Z", IC.paper, stroke: IC.pageStroke, lw: 1)
        if lines {
            var ly = y + f + 2.5
            while ly < y + h - 2 {
                p.line(x + 2.5, ly, x + w - 2.5, ly, IC.grayLight, lw: 1)
                ly += 2.5
            }
        }
    }

    static func clipboard(_ p: P, _ x: CGFloat, _ y: CGFloat, _ s: CGFloat) {
        p.sub(x, y, s) { p in
            p.rect(3.5, 4.5, 19, 25, NSColor(hex: 0xB98A52), stroke: NSColor(hex: 0x82592C), lw: 1, radius: 1.2)
            p.rect(6, 7.5, 14, 19.5, NSColor(hex: 0xF6F0E3))
            p.rect(8.5, 2.5, 9, 5, NSColor(hex: 0x9A9A9A), stroke: NSColor(hex: 0x5E5E5E), lw: 1, radius: 1)
        }
    }

    static func blueArrowRight(_ p: P, _ x: CGFloat, _ y: CGFloat, _ s: CGFloat) {
        p.sub(x, y, s) { p in
            p.path("M1 6 H9 V2 L16 8.5 L9 15 V11 H1 Z", IC.blue)
        }
    }

    static func redX(_ p: P, _ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, lw: CGFloat) {
        p.line(cx - r, cy - r, cx + r, cy + r, IC.red, lw: lw)
        p.line(cx + r, cy - r, cx - r, cy + r, IC.red, lw: lw)
    }

    static func sparkle(_ p: P, _ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) {
        let c = NSColor(hex: 0xF5A300)
        for i in 0..<8 {
            let a = CGFloat(i) * .pi / 4
            let r0 = r * 0.35, r1 = i % 2 == 0 ? r : r * 0.7
            p.line(cx + r0 * cos(a), cy + r0 * sin(a), cx + r1 * cos(a), cy + r1 * sin(a), c, lw: r * 0.28, round: true)
        }
    }

    static func checkSheet(_ p: P) {
        p.rect(5.5, 2.5, 21, 27, IC.paper, stroke: IC.pageStroke, lw: 1)
        for (i, y) in [CGFloat(8), 14, 20].enumerated() {
            p.lines([8.5, y, 10, y + 1.8, 13, y - 1.8], i == 0 ? IC.red : IC.green, lw: 1.5)
            p.line(15, y, 23.5, y, IC.grayLight, lw: 1.2)
        }
    }

    static func windowFrame(_ p: P, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
        p.rect(x + 0.5, y + 0.5, w - 1, h - 1, IC.paper, stroke: NSColor(hex: 0x6E6E6E), lw: 1)
        p.rect(x + 1, y + 1, w - 2, 2.5, NSColor(hex: 0xBFD8EE))
    }

    static func gear(_ p: P, _ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ c: NSColor) {
        for i in 0..<8 {
            let a = CGFloat(i) * .pi / 4
            p.line(cx + r * 0.6 * cos(a), cy + r * 0.6 * sin(a), cx + r * cos(a), cy + r * sin(a), c, lw: r * 0.38)
        }
        p.circle(cx, cy, r * 0.72, c)
        p.circle(cx, cy, r * 0.3, .white)
    }

    static func layoutGlyph(_ p: P, _ kind: String) {
        let c = NSColor(hex: 0x5B7FA6)
        let l = NSColor(hex: 0x9A9A9A)
        switch kind {
        case "xl": p.rect(2.5, 2.5, 11, 11, nil, stroke: c, lw: 1); p.rect(4.5, 4.5, 7, 7, c)
        case "l":
            for (x, y) in [(2, 2), (9, 2), (2, 9), (9, 9)] as [(CGFloat, CGFloat)] { p.rect(x, y, 5, 5, c) }
        case "m":
            for x in [CGFloat(1.5), 6.5, 11.5] { for y in [CGFloat(1.5), 6.5, 11.5] { p.rect(x, y, 3, 3, c) } }
        case "s":
            for y in [CGFloat(2), 7, 12] {
                p.rect(1.5, y, 2.5, 2.5, c); p.line(5, y + 1.25, 7.5, y + 1.25, l)
                p.rect(9, y, 2.5, 2.5, c); p.line(12.5, y + 1.25, 15, y + 1.25, l)
            }
        case "list":
            for y in [CGFloat(2.5), 6.5, 10.5] {
                p.rect(1.5, y, 2, 2, c); p.line(4.5, y + 1, 7.5, y + 1, l)
                p.rect(9, y, 2, 2, c); p.line(12, y + 1, 15, y + 1, l)
            }
        case "details":
            for y in [CGFloat(2.5), 6.5, 10.5] {
                p.rect(1.5, y, 2, 2, c); p.line(4.5, y + 1, 8, y + 1, l); p.line(9.5, y + 1, 12, y + 1, l); p.line(13, y + 1, 15, y + 1, l)
            }
        case "tiles":
            for y in [CGFloat(2), 9] {
                p.rect(1.5, y, 5, 5, c); p.line(7.5, y + 1.5, 14.5, y + 1.5, l); p.line(7.5, y + 3.5, 12, y + 3.5, l)
            }
        default: // content
            for y in [CGFloat(1.5), 8.5] {
                p.rect(1.5, y, 4, 4, c); p.line(6.5, y + 1, 11, y + 1, l); p.line(6.5, y + 3, 9.5, y + 3, l); p.line(12, y + 1, 15, y + 1, l)
                p.line(1, y + 6, 15, y + 6, NSColor(hex: 0xD5D5D5), lw: 0.6)
            }
        }
    }

    static func register(_ d: inout [String: IconDef]) {
        // --- Clipboard group
        d["cmdPin"] = IconDef(grid: 32) { p in
            p.path("M18 2 L30 14 L27.2 15.2 L21.2 21.2 L21.5 26 L19.5 28 L4 12.5 L6 10.5 L10.8 10.8 L16.8 4.8 Z", IC.blue)
            p.line(11.5, 20.5, 3, 29, NSColor(hex: 0x5E5E5E), lw: 2, round: true)
            p.path("M18 2 L30 14 L27.2 15.2 L16.8 4.8 Z", IC.blueDark)
        }
        d["cmdPin@16"] = IconDef(grid: 16) { p in
            p.path("M9 1 L15 7 L13.6 7.6 L10.6 10.6 L10.7 13 L9.7 14 L2 6.3 L3 5.3 L5.4 5.4 L8.4 2.4 Z", NSColor(hex: 0x7A7A7A))
            p.line(5.8, 10.2, 1.5, 14.5, NSColor(hex: 0x7A7A7A), lw: 1.2)
        }
        d["cmdCopy"] = IconDef(grid: 32) { p in
            smallPage(p, 3, 2, 17, 21)
            smallPage(p, 12, 9, 17, 21)
        }
        d["cmdCopy@16"] = IconDef(grid: 16) { p in
            smallPage(p, 1, 1, 9, 11, lines: false)
            smallPage(p, 6, 4, 9, 11, lines: false)
        }
        d["cmdPaste"] = IconDef(grid: 32) { p in
            clipboard(p, 0, 0, 1)
            smallPage(p, 13, 11, 16, 19)
        }
        d["cmdPaste@16"] = IconDef(grid: 16) { p in
            clipboard(p, 0, 0, 0.5)
            smallPage(p, 7, 6, 8, 9.5, lines: false)
        }
        d["cmdCut@16"] = IconDef(grid: 16) { p in
            p.circle(4.5, 12, 2.3, nil, stroke: IC.ink, lw: 1.2)
            p.circle(11.5, 12, 2.3, nil, stroke: IC.ink, lw: 1.2)
            p.line(5.8, 10, 11, 1.5, IC.ink, lw: 1.2)
            p.line(10.2, 10, 5, 1.5, IC.ink, lw: 1.2)
        }
        d["cmdCut"] = IconDef(grid: 32) { p in p.sub(0, 0, 2) { d16 in
            d16.circle(4.5, 12, 2.3, nil, stroke: IC.ink, lw: 1.2)
            d16.circle(11.5, 12, 2.3, nil, stroke: IC.ink, lw: 1.2)
            d16.line(5.8, 10, 11, 1.5, IC.ink, lw: 1.2)
            d16.line(10.2, 10, 5, 1.5, IC.ink, lw: 1.2)
        } }
        d["cmdCopyPath@16"] = IconDef(grid: 16) { p in
            smallPage(p, 1, 1, 9, 11, lines: false)
            smallPage(p, 6, 4, 9, 11, lines: false)
            p.line(8, 9, 13, 9, IC.blue, lw: 1)
            p.line(8, 11.5, 12, 11.5, IC.blue, lw: 1)
        }
        d["cmdPasteShortcut@16"] = IconDef(grid: 16) { p in
            clipboard(p, 0, 0, 0.5)
            p.rect(7.5, 7.5, 8, 8, IC.paper, stroke: IC.gray, lw: 1)
            p.path("M9.5 14 C9.5 11.5 10.5 10.5 12.5 10.5", nil, stroke: IC.blue, lw: 1.2)
            p.poly([12, 8.8, 14.2, 10.5, 12, 12.2], IC.blue)
        }

        // --- Organize
        d["cmdMoveTo"] = IconDef(grid: 32) { p in
            p.sub(6, 8, 0.8) { F.folder($0) }
            blueArrowRight(p, 0, 1, 0.9)
        }
        d["cmdCopyTo"] = IconDef(grid: 32) { p in
            p.sub(6, 8, 0.8) { F.folder($0) }
            smallPage(p, 1, 1, 9, 11, lines: false)
            blueArrowRight(p, 6, 3, 0.55)
        }
        d["cmdDelete"] = IconDef(grid: 32) { p in redX(p, 16, 16, 10, lw: 4.2) }
        d["cmdDelete@16"] = IconDef(grid: 16) { p in redX(p, 8, 8, 5, lw: 2.2) }
        d["cmdRename"] = IconDef(grid: 32) { p in
            p.rect(2.5, 10.5, 27, 12, IC.paper, stroke: NSColor(hex: 0x6E6E6E), lw: 1)
            p.rect(5, 13.5, 13, 6, IC.selFillIcon)
            p.line(23, 7, 23, 26, IC.ink, lw: 1.4)
            p.line(20.5, 7, 25.5, 7, IC.ink, lw: 1.4)
            p.line(20.5, 26, 25.5, 26, IC.ink, lw: 1.4)
        }
        d["cmdRename@16"] = IconDef(grid: 16) { p in
            p.rect(0.5, 4.5, 15, 7, IC.paper, stroke: NSColor(hex: 0x6E6E6E), lw: 1)
            p.rect(2, 6, 7, 4, IC.selFillIcon)
            p.line(12, 2.5, 12, 13.5, IC.ink, lw: 1)
        }

        // --- New
        d["cmdNewFolder"] = IconDef(grid: 32) { p in
            p.sub(2, 4, 0.9) { F.folder($0) }
            sparkle(p, 25, 7, 6)
        }
        d["cmdNewFolder@16"] = IconDef(grid: 16) { p in
            p.sub(0, 2, 0.85) { F.folder16($0) }
            sparkle(p, 12.5, 3.5, 3.2)
        }
        d["cmdNewItem@16"] = IconDef(grid: 16) { p in
            F.page16(p)
            sparkle(p, 12.5, 12.5, 3.4)
        }
        d["cmdEasyAccess@16"] = IconDef(grid: 16) { p in
            p.sub(0, 3, 0.85) { F.folder16($0) }
            p.path("M9 1 L15 7 L12 7 L12 11 L9 11 Z", IC.green)
        }

        // --- Open
        d["cmdProperties"] = IconDef(grid: 32) { checkSheet($0) }
        d["cmdProperties@16"] = IconDef(grid: 16) { p in
            p.rect(2.5, 1.5, 11, 13, IC.paper, stroke: IC.pageStroke, lw: 1)
            p.lines([4.5, 5, 5.5, 6.2, 7.5, 3.8], IC.red, lw: 1.1)
            p.line(8.5, 5, 11.5, 5, IC.grayLight)
            p.lines([4.5, 10, 5.5, 11.2, 7.5, 8.8], IC.green, lw: 1.1)
            p.line(8.5, 10, 11.5, 10, IC.grayLight)
        }
        d["cmdOpen@16"] = IconDef(grid: 16) { p in
            F.page16(p)
            p.path("M6 12 L11 7 M8 7 H11 V10", nil, stroke: IC.blue, lw: 1.4)
        }
        d["cmdEdit@16"] = IconDef(grid: 16) { p in
            p.path("M2 14 L3 10.5 L11 2.5 L13.5 5 L5.5 13 Z", NSColor(hex: 0xF4B400), stroke: NSColor(hex: 0x9A6B00), lw: 0.8)
            p.poly([2, 14, 3, 10.5, 5.5, 13], NSColor(hex: 0x3C3C3C))
        }
        d["cmdHistory@16"] = IconDef(grid: 16) { p in
            p.circle(8, 8, 6.5, IC.paper, stroke: IC.blue, lw: 1.3)
            p.lines([8, 4, 8, 8, 11, 9.5], IC.ink, lw: 1.1)
        }

        // --- Select
        d["cmdSelectAll@16"] = IconDef(grid: 16) { p in
            for y in [CGFloat(1.5), 6, 10.5] {
                p.rect(1, y, 14, 3.5, IC.selFillIcon, stroke: IC.blue, lw: 0.6)
                p.rect(2.5, y + 0.8, 2, 2, IC.blue)
            }
        }
        d["cmdSelectNone@16"] = IconDef(grid: 16) { p in
            for y in [CGFloat(1.5), 6, 10.5] {
                p.rect(1, y, 14, 3.5, nil, stroke: IC.grayLight, lw: 0.6)
                p.rect(2.5, y + 0.8, 2, 2, IC.gray)
            }
        }
        d["cmdInvert@16"] = IconDef(grid: 16) { p in
            for (i, y) in [CGFloat(1.5), 6, 10.5].enumerated() {
                if i == 1 { p.rect(1, y, 14, 3.5, nil, stroke: IC.grayLight, lw: 0.6) }
                else { p.rect(1, y, 14, 3.5, IC.selFillIcon, stroke: IC.blue, lw: 0.6) }
                p.rect(2.5, y + 0.8, 2, 2, i == 1 ? IC.gray : IC.blue)
            }
        }

        // --- Share tab
        d["cmdShare"] = IconDef(grid: 32) { p in
            p.path("M5 14 V28 H27 V14", nil, stroke: IC.ink, lw: 1.6)
            p.path("M16 3 L22 9 H18 V20 H14 V9 H10 Z", IC.blue)
        }
        d["cmdEmail"] = IconDef(grid: 32) { p in
            p.rect(2.5, 7.5, 27, 18, IC.paper, stroke: IC.gray, lw: 1)
            p.lines([3, 8, 16, 18, 29, 8], IC.blue, lw: 1.4, round: false)
        }
        d["cmdZip"] = IconDef(grid: 32) { p in F.folder(p); F.emblem(p, "zip") }
        d["cmdBurn@16"] = IconDef(grid: 16) { p in
            p.circle(8, 8, 6.5, NSColor(hex: 0xDDE3E8), stroke: IC.gray, lw: 0.8)
            p.circle(8, 8, 2, .white, stroke: IC.gray, lw: 0.8)
            p.circle(12.5, 3.5, 2.2, IC.red)
        }
        d["cmdPrint@16"] = IconDef(grid: 16) { p in
            p.rect(4, 1.5, 8, 5, IC.paper, stroke: IC.gray, lw: 0.8)
            p.rect(1, 6, 14, 6, NSColor(hex: 0x8A8A8A), radius: 1)
            p.rect(4, 10, 8, 5, IC.paper, stroke: IC.gray, lw: 0.8)
            p.rect(12, 7.5, 1.5, 1, NSColor(hex: 0x3AD35A))
        }
        d["cmdFax@16"] = IconDef(grid: 16) { p in
            p.rect(1, 6, 14, 8, NSColor(hex: 0x8A8A8A), radius: 1)
            p.rect(6, 2, 7, 5, IC.paper, stroke: IC.gray, lw: 0.8)
            p.rect(2, 4, 3, 9, NSColor(hex: 0x5A5A5A), radius: 1)
        }
        d["cmdStopShare"] = IconDef(grid: 32) { p in
            p.sub(2, 4, 0.9) { F.folder($0) }
            p.circle(23, 23, 7, IC.paper)
            p.circle(23, 23, 6, nil, stroke: IC.red, lw: 2)
            p.line(19, 27, 27, 19, IC.red, lw: 2)
        }
        d["cmdSecurity"] = IconDef(grid: 32) { p in
            p.path("M16 3 L27 7 V15 C27 22 22 27 16 29.5 C10 27 5 22 5 15 V7 Z", IC.blue)
            p.path("M16 3 L27 7 V15 C27 22 22 27 16 29.5 Z", IC.blueDark)
        }
        d["cmdAirDrop@16"] = IconDef(grid: 16) { p in
            p.arc(8, 9, 6.5, from: 200, to: 340, IC.blue, lw: 1.3)
            p.arc(8, 9, 4, from: 200, to: 340, IC.blue, lw: 1.3)
            p.circle(8, 9.5, 1.5, IC.blue)
            p.line(8, 11, 8, 15, IC.blue, lw: 1.3)
        }
        d["cmdUsers@16"] = IconDef(grid: 16) { p in
            p.circle(6, 5, 2.6, IC.blue)
            p.path("M1.5 14 C1.5 10.5 3.5 9 6 9 C8.5 9 10.5 10.5 10.5 14 Z", IC.blue)
            p.circle(11.5, 6, 2, IC.gray)
            p.path("M11 9.5 C13.5 9.5 15 11 15 14 H11.5", IC.gray)
        }

        // --- View tab
        d["cmdNavPane"] = IconDef(grid: 32) { p in
            windowFrame(p, 2, 4, 28, 24)
            p.rect(3, 7.5, 9, 19.5, IC.selFillIcon)
            p.line(12.5, 7, 12.5, 27, NSColor(hex: 0x6E6E6E))
            for y in stride(from: CGFloat(10), through: 22, by: 4) { p.rect(4.5, y, 2, 2, IC.folderFront); p.line(7.5, y + 1, 10.5, y + 1, IC.gray) }
        }
        d["cmdPreviewPane@16"] = IconDef(grid: 16) { p in
            windowFrame(p, 0, 1, 16, 14)
            p.rect(9, 4, 6, 10, IC.sky)
            p.poly([9, 14, 11.5, 9.5, 15, 14], IC.green)
        }
        d["cmdDetailsPane@16"] = IconDef(grid: 16) { p in
            windowFrame(p, 0, 1, 16, 14)
            p.rect(9, 4, 6, 10, IC.selFillIcon)
            for y in [CGFloat(6), 8.5, 11] { p.line(10, y, 14, y, IC.blue) }
        }
        for k in ["xl", "l", "m", "s", "list", "details", "tiles", "content"] {
            d["layout_" + k] = IconDef(grid: 16) { layoutGlyph($0, k) }
        }
        d["cmdSortBy"] = IconDef(grid: 32) { p in
            for (i, y) in [CGFloat(7), 13, 19, 25].enumerated() {
                p.rect(3, y - 1.5, 3, 3, IC.blue)
                p.line(8, y, CGFloat(20 - i * 2), y, IC.gray, lw: 1.3)
            }
            p.line(26, 4, 26, 27, IC.ink, lw: 1.5)
            p.lines([22, 23, 26, 27.5, 30, 23], IC.ink, lw: 1.5)
        }
        d["cmdGroupBy@16"] = IconDef(grid: 16) { p in
            p.line(1, 2, 15, 2, IC.blue, lw: 1)
            p.rect(3, 4, 2, 2, IC.gray); p.line(6, 5, 13, 5, IC.grayLight)
            p.line(1, 9, 15, 9, IC.blue, lw: 1)
            p.rect(3, 11, 2, 2, IC.gray); p.line(6, 12, 13, 12, IC.grayLight)
        }
        d["cmdAddColumns@16"] = IconDef(grid: 16) { p in
            p.rect(0.5, 2.5, 10, 11, IC.paper, stroke: IC.gray, lw: 1)
            p.line(4, 3, 4, 13, IC.gray); p.line(7, 3, 7, 13, IC.gray)
            p.line(12.5, 4, 12.5, 11, IC.green, lw: 1.6); p.line(9, 7.5, 16, 7.5, IC.green, lw: 1.6)
        }
        d["cmdSizeColumns@16"] = IconDef(grid: 16) { p in
            p.rect(0.5, 2.5, 15, 11, IC.paper, stroke: IC.gray, lw: 1)
            p.line(8, 3, 8, 13, IC.gray)
            p.lines([2.5, 8, 6, 8], IC.blue, lw: 1.1)
            p.lines([3.8, 6.5, 2.5, 8, 3.8, 9.5], IC.blue, lw: 1.1)
            p.lines([10, 8, 13.5, 8], IC.blue, lw: 1.1)
            p.lines([12.2, 6.5, 13.5, 8, 12.2, 9.5], IC.blue, lw: 1.1)
        }
        d["cmdHideSelected"] = IconDef(grid: 32) { p in
            p.alpha(0.45) { smallPage($0, 3, 2, 17, 21) }
            smallPage(p, 12, 9, 17, 21)
            p.circle(23, 23, 6.5, IC.paper, stroke: IC.gray, lw: 1.5)
            p.line(18.5, 27.5, 27.5, 18.5, IC.gray, lw: 1.5)
        }
        d["cmdOptions"] = IconDef(grid: 32) { p in
            checkSheet(p)
            gear(p, 23.5, 23.5, 7, NSColor(hex: 0x5E6E80))
        }

        // --- Computer tab
        d["cmdMedia"] = IconDef(grid: 32) { p in
            F.monitor(p)
            p.poly([13, 9, 20, 13.25, 13, 17.5], .white)
        }
        d["cmdMapDrive"] = IconDef(grid: 32) { p in
            p.sub(0, 0, 1) { FileIconSet.drive($0) }
            p.rect(15, 24, 2, 4, IC.green)
            p.rect(7, 27.5, 18, 2, IC.green)
        }
        d["cmdAddNetLoc"] = IconDef(grid: 32) { p in
            p.sub(0, 2, 0.85) { F.monitor($0) }
            p.circle(24.5, 24.5, 6.5, IC.green)
            p.line(24.5, 21, 24.5, 28, .white, lw: 1.6)
            p.line(21, 24.5, 28, 24.5, .white, lw: 1.6)
        }
        d["cmdSettings"] = IconDef(grid: 32) { p in gear(p, 16, 16, 13, NSColor(hex: 0x5E6E80)) }
        d["cmdUninstall@16"] = IconDef(grid: 16) { p in
            windowFrame(p, 0, 1, 14, 12)
            redX(p, 11.5, 11.5, 3, lw: 1.6)
        }
        d["cmdSysProps@16"] = IconDef(grid: 16) { p in
            p.sub(0, 0, 0.5) { F.monitor($0) }
            p.lines([8, 11, 10, 13.5, 15, 7.5], IC.green, lw: 1.6)
        }
        d["cmdManage@16"] = IconDef(grid: 16) { p in
            p.sub(0, 0, 0.5) { F.monitor($0) }
            gear(p, 11.5, 11.5, 4.3, NSColor(hex: 0x5E6E80))
        }

        // --- Search tab
        d["cmdCurrentFolder@16"] = IconDef(grid: 16) { F.folder16($0) }
        d["cmdSubfolders@16"] = IconDef(grid: 16) { p in
            p.sub(0, 0, 0.55) { F.folder16($0) }
            p.lines([3, 9, 3, 13, 6.5, 13], IC.gray, lw: 1, round: false)
            p.sub(7, 8.5, 0.55) { F.folder16($0) }
        }
        d["cmdCloseSearch"] = IconDef(grid: 32) { p in redX(p, 16, 16, 9, lw: 3.6) }
        d["cmdOpenLocation"] = IconDef(grid: 32) { p in
            F.folder(p)
            p.path("M12 24 L21 15 M16 15 H21 V20", nil, stroke: IC.blue, lw: 2.2)
        }
        d["cmdSearchFilter@16"] = IconDef(grid: 16) { p in
            p.path("M1.5 2.5 H14.5 L9.5 8.5 V13.5 L6.5 12 V8.5 Z", IC.paper, stroke: IC.gray, lw: 1)
        }

        // --- File menu / misc
        d["cmdNewWindow"] = IconDef(grid: 32) { p in
            windowFrame(p, 2, 3, 22, 18)
            windowFrame(p, 8, 10, 22, 18)
            sparkle(p, 26, 6, 5)
        }
        d["cmdTerminal"] = IconDef(grid: 32) { p in
            p.rect(2.5, 4.5, 27, 23, NSColor(hex: 0x1F1F1F), stroke: NSColor(hex: 0x6E6E6E), lw: 1)
            p.rect(3, 5, 26, 3, NSColor(hex: 0x5E5E5E))
            p.lines([7, 12.5, 11.5, 16, 7, 19.5], .white, lw: 1.6)
            p.line(13, 21, 20, 21, .white, lw: 1.6)
        }
        d["cmdFolderOptions"] = IconDef(grid: 32) { p in
            F.folder(p)
            gear(p, 23, 22, 7, NSColor(hex: 0x5E6E80))
        }
        d["cmdHelp"] = IconDef(grid: 32) { p in
            p.circle(16, 16, 13, IC.blue)
            p.text("?", 6, 5.5, 20, size: 15, color: .white)
        }
        d["cmdClose"] = IconDef(grid: 32) { p in
            windowFrame(p, 3, 4, 26, 22)
            redX(p, 22, 22, 5, lw: 2.6)
        }
        d["cmdQATDropdown@16"] = IconDef(grid: 16) { p in
            p.line(4, 5.5, 12, 5.5, IC.ink, lw: 1)
            p.poly([4.5, 8.5, 11.5, 8.5, 8, 12], IC.ink)
        }
        d["cmdUndo@16"] = IconDef(grid: 16) { p in
            p.path("M4 6 H10 C12.5 6 14 7.8 14 10 C14 12.2 12.5 14 10 14 H7", nil, stroke: IC.blue, lw: 1.5)
            p.poly([1.5, 6, 5.5, 2.5, 5.5, 9.5], IC.blue)
        }
        d["cmdRefresh@16"] = IconDef(grid: 16) { p in
            p.arc(8, 8, 5.5, from: -40, to: 260, IC.blue, lw: 1.5)
            p.poly([11, 0.5, 14.5, 4.8, 9.6, 5.8], IC.blue)
        }
        d["cmdExtract"] = IconDef(grid: 32) { p in
            F.folder(p)
            F.emblem(p, "zip")
            p.path("M20 2 H27 V9", nil, stroke: IC.blue, lw: 2)
            p.line(27, 2, 19.5, 9.5, IC.blue, lw: 2)
        }
    }
}

extension IC {
    static let selFillIcon = NSColor(hex: 0xCCE8FF)
}
