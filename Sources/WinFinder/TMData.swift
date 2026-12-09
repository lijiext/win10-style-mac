import AppKit
import Darwin
import IOKit
import Security
import SystemConfiguration

// MARK: - Helpers

enum SysInfo {
    static func int(_ name: String) -> Int64? {
        var v: Int64 = 0
        var s = MemoryLayout<Int64>.size
        guard sysctlbyname(name, &v, &s, nil, 0) == 0 else { return nil }
        if s == 4 { return Int64(Int32(truncatingIfNeeded: v)) }
        return v
    }

    static func string(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var b = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &b, &size, nil, 0) == 0 else { return nil }
        return String(cString: b)
    }

    static let timebase: (numer: UInt64, denom: UInt64) = {
        var tb = mach_timebase_info_data_t()
        mach_timebase_info(&tb)
        return (UInt64(tb.numer), UInt64(max(1, tb.denom)))
    }()

    static func machToNs(_ t: UInt64) -> UInt64 { t &* timebase.numer / timebase.denom }

    static var bootTime: Date? {
        var tv = timeval()
        var s = MemoryLayout<timeval>.size
        var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        guard sysctl(&mib, 2, &tv, &s, nil, 0) == 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(tv.tv_sec))
    }

    static let cpuName: String = string("machdep.cpu.brand_string") ?? "CPU"
    static let logicalCPUs = Int(int("hw.logicalcpu") ?? Int64(ProcessInfo.processInfo.activeProcessorCount))
    static let physicalCPUs = Int(int("hw.physicalcpu") ?? Int64(logicalCPUs))
    static let memTotal = UInt64(int("hw.memsize") ?? Int64(ProcessInfo.processInfo.physicalMemory))
    static let isAppleSilicon: Bool = int("hw.optional.arm64") == 1
    static let pageSize = UInt64(vm_kernel_page_size)
    static let me = getuid()

    static func userName(_ uid: uid_t) -> String {
        if let pw = getpwuid(uid) { return String(cString: pw.pointee.pw_name) }
        return "\(uid)"
    }
}

extension Fmt {
    /// "12.3 MB" style used by the Processes tab.
    static func mb(_ bytes: UInt64) -> String {
        let mb = Double(bytes) / 1_048_576
        if mb >= 1024 * 10 { return String(format: "%.1f GB", mb / 1024) }
        return String(format: "%.1f MB", mb)
    }

    static func rate(_ bytesPerSec: Double) -> String { String(format: L("%.1f MB/秒"), bytesPerSec / 1_048_576) }

    static func mbps(_ bytesPerSec: Double) -> String {
        let v = bytesPerSec * 8 / 1_000_000
        if v == 0 { return "0 Mbps" }
        return String(format: "%.1f Mbps", v)
    }

    static func bits(_ bytesPerSec: Double) -> String {
        let b = bytesPerSec * 8
        if b < 1000 { return String(format: "%.0f Kbps", b / 1000) }
        if b < 1_000_000 { return String(format: "%.1f Kbps", b / 1000) }
        if b < 1_000_000_000 { return String(format: "%.1f Mbps", b / 1_000_000) }
        return String(format: "%.1f Gbps", b / 1_000_000_000)
    }

    static func kbps(_ bytesPerSec: Double) -> String {
        let kb = bytesPerSec / 1024
        if kb < 1024 { return String(format: L("%.0f KB/秒"), kb) }
        return String(format: L("%.1f MB/秒"), kb / 1024)
    }

    static func gb(_ bytes: UInt64, digits: Int = 1) -> String {
        String(format: "%.\(digits)f GB", Double(bytes) / 1_073_741_824)
    }

    static func uptime(_ secs: TimeInterval) -> String {
        let s = Int(max(0, secs))
        return String(format: "%d:%02d:%02d:%02d", s / 86400, (s / 3600) % 24, (s / 60) % 60, s % 60)
    }

    static func cpuTime(_ secs: Double) -> String {
        let s = Int(secs)
        return String(format: "%d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60)
    }
}

// MARK: - Process model

final class ProcInfo {
    let pid: Int32
    var ppid: Int32 = 0
    var uid: uid_t = 0
    var name = ""
    var path = ""
    var state: Int8 = 0
    var translated = false
    var startTime: Date?
    var accessible = false
    var cpu: Double = 0              // percent of whole machine
    var mem: UInt64 = 0              // physical footprint
    var diskRate: Double = 0         // bytes / s
    var netRate: Double = 0          // bytes / s
    var threads = 0
    var fds = 0
    var cpuSeconds: Double = 0       // cumulative
    var diskTotal: UInt64 = 0
    var netTotal: UInt64 = 0
    var app: NSRunningApplication?
    fileprivate var lastCPU: UInt64 = 0
    fileprivate var lastDisk: UInt64 = 0
    fileprivate var seen = 0

    init(pid: Int32) { self.pid = pid }

    var isSystem: Bool { uid != SysInfo.me }
    var stateText: String {
        switch state {
        case 4: return L("已挂起")
        case 5: return L("已终止")
        default: return ""
        }
    }
    var detailsState: String {
        switch state {
        case 4: return L("已挂起")
        case 5: return L("已终止")
        default: return L("正在运行")
        }
    }
    var arch: String {
        if SysInfo.isAppleSilicon { return translated ? "x64" : "ARM64" }
        return "x64"
    }

    /// The enclosing .app bundle, if the executable lives inside one.
    lazy var bundlePath: String? = {
        guard let r = path.range(of: ".app/") else { return nil }
        return String(path[..<r.lowerBound]) + ".app"
    }()

    lazy var displayName: String = {
        if let a = app, let n = a.localizedName { return n }
        if let bp = bundlePath, path.hasSuffix("/Contents/MacOS/" + (path as NSString).lastPathComponent),
           let b = Bundle(path: bp) {
            if let n = b.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String { return n }
            if let n = b.object(forInfoDictionaryKey: "CFBundleName") as? String { return n }
        }
        return name
    }()

    lazy var icon: NSImage = {
        if let a = app, let i = a.icon { return i }
        if let bp = bundlePath { return NSWorkspace.shared.icon(forFile: bp) }
        return Icons.img("exe", 16)
    }()

    lazy var description: String = {
        if let bp = bundlePath, let b = Bundle(path: bp),
           let n = (b.object(forInfoDictionaryKey: "CFBundleDisplayName") ?? b.object(forInfoDictionaryKey: "CFBundleName")) as? String {
            return n
        }
        return name
    }()

    lazy var publisher: String = StartupItems.publisher(of: bundlePath ?? path)
}

// MARK: - Per-process network (nettop)

final class NetTop {
    private var proc: Process?
    private var buffer = ""
    private var current: [Int32: (UInt64, UInt64)] = [:]
    private var samples = 0
    private let lock = NSLock()
    private var rates: [Int32: Double] = [:]
    private var totals: [Int32: UInt64] = [:]

    func start() {
        guard proc == nil, FileManager.default.isExecutableFile(atPath: "/usr/bin/nettop") else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
        p.arguments = ["-P", "-L", "0", "-d", "-s", "1", "-x", "-J", "bytes_in,bytes_out"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        pipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            guard !d.isEmpty, let s = String(data: d, encoding: .utf8) else { return }
            self?.consume(s)
        }
        do { try p.run(); proc = p } catch { proc = nil }
    }

    func stop() { proc?.terminate(); proc = nil }

    private func consume(_ s: String) {
        buffer += s
        while let nl = buffer.firstIndex(of: "\n") {
            let line = String(buffer[..<nl])
            buffer.removeSubrange(...nl)
            if line.hasPrefix(",") { commit(); continue }
            let parts = line.split(separator: ",", omittingEmptySubsequences: false)
            guard parts.count >= 3, let dot = parts[0].lastIndex(of: "."),
                  let pid = Int32(parts[0][parts[0].index(after: dot)...]),
                  let bi = UInt64(parts[1]), let bo = UInt64(parts[2]) else { continue }
            current[pid] = (bi, bo)
        }
    }

    private func commit() {
        guard !current.isEmpty || samples > 0 else { return }
        lock.lock()
        if samples == 0 {
            for (pid, v) in current { totals[pid] = v.0 &+ v.1 }
            rates = [:]
        } else {
            var r: [Int32: Double] = [:]
            for (pid, v) in current {
                let b = v.0 &+ v.1
                r[pid] = Double(b)
                totals[pid, default: 0] &+= b
            }
            rates = r
        }
        lock.unlock()
        samples += 1
        current = [:]
    }

    func snapshot() -> (rates: [Int32: Double], totals: [Int32: UInt64]) {
        lock.lock(); defer { lock.unlock() }
        return (rates, totals)
    }
}

// MARK: - Devices

struct DiskDevice {
    let id: Int
    var name: String
    var model: String
    var isSSD: Bool
    var lastRead: UInt64 = 0, lastWrite: UInt64 = 0
    var lastTime: UInt64 = 0, lastOps: UInt64 = 0
    var read: Double = 0, write: Double = 0, active: Double = 0, response: Double = 0
    var activeHist: [Double] = []
    var readHist: [Double] = [], writeHist: [Double] = []
}

struct NetAdapter {
    let bsd: String
    var title: String       // 以太网 / Wi-Fi
    var display: String     // adapter description
    var ipv4 = "", ipv6 = ""
    var baud: UInt64 = 0
    var lastIn: UInt64 = 0, lastOut: UInt64 = 0
    var sendRate: Double = 0, recvRate: Double = 0
    var sendHist: [Double] = [], recvHist: [Double] = []
}

// MARK: - Sampler

enum UpdateSpeed: Int, CaseIterable {
    case high, normal, low, paused
    var title: String { [L("高"), L("正常"), L("低"), L("已暂停")][rawValue] }
    var interval: TimeInterval { [0.5, 1, 4, 0][rawValue] }
}

final class TMSampler {
    static let shared = TMSampler()
    static let historyLen = 61
    static let updated = Notification.Name("TMSampled")

    private(set) var procs: [Int32: ProcInfo] = [:]
    private var timer: Timer?
    private let net = NetTop()
    private var lastSample = Date()

    // CPU
    private var lastTicks: [(UInt64, UInt64)] = []   // (busy, total) per core
    var cpu: Double = 0
    var cpuHist: [Double] = []
    var coreUsage: [Double] = []
    var coreHist: [[Double]] = []
    var processCount = 0, threadCount = 0, handleCount = 0

    // Memory
    var memUsed: UInt64 = 0, memCompressed: UInt64 = 0, memCached: UInt64 = 0, memWired: UInt64 = 0, memFree: UInt64 = 0
    var memApp: UInt64 = 0
    var swapUsed: UInt64 = 0, swapTotal: UInt64 = 0
    var memHist: [Double] = []

    // Disk / Net / GPU
    var disks: [DiskDevice] = []
    var adapters: [NetAdapter] = []
    var gpuName = ""
    var gpu: Double = 0
    var gpuMem: UInt64 = 0
    var gpuHist: [Double] = []
    var hasGPU = false

    var speed: UpdateSpeed = UpdateSpeed(rawValue: UserDefaults.standard.integer(forKey: "tm.speed")) ?? .normal {
        didSet { UserDefaults.standard.set(speed.rawValue, forKey: "tm.speed"); schedule() }
    }

    func start() {
        net.start()
        discoverDisks()
        discoverAdapters()
        sample()
        schedule()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] _ in self?.sample() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] _ in self?.sample() }
    }

    func stop() { net.stop(); timer?.invalidate() }

    private func schedule() {
        timer?.invalidate()
        timer = nil
        guard speed != .paused else { return }
        let t = Timer(timeInterval: speed.interval, repeats: true) { [weak self] _ in self?.sample() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func push(_ v: Double, _ h: inout [Double]) {
        h.append(v)
        if h.count > TMSampler.historyLen { h.removeFirst(h.count - TMSampler.historyLen) }
    }

    func sample() {
        let now = Date()
        let dt = max(0.05, now.timeIntervalSince(lastSample))
        lastSample = now
        sampleCPU()
        sampleProcs(dt: dt)
        sampleMemory()
        sampleDisks(dt: dt)
        sampleNet(dt: dt)
        sampleGPU()
        NotificationCenter.default.post(name: TMSampler.updated, object: nil)
    }

    // MARK: CPU

    private func sampleCPU() {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS, let info else { return }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride)) }
        var ticks: [(UInt64, UInt64)] = []
        for i in 0..<Int(count) {
            let b = i * Int(CPU_STATE_MAX)
            let user = UInt64(UInt32(bitPattern: info[b + Int(CPU_STATE_USER)]))
            let sys = UInt64(UInt32(bitPattern: info[b + Int(CPU_STATE_SYSTEM)]))
            let idle = UInt64(UInt32(bitPattern: info[b + Int(CPU_STATE_IDLE)]))
            let nice = UInt64(UInt32(bitPattern: info[b + Int(CPU_STATE_NICE)]))
            ticks.append((user + sys + nice, user + sys + nice + idle))
        }
        if lastTicks.count == ticks.count {
            var busy: UInt64 = 0, total: UInt64 = 0
            var cores: [Double] = []
            for (a, b) in zip(lastTicks, ticks) {
                let db = b.0 &- a.0, dtot = b.1 &- a.1
                busy &+= db; total &+= dtot
                cores.append(dtot > 0 ? min(100, Double(db) / Double(dtot) * 100) : 0)
            }
            cpu = total > 0 ? min(100, Double(busy) / Double(total) * 100) : 0
            coreUsage = cores
        } else {
            coreUsage = Array(repeating: 0, count: ticks.count)
        }
        lastTicks = ticks
        push(cpu, &cpuHist)
        if coreHist.count != coreUsage.count { coreHist = Array(repeating: [], count: coreUsage.count) }
        for i in coreUsage.indices { push(coreUsage[i], &coreHist[i]) }
    }

    // MARK: Processes

    private func listKinfo() -> [kinfo_proc] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        var size = 0
        guard sysctl(&mib, 4, nil, &size, nil, 0) == 0 else { return [] }
        let stride = MemoryLayout<kinfo_proc>.stride
        var buf = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 32)
        size = buf.count * stride
        guard sysctl(&mib, 4, &buf, &size, nil, 0) == 0 else { return [] }
        return Array(buf.prefix(size / stride))
    }

    private func sampleProcs(dt: TimeInterval) {
        let kps = listKinfo()
        let apps = Dictionary(NSWorkspace.shared.runningApplications.map { ($0.processIdentifier, $0) }, uniquingKeysWith: { a, _ in a })
        let netSnap = net.snapshot()
        var next: [Int32: ProcInfo] = [:]
        var threads = 0, handles = 0
        let ncpu = Double(max(1, SysInfo.logicalCPUs))
        for var kp in kps {
            let pid = kp.kp_proc.p_pid
            if pid == 0 { continue }
            let p = procs[pid] ?? ProcInfo(pid: pid)
            p.ppid = kp.kp_eproc.e_ppid
            p.uid = kp.kp_eproc.e_ucred.cr_uid
            p.state = kp.kp_proc.p_stat
            p.translated = (kp.kp_proc.p_flag & 0x00020000) != 0
            if p.seen == 0 {
                let comm = withUnsafePointer(to: &kp.kp_proc.p_comm) { $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXCOMLEN) + 1) { String(cString: $0) } }
                var buf = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
                if proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 { p.path = String(cString: buf) }
                p.name = p.path.isEmpty ? comm : (p.path as NSString).lastPathComponent
                let st = kp.kp_proc.p_starttime
                p.startTime = Date(timeIntervalSince1970: TimeInterval(st.tv_sec) + TimeInterval(st.tv_usec) / 1e6)
            }
            p.app = apps[pid]
            var ru = rusage_info_v4()
            let ok = withUnsafeMutablePointer(to: &ru) { ptr in
                ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
            } == 0
            p.accessible = ok
            if ok {
                let cpuNs = SysInfo.machToNs(ru.ri_user_time &+ ru.ri_system_time)
                let disk = ru.ri_diskio_bytesread &+ ru.ri_diskio_byteswritten
                if p.seen > 0 {
                    p.cpu = min(100, Double(cpuNs &- min(cpuNs, p.lastCPU)) / (dt * 1e9 * ncpu) * 100)
                    p.diskRate = Double(disk &- min(disk, p.lastDisk)) / dt
                }
                p.lastCPU = cpuNs
                p.lastDisk = disk
                p.cpuSeconds = Double(cpuNs) / 1e9
                p.diskTotal = disk
                p.mem = ru.ri_phys_footprint
                var ti = proc_taskinfo()
                if proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &ti, Int32(MemoryLayout<proc_taskinfo>.size)) > 0 {
                    p.threads = Int(ti.pti_threadnum)
                }
                let fdBytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
                p.fds = fdBytes > 0 ? Int(fdBytes) / MemoryLayout<proc_fdinfo>.stride : 0
                threads += p.threads
                handles += p.fds
            }
            p.netRate = netSnap.rates[pid] ?? 0
            p.netTotal = netSnap.totals[pid] ?? 0
            p.seen += 1
            next[pid] = p
        }
        procs = next
        processCount = next.count
        threadCount = threads
        handleCount = handles
    }

    // MARK: Memory

    private func sampleMemory() {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let r = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        guard r == KERN_SUCCESS else { return }
        let ps = SysInfo.pageSize
        let inPages = UInt64(stats.internal_page_count), purgeable = UInt64(stats.purgeable_count)
        memApp = (inPages > purgeable ? inPages - purgeable : 0) * ps
        memWired = UInt64(stats.wire_count) * ps
        memCompressed = UInt64(stats.compressor_page_count) * ps
        memCached = (UInt64(stats.external_page_count) + purgeable) * ps
        memUsed = min(SysInfo.memTotal, memApp + memWired + memCompressed)
        memFree = SysInfo.memTotal - memUsed
        var sw = xsw_usage()
        var s = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &sw, &s, nil, 0) == 0 {
            swapUsed = sw.xsu_used
            swapTotal = sw.xsu_total
        }
        push(Double(memUsed) / Double(SysInfo.memTotal) * 100, &memHist)
    }

    // MARK: Disks

    private func discoverDisks() {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &it) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(it) }
        var list: [DiskDevice] = []
        var idx = 0
        while case let s = IOIteratorNext(it), s != 0 {
            defer { IOObjectRelease(s) }
            var parent: io_registry_entry_t = 0
            var model = "", ssd = true
            if IORegistryEntryGetParentEntry(s, kIOServicePlane, &parent) == KERN_SUCCESS {
                if let dc = IORegistryEntryCreateCFProperty(parent, "Device Characteristics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any] {
                    model = (dc["Product Name"] as? String ?? "").trimmingCharacters(in: .whitespaces)
                    if let mt = dc["Medium Type"] as? String { ssd = mt.contains("Solid") }
                }
                IOObjectRelease(parent)
            }
            let name = idx == 0 ? (Places.volumes().first?.name ?? "Macintosh HD") : (model.isEmpty ? L("磁盘") : model)
            list.append(DiskDevice(id: idx, name: name, model: model.isEmpty ? "Apple SSD" : model, isSSD: ssd))
            idx += 1
        }
        disks = list
    }

    private func diskStats() -> [[String: Any]] {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &it) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(it) }
        var out: [[String: Any]] = []
        while case let s = IOIteratorNext(it), s != 0 {
            let st = IORegistryEntryCreateCFProperty(s, "Statistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any]
            out.append(st ?? [:])
            IOObjectRelease(s)
        }
        return out
    }

    private func sampleDisks(dt: TimeInterval) {
        let stats = diskStats()
        func u(_ d: [String: Any], _ k: String) -> UInt64 { (d[k] as? NSNumber)?.uint64Value ?? 0 }
        for i in disks.indices where i < stats.count {
            let st = stats[i]
            let r = u(st, "Bytes (Read)"), w = u(st, "Bytes (Write)")
            var t = u(st, "Total Time (Read)") &+ u(st, "Total Time (Write)")
            if t == 0 { t = u(st, "Latency Time (Read)") &+ u(st, "Latency Time (Write)") }
            let ops = u(st, "Operations (Read)") &+ u(st, "Operations (Write)")
            var d = disks[i]
            if d.lastRead > 0 || d.lastWrite > 0 {
                d.read = Double(r &- min(r, d.lastRead)) / dt
                d.write = Double(w &- min(w, d.lastWrite)) / dt
                let busyNs = Double(t &- min(t, d.lastTime))
                d.active = min(100, busyNs / (dt * 1e9) * 100)
                let dops = ops &- min(ops, d.lastOps)
                d.response = dops > 0 ? busyNs / Double(dops) / 1e6 : 0
            }
            d.lastRead = r; d.lastWrite = w; d.lastTime = t; d.lastOps = ops
            push(d.active, &d.activeHist)
            push(d.read, &d.readHist)
            push(d.write, &d.writeHist)
            disks[i] = d
        }
    }

    // MARK: Network

    private func discoverAdapters() {
        var names: [String: (String, String)] = [:]   // bsd -> (title, display)
        if let all = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] {
            for i in all {
                guard let bsd = SCNetworkInterfaceGetBSDName(i) as String? else { continue }
                let type = SCNetworkInterfaceGetInterfaceType(i) as String? ?? ""
                let disp = SCNetworkInterfaceGetLocalizedDisplayName(i) as String? ?? bsd
                let title = type == (kSCNetworkInterfaceTypeIEEE80211 as String) ? "Wi-Fi" : L("以太网")
                names[bsd] = (title, disp)
            }
        }
        var addrs: [String: (String, String)] = [:]
        var ifap: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&ifap) == 0, let first = ifap {
            var p: UnsafeMutablePointer<ifaddrs>? = first
            while let cur = p {
                let name = String(cString: cur.pointee.ifa_name)
                if let sa = cur.pointee.ifa_addr {
                    let fam = Int32(sa.pointee.sa_family)
                    if fam == AF_INET || fam == AF_INET6 {
                        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                        if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                            var e = addrs[name] ?? ("", "")
                            let h = String(cString: host)
                            if fam == AF_INET { e.0 = h } else if e.1.isEmpty || !h.hasPrefix("fe80") { e.1 = h }
                            addrs[name] = e
                        }
                    }
                }
                p = cur.pointee.ifa_next
            }
            freeifaddrs(first)
        }
        var list: [NetAdapter] = []
        for (bsd, a) in addrs.sorted(by: { $0.key < $1.key }) where !a.0.isEmpty {
            guard let n = names[bsd] else { continue }
            var ad = NetAdapter(bsd: bsd, title: n.0, display: n.1)
            ad.ipv4 = a.0
            ad.ipv6 = a.1.split(separator: "%").first.map(String.init) ?? a.1
            list.append(ad)
        }
        // Number duplicates like Windows: 以太网, 以太网 2
        var seen: [String: Int] = [:]
        for i in list.indices {
            let c = seen[list[i].title, default: 0] + 1
            seen[list[i].title] = c
            if c > 1 { list[i].title += " \(c)" }
        }
        adapters = list
    }

    private func ifCounters() -> [String: (UInt64, UInt64, UInt64)] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var len = 0
        guard sysctl(&mib, 6, nil, &len, nil, 0) == 0, len > 0 else { return [:] }
        var buf = [UInt8](repeating: 0, count: len)
        guard sysctl(&mib, 6, &buf, &len, nil, 0) == 0 else { return [:] }
        var out: [String: (UInt64, UInt64, UInt64)] = [:]
        buf.withUnsafeBytes { raw in
            var off = 0
            while off + MemoryLayout<if_msghdr>.size <= len {
                let hdr = raw.loadUnaligned(fromByteOffset: off, as: if_msghdr.self)
                if hdr.ifm_msglen == 0 { break }
                if Int32(hdr.ifm_type) == RTM_IFINFO2, off + MemoryLayout<if_msghdr2>.size <= len {
                    let m = raw.loadUnaligned(fromByteOffset: off, as: if_msghdr2.self)
                    var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE) + 1)
                    if if_indextoname(UInt32(m.ifm_index), &name) != nil {
                        out[String(cString: name)] = (m.ifm_data.ifi_ibytes, m.ifm_data.ifi_obytes, UInt64(m.ifm_data.ifi_baudrate))
                    }
                }
                off += Int(hdr.ifm_msglen)
            }
        }
        return out
    }

    private func sampleNet(dt: TimeInterval) {
        let c = ifCounters()
        for i in adapters.indices {
            guard let v = c[adapters[i].bsd] else { continue }
            var a = adapters[i]
            if a.lastIn > 0 || a.lastOut > 0 {
                a.recvRate = Double(v.0 &- min(v.0, a.lastIn)) / dt
                a.sendRate = Double(v.1 &- min(v.1, a.lastOut)) / dt
            }
            a.lastIn = v.0; a.lastOut = v.1; a.baud = v.2
            push(a.sendRate, &a.sendHist)
            push(a.recvRate, &a.recvHist)
            adapters[i] = a
        }
    }

    /// Network utilization of all adapters as percent of link speed.
    var netUtilization: Double {
        var bits = 0.0, cap = 0.0
        for a in adapters { bits += (a.sendRate + a.recvRate) * 8; cap += Double(a.baud) }
        return cap > 0 ? min(100, bits / cap * 100) : 0
    }

    // MARK: GPU

    private func sampleGPU() {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &it) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(it) }
        while case let s = IOIteratorNext(it), s != 0 {
            defer { IOObjectRelease(s) }
            guard let st = IORegistryEntryCreateCFProperty(s, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any] else { continue }
            hasGPU = true
            gpu = (st["Device Utilization %"] as? NSNumber)?.doubleValue ?? 0
            gpuMem = (st["In use system memory"] as? NSNumber)?.uint64Value ?? 0
            if gpuName.isEmpty {
                if let m = IORegistryEntryCreateCFProperty(s, "model" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() {
                    if let str = m as? String { gpuName = str }
                    else if let d = m as? Data { gpuName = String(decoding: d.prefix(while: { $0 != 0 }), as: UTF8.self) }
                }
                if gpuName.isEmpty { gpuName = SysInfo.cpuName }
            }
            push(gpu, &gpuHist)
            return
        }
    }
}

// MARK: - Startup items (LaunchAgents)

struct StartupItem {
    let label: String
    let name: String
    let publisher: String
    let plist: URL
    let program: String
    var enabled: Bool
    let icon: NSImage
    let isUser: Bool
}

enum StartupItems {
    static func load() -> [StartupItem] {
        let disabled = disabledLabels()
        let dirs: [(URL, Bool)] = [
            (FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents"), true),
            (URL(fileURLWithPath: "/Library/LaunchAgents"), false),
        ]
        var items: [StartupItem] = []
        for (dir, user) in dirs {
            let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            for f in files where f.pathExtension == "plist" {
                guard let d = NSDictionary(contentsOf: f) as? [String: Any] else { continue }
                let label = d["Label"] as? String ?? f.deletingPathExtension().lastPathComponent
                var program = d["Program"] as? String ?? (d["ProgramArguments"] as? [String])?.first ?? ""
                if program.isEmpty, let bp = d["BundleProgram"] as? String { program = bp }
                var name = label
                var icon = Icons.img("exe", 16)
                if let r = program.range(of: ".app/") {
                    let bundle = String(program[..<r.lowerBound]) + ".app"
                    icon = NSWorkspace.shared.icon(forFile: bundle)
                    if let b = Bundle(path: bundle), let n = (b.object(forInfoDictionaryKey: "CFBundleDisplayName") ?? b.object(forInfoDictionaryKey: "CFBundleName")) as? String {
                        name = n
                    }
                } else if !program.isEmpty {
                    name = (program as NSString).lastPathComponent
                }
                let plistDisabled = (d["Disabled"] as? Bool) ?? false
                let enabled = !(disabled[label] ?? plistDisabled)
                items.append(StartupItem(label: label, name: name, publisher: publisher(of: program), plist: f, program: program, enabled: enabled, icon: icon, isUser: user))
            }
        }
        return items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func disabledLabels() -> [String: Bool] {
        let out = Shell.run("/bin/launchctl", ["print-disabled", "gui/\(SysInfo.me)"])
        var map: [String: Bool] = [:]
        for line in out.split(separator: "\n") {
            let parts = line.components(separatedBy: "=>")
            guard parts.count == 2 else { continue }
            let k = parts[0].trimmingCharacters(in: CharacterSet(charactersIn: " \t\""))
            let v = parts[1].trimmingCharacters(in: .whitespaces)
            map[k] = v.hasPrefix("disabled") || v.hasPrefix("true")
        }
        return map
    }

    static func setEnabled(_ item: StartupItem, _ on: Bool) -> Bool {
        let out = Shell.run("/bin/launchctl", [on ? "enable" : "disable", "gui/\(SysInfo.me)/\(item.label)"], status: true)
        return out == "0"
    }

    private static var pubCache: [String: String] = [:]

    static func publisher(of path: String) -> String {
        guard !path.isEmpty else { return "" }
        if let c = pubCache[path] { return c }
        var result = ""
        var code: SecStaticCode?
        if SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &code) == errSecSuccess, let code {
            var info: CFDictionary?
            if SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
               let dict = info as? [String: Any], let certs = dict[kSecCodeInfoCertificates as String] as? [SecCertificate], let leaf = certs.first,
               let summary = SecCertificateCopySubjectSummary(leaf) as String? {
                result = cleanPublisher(summary)
            }
        }
        pubCache[path] = result
        return result
    }

    static func cleanPublisher(_ s: String) -> String {
        var t = s
        for p in ["Developer ID Application: ", "Apple Development: ", "Apple Distribution: ", "Mac Developer: "] where t.hasPrefix(p) {
            t.removeFirst(p.count)
        }
        if let r = t.range(of: " (", options: .backwards), t.hasSuffix(")") { t = String(t[..<r.lowerBound]) }
        if t == "Software Signing" || t.hasPrefix("Apple Mac OS") { return "Apple Inc." }
        return t
    }
}

// MARK: - Services (launchctl list)

struct ServiceItem {
    let label: String
    let pid: Int32?
    let status: Int
    var running: Bool { pid != nil }
}

enum Services {
    static func load() -> [ServiceItem] {
        let out = Shell.run("/bin/launchctl", ["list"])
        var items: [ServiceItem] = []
        for line in out.split(separator: "\n").dropFirst() {
            let parts = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard parts.count >= 3 else { continue }
            items.append(ServiceItem(label: String(parts[2]), pid: Int32(parts[0]), status: Int(parts[1]) ?? 0))
        }
        return items.sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
    }

    static func describe(_ label: String) -> String {
        var parts = label.split(separator: ".").map(String.init)
        if parts.count > 2, ["com", "org", "net", "io", "application"].contains(parts[0]) { parts.removeFirst(2) }
        let s = parts.joined(separator: " ")
        return s.isEmpty ? label : s
    }

    static func group(_ label: String) -> String {
        if label.hasPrefix("com.apple.") { return "Apple" }
        if label.hasPrefix("application.") { return L("应用程序§type") }
        return ""
    }
}

// MARK: - Logged-in users

enum LoggedInUsers {
    static func list() -> [(name: String, uid: uid_t)] {
        var seen = Set<String>()
        var out: [(String, uid_t)] = []
        setutxent()
        while let e = getutxent() {
            guard e.pointee.ut_type == USER_PROCESS else { continue }
            let name = withUnsafePointer(to: &e.pointee.ut_user) { $0.withMemoryRebound(to: CChar.self, capacity: 256) { String(cString: $0) } }
            guard !name.isEmpty, !seen.contains(name), let pw = getpwnam(name) else { continue }
            seen.insert(name)
            out.append((name, pw.pointee.pw_uid))
        }
        endutxent()
        if out.isEmpty { out.append((SysInfo.userName(SysInfo.me), SysInfo.me)) }
        return out
    }

    static func fullName(_ name: String) -> String {
        if name == NSUserName() { return NSFullUserName() }
        if let pw = getpwnam(name), let g = pw.pointee.pw_gecos {
            let s = String(cString: g)
            if !s.isEmpty { return s }
        }
        return name
    }
}

// MARK: - Shell

enum Shell {
    /// Runs a tool and returns stdout (or the exit status when `status` is true).
    @discardableResult
    static func run(_ tool: String, _ args: [String], status: Bool = false) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return status ? "-1" : "" }
        let d = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return status ? "\(p.terminationStatus)" : (String(data: d, encoding: .utf8) ?? "")
    }
}
