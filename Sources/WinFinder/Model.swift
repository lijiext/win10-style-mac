import AppKit
import QuickLookThumbnailing
import UniformTypeIdentifiers

// MARK: - Places

struct VolumeInfo {
    let url: URL
    let name: String
    let total: Int64
    let free: Int64
    let isRoot: Bool
    let isRemovable: Bool
    let isLocal: Bool
    let isInternal: Bool
    let format: String

    var iconName: String {
        if !isLocal { return "driveNetwork" }
        if isRoot { return "driveSystem" }
        if isRemovable || !isInternal { return "driveUSB" }
        return "drive"
    }
    var typeName: String {
        if !isLocal { return L("网络位置") }
        if isRemovable || !isInternal { return L("可移动磁盘") }
        return L("本地磁盘")
    }
    var used: Int64 { max(0, total - free) }
}

enum Places {
    static let fm = FileManager.default
    /// W10_DEMO_HOME points the app at a demo home folder; used only to take the README screenshots
    /// without showing anyone's real files.
    static let demoHome: URL? = ProcessInfo.processInfo.environment["W10_DEMO_HOME"].map { URL(fileURLWithPath: $0).standardizedFileURL }
    static let home = demoHome ?? fm.homeDirectoryForCurrentUser.standardizedFileURL
    static let desktop = home.appendingPathComponent("Desktop")
    static let documents = home.appendingPathComponent("Documents")
    static let downloads = home.appendingPathComponent("Downloads")
    static let music = home.appendingPathComponent("Music")
    static let pictures = home.appendingPathComponent("Pictures")
    static let movies = home.appendingPathComponent("Movies")
    static let applications = URL(fileURLWithPath: "/Applications")
    static let trash = home.appendingPathComponent(".Trash")

    /// Win10 "This PC" folder order.
    static let specials: [(url: URL, name: String, icon: String)] = [
        (movies, L("视频"), "folderVideos"),
        (pictures, L("图片"), "folderPictures"),
        (documents, L("文档"), "folderDocuments"),
        (downloads, L("下载"), "folderDownloads"),
        (music, L("音乐"), "folderMusic"),
        (desktop, L("桌面"), "desktop"),
    ]

    /// Looked up on every folder of every listing, so it is found once at launch rather than with a stat per
    /// call. Turning iCloud Drive on while the app runs shows up after a relaunch.
    static let iCloud: URL? = {
        let u = home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
        return fm.fileExists(atPath: u.path) ? u : nil
    }()

    // Known folders by standardized path: naming a folder is one hash lookup instead of a dozen URL compares.
    private static let knownNames: [String: String] = {
        var d: [String: String] = [trash.path: L("回收站"), applications.path: L("应用程序")]
        if let ic = iCloud { d[ic.standardizedFileURL.path] = L("iCloud 云盘") }
        for s in specials { d[s.url.standardizedFileURL.path] = s.name }
        return d
    }()
    private static let knownIcons: [String: String] = {
        var d: [String: String] = [home.path: "folderHome", applications.path: "folderApps",
                                   home.appendingPathComponent("Applications").path: "folderApps", trash.path: "trash"]
        if let ic = iCloud { d[ic.standardizedFileURL.path] = "icloud" }
        for s in specials { d[s.url.standardizedFileURL.path] = s.icon }
        return d
    }()
    private static let specialPaths: [String: (name: String, icon: String)] =
        Dictionary(specials.map { ($0.url.standardizedFileURL.path, ($0.name, $0.icon)) }, uniquingKeysWith: { a, _ in a })

    static func same(_ a: URL, _ b: URL) -> Bool {
        a.standardizedFileURL.path == b.standardizedFileURL.path
    }

    static func special(for url: URL) -> (name: String, icon: String)? {
        specialPaths[url.standardizedFileURL.path]
    }

    static func volumes() -> [VolumeInfo] {
        let keys: [URLResourceKey] = [.volumeLocalizedNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey, .volumeIsRemovableKey, .volumeIsInternalKey, .volumeIsLocalKey, .volumeIsBrowsableKey, .volumeLocalizedFormatDescriptionKey]
        let urls = fm.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        var out: [VolumeInfo] = []
        for u in urls {
            guard let v = try? u.resourceValues(forKeys: Set(keys)) else { continue }
            if v.volumeIsBrowsable == false { continue }
            let isRoot = u.path == "/"
            var free = Int64(v.volumeAvailableCapacity ?? 0)
            if let imp = v.volumeAvailableCapacityForImportantUsage, imp > 0 { free = imp }
            out.append(VolumeInfo(url: u, name: v.volumeLocalizedName ?? u.lastPathComponent, total: Int64(v.volumeTotalCapacity ?? 0), free: free, isRoot: isRoot, isRemovable: v.volumeIsRemovable ?? false, isLocal: v.volumeIsLocal ?? true, isInternal: v.volumeIsInternal ?? true, format: v.volumeLocalizedFormatDescription ?? ""))
        }
        return out.sorted { a, b in
            if a.isRoot != b.isRoot { return a.isRoot }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    /// The volume a path is on, for the address bar. Only that volume is asked: volumes() queries every mount
    /// for its capacity, so one network share that stopped answering would stall navigation everywhere.
    static func volumeRoot(containing url: URL) -> (url: URL, name: String) {
        func name(_ v: URL) -> String { (try? v.resourceValues(forKeys: [.volumeLocalizedNameKey]).volumeLocalizedName) ?? v.lastPathComponent }
        let p = url.standardizedFileURL.path
        if let v = try? url.resourceValues(forKeys: [.volumeURLKey]).volume {
            let vp = v.standardizedFileURL.path
            if vp != "/" && (p == vp || p.hasPrefix(vp + "/")) { return (v.standardizedFileURL, name(v)) }
        }
        let root = URL(fileURLWithPath: "/")   // also the system volume's firmlinked Data volume
        return (root, name(root))
    }

    static func isVolumeRoot(_ url: URL) -> Bool {
        if url.path == "/" { return true }
        return (try? url.resourceValues(forKeys: [.isVolumeKey]).isVolume) ?? false
    }

    /// The name a folder is shown under. `onLocalVolume: false` (a network share) skips the stat that looks
    /// for a ".localized" marker, which there would be a round trip to the server for each folder.
    static func displayName(_ url: URL, onLocalVolume: Bool = true) -> String {
        let p = url.standardizedFileURL.path
        if let n = knownNames[p] { return n }
        if isVolumeRoot(url) {
            return (try? url.resourceValues(forKeys: [.volumeLocalizedNameKey]).volumeLocalizedName) ?? url.lastPathComponent
        }
        // fm.displayName is a LaunchServices lookup: ~0.3 ms a folder on an SSD, 2000 folders take 0.6 s. macOS
        // only shows a folder under another name when its name ends in ".localized" or it holds a ".localized"
        // marker (checked against 800+ folders in /, /System, /Library, ~ and ~/Library), so the lookup
        // runs only for those.
        let raw = url.lastPathComponent
        if raw.hasSuffix(".localized") || (onLocalVolume && fm.fileExists(atPath: p + "/.localized")) {
            return fm.displayName(atPath: p)
        }
        return raw
    }

    static func folderIcon(_ url: URL) -> String {
        if let i = knownIcons[url.standardizedFileURL.path] { return i }
        if isVolumeRoot(url) {
            if url.path == "/" { return "driveSystem" }
            let v = try? url.resourceValues(forKeys: [.volumeIsLocalKey, .volumeIsRemovableKey, .volumeIsInternalKey])
            if v?.volumeIsLocal == false { return "driveNetwork" }
            if v?.volumeIsRemovable == true || v?.volumeIsInternal == false { return "driveUSB" }
            return "drive"
        }
        return "folder"
    }
}

// MARK: - Types

enum TypeNames {
    static let map: [String: String] = [
        "txt": L("文本文档"), "rtf": L("RTF 格式"), "rtfd": L("RTFD 文档"), "md": L("Markdown 文档"), "log": L("文本文档"),
        "pdf": L("PDF 文件"), "jpg": L("JPG 文件"), "jpeg": L("JPEG 文件"), "png": L("PNG 文件"), "gif": L("GIF 文件"),
        "bmp": L("BMP 文件"), "heic": L("HEIC 文件"), "tif": L("TIF 文件"), "tiff": L("TIFF 文件"), "webp": L("WEBP 文件"), "svg": L("SVG 文档"),
        "zip": L("压缩(zipped)文件夹"), "rar": L("RAR 压缩文件"), "7z": L("7Z 压缩文件"), "gz": L("GZ 压缩文件"), "tar": L("TAR 文件"),
        "doc": L("DOC 文档"), "docx": L("DOCX 文档"), "xls": L("XLS 工作表"), "xlsx": L("XLSX 工作表"), "ppt": L("PPT 演示文稿"), "pptx": L("PPTX 演示文稿"),
        "pages": L("Pages 文稿"), "numbers": L("Numbers 表格"), "key": L("Keynote 演示文稿"),
        "mp3": L("MP3 文件"), "m4a": L("M4A 文件"), "wav": L("WAV 文件"), "flac": L("FLAC 文件"), "aac": L("AAC 文件"),
        "mp4": L("MP4 文件"), "mov": L("MOV 文件"), "mkv": L("MKV 文件"), "avi": L("AVI 文件"), "m4v": L("M4V 文件"),
        "html": L("HTML 文档"), "htm": L("HTML 文档"), "css": L("CSS 文件"), "js": L("JavaScript 文件"), "json": L("JSON 文件"),
        "swift": L("Swift 源文件"), "py": L("Python 文件"), "c": L("C 源文件"), "h": L("C 头文件"), "cpp": L("C++ 源文件"), "java": L("Java 文件"), "ts": L("TypeScript 文件"),
        "sh": L("Shell 脚本"), "command": L("终端命令"), "dmg": L("光盘映像文件"), "iso": L("光盘映像文件"), "pkg": L("安装包"),
        "ttf": L("TrueType 字体文件"), "otf": L("OpenType 字体文件"), "app": L("应用程序§type"), "exe": L("应用程序§type"), "csv": L("CSV 文件"), "xml": L("XML 文档"),
    ]

    static func name(forExtension ext: String) -> String {
        let e = ext.lowercased()
        if let n = map[e] { return n }
        return e.isEmpty ? L("文件") : Lf("%@ 文件", "\(e.uppercased())")
    }

    static func iconName(forExtension ext: String) -> String {
        switch ext.lowercased() {
        case "txt", "rtf", "rtfd", "md", "log", "csv": return "fileText"
        case "jpg", "jpeg", "png", "gif", "bmp", "heic", "tif", "tiff", "webp", "svg", "raw", "psd": return "fileImage"
        case "mp3", "m4a", "wav", "flac", "aac", "aiff", "ogg": return "fileAudio"
        case "mp4", "mov", "mkv", "avi", "m4v", "wmv", "webm": return "fileVideo"
        case "pdf": return "filePDF"
        case "doc", "docx", "pages", "odt": return "fileDoc"
        case "xls", "xlsx", "numbers", "ods": return "fileSheet"
        case "ppt", "pptx", "key", "odp": return "fileSlide"
        case "zip", "rar", "7z", "gz", "tar", "bz2", "xz", "tgz": return "zip"
        case "swift", "py", "c", "h", "cpp", "m", "java", "js", "ts", "json", "xml", "css", "go", "rs", "rb", "php", "yml", "yaml", "plist": return "fileCode"
        case "html", "htm", "webloc", "url": return "fileWeb"
        case "ttf", "otf", "ttc": return "fileFont"
        case "sh", "command", "zsh", "bash": return "fileScript"
        case "dmg", "iso", "img": return "fileDisk"
        case "exe", "pkg", "mpkg": return "exe"
        default: return "file"
        }
    }

    static let thumbnailable: Set<String> = ["jpg", "jpeg", "png", "gif", "bmp", "heic", "tif", "tiff", "webp", "mp4", "mov", "m4v", "pdf", "psd", "raw", "cr2", "nef", "arw", "dng", "svg"]
}

// MARK: - File item

final class FileItem {
    let url: URL
    let fileName: String
    var name: String
    let isDir: Bool
    let isPackage: Bool
    let isApp: Bool
    let isAlias: Bool
    let isSymlink: Bool
    let isHidden: Bool
    let size: Int64?
    let modified: Date?
    let created: Date?
    let typeName: String
    let iconName: String
    let ext: String
    var volume: VolumeInfo?
    var lastUsed: Date?

    static let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .isHiddenKey, .fileSizeKey, .contentModificationDateKey, .creationDateKey, .isSymbolicLinkKey, .isApplicationKey, .isAliasFileKey, .isVolumeKey]

    init(url: URL, showExt: Bool, onLocalVolume: Bool = true) {
        let v = try? url.resourceValues(forKeys: Set(FileItem.keys))
        self.url = url
        fileName = url.lastPathComponent
        isSymlink = v?.isSymbolicLink ?? false
        isAlias = (v?.isAliasFile ?? false) && !isSymlink
        var dir = v?.isDirectory ?? false
        if isSymlink {
            var isD: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isD) { dir = isD.boolValue }
        }
        isPackage = v?.isPackage ?? false
        isApp = v?.isApplication ?? (url.pathExtension.lowercased() == "app")
        isDir = dir && !isPackage
        isHidden = (v?.isHidden ?? false) || fileName.hasPrefix(".")
        size = isDir ? nil : Int64(v?.fileSize ?? 0)
        modified = v?.contentModificationDate
        created = v?.creationDate
        ext = url.pathExtension
        if isDir {
            typeName = Places.isVolumeRoot(url) ? L("本地磁盘") : L("文件夹§type")
            iconName = Places.folderIcon(url)
            name = Places.displayName(url, onLocalVolume: onLocalVolume)
        } else {
            if isApp { typeName = L("应用程序§type") }
            else if isAlias { typeName = L("快捷方式") }
            else { typeName = TypeNames.name(forExtension: ext) }
            iconName = TypeNames.iconName(forExtension: ext)
            if showExt || ext.isEmpty || fileName.hasPrefix(".") || isAlias && ext.isEmpty {
                name = fileName
            } else {
                name = (fileName as NSString).deletingPathExtension
            }
        }
    }

    /// Virtual item used for This PC drives.
    init(volume v: VolumeInfo) {
        url = v.url
        fileName = v.name
        name = v.name
        isDir = true
        isPackage = false
        isApp = false
        isAlias = false
        isSymlink = false
        isHidden = false
        size = nil
        modified = nil
        created = nil
        typeName = v.typeName
        iconName = v.iconName
        ext = ""
        volume = v
    }

    /// Virtual folder item with a forced display name & icon (This PC folders).
    init(folder url: URL, name: String, icon: String, type: String = L("系统文件夹")) {
        self.url = url
        fileName = url.lastPathComponent
        self.name = name
        isDir = true
        isPackage = false
        isApp = false
        isAlias = false
        isSymlink = false
        isHidden = false
        size = nil
        modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        created = nil
        typeName = type
        iconName = icon
        ext = ""
    }

    var parentPath: String { url.deletingLastPathComponent().path }
    var canThumbnail: Bool { !isDir && TypeNames.thumbnailable.contains(ext.lowercased()) }
    var isShortcut: Bool { isAlias || isSymlink }

    private static var appIconCache: [String: NSImage] = [:]

    lazy var aliasTarget: URL? = isAlias ? (try? URL(resolvingAliasFileAt: url, options: [.withoutUI, .withoutMounting])) : (isSymlink ? url.resolvingSymlinksInPath() : nil)
    lazy var aliasFolderIcon: String? = {
        guard let t = aliasTarget, (try? t.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { return nil }
        return Places.folderIcon(t)
    }()

    func icon(_ size: CGFloat) -> NSImage {
        var base: NSImage
        if isApp || (isPackage && !isDir && iconName == "file") {
            let key = url.path
            if let c = FileItem.appIconCache[key] { base = c } else {
                base = NSWorkspace.shared.icon(forFile: url.path)
                FileItem.appIconCache[key] = base
            }
        } else if isAlias, let f = aliasFolderIcon {
            base = Icons.img(f, size)
        } else {
            base = Icons.img(iconName, size)
        }
        if isShortcut { return Icons.withOverlay(base, size: size) }
        return base
    }
}

// MARK: - Locations

indirect enum Location: Equatable {
    case quickAccess
    case thisPC
    case network
    case folder(URL)
    case search(scope: Location, query: String)

    static func == (a: Location, b: Location) -> Bool {
        switch (a, b) {
        case (.quickAccess, .quickAccess), (.thisPC, .thisPC), (.network, .network): return true
        case let (.folder(x), .folder(y)): return Places.same(x, y)
        case let (.search(s1, q1), .search(s2, q2)): return s1 == s2 && q1 == q2
        default: return false
        }
    }

    var url: URL? {
        if case .folder(let u) = self { return u }
        return nil
    }

    var title: String {
        switch self {
        case .quickAccess: return L("快速访问")
        case .thisPC: return L("此电脑")
        case .network: return L("网络")
        case .folder(let u): return Places.displayName(u)
        case .search(_, let q): return Lf("“%@”的搜索结果", "\(q)")
        }
    }

    var iconName: String {
        switch self {
        case .quickAccess: return "quickAccess"
        case .thisPC: return "thisPC"
        case .network: return "network"
        case .folder(let u): return Places.folderIcon(u)
        case .search: return "cmdSearchFilter"
        }
    }

    var key: String {
        switch self {
        case .quickAccess: return "::quick"
        case .thisPC: return "::pc"
        case .network: return "::net"
        case .folder(let u): return u.standardizedFileURL.path
        case .search: return "::search"
        }
    }

    var isSearch: Bool { if case .search = self { return true }; return false }

    var parent: Location? {
        switch self {
        case .quickAccess, .thisPC, .network: return nil
        case .search(let s, _): return s
        case .folder(let u):
            if Places.special(for: u) != nil || Places.isVolumeRoot(u) { return .thisPC }
            if let ic = Places.iCloud, Places.same(ic, u) { return .quickAccess }
            let p = u.deletingLastPathComponent()
            if Places.same(p, u) { return .thisPC }
            return .folder(p)
        }
    }
}

// MARK: - Settings

enum ViewMode: Int, CaseIterable, Codable {
    case extraLarge, large, medium, small, list, details, tiles, content
    var title: String { [L("超大图标"), L("大图标"), L("中图标"), L("小图标"), L("列表"), L("详细信息"), L("平铺"), L("内容")][rawValue] }
    var icon: String { ["layout_xl", "layout_l", "layout_m", "layout_s", "layout_list", "layout_details", "layout_tiles", "layout_content"][rawValue] }
    var isGrid: Bool { [.extraLarge, .large, .medium].contains(self) }
}

enum SortKey: String, CaseIterable, Codable {
    case name, date, type, size, created, folder
    var title: String {
        switch self {
        case .name: return L("名称")
        case .date: return L("修改日期")
        case .type: return L("类型")
        case .size: return L("大小")
        case .created: return L("创建日期")
        case .folder: return L("文件夹§1")
        }
    }
}

enum GroupKey: String, CaseIterable, Codable {
    case none, name, date, type, size
    var title: String {
        switch self {
        case .none: return L("(无)")
        case .name: return L("名称")
        case .date: return L("修改日期")
        case .type: return L("类型")
        case .size: return L("大小")
        }
    }
}

struct ViewState: Codable, Equatable {
    var mode: ViewMode = .details
    var sortKey: SortKey = .name
    var ascending = true
    var groupBy: GroupKey = .none
    var columns: [SortKey] = [.name, .date, .type, .size]
}

final class Settings {
    static let shared = Settings()
    static let changed = Notification.Name("RESettingsChanged")
    private let d = UserDefaults.standard

    private func bool(_ k: String, _ def: Bool) -> Bool { d.object(forKey: k) == nil ? def : d.bool(forKey: k) }
    private func set(_ k: String, _ v: Any?) {
        d.set(v, forKey: k)
        NotificationCenter.default.post(name: Settings.changed, object: k)
    }

    var showHidden: Bool { get { bool("showHidden", false) } set { set("showHidden", newValue) } }
    var showExtensions: Bool { get { bool("showExtensions", false) } set { set("showExtensions", newValue) } }
    var showCheckboxes: Bool { get { bool("showCheckboxes", false) } set { set("showCheckboxes", newValue) } }
    var navPane: Bool { get { bool("navPane", true) } set { set("navPane", newValue) } }
    var previewPane: Bool { get { bool("previewPane", false) } set { set("previewPane", newValue) } }
    var detailsPane: Bool { get { bool("detailsPane", false) } set { set("detailsPane", newValue) } }
    var ribbonMinimized: Bool { get { bool("ribbonMinimized", false) } set { set("ribbonMinimized", newValue) } }
    var expandToOpenFolder: Bool { get { bool("expandToOpenFolder", false) } set { set("expandToOpenFolder", newValue) } }
    var openInNewWindow: Bool { get { bool("openInNewWindow", false) } set { set("openInNewWindow", newValue) } }
    var singleClick: Bool { get { bool("singleClick", false) } set { set("singleClick", newValue) } }
    var skipPermissionPrompt: Bool { get { bool("skipPermissionPrompt", false) } set { set("skipPermissionPrompt", newValue) } }
    // Second confirmations (Folder Options › Operations). All on by default.
    var confirmTrash: Bool { get { bool("confirmTrash", true) } set { set("confirmTrash", newValue) } }
    var confirmReplace: Bool { get { bool("confirmReplace", true) } set { set("confirmReplace", newValue) } }
    var confirmLargeMove: Bool { get { bool("confirmLargeMove", true) } set { set("confirmLargeMove", newValue) } }
    /// The app "Open in Terminal" uses; nil means Terminal.
    var terminalApp: String? { get { d.string(forKey: "terminalApp") } set { set("terminalApp", newValue) } }
    var showRecentFiles: Bool { get { bool("showRecentFiles", true) } set { set("showRecentFiles", newValue) } }
    var showFrequentFolders: Bool { get { bool("showFrequentFolders", true) } set { set("showFrequentFolders", newValue) } }
    var fullPathInTitle: Bool { get { bool("fullPathInTitle", false) } set { set("fullPathInTitle", newValue) } }
    var showThumbnails: Bool { get { bool("showThumbnails", true) } set { set("showThumbnails", newValue) } }
    var appMode: AppMode {
        get { AppMode(rawValue: d.string(forKey: "appMode") ?? "") ?? .system }
        set { set("appMode", newValue.rawValue) }
    }
    var startAtThisPC: Bool { get { bool("startAtThisPC", false) } set { set("startAtThisPC", newValue) } }
    var navWidth: CGFloat { get { d.object(forKey: "navWidth") == nil ? 200 : CGFloat(d.double(forKey: "navWidth")) } set { d.set(Double(newValue), forKey: "navWidth") } }
    var previewWidth: CGFloat { get { d.object(forKey: "previewWidth") == nil ? 300 : CGFloat(d.double(forKey: "previewWidth")) } set { d.set(Double(newValue), forKey: "previewWidth") } }

    var pins: [URL] {
        get {
            if let arr = d.array(forKey: "pins") as? [String] { return arr.map { URL(fileURLWithPath: $0) } }
            return [Places.desktop, Places.downloads, Places.documents, Places.pictures]
        }
        set { set("pins", newValue.map { $0.path }) }
    }

    func isPinned(_ u: URL) -> Bool { pins.contains { Places.same($0, u) } }
    func pin(_ u: URL) { if !isPinned(u) { pins = pins + [u] } }
    func unpin(_ u: URL) { pins = pins.filter { !Places.same($0, u) } }

    // Frequent folders: visit counts
    private var visits: [String: Int] {
        get { d.dictionary(forKey: "visits") as? [String: Int] ?? [:] }
        set { d.set(newValue, forKey: "visits") }
    }
    func recordVisit(_ u: URL) {
        var v = visits
        v[u.standardizedFileURL.path, default: 0] += 1
        visits = v
    }
    func frequentFolders(limit: Int = 10) -> [URL] {
        guard showFrequentFolders else { return [] }
        let pinned = Set(pins.map { $0.path })
        return visits.sorted { $0.value > $1.value }
            .map { URL(fileURLWithPath: $0.key) }
            .filter { !pinned.contains($0.path) && FileManager.default.fileExists(atPath: $0.path) && $0.path != "/" }
            .prefix(limit).map { $0 }
    }

    var recentFiles: [URL] {
        get { (d.array(forKey: "recentFiles") as? [String] ?? []).map { URL(fileURLWithPath: $0) } }
        set { d.set(newValue.map { $0.path }, forKey: "recentFiles") }
    }
    func recordOpen(_ u: URL) {
        var r = recentFiles.filter { !Places.same($0, u) }
        r.insert(u, at: 0)
        recentFiles = Array(r.prefix(40))
    }
    func clearHistory() {
        d.removeObject(forKey: "visits")
        d.removeObject(forKey: "recentFiles")
        NotificationCenter.default.post(name: Settings.changed, object: "history")
    }

    var typedPaths: [String] {
        get { d.array(forKey: "typedPaths") as? [String] ?? [] }
        set { d.set(Array(newValue.prefix(20)), forKey: "typedPaths") }
    }

    func viewState(for loc: Location) -> ViewState {
        if let data = d.dictionary(forKey: "viewStates")?[loc.key] as? Data, let vs = try? JSONDecoder().decode(ViewState.self, from: data) {
            return vs
        }
        var vs = ViewState()
        switch loc {
        case .thisPC: vs.mode = .tiles
        case .quickAccess: vs.mode = .tiles
        case .search: vs.columns = [.name, .date, .type, .size, .folder]
        case .folder(let u):
            if Places.same(u, Places.pictures) || Places.same(u, Places.movies) { vs.mode = .large }
        case .network: vs.mode = .tiles
        }
        return vs
    }

    func setViewState(_ vs: ViewState, for loc: Location) {
        var all = d.dictionary(forKey: "viewStates") ?? [:]
        if let data = try? JSONEncoder().encode(vs) { all[loc.key] = data }
        d.set(all, forKey: "viewStates")
    }

    var columnWidths: [String: CGFloat] {
        get { (d.dictionary(forKey: "columnWidths") as? [String: Double] ?? [:]).mapValues { CGFloat($0) } }
        set { d.set(newValue.mapValues { Double($0) }, forKey: "columnWidths") }
    }
}

// MARK: - Directory loading & watching

enum DirLoader {
    static func load(_ url: URL, showHidden: Bool, showExt: Bool) throws -> [FileItem] {
        let urls = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: FileItem.keys, options: showHidden ? [] : [.skipsHiddenFiles])
        let local = (try? url.resourceValues(forKeys: [.volumeIsLocalKey]).volumeIsLocal) ?? true
        return urls.compactMap { u in
            let it = FileItem(url: u, showExt: showExt, onLocalVolume: local)
            if !showHidden && it.isHidden { return nil }
            return it
        }
    }

    static func subfolders(_ url: URL, showHidden: Bool) -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey, .isHiddenKey], options: showHidden ? [] : [.skipsHiddenFiles])) ?? []
        let local = (try? url.resourceValues(forKeys: [.volumeIsLocalKey]).volumeIsLocal) ?? true
        // Each name is worked out once, not inside the comparator: there it ran 2·n·log n times, and
        // expanding a folder with 2000 subfolders in the navigation pane took 40 s.
        return urls.compactMap { u -> (url: URL, name: String)? in
            let v = try? u.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            guard (v?.isDirectory ?? false) && !(v?.isPackage ?? false) else { return nil }
            return (u, Places.displayName(u, onLocalVolume: local))
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }.map(\.url)
    }
}

final class DirWatcher {
    private var source: DispatchSourceFileSystemObject?
    private var fd: Int32 = -1
    private var pending: DispatchWorkItem?

    init?(url: URL, onChange: @escaping () -> Void) {
        fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return nil }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .delete, .rename, .extend, .attrib, .link], queue: .main)
        s.setEventHandler { [weak self] in
            self?.pending?.cancel()
            let w = DispatchWorkItem(block: onChange)
            self?.pending = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: w)
        }
        let f = fd
        s.setCancelHandler { close(f) }
        s.resume()
        source = s
    }

    deinit {
        pending?.cancel()
        source?.cancel()
    }
}

// MARK: - Search

final class SearchTask {
    private(set) var cancelled = false
    private(set) var finished = false

    init(roots: [URL], query: String, showHidden: Bool, showExt: Bool, onBatch: @escaping ([FileItem]) -> Void, onDone: @escaping () -> Void) {
        let q = query
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var batch: [FileItem] = []
            var last = Date()
            var total = 0
            outer: for root in roots {
                guard let en = FileManager.default.enumerator(at: root, includingPropertiesForKeys: FileItem.keys, options: showHidden ? [.skipsPackageDescendants] : [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { _, _ in true }) else { continue }
                for case let u as URL in en {
                    if self?.cancelled ?? true { break outer }
                    let name = u.lastPathComponent
                    if name.range(of: q, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) != nil {
                        batch.append(FileItem(url: u, showExt: showExt))
                        total += 1
                    }
                    if !batch.isEmpty && (batch.count >= 200 || Date().timeIntervalSince(last) > 0.3) {
                        let b = batch
                        batch.removeAll()
                        last = Date()
                        DispatchQueue.main.async { if self?.cancelled == false { onBatch(b) } }
                    }
                    if total >= 20000 { break outer }
                }
            }
            let b = batch
            DispatchQueue.main.async {
                guard let self, !self.cancelled else { return }
                if !b.isEmpty { onBatch(b) }
                self.finished = true
                onDone()
            }
        }
    }

    func cancel() { cancelled = true }
}

// MARK: - Recent files (Spotlight)

final class RecentFilesQuery {
    private var query: NSMetadataQuery?
    private var observer: Any?

    func run(limit: Int = 20, completion: @escaping ([URL]) -> Void) {
        if Places.demoHome != nil {
            // Demo screenshots: newest files of the demo home instead of the Spotlight history.
            let e = FileManager.default.enumerator(at: Places.home, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey], options: [.skipsHiddenFiles, .skipsPackageDescendants])
            var files: [(URL, Date)] = []
            while let u = e?.nextObject() as? URL {
                let v = try? u.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey])
                if v?.isRegularFile == true { files.append((u, v?.contentModificationDate ?? .distantPast)) }
            }
            let urls = files.sorted { $0.1 > $1.1 }.prefix(limit).map(\.0)
            DispatchQueue.main.async { completion(Array(urls)) }
            return
        }
        let q = NSMetadataQuery()
        let since = Date().addingTimeInterval(-30 * 24 * 3600)
        q.predicate = NSPredicate(format: "kMDItemLastUsedDate >= %@ AND kMDItemContentTypeTree != 'public.folder' AND kMDItemContentTypeTree != 'com.apple.application'", since as NSDate)
        q.searchScopes = [Places.home.path]
        q.sortDescriptors = [NSSortDescriptor(key: "kMDItemLastUsedDate", ascending: false)]
        observer = NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: q, queue: .main) { [weak self] _ in
            q.disableUpdates()
            var urls: [URL] = []
            for i in 0..<min(q.resultCount, limit * 3) {
                if let item = q.result(at: i) as? NSMetadataItem, let p = item.value(forAttribute: NSMetadataItemPathKey) as? String {
                    if p.contains("/Library/") || p.contains("/.") { continue }
                    urls.append(URL(fileURLWithPath: p))
                }
                if urls.count >= limit { break }
            }
            q.stop()
            if let o = self?.observer { NotificationCenter.default.removeObserver(o) }
            completion(urls)
        }
        query = q
        if !q.start() { completion([]) }
    }
}

// MARK: - Thumbnails

final class Thumbnails {
    static let shared = Thumbnails()
    private var cache = NSCache<NSString, NSImage>()
    private var inflight = Set<String>()
    static let ready = Notification.Name("REThumbReady")

    func image(for item: FileItem, size: CGFloat) -> NSImage? {
        guard Settings.shared.showThumbnails, item.canThumbnail else { return nil }
        let bucket: CGFloat = size <= 48 ? 48 : (size <= 96 ? 96 : 256)
        let key = "\(item.url.path)#\(bucket)#\(item.modified?.timeIntervalSince1970 ?? 0)" as NSString
        if let img = cache.object(forKey: key) { return img }
        if inflight.contains(key as String) { return nil }
        inflight.insert(key as String)
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let req = QLThumbnailGenerator.Request(fileAt: item.url, size: CGSize(width: bucket, height: bucket), scale: scale, representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: req) { [weak self] rep, _ in
            DispatchQueue.main.async {
                self?.inflight.remove(key as String)
                if let rep {
                    self?.cache.setObject(rep.nsImage, forKey: key)
                    NotificationCenter.default.post(name: Thumbnails.ready, object: nil)
                }
            }
        }
        return nil
    }
}

// MARK: - Clipboard

final class FileClipboard {
    static let shared = FileClipboard()
    static let changed = Notification.Name("REClipboardChanged")
    private let pb = NSPasteboard.general
    private var cutURLs: Set<String> = []
    private var cutChange = -1

    func write(_ urls: [URL], cut: Bool) {
        pb.clearContents()
        pb.writeObjects(urls as [NSURL])
        cutURLs = cut ? Set(urls.map { $0.standardizedFileURL.path }) : []
        cutChange = pb.changeCount
        NotificationCenter.default.post(name: FileClipboard.changed, object: nil)
    }

    func read() -> (urls: [URL], isCut: Bool) {
        let urls = (pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        return (urls, pb.changeCount == cutChange && !cutURLs.isEmpty)
    }

    var hasFiles: Bool { pb.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) }

    func isCut(_ u: URL) -> Bool { pb.changeCount == cutChange && cutURLs.contains(u.standardizedFileURL.path) }

    func clearCut() {
        cutURLs = []
        NotificationCenter.default.post(name: FileClipboard.changed, object: nil)
    }

    func writeText(_ s: String) {
        pb.clearContents()
        pb.setString(s, forType: .string)
        cutURLs = []
    }
}
