import AppKit

/// Original Win10-flavoured shell icons (folders, drives, file types, places).
enum FileIconSet {
    // MARK: building blocks (32 grid)

    static func folder(_ p: P, front: NSColor = IC.folderFront, back: NSColor = IC.folderBack) {
        p.path("M1.5 5.5 H11 L13.5 8 H30.5 V27.5 H1.5 Z", back)
        p.rect(3.5, 9.5, 25, 13, IC.paper, stroke: IC.paperLine, lw: 0.6)
        p.rect(1.5, 12, 29, 15.5, front)
        p.line(1.5, 12.5, 30.5, 12.5, IC.folderHi, lw: 1)
        p.line(1.5, 27, 30.5, 27, IC.folderShade, lw: 1)
    }

    static func folder16(_ p: P) {
        p.path("M0.5 2 H6 L7.5 3.5 H15.5 V14 H0.5 Z", IC.folderBack)
        p.rect(1.5, 4.5, 13, 5, IC.paper)
        p.rect(0.5, 6, 15, 8, IC.folderFront)
        p.line(0.5, 6.5, 15.5, 6.5, IC.folderHi, lw: 1)
    }

    static func page(_ p: P, fill: NSColor = IC.paper) {
        p.path("M6.5 1.5 H20 L26.5 8 V30.5 H6.5 Z", fill, stroke: IC.pageStroke, lw: 1)
        p.path("M20 1.5 V8 H26.5", IC.fold, stroke: IC.pageStroke, lw: 1)
    }

    static func page16(_ p: P) {
        p.path("M2.5 0.5 H10 L13.5 4 V15.5 H2.5 Z", IC.paper, stroke: IC.pageStroke, lw: 1)
        p.path("M10 0.5 V4 H13.5", IC.fold, stroke: IC.pageStroke, lw: 1)
    }

    static func band(_ p: P, _ color: NSColor, _ label: String) {
        p.rect(3, 17, 22, 9, color)
        p.text(label, 3, 17.6, 22, size: 6.2, color: .white)
    }

    static func monitor(_ p: P) {
        p.rect(2.5, 4, 27, 18.5, NSColor(hex: 0x37475A), radius: 1)
        p.rect(4, 5.5, 24, 15.5, NSColor(hex: 0x1E9BE6))
        p.poly([4, 5.5, 18, 5.5, 4, 17], NSColor(hex: 0x52B8F2))
        p.rect(13, 22.5, 6, 3, NSColor(hex: 0x8D9CAC))
        p.rect(8.5, 25.5, 15, 2.5, NSColor(hex: 0x6A7B8D), radius: 0.8)
    }

    static func drive(_ p: P, body: NSColor = IC.silver, top: NSColor = NSColor(hex: 0xF4F4F4), strip: NSColor = NSColor(hex: 0xBDBDBD)) {
        p.path("M5.5 8.5 H26.5 L30 13.5 H2 Z", top, stroke: NSColor(hex: 0x8C8C8C), lw: 1)
        p.rect(2, 13.5, 28, 11, body, stroke: NSColor(hex: 0x8C8C8C), lw: 1)
        p.rect(2.5, 20, 27, 4, strip)
        p.rect(23.5, 21.3, 4, 1.4, NSColor(hex: 0x3AD35A))
    }

    static func cloud(_ p: P, _ c: NSColor) {
        p.path("M9 25 H24 C27.5 25 30 22.5 30 19.5 C30 16.5 27.8 14.2 25 14 C24.2 10 21 7.5 17 7.5 C13.2 7.5 10.2 10 9.4 13.4 C5.6 13.8 2.5 16.8 2.5 20.5 C2.5 23 5 25 9 25 Z", c)
    }

    static func star(_ p: P, cx: CGFloat, cy: CGFloat, r: CGFloat, inner: CGFloat, _ c: NSColor) {
        var pts: [CGFloat] = []
        for i in 0..<10 {
            let a = CGFloat(i) * .pi / 5 - .pi / 2
            let rr = i % 2 == 0 ? r : inner
            pts += [cx + rr * cos(a), cy + rr * sin(a)]
        }
        p.poly(pts, c)
    }

    // emblems drawn on the folder front (32 grid)
    static func emblem(_ p: P, _ kind: String) {
        let b = IC.blue
        switch kind {
        case "documents":
            p.rect(11.5, 12, 9, 12, IC.paper, stroke: b, lw: 1)
            for y in stride(from: CGFloat(15), through: 21, by: 2) { p.line(13.5, y, 18.5, y, b, lw: 1) }
        case "downloads":
            p.path("M14.3 13.5 H17.7 V18.8 H20.8 L16 23.6 L11.2 18.8 H14.3 Z", b)
            p.rect(10.5, 24.6, 11, 1.6, b)
        case "music":
            p.circle(13.2, 23, 2.2, b)
            p.circle(20, 21.5, 2.2, b)
            p.lines([15.2, 23, 15.2, 14.6, 22, 13.2, 22, 21.5], b, lw: 1.5, round: false)
        case "pictures":
            p.rect(10, 14, 12, 10, IC.paper, stroke: b, lw: 1)
            p.rect(11, 15, 10, 8, IC.sky)
            p.poly([11, 23, 14.5, 18.5, 17, 21, 18.5, 19.5, 21, 23], IC.green)
            p.circle(18.6, 17.2, 1.2, IC.yellow)
        case "videos":
            p.rect(10, 14.5, 12, 9.5, b)
            for x in stride(from: CGFloat(11), through: 20.5, by: 2.5) {
                p.rect(x, 15.3, 1.3, 1.2, .white)
                p.rect(x, 21.6, 1.3, 1.2, .white)
            }
            p.poly([14.6, 17.3, 18.4, 19.25, 14.6, 21.2], .white)
        case "apps":
            for (x, y) in [(11.5, 14.5), (16.5, 14.5), (11.5, 19.5), (16.5, 19.5)] as [(CGFloat, CGFloat)] {
                p.rect(x, y, 4, 4, b, radius: 0.8)
            }
        case "home":
            p.circle(16, 16.5, 2.8, b)
            p.path("M10.5 25 C10.5 21.3 13 19.8 16 19.8 C19 19.8 21.5 21.3 21.5 25 Z", b)
        case "zip":
            p.rect(14.5, 12, 3, 15.5, NSColor(hex: 0x6E6E6E))
            for y in stride(from: CGFloat(12.5), through: 22, by: 2) {
                p.rect(15.2, y, 1.6, 1, NSColor(hex: 0xDADADA))
            }
            p.rect(13.8, 23, 4.4, 4, NSColor(hex: 0x9A9A9A), stroke: NSColor(hex: 0x5E5E5E), lw: 0.6)
        case "cloud":
            p.sub(8, 9.5, 0.5) { cloud($0, b) }
        default:
            break
        }
    }

    static func trashBin(_ p: P) {
        p.path("M7 9.5 H25 L23 29.5 H9 Z", NSColor(hex: 0xDCEBF7, alpha: 0.95), stroke: NSColor(hex: 0x6B8CAA), lw: 1)
        for x in stride(from: CGFloat(11), through: 21, by: 2.5) { p.line(x, 11, x + (x - 16) * 0.08, 28, NSColor(hex: 0xA9C3DA), lw: 0.8) }
        p.rect(5.5, 6.5, 21, 3, NSColor(hex: 0xEAF3FB), stroke: NSColor(hex: 0x6B8CAA), lw: 1)
    }

    static func register(_ d: inout [String: IconDef]) {
        d["folder"] = IconDef(grid: 32) { folder($0) }
        d["folder@16"] = IconDef(grid: 16) { folder16($0) }
        for kind in ["documents", "downloads", "music", "pictures", "videos", "apps", "home", "zip", "cloud"] {
            let name = "folder" + kind.prefix(1).uppercased() + kind.dropFirst()
            d[name] = IconDef(grid: 32) { p in folder(p); emblem(p, kind) }
        }
        d["zip"] = d["folderZip"]

        d["desktop"] = IconDef(grid: 32) { p in
            p.rect(2, 5, 28, 21, NSColor(hex: 0x1279C9), radius: 0.5)
            p.rect(3, 6, 26, 16, NSColor(hex: 0x2EA6EE))
            p.poly([3, 6, 20, 6, 3, 18], NSColor(hex: 0x5DC0F5))
            p.rect(3, 22, 26, 3, NSColor(hex: 0x0D4F8A))
            p.rect(4, 22.8, 2, 1.4, NSColor(hex: 0x9FD7FA))
        }

        d["thisPC"] = IconDef(grid: 32) { monitor($0) }

        d["network"] = IconDef(grid: 32) { p in
            p.sub(0, 0, 0.78) { monitor($0) }
            p.line(12.5, 22, 12.5, 26, IC.gray, lw: 1.5)
            p.line(12.5, 26, 19, 26, IC.gray, lw: 1.5)
            p.circle(23.5, 23, 7, NSColor(hex: 0x2C9F4B))
            p.ellipse(20.5, 16, 6, 14, nil, stroke: .white, lw: 1)
            p.line(16.5, 23, 30.5, 23, .white, lw: 1)
            p.line(23.5, 16, 23.5, 30, .white, lw: 1)
        }

        d["quickAccess"] = IconDef(grid: 32) { star($0, cx: 16, cy: 17, r: 14, inner: 6, IC.blue) }

        d["icloud"] = IconDef(grid: 32) { cloud($0, NSColor(hex: 0x3B9AE8)) }

        d["drive"] = IconDef(grid: 32) { drive($0) }
        d["driveSystem"] = IconDef(grid: 32) { p in
            drive(p)
            p.rect(5, 15.5, 2.2, 2.2, IC.blue)
            p.rect(7.6, 15.5, 2.2, 2.2, IC.blue)
            p.rect(5, 18.1, 2.2, 1.4, IC.blue)
            p.rect(7.6, 18.1, 2.2, 1.4, IC.blue)
        }
        d["driveUSB"] = IconDef(grid: 32) { p in
            drive(p, body: NSColor(hex: 0x5E5E5E), top: NSColor(hex: 0x7E7E7E), strip: NSColor(hex: 0x484848))
            p.rect(5, 16, 7, 2, NSColor(hex: 0xBBBBBB))
        }
        d["driveNetwork"] = IconDef(grid: 32) { p in
            p.sub(0, -3, 1) { drive($0) }
            p.rect(15, 21.5, 2, 4.5, IC.green)
            p.rect(7, 26, 18, 2.2, IC.green)
        }
        d["driveOptical"] = IconDef(grid: 32) { p in
            p.circle(16, 16, 13, NSColor(hex: 0xDDE3E8), stroke: IC.gray, lw: 1)
            p.circle(16, 16, 9, NSColor(hex: 0xC6D7E6))
            p.circle(16, 16, 3.5, .white, stroke: IC.gray, lw: 1)
        }

        d["trash"] = IconDef(grid: 32) { trashBin($0) }
        d["trashFull"] = IconDef(grid: 32) { p in
            p.poly([9, 9, 16, 3, 21, 8], IC.paper, stroke: IC.gray, lw: 0.8)
            p.poly([13, 8, 22, 2.5, 24, 8.5], NSColor(hex: 0xFFF3C4), stroke: IC.gray, lw: 0.8)
            trashBin(p)
        }

        // Files
        d["file"] = IconDef(grid: 32) { page($0) }
        d["file@16"] = IconDef(grid: 16) { page16($0) }
        d["fileText"] = IconDef(grid: 32) { p in
            page(p)
            for y in stride(from: CGFloat(12), through: 26, by: 3) { p.line(10, y, 23, y, NSColor(hex: 0x8A8A8A), lw: 1) }
        }
        d["fileText@16"] = IconDef(grid: 16) { p in
            page16(p)
            for y in stride(from: CGFloat(6.5), through: 13.5, by: 2) { p.line(4.5, y, 11.5, y, NSColor(hex: 0x8A8A8A), lw: 1) }
        }
        d["fileImage"] = IconDef(grid: 32) { p in
            page(p)
            p.rect(9.5, 12, 14, 12, IC.sky)
            p.poly([9.5, 24, 14, 17.5, 17.5, 21, 19.5, 19, 23.5, 24], IC.green)
            p.circle(19.5, 15, 1.6, IC.yellow)
        }
        d["fileImage@16"] = IconDef(grid: 16) { p in
            page16(p)
            p.rect(4, 6, 8, 7, IC.sky)
            p.poly([4, 13, 6.5, 9, 8.5, 11, 9.5, 10, 12, 13], IC.green)
        }
        d["fileAudio"] = IconDef(grid: 32) { p in
            page(p)
            p.circle(12.5, 24, 2.4, IC.blue)
            p.circle(20, 22.5, 2.4, IC.blue)
            p.lines([14.7, 24, 14.7, 14, 22.2, 12.3, 22.2, 22.5], IC.blue, lw: 1.6, round: false)
        }
        d["fileAudio@16"] = IconDef(grid: 16) { p in
            page16(p)
            p.circle(6, 12, 1.5, IC.blue)
            p.circle(10, 11, 1.5, IC.blue)
            p.lines([7.3, 12, 7.3, 6, 11.3, 5, 11.3, 11], IC.blue, lw: 1.1, round: false)
        }
        d["fileVideo"] = IconDef(grid: 32) { p in
            page(p)
            p.rect(9, 12, 15, 12, NSColor(hex: 0x3A3A3A))
            for x in stride(from: CGFloat(10), through: 22, by: 3) {
                p.rect(x, 12.8, 1.6, 1.4, .white)
                p.rect(x, 21.8, 1.6, 1.4, .white)
            }
            p.poly([14.5, 15.4, 19.5, 18, 14.5, 20.6], .white)
        }
        d["fileVideo@16"] = IconDef(grid: 16) { p in
            page16(p)
            p.rect(4, 6, 8, 7, NSColor(hex: 0x3A3A3A))
            p.poly([6.8, 7.8, 9.8, 9.5, 6.8, 11.2], .white)
        }
        d["filePDF"] = IconDef(grid: 32) { p in page(p); band(p, IC.red, "PDF") }
        d["fileDoc"] = IconDef(grid: 32) { p in
            page(p)
            for y in stride(from: CGFloat(10), through: 14, by: 2) { p.line(10, y, 23, y, IC.grayLight, lw: 1) }
            band(p, NSColor(hex: 0x2B5FAD), "DOC")
        }
        d["fileSheet"] = IconDef(grid: 32) { p in
            page(p)
            for y in stride(from: CGFloat(9), through: 15, by: 3) { p.line(9, y, 24, y, IC.grayLight, lw: 1) }
            band(p, NSColor(hex: 0x1E7B45), "XLS")
        }
        d["fileSlide"] = IconDef(grid: 32) { p in
            page(p)
            p.rect(10, 8, 13, 7, NSColor(hex: 0xF3D3C3))
            band(p, NSColor(hex: 0xC8501F), "PPT")
        }
        for (key, c) in [("filePDF", IC.red), ("fileDoc", NSColor(hex: 0x2B5FAD)), ("fileSheet", NSColor(hex: 0x1E7B45)), ("fileSlide", NSColor(hex: 0xC8501F))] {
            d[key + "@16"] = IconDef(grid: 16) { p in
                page16(p)
                p.rect(1.5, 8, 10, 5.5, c)
                p.line(3, 10.75, 10, 10.75, .white, lw: 1)
            }
        }
        d["fileCode"] = IconDef(grid: 32) { p in
            page(p)
            p.lines([13, 14, 9.5, 18.5, 13, 23], IC.blue, lw: 1.6)
            p.lines([20, 14, 23.5, 18.5, 20, 23], IC.blue, lw: 1.6)
            p.line(17.8, 13, 15.2, 24, IC.gray, lw: 1.3, round: true)
        }
        d["fileCode@16"] = IconDef(grid: 16) { p in
            page16(p)
            p.lines([6.5, 7, 4.5, 9.5, 6.5, 12], IC.blue, lw: 1.1)
            p.lines([9.5, 7, 11.5, 9.5, 9.5, 12], IC.blue, lw: 1.1)
        }
        d["fileWeb"] = IconDef(grid: 32) { p in
            page(p)
            p.circle(16.5, 19, 6.5, NSColor(hex: 0x3B9AE8))
            p.ellipse(13.5, 12.5, 6, 13, nil, stroke: .white, lw: 0.9)
            p.line(10, 19, 23, 19, .white, lw: 0.9)
        }
        d["fileFont"] = IconDef(grid: 32) { p in
            page(p)
            p.text("Aa", 7, 12.5, 19, size: 9, color: NSColor(hex: 0x3C3C3C))
        }
        d["fileScript"] = IconDef(grid: 32) { p in
            page(p)
            p.rect(9, 12, 15, 12, NSColor(hex: 0x2A2A2A))
            p.lines([11, 15, 14, 17.5, 11, 20], .white, lw: 1.2)
            p.line(15, 21, 20, 21, .white, lw: 1.2)
        }
        d["fileDisk"] = IconDef(grid: 32) { p in
            page(p)
            p.sub(8.5, 11, 0.5) { drive($0) }
        }
        d["fileArchive"] = d["folderZip"]
        d["exe"] = IconDef(grid: 32) { p in
            p.rect(3.5, 6.5, 25, 19, IC.paper, stroke: NSColor(hex: 0x6E6E6E), lw: 1)
            p.rect(4, 7, 24, 4, IC.blue)
            p.rect(6, 14, 8, 1.4, IC.grayLight)
            p.rect(6, 17, 12, 1.4, IC.grayLight)
        }
        d["exe@16"] = IconDef(grid: 16) { p in
            p.rect(1.5, 2.5, 13, 11, IC.paper, stroke: NSColor(hex: 0x6E6E6E), lw: 1)
            p.rect(2, 3, 12, 2.5, IC.blue)
        }

        d["shortcutOverlay"] = IconDef(grid: 32) { p in
            p.rect(0.5, 21, 10.5, 10.5, IC.paper, stroke: NSColor(hex: 0x9A9A9A), lw: 1)
            p.path("M3 29.5 C3 25.5 5 24 8 24", nil, stroke: IC.blue, lw: 1.6)
            p.poly([7, 21.8, 10.2, 24, 7, 26.2], IC.blue)
        }

        // App icon (dock): rounded square with folder
        d["appIcon"] = IconDef(grid: 32) { p in
            p.rect(1.5, 1.5, 29, 29, NSColor(hex: 0x1D2A3A), radius: 6.5)
            p.rect(1.5, 1.5, 29, 9, NSColor(hex: 0x0078D7), radius: 6.5)
            p.rect(1.5, 6, 29, 4.5, NSColor(hex: 0x0078D7))
            p.rect(5, 4.6, 7, 1.6, .white)
            p.rect(13.5, 4.6, 4, 1.6, NSColor(hex: 0x9ED4F6))
            p.rect(19, 4.6, 4, 1.6, NSColor(hex: 0x9ED4F6))
            p.sub(5, 9.5, 0.69) { folder($0) }
        }
        d["tmAppIcon"] = IconDef(grid: 32) { p in
            p.rect(1.5, 1.5, 29, 29, NSColor(hex: 0x1D2A3A), radius: 6.5)
            p.rect(1.5, 1.5, 29, 9, NSColor(hex: 0x0078D7), radius: 6.5)
            p.rect(1.5, 6, 29, 4.5, NSColor(hex: 0x0078D7))
            p.rect(5, 4.6, 7, 1.6, .white)
            p.rect(13.5, 4.6, 4, 1.6, NSColor(hex: 0x9ED4F6))
            p.rect(5, 13, 22, 14, .white, radius: 1)
            for i in 1..<4 { p.line(5, 13 + CGFloat(i) * 3.5, 27, 13 + CGFloat(i) * 3.5, NSColor(hex: 0xD6EBD9), lw: 0.5) }
            p.poly([5, 24, 9, 24, 11.5, 18, 14, 25, 17, 15.5, 20, 22, 22.5, 20, 27, 20, 27, 27, 5, 27], NSColor(hex: 0x3AA655, alpha: 0.22))
            p.lines([5, 24, 9, 24, 11.5, 18, 14, 25, 17, 15.5, 20, 22, 22.5, 20, 27, 20], NSColor(hex: 0x2E9E4A), lw: 1.5)
        }
        d["taskmgr"] = IconDef(grid: 16) { p in
            p.rect(1.5, 2.5, 13, 11, .white, stroke: NSColor(hex: 0x4A4A4A))
            p.rect(1.5, 2.5, 13, 2.5, NSColor(hex: 0x0078D7))
            p.lines([2.5, 11, 5, 11, 6.5, 7.5, 8.5, 12, 10.5, 6.5, 12, 9.5, 13.5, 9.5], NSColor(hex: 0x2E9E4A), lw: 1.2)
        }
    }
}
