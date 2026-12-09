import AppKit

enum PerfKind: Equatable {
    case cpu, mem, disk(Int), net(Int), gpu
}

enum PerfColor {
    static let cpu = NSColor(hex: 0x117DBB)
    static let mem = NSColor(hex: 0x8B12AE)
    static let disk = NSColor(hex: 0x4DA60C)
    static let net = NSColor(hex: 0xA74F01)
    static let gpu = NSColor(hex: 0x117DBB)

    static func of(_ k: PerfKind) -> NSColor {
        switch k {
        case .cpu: return cpu
        case .mem: return mem
        case .disk: return disk
        case .net: return net
        case .gpu: return gpu
        }
    }
}

/// Picks a "nice" ceiling for auto-scaled graphs (bytes per second).
func niceScale(_ v: Double, bits: Bool) -> Double {
    let K: Double = 1024, M: Double = 1_048_576, G: Double = 1_073_741_824
    let bitSteps: [Double] = [100e3, 500e3, 1e6, 5e6, 10e6, 50e6, 100e6, 500e6, 1e9, 10e9]
    let byteSteps: [Double] = [100 * K, M, 10 * M, 50 * M, 100 * M, 500 * M, G, 5 * G]
    if bits {
        let b = v * 8
        for s in bitSteps where b <= s { return s / 8 }
        return bitSteps[bitSteps.count - 1] / 8
    }
    for s in byteSteps where v <= s { return s }
    return byteSteps[byteSteps.count - 1]
}

/// Draws a Win10 performance graph.
enum PerfGraph {
    static func draw(_ r: NSRect, series: [[Double]], max: Double, color: NSColor, dashed: [Bool] = [], fill: Bool = true, grid: Bool = true, tick: Int = 0) {
        let dark = NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        fillRect(r, W10.bg)
        let n = TMSampler.historyLen - 1
        let dx = r.width / CGFloat(n)
        if grid {
            let gc = color.withAlphaComponent(dark ? 0.28 : 0.18)
            for i in 1..<10 { hline(r.minX, r.maxX, round(r.minY + r.height * CGFloat(i) / 10), gc) }
            // Vertical lines every 6 samples, scrolling with time.
            let off = CGFloat(tick % 6) * dx
            var x = r.maxX - off
            while x > r.minX { vline(round(x), r.minY, r.maxY, gc); x -= dx * 6 }
        }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: r).addClip()
        for (si, s) in series.enumerated() where !s.isEmpty {
            let pts = s.enumerated().map { (i, v) -> NSPoint in
                let x = r.maxX - CGFloat(s.count - 1 - i) * dx
                let y = r.maxY - CGFloat(Swift.min(1, Swift.max(0, v / Swift.max(max, 0.0001)))) * r.height
                return NSPoint(x: x, y: y)
            }
            if fill && si == 0 && pts.count > 1 {
                let p = NSBezierPath()
                p.move(to: NSPoint(x: pts[0].x, y: r.maxY))
                pts.forEach { p.line(to: $0) }
                p.line(to: NSPoint(x: pts.last!.x, y: r.maxY))
                p.close()
                color.withAlphaComponent(dark ? 0.22 : 0.1).setFill()
                p.fill()
            }
            let line = NSBezierPath()
            line.move(to: pts[0])
            pts.dropFirst().forEach { line.line(to: $0) }
            line.lineWidth = 1
            if si < dashed.count, dashed[si] { line.setLineDash([3, 2], count: 2, phase: 0) }
            color.setStroke()
            line.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()
        strokeRect(r, color)
    }
}


// MARK: - Sidebar

final class TMPerfSidebar: FlippedView {
    var kinds: [PerfKind] = []
    var selected: PerfKind = .cpu { didSet { needsDisplay = true; onSelect?(selected) } }
    var onSelect: ((PerfKind) -> Void)?
    var onMenu: ((NSEvent) -> Void)?
    var tick = 0
    private var hover: Int?
    private var area: NSTrackingArea?
    static let itemH: CGFloat = 68

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let a = area { removeTrackingArea(a) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(a)
        area = a
    }

    private func index(at p: NSPoint) -> Int? {
        let i = Int((p.y - 6) / TMPerfSidebar.itemH)
        return p.y >= 6 && i >= 0 && i < kinds.count ? i : nil
    }

    override func mouseMoved(with event: NSEvent) {
        let h = index(at: convert(event.locationInWindow, from: nil))
        if h != hover { hover = h; needsDisplay = true }
    }
    override func mouseExited(with event: NSEvent) { hover = nil; needsDisplay = true }
    override func mouseDown(with event: NSEvent) {
        if let i = index(at: convert(event.locationInWindow, from: nil)) { selected = kinds[i] }
    }
    override func rightMouseDown(with event: NSEvent) { onMenu?(event) }

    static func info(_ k: PerfKind) -> (title: String, lines: [String], series: [[Double]], max: Double) {
        let s = TMSampler.shared
        switch k {
        case .cpu:
            return ("CPU", [String(format: "%.0f%%", s.cpu)], [s.cpuHist], 100)
        case .mem:
            let pct = Double(s.memUsed) / Double(SysInfo.memTotal) * 100
            return (L10n("内存"), [String(format: "%.1f/%.1f GB (%.0f%%)", Double(s.memUsed) / 1_073_741_824, Double(SysInfo.memTotal) / 1_073_741_824, pct)], [s.memHist], 100)
        case .disk(let i):
            guard i < s.disks.count else { return (L10n("磁盘"), [], [], 100) }
            let d = s.disks[i]
            return (Lf("磁盘 %@ (%@)", "\(i)", "\(d.name)"), [d.isSSD ? "SSD" : "HDD", String(format: "%.0f%%", d.active)], [d.activeHist], 100)
        case .net(let i):
            guard i < s.adapters.count else { return (L10n("网络"), [], [], 1) }
            let a = s.adapters[i]
            let m = niceScale(max(a.sendHist.max() ?? 0, a.recvHist.max() ?? 0), bits: true)
            return (a.title, [a.title == "Wi-Fi" ? "Wi-Fi" : a.display, Lf("发送: %@ 接收: %@", "\(Fmt.bits(a.sendRate).replacingOccurrences(of: " Kbps", with: ""))", "\(Fmt.bits(a.recvRate))")], [a.recvHist, a.sendHist], m)
        case .gpu:
            return ("GPU 0", [s.gpuName, String(format: "%.0f%%", s.gpu)], [s.gpuHist], 100)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        fillRect(bounds, W10.bg)
        for (i, k) in kinds.enumerated() {
            let r = NSRect(x: 0, y: 6 + CGFloat(i) * TMPerfSidebar.itemH, width: bounds.width, height: TMPerfSidebar.itemH)
            if k == selected { drawHighlight(r.insetBy(dx: 4, dy: 1), fill: W10.selFill, border: W10.selBorder) }
            else if hover == i { drawHighlight(r.insetBy(dx: 4, dy: 1), fill: W10.hoverFill, border: W10.hoverBorder) }
            let inf = TMPerfSidebar.info(k)
            let g = NSRect(x: 12, y: r.minY + 11, width: 70, height: 46)
            PerfGraph.draw(g, series: Array(inf.series.prefix(1)), max: inf.max, color: PerfColor.of(k), grid: false)
            inf.title.draw(in: NSRect(x: 92, y: r.minY + 9, width: bounds.width - 98, height: 20), font: W10.font(14.5), color: W10.text)
            for (li, line) in inf.lines.prefix(2).enumerated() {
                line.draw(in: NSRect(x: 92, y: r.minY + 30 + CGFloat(li) * 16, width: bounds.width - 98, height: 16), font: W10.font(11.5), color: W10.textGray)
            }
        }
        vline(bounds.width - 1, 0, bounds.height, W10.paneLine)
    }
}

// MARK: - Detail

final class TMPerfDetail: FlippedView {
    var kind: PerfKind = .cpu { didSet { needsDisplay = true } }
    var logical = UserDefaults.standard.bool(forKey: "tm.cpuLogical") { didSet { UserDefaults.standard.set(logical, forKey: "tm.cpuLogical"); needsDisplay = true } }
    var tick = 0
    var onGraphMenu: ((NSEvent) -> Void)?

    override func rightMouseDown(with event: NSEvent) { onGraphMenu?(event) }

    private func small(_ s: String, _ r: NSRect, align: NSTextAlignment = .left) {
        s.draw(in: r, font: W10.font(11.5), color: W10.textGray, align: align)
    }

    /// Big value block: gray label above a large value.
    private func stat(_ label: String, _ value: String, x: CGFloat, y: CGFloat, w: CGFloat = 120) {
        label.draw(in: NSRect(x: x, y: y, width: w, height: 16), font: W10.font(11.5), color: W10.textGray)
        value.draw(in: NSRect(x: x, y: y + 15, width: w + 60, height: 24), font: W10.font(18), color: W10.text)
    }

    private func table(_ rows: [(String, String)], x: CGFloat, y: CGFloat) {
        // Label column fits the longest label (English labels are wider); the block keeps to the right margin.
        let f = W10.font(11.5)
        let labelW = max(120, (rows.map { $0.0.width(f) }.max() ?? 0) + 14)
        let valueW = max(60, rows.map { $0.1.width(f) }.max() ?? 0) + 4
        let x = max(22, min(x, bounds.width - 22 - labelW - valueW))
        for (i, r) in rows.enumerated() {
            let yy = y + CGFloat(i) * 18
            r.0.draw(in: NSRect(x: x, y: yy, width: labelW, height: 18), font: f, color: W10.textGray)
            r.1.draw(in: NSRect(x: x + labelW, y: yy, width: max(200, valueW), height: 18), font: f, color: W10.text)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        fillRect(bounds, W10.bg)
        let s = TMSampler.shared
        let L: CGFloat = 22, R = bounds.width - 22
        let W = R - L
        let color = PerfColor.of(kind)
        let inf = TMPerfSidebar.info(kind)
        var right = ""
        switch kind {
        case .cpu: right = SysInfo.cpuName
        case .mem: right = Fmt.gb(SysInfo.memTotal)
        case .disk(let i): right = i < s.disks.count ? s.disks[i].model : ""
        case .net(let i): right = i < s.adapters.count ? s.adapters[i].display : ""
        case .gpu: right = s.gpuName
        }
        let title = kind == .gpu ? "GPU" : (kind == .cpu ? "CPU" : inf.title.components(separatedBy: " (").first ?? inf.title)
        title.draw(in: NSRect(x: L, y: 12, width: W / 2, height: 36), font: W10.font(26, .light), color: W10.text)
        right.draw(in: NSRect(x: L + W / 3, y: 22, width: W * 2 / 3, height: 22), font: W10.font(14.5), color: W10.text, align: .right)

        let statsH: CGFloat
        switch kind {
        case .cpu: statsH = 170
        case .mem: statsH = 236
        case .disk: statsH = 150
        case .net: statsH = 120
        case .gpu: statsH = 120
        }
        let top: CGFloat = 62
        let graphBottom = bounds.height - statsH - 26
        let gh = max(80, graphBottom - top - 18)

        switch kind {
        case .cpu:
            small(L10n("% 利用率"), NSRect(x: L, y: top, width: 200, height: 16))
            small("100%", NSRect(x: R - 100, y: top, width: 100, height: 16), align: .right)
            let g = NSRect(x: L, y: top + 18, width: W, height: gh)
            if logical && !s.coreHist.isEmpty {
                let n = s.coreHist.count
                var cols = Int(ceil(sqrt(Double(n) * Double(g.width / g.height))))
                cols = max(1, min(n, cols))
                let rowsN = Int(ceil(Double(n) / Double(cols)))
                let gap: CGFloat = 4
                let cw = (g.width - gap * CGFloat(cols - 1)) / CGFloat(cols)
                let ch = (g.height - gap * CGFloat(rowsN - 1)) / CGFloat(rowsN)
                for i in 0..<n {
                    let c = i % cols, rr = i / cols
                    let cell = NSRect(x: round(g.minX + CGFloat(c) * (cw + gap)), y: round(g.minY + CGFloat(rr) * (ch + gap)), width: floor(cw), height: floor(ch))
                    PerfGraph.draw(cell, series: [s.coreHist[i]], max: 100, color: color, tick: tick)
                }
            } else {
                PerfGraph.draw(g, series: [s.cpuHist], max: 100, color: color, tick: tick)
            }
            small(L10n("60 秒"), NSRect(x: L, y: g.maxY + 3, width: 100, height: 16))
            small("0", NSRect(x: R - 100, y: g.maxY + 3, width: 100, height: 16), align: .right)
            let y0 = g.maxY + 30
            stat(L10n("利用率"), String(format: "%.0f%%", s.cpu), x: L, y: y0)
            stat(L10n("速度"), SysInfo.int("hw.cpufrequency").map { String(format: "%.2f GHz", Double($0) / 1e9) } ?? "—", x: L + 110, y: y0)
            stat(L10n("进程"), "\(s.processCount)", x: L, y: y0 + 48, w: 90)
            stat(L10n("线程"), "\(s.threadCount)", x: L + 90, y: y0 + 48, w: 90)
            stat(L10n("句柄"), "\(s.handleCount)", x: L + 180, y: y0 + 48, w: 90)
            stat(L10n("正常运行时间"), Fmt.uptime(SysInfo.bootTime.map { Date().timeIntervalSince($0) } ?? 0), x: L, y: y0 + 96, w: 200)
            var rows: [(String, String)] = []
            if let f = SysInfo.int("hw.cpufrequency") { rows.append((L10n("基准速度:"), String(format: "%.2f GHz", Double(f) / 1e9))) }
            rows.append((L10n("插槽:"), "1"))
            rows.append((L10n("内核:"), "\(SysInfo.physicalCPUs)"))
            if let p = SysInfo.int("hw.perflevel0.physicalcpu"), let e = SysInfo.int("hw.perflevel1.physicalcpu") {
                rows.append((L10n("性能核心:"), "\(p)"))
                rows.append((L10n("能效核心:"), "\(e)"))
            }
            rows.append((L10n("逻辑处理器:"), "\(SysInfo.logicalCPUs)"))
            rows.append((L10n("虚拟化:"), SysInfo.int("kern.hv_support") == 1 ? L10n("已启用") : L10n("不支持")))
            func cache(_ k: String) -> String? { SysInfo.int(k).flatMap { $0 > 0 ? Fmt.cacheSize($0) : nil } }
            if let c = cache("hw.l1dcachesize") ?? cache("hw.perflevel0.l1dcachesize") { rows.append((L10n("L1 缓存:"), c)) }
            if let c = cache("hw.perflevel0.l2cachesize") ?? cache("hw.l2cachesize") { rows.append((L10n("L2 缓存:"), c)) }
            if let c = cache("hw.l3cachesize") { rows.append((L10n("L3 缓存:"), c)) }
            table(rows, x: L + max(300, W * 0.5), y: y0)

        case .mem:
            small(L10n("内存使用量"), NSRect(x: L, y: top, width: 200, height: 16))
            small(Fmt.gb(SysInfo.memTotal), NSRect(x: R - 100, y: top, width: 100, height: 16), align: .right)
            let g = NSRect(x: L, y: top + 18, width: W, height: gh)
            PerfGraph.draw(g, series: [s.memHist], max: 100, color: color, tick: tick)
            small(L10n("60 秒"), NSRect(x: L, y: g.maxY + 3, width: 100, height: 16))
            small("0", NSRect(x: R - 100, y: g.maxY + 3, width: 100, height: 16), align: .right)
            small(L10n("内存组合"), NSRect(x: L, y: g.maxY + 24, width: 200, height: 16))
            let bar = NSRect(x: L, y: g.maxY + 42, width: W, height: 40)
            fillRect(bar, W10.bg)
            let total = Double(SysInfo.memTotal)
            let used = Double(s.memApp + s.memWired), comp = Double(s.memCompressed), cached = Double(min(s.memCached, s.memFree))
            var x = bar.minX
            let segs: [(Double, CGFloat, String)] = [(used, 0.35, L10n("使用中")), (comp, 0.2, L10n("已压缩")), (cached, 0.08, L10n("已缓存"))]
            for (v, a, _) in segs {
                let w = CGFloat(v / total) * bar.width
                let seg = NSRect(x: x, y: bar.minY, width: w, height: bar.height)
                fillRect(seg, color.withAlphaComponent(a))
                vline(round(seg.maxX), bar.minY, bar.maxY, color)
                x += w
            }
            strokeRect(bar, color)
            let y0 = bar.maxY + 16
            let compressed = Fmt.gb(s.memCompressed, digits: s.memCompressed < 1_073_741_824 ? 2 : 1)
            stat(L10n("使用中(已压缩)"), "\(Fmt.gb(s.memUsed)) (\(compressed))", x: L, y: y0, w: 160)
            stat(L10n("可用"), Fmt.gb(s.memFree), x: L + 190, y: y0)
            stat(L10n("已提交"), "\(String(format: "%.1f", Double(s.memUsed + s.swapUsed) / 1_073_741_824))/\(Fmt.gb(SysInfo.memTotal + s.swapTotal))", x: L, y: y0 + 48, w: 160)
            stat(L10n("已缓存"), Fmt.gb(s.memCached), x: L + 190, y: y0 + 48)
            stat(L10n("联动内存"), Fmt.gb(s.memWired), x: L, y: y0 + 96, w: 160)
            stat(L10n("交换区"), Fmt.gb(s.swapUsed, digits: 2), x: L + 190, y: y0 + 96)
            table([(L10n("外形规格:"), SysInfo.isAppleSilicon ? L10n("统一内存") : "—"),
                   (L10n("页面大小:"), "\(SysInfo.pageSize / 1024) KB"),
                   (L10n("为硬件保留的内存:"), "—")], x: L + max(380, W * 0.55), y: y0)

        case .disk(let i):
            guard i < s.disks.count else { return }
            let d = s.disks[i]
            let gh1 = gh * 0.58, gh2 = gh - gh1 - 40
            small(L10n("活动时间"), NSRect(x: L, y: top, width: 200, height: 16))
            small("100%", NSRect(x: R - 100, y: top, width: 100, height: 16), align: .right)
            let g1 = NSRect(x: L, y: top + 18, width: W, height: gh1)
            PerfGraph.draw(g1, series: [d.activeHist], max: 100, color: color, tick: tick)
            small(L10n("60 秒"), NSRect(x: L, y: g1.maxY + 3, width: 100, height: 16))
            small("0", NSRect(x: R - 100, y: g1.maxY + 3, width: 100, height: 16), align: .right)
            let m = niceScale(max(d.readHist.max() ?? 0, d.writeHist.max() ?? 0), bits: false)
            small(L10n("磁盘传输速率"), NSRect(x: L, y: g1.maxY + 22, width: 200, height: 16))
            small(Fmt.kbps(m), NSRect(x: R - 140, y: g1.maxY + 22, width: 140, height: 16), align: .right)
            let g2 = NSRect(x: L, y: g1.maxY + 40, width: W, height: gh2)
            PerfGraph.draw(g2, series: [d.readHist, d.writeHist], max: m, color: color, dashed: [false, true], tick: tick)
            let y0 = g2.maxY + 26
            stat(L10n("活动时间"), String(format: "%.0f%%", d.active), x: L, y: y0)
            stat(L10n("平均响应时间"), String(format: L10n("%.1f 毫秒"), d.response), x: L + 130, y: y0)
            legend(L, y0 + 50, L10n("读取速度"), Fmt.kbps(d.read), color, dashed: false)
            legend(L + 130, y0 + 50, L10n("写入速度"), Fmt.kbps(d.write), color, dashed: true)
            let vol = Places.volumes().first
            table([(L10n("容量:"), vol.map { Fmt.size($0.total) } ?? "—"),
                   (L10n("已格式化:"), vol.map { Fmt.size($0.total) } ?? "—"),
                   (L10n("系统磁盘:"), i == 0 ? L10n("是") : L10n("否")),
                   (L10n("页面文件:"), i == 0 ? L10n("是") : L10n("否")),
                   (L10n("类型:"), d.isSSD ? "SSD" : "HDD")], x: L + max(320, W * 0.55), y: y0)

        case .net(let i):
            guard i < s.adapters.count else { return }
            let a = s.adapters[i]
            let m = inf.max
            small(L10n("吞吐量"), NSRect(x: L, y: top, width: 200, height: 16))
            small(Fmt.bits(m), NSRect(x: R - 140, y: top, width: 140, height: 16), align: .right)
            let g = NSRect(x: L, y: top + 18, width: W, height: gh)
            PerfGraph.draw(g, series: [a.recvHist, a.sendHist], max: m, color: color, dashed: [false, true], tick: tick)
            small(L10n("60 秒"), NSRect(x: L, y: g.maxY + 3, width: 100, height: 16))
            small("0", NSRect(x: R - 100, y: g.maxY + 3, width: 100, height: 16), align: .right)
            let y0 = g.maxY + 30
            legend(L, y0, L10n("发送"), Fmt.bits(a.sendRate), color, dashed: true)
            legend(L, y0 + 50, L10n("接收"), Fmt.bits(a.recvRate), color, dashed: false)
            table([(L10n("适配器名称:"), a.display),
                   (L10n("连接类型:"), a.title.hasPrefix("Wi-Fi") ? "802.11" : L10n("以太网")),
                   (L10n("IPv4 地址:"), a.ipv4),
                   (L10n("IPv6 地址:"), a.ipv6.isEmpty ? "—" : a.ipv6)], x: L + max(260, W * 0.45), y: y0)

        case .gpu:
            small(L10n("利用率"), NSRect(x: L, y: top, width: 200, height: 16))
            small("100%", NSRect(x: R - 100, y: top, width: 100, height: 16), align: .right)
            let g = NSRect(x: L, y: top + 18, width: W, height: gh)
            PerfGraph.draw(g, series: [s.gpuHist], max: 100, color: color, tick: tick)
            small(L10n("60 秒"), NSRect(x: L, y: g.maxY + 3, width: 100, height: 16))
            small("0", NSRect(x: R - 100, y: g.maxY + 3, width: 100, height: 16), align: .right)
            let y0 = g.maxY + 30
            stat(L10n("利用率"), String(format: "%.0f%%", s.gpu), x: L, y: y0)
            stat(L10n("共享 GPU 内存"), Fmt.gb(s.gpuMem, digits: 1), x: L + 130, y: y0, w: 140)
            table([(L10n("GPU 内存:"), L10n("共享（统一内存）")),
                   (L10n("物理位置:"), L10n("内置"))], x: L + max(320, W * 0.55), y: y0)
        }
    }

    private func legend(_ x: CGFloat, _ y: CGFloat, _ label: String, _ value: String, _ color: NSColor, dashed: Bool) {
        let p = NSBezierPath()
        p.move(to: NSPoint(x: x, y: y + 8))
        p.line(to: NSPoint(x: x + 14, y: y + 8))
        p.lineWidth = 2
        if dashed { p.setLineDash([3, 2], count: 2, phase: 0) }
        color.setStroke()
        p.stroke()
        label.draw(in: NSRect(x: x + 20, y: y, width: 120, height: 16), font: W10.font(11.5), color: W10.textGray)
        value.draw(in: NSRect(x: x, y: y + 15, width: 200, height: 24), font: W10.font(18), color: W10.text)
    }
}

extension Fmt {
    static func cacheSize(_ bytes: Int64) -> String {
        if bytes >= 1_048_576 { return "\(bytes / 1_048_576) MB" }
        return "\(bytes / 1024) KB"
    }
}
