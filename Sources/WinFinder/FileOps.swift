import AppKit

enum TransferKind { case copy, move }

final class TransferJob {
    let kind: TransferKind
    var totalBytes: Int64 = 0
    var doneBytes: Int64 = 0
    var fileBase: Int64 = 0
    var totalItems = 0
    var doneItems = 0
    var currentName = ""
    var cancelled = false
    var scanning = true
    let start = Date()
    var srcName = ""
    var dstName = ""
    init(kind: TransferKind) { self.kind = kind }
}

private let copyCallback: copyfile_callback_t = { what, stage, state, _, _, ctx in
    guard let ctx else { return COPYFILE_CONTINUE }
    let job = Unmanaged<TransferJob>.fromOpaque(ctx).takeUnretainedValue()
    if job.cancelled { return COPYFILE_QUIT }
    if what == COPYFILE_COPY_DATA && stage == COPYFILE_PROGRESS {
        var copied: off_t = 0
        copyfile_state_get(state, UInt32(COPYFILE_STATE_COPIED), &copied)
        job.doneBytes = job.fileBase + Int64(copied)
    }
    return COPYFILE_CONTINUE
}

final class FileOps {
    static let shared = FileOps()
    let undo = UndoManager()
    private let fm = FileManager.default

    init() { undo.groupsByEvent = false }

    private func registerUndo(_ name: String, _ action: @escaping () -> Void) {
        undo.beginUndoGrouping()
        undo.registerUndo(withTarget: self) { _ in action() }
        undo.setActionName(name)
        undo.endUndoGrouping()
    }

    // MARK: naming

    func uniqueURL(in dir: URL, base: String, ext: String) -> URL {
        func make(_ n: String) -> URL { dir.appendingPathComponent(ext.isEmpty ? n : "\(n).\(ext)") }
        var u = make(base)
        var i = 2
        while fm.fileExists(atPath: u.path) || (try? u.checkResourceIsReachable()) == true {
            u = make("\(base) (\(i))")
            i += 1
        }
        return u
    }

    /// "name - 副本.ext", "name - 副本 (2).ext"
    func copyName(for src: URL, in dir: URL) -> URL {
        let ext = src.pathExtension
        let base = (src.lastPathComponent as NSString).deletingPathExtension
        let isDir = (try? src.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]))
        let treatDir = (isDir?.isDirectory ?? false) && !(isDir?.isPackage ?? false)
        if treatDir { return uniqueURL(in: dir, base: src.lastPathComponent + L(" - 副本"), ext: "") }
        return uniqueURL(in: dir, base: base + L(" - 副本"), ext: ext)
    }

    func keepBothName(for name: String, in dir: URL) -> URL {
        let ext = (name as NSString).pathExtension
        let base = (name as NSString).deletingPathExtension
        return uniqueURL(in: dir, base: base, ext: ext)
    }

    // MARK: blast-radius guard

    /// Whether WinFinder must refuse to trash, delete, overwrite, move or rename `url`. The app runs as the
    /// user, not root, but an admin user can still write to /Applications, parts of /Library, /opt/homebrew
    /// and more. So this is an allow-list: only the places a user works in can be changed, and even there
    /// not the folders that hold them up. Anything not listed is protected.
    static func isProtected(_ url: URL) -> Bool {
        // Resolve the folder the item is in, not the item: a symlink in ~ pointing at /System is still the
        // user's to delete.
        let name = url.standardizedFileURL.lastPathComponent
        let parent = url.standardizedFileURL.deletingLastPathComponent().resolvingSymlinksInPath().path
        let path = url.standardizedFileURL.path == "/" ? "/" : (parent == "/" ? "/" + name : parent + "/" + name)
        let home = FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath().path
        func inside(_ base: String) -> Bool { path.hasPrefix(base + "/") }

        // The folders that hold the user's places up.
        let pillars: Set<String> = ["/", home, home + "/Library", home + "/.Trash", Places.home.path,
                                    "/Applications", "/Users", "/Users/Shared", "/Volumes"]
        if pillars.contains(path) { return true }
        if (try? url.resourceValues(forKeys: [.isVolumeKey]).isVolume) == true { return true }   // any disk's root
        if parent == "/Volumes" { return true }   // mount points, and aliases like "Macintosh HD" → /

        // Where the user works.
        if inside(home) || inside(Places.home.path) { return false }
        if inside("/Volumes") { return false }        // external and network disks
        if inside("/Applications") { return false }   // removing an app is dragging it to the Recycle Bin
        if inside("/Users/Shared") { return false }

        // The rest of the system disk: /Library, /opt/homebrew, /private, other users' homes, …
        return true
    }

    // MARK: simple ops

    func newFolder(in dir: URL) throws -> URL {
        let u = uniqueURL(in: dir, base: L("新建文件夹"), ext: "")
        try fm.createDirectory(at: u, withIntermediateDirectories: false)
        registerUndo(L("新建")) { [weak self] in try? self?.fm.trashItem(at: u, resultingItemURL: nil) }
        return u
    }

    func newFile(in dir: URL, base: String, ext: String, data: Data) throws -> URL {
        let u = uniqueURL(in: dir, base: base, ext: ext)
        guard fm.createFile(atPath: u.path, contents: data) else {
            throw NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError, userInfo: [NSLocalizedDescriptionKey: L("无法在此位置创建文件。")])
        }
        registerUndo(L("新建")) { [weak self] in try? self?.fm.trashItem(at: u, resultingItemURL: nil) }
        return u
    }

    func makeShortcut(to target: URL, in dir: URL) throws -> URL {
        let base = (target.lastPathComponent as NSString).deletingPathExtension
        let u = uniqueURL(in: dir, base: (base.isEmpty ? target.lastPathComponent : base) + L(" - 快捷方式"), ext: "")
        let data = try target.bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil)
        try URL.writeBookmarkData(data, to: u)
        registerUndo(L("新建")) { [weak self] in try? self?.fm.trashItem(at: u, resultingItemURL: nil) }
        return u
    }

    func rename(_ url: URL, to newName: String) throws -> URL {
        if Self.isProtected(url) {
            throw NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError,
                          userInfo: [NSLocalizedDescriptionKey: Lf("%@: 这是受保护的位置，不能删除、替换、移动或重命名。", url.lastPathComponent)])
        }
        let dst = url.deletingLastPathComponent().appendingPathComponent(newName)
        if newName.lowercased() == url.lastPathComponent.lowercased() && newName != url.lastPathComponent {
            let tmp = url.deletingLastPathComponent().appendingPathComponent(".re-tmp-\(UUID().uuidString)")
            try fm.moveItem(at: url, to: tmp)
            try fm.moveItem(at: tmp, to: dst)
        } else {
            try fm.moveItem(at: url, to: dst)
        }
        registerUndo(L("重命名")) { [weak self] in try? self?.fm.moveItem(at: dst, to: url) }
        return dst
    }

    func trash(_ urls: [URL]) -> (done: [URL], errors: [String]) {
        var pairs: [(URL, URL)] = []
        var errors: [String] = []
        for u in urls {
            if Self.isProtected(u) { errors.append(Lf("%@: 这是受保护的位置，不能删除、替换、移动或重命名。", u.lastPathComponent)); continue }
            var out: NSURL?
            do {
                try fm.trashItem(at: u, resultingItemURL: &out)
                if let o = out as URL? { pairs.append((u, o)) }
            } catch {
                errors.append("\(u.lastPathComponent): \(error.localizedDescription)")
            }
        }
        if !pairs.isEmpty {
            registerUndo(L("删除")) { [weak self] in
                for (orig, t) in pairs { try? self?.fm.moveItem(at: t, to: orig) }
            }
        }
        return (pairs.map { $0.0 }, errors)
    }

    func deletePermanently(_ urls: [URL], completion: @escaping ([String]) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            var errs: [String] = []
            for u in urls {
                if Self.isProtected(u) { errs.append(Lf("%@: 这是受保护的位置，不能删除、替换、移动或重命名。", u.lastPathComponent)); continue }
                do { try FileManager.default.removeItem(at: u) } catch { errs.append("\(u.lastPathComponent): \(error.localizedDescription)") }
            }
            DispatchQueue.main.async { completion(errs) }
        }
    }

    func zip(_ urls: [URL], completion: @escaping (URL?, String?) -> Void) {
        guard let first = urls.first else { return }
        let dir = first.deletingLastPathComponent()
        let base = (first.lastPathComponent as NSString).deletingPathExtension
        let dst = uniqueURL(in: dir, base: base.isEmpty ? first.lastPathComponent : base, ext: "zip")
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.currentDirectoryURL = dir
            if urls.count == 1 {
                // Absolute source path: it always starts with "/", so a name like "-o" can't be read as an
                // option. --keepParent only for folders; on a file it would add the parent folder's name too.
                p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                let isDir = (try? first.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                p.arguments = ["-c", "-k", "--sequesterRsrc"] + (isDir ? ["--keepParent"] : []) + ["--", first.path, dst.path]
            } else {
                // Relative names keep the archive paths short. zip only takes "--" after the archive name,
                // and everything after it is a file, so -x goes before it.
                p.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
                p.arguments = ["-r", "-q", "-y", dst.path, "-x", "*.DS_Store", "--"] + urls.map { $0.lastPathComponent }
            }
            let errPipe = Pipe()
            p.standardError = errPipe
            do {
                try p.run()
                // Drain stderr before waiting: a full pipe would block the tool and waitUntilExit forever.
                let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                let ok = p.terminationStatus == 0
                if !ok { try? FileManager.default.removeItem(at: dst) }  // no half-written archive left behind
                let msg = String(data: errData, encoding: .utf8)
                DispatchQueue.main.async {
                    if ok { self.registerUndo(L("压缩")) { try? FileManager.default.trashItem(at: dst, resultingItemURL: nil) } }
                    completion(ok ? dst : nil, ok ? nil : msg)
                }
            } catch {
                DispatchQueue.main.async { completion(nil, error.localizedDescription) }
            }
        }
    }

    func extract(_ zipURL: URL, completion: @escaping (URL?, String?) -> Void) {
        let dir = zipURL.deletingLastPathComponent()
        let dst = uniqueURL(in: dir, base: (zipURL.lastPathComponent as NSString).deletingPathExtension, ext: "")
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            // ditto confines entries to dst: "../" and absolute names are rebased inside it, writes through
            // a symlink from the archive fail, and the zip's quarantine flag is carried to what it extracts.
            p.arguments = ["-x", "-k", "--", zipURL.path, dst.path]
            do {
                try p.run()
                p.waitUntilExit()
                let ok = p.terminationStatus == 0
                DispatchQueue.main.async { completion(ok ? dst : nil, ok ? nil : L("解压缩失败。")) }
            } catch {
                DispatchQueue.main.async { completion(nil, error.localizedDescription) }
            }
        }
    }

    // MARK: transfer (copy / move)

    private func sameVolume(_ a: URL, _ b: URL) -> Bool {
        let ka = try? a.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject
        let kb = try? b.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier as? NSObject
        guard let x = ka, let y = kb else { return false }
        return x.isEqual(y)
    }

    func defaultKind(for sources: [URL], to dest: URL) -> TransferKind {
        guard let s = sources.first else { return .copy }
        return sameVolume(s, dest) ? .move : .copy
    }

    /// Copies or moves `sources` into folder `dest`. Shows Win10 progress + conflict dialogs.
    func transfer(_ sources: [URL], to dest: URL, kind: TransferKind, parent: NSWindow?, completion: @escaping ([URL]) -> Void) {
        let job = TransferJob(kind: kind)
        job.totalItems = sources.count
        job.srcName = sources.first.map { Places.displayName($0.deletingLastPathComponent()) } ?? ""
        job.dstName = Places.displayName(dest)
        var dialog: ProgressDialog?
        var finished = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            if !finished {
                dialog = ProgressDialog(job: job, parent: parent)
                dialog?.window.orderFront(nil)
            }
        }

        DispatchQueue.global(qos: .userInitiated).async { [self] in
            // scan. A same-volume move into a free name is a rename: no bytes to copy, so its tree isn't walked.
            var sizes: [Int64] = []
            var files = 0
            var crossVolume = false
            for s in sources {
                let same = self.sameVolume(s, dest)
                if !same { crossVolume = true }
                let isRename = kind == .move && same
                    && !self.fm.fileExists(atPath: dest.appendingPathComponent(s.lastPathComponent).path)
                if isRename {
                    sizes.append(0)
                    files += 1
                } else {
                    let t = self.treeStats(s, job: job)
                    sizes.append(t.bytes)
                    files += t.files
                }
                if job.cancelled { break }
            }
            job.totalBytes = sizes.reduce(0, +)
            job.scanning = false

            if kind == .move, !job.cancelled, Settings.shared.confirmLargeMove,
               FileOps.moveNeedsConfirmation(topLevel: sources.count, files: files, bytes: job.totalBytes, crossVolume: crossVolume) {
                var go = false
                DispatchQueue.main.sync {
                    var msg = Lf("确定要将 %@ 个项目（%@ 个文件，%@）从“%@”移动到“%@”吗?", "\(sources.count)", "\(files)", Fmt.size(job.totalBytes), job.srcName, job.dstName)
                    if crossVolume { msg += "\n\n" + L("目标在另一个磁盘上：源文件会在复制完成后从原位置删除。") }
                    go = MessageBox.run(L("确认移动"), msg, icon: .warning, buttons: [L("移动"), L("取消")], defaultIndex: 1, parent: dialog?.window ?? parent) == 0
                }
                if !go { job.cancelled = true }
            }

            var created: [URL] = []
            var undoPairs: [(from: URL, to: URL)] = []
            var errors: [String] = []
            var applyAll: ConflictChoice?

            func resolveConflict(_ name: String, remaining: Int) -> ConflictChoice {
                if let a = applyAll { return a }
                while true {
                    var choice = ConflictChoice.cancel
                    var all = false
                    DispatchQueue.main.sync {
                        let d = ConflictDialog(name: name, srcName: job.srcName, dstName: job.dstName, remaining: remaining, kind: kind, parent: dialog?.window ?? parent)
                        d.runModal()
                        choice = d.choice
                        all = d.applyAll
                    }
                    if choice == .replace && Settings.shared.confirmReplace {
                        var ok = false
                        DispatchQueue.main.sync {
                            let what = all ? Lf("目标中所有同名的项目（剩余 %@ 个冲突）", "\(remaining)") : Lf("“%@”", name)
                            let msg = Lf("将用源文件替换%@。被替换的旧项目会移到回收站。\n\n确定要替换吗?", what)
                            ok = MessageBox.run(L("确认替换"), msg, icon: .warning, buttons: [L("替换"), L("返回")], defaultIndex: 1, parent: dialog?.window ?? parent) == 0
                        }
                        if !ok { continue }   // back to the choice between replace, skip and keep both
                    }
                    if all { applyAll = choice }
                    return choice
                }
            }

            for (idx, src) in sources.enumerated() {
                if job.cancelled { break }
                job.currentName = src.lastPathComponent
                let srcParent = src.deletingLastPathComponent()
                if Places.same(srcParent, dest) {
                    if kind == .move { job.doneItems += 1; continue }
                    let dst = self.copyName(for: src, in: dest)
                    do { try self.copyTree(src, dst, job: job, move: false, conflict: { _ in .replace }); created.append(dst) } catch { errors.append(self.msg(src, error)) }
                    job.doneItems += 1
                    continue
                }
                let destPath = dest.standardizedFileURL.path
                let srcPath = src.standardizedFileURL.path
                if destPath == srcPath || destPath.hasPrefix(srcPath + "/") {
                    errors.append(Lf("%@: 目标文件夹是源文件夹的子文件夹。", "\(src.lastPathComponent)"))
                    job.doneItems += 1
                    continue
                }
                let size = idx < sizes.count ? sizes[idx] : 0
                // Moving a protected folder takes it away from where it was, so it counts as deleting it.
                if kind == .move && Self.isProtected(src) {
                    errors.append(Lf("%@: 这是受保护的位置，不能删除、替换、移动或重命名。", src.lastPathComponent))
                    job.doneItems += 1
                    continue
                }
                var dst = dest.appendingPathComponent(src.lastPathComponent)
                var mergeDir = false
                var replacing = false
                if self.fm.fileExists(atPath: dst.path) {
                    let srcIsDir = self.isRealDir(src), dstIsDir = self.isRealDir(dst)
                    if srcIsDir && dstIsDir {
                        mergeDir = true
                    } else {
                        switch resolveConflict(src.lastPathComponent, remaining: sources.count - idx) {
                        case .replace:
                            if Self.isProtected(dst) {
                                errors.append(Lf("%@: 这是受保护的位置，不能删除、替换、移动或重命名。", dst.lastPathComponent))
                                job.doneItems += 1; job.doneBytes += size; continue
                            }
                            replacing = true   // the old item goes only once the new one is in place
                        case .skip: job.doneItems += 1; job.doneBytes += size; continue
                        case .keepBoth: dst = self.keepBothName(for: src.lastPathComponent, in: dest)
                        case .cancel: job.cancelled = true
                        }
                    }
                }
                if job.cancelled { break }
                do {
                    if kind == .move && !mergeDir && self.sameVolume(src, dest) {
                        if replacing { try self.replaceKeepingOld(dst, with: src) }
                        else { try self.fm.moveItem(at: src, to: dst) }
                        job.doneBytes += size
                        undoPairs.append((src, dst))
                        created.append(dst)
                    } else if replacing {
                        try self.copyReplacing(src, dst, job: job, move: kind == .move)
                        if job.cancelled { break }
                        created.append(dst)
                        if kind == .move { undoPairs.append((src, dst)) }
                    } else {
                        // In move mode copyTree deletes each source file once it is copied, so whatever the
                        // user chose to skip stays in the source instead of being deleted with the folder.
                        try self.copyTree(src, dst, job: job, move: kind == .move, conflict: { name in resolveConflict(name, remaining: 1) })
                        if job.cancelled { break }
                        created.append(dst)
                        // Undo moves the whole folder back, which is only right when it didn't merge into an
                        // existing one and nothing was left behind.
                        if kind == .move && !mergeDir && !self.fm.fileExists(atPath: src.path) { undoPairs.append((src, dst)) }
                    }
                } catch {
                    if !job.cancelled { errors.append(self.msg(src, error)) }
                }
                job.doneItems += 1
            }

            DispatchQueue.main.async {
                finished = true
                dialog?.close()
                if kind == .copy && !created.isEmpty {
                    let c = created
                    self.registerUndo(L("复制")) { _ = self.trash(c) }
                } else if kind == .move && !undoPairs.isEmpty {
                    let pairs = undoPairs
                    self.registerUndo(L("移动")) {
                        for p in pairs { try? FileManager.default.moveItem(at: p.to, to: p.from) }
                    }
                }
                if !errors.isEmpty {
                    _ = MessageBox.run(kind == .copy ? L("复制项目") : L("移动项目"), L("部分项目无法完成:\n\n") + errors.prefix(8).joined(separator: "\n"), icon: .error, parent: parent)
                }
                completion(created)
            }
        }
    }

    private func msg(_ u: URL, _ e: Error) -> String { "\(u.lastPathComponent): \(e.localizedDescription)" }

    private func isRealDir(_ u: URL) -> Bool {
        let v = try? u.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey])
        return (v?.isDirectory ?? false) && !(v?.isPackage ?? false) && !(v?.isSymbolicLink ?? false)
    }

    /// Puts `new` in place of `dst` and sends the old `dst` to the Recycle Bin rather than deleting it, so a
    /// wrong "Replace" can be undone by hand. Where there is no Recycle Bin (some network volumes) the old
    /// item is deleted, as before.
    private func replaceKeepingOld(_ dst: URL, with new: URL) throws {
        let ext = dst.pathExtension
        let base = (dst.lastPathComponent as NSString).deletingPathExtension
        let backup = uniqueURL(in: dst.deletingLastPathComponent(), base: base + L(" (已被替换)"), ext: ext).lastPathComponent
        _ = try fm.replaceItemAt(dst, withItemAt: new, backupItemName: backup, options: .withoutDeletingBackupItem)
        let b = dst.deletingLastPathComponent().appendingPathComponent(backup)
        if (try? fm.trashItem(at: b, resultingItemURL: nil)) == nil { try? fm.removeItem(at: b) }
    }

    /// Whether a move is big enough to ask about first. A move on one volume is a rename and Undo puts it
    /// back; a move to another volume copies and then deletes the source, so it gets a lower bar.
    static func moveNeedsConfirmation(topLevel: Int, files: Int, bytes: Int64, crossVolume: Bool) -> Bool {
        if topLevel >= 20 { return true }
        return crossVolume && (files >= 100 || bytes >= 1 << 30)
    }

    private func treeStats(_ u: URL, job: TransferJob?) -> (bytes: Int64, files: Int) {
        let v = try? u.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .isSymbolicLinkKey])
        if v?.isSymbolicLink == true { return (0, 1) }
        if v?.isDirectory != true { return (Int64(v?.fileSize ?? 0), 1) }
        var total: Int64 = 0, n = 0
        if let en = fm.enumerator(at: u, includingPropertiesForKeys: [.fileSizeKey, .isDirectoryKey], options: [], errorHandler: { _, _ in true }) {
            for case let f as URL in en {
                if job?.cancelled == true { break }
                let fv = try? f.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
                if fv?.isDirectory != true { n += 1 }
                total += Int64(fv?.fileSize ?? 0)
            }
        }
        return (total, n)
    }

    /// Recursive copy; merges into existing folders, asks for file conflicts.
    /// With `move`, each source file is deleted right after it is copied and each source folder is removed
    /// only if that left it empty, so skipped or failed items are never lost.
    private func copyTree(_ src: URL, _ dst: URL, job: TransferJob, move: Bool, conflict: (String) -> ConflictChoice) throws {
        if job.cancelled { return }
        let v = try? src.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey])
        let isDir = (v?.isDirectory ?? false) && !(v?.isSymbolicLink ?? false)
        if isDir && !(v?.isPackage ?? false) {
            var isD: ObjCBool = false
            if !fm.fileExists(atPath: dst.path, isDirectory: &isD) {
                try fm.createDirectory(at: dst, withIntermediateDirectories: false)
            }
            let kids = try fm.contentsOfDirectory(at: src, includingPropertiesForKeys: nil, options: [])
            for k in kids {
                if job.cancelled { return }
                var target = dst.appendingPathComponent(k.lastPathComponent)
                if fm.fileExists(atPath: target.path) && !(isRealDir(k) && isRealDir(target)) {
                    switch conflict(k.lastPathComponent) {
                    case .replace: try copyReplacing(k, target, job: job, move: move); continue
                    case .skip: continue
                    case .keepBoth: target = keepBothName(for: k.lastPathComponent, in: dst)
                    case .cancel: job.cancelled = true; return
                    }
                }
                try copyTree(k, target, job: job, move: move, conflict: conflict)
            }
            // copy folder metadata (dates etc)
            if let attrs = try? fm.attributesOfItem(atPath: src.path) {
                try? fm.setAttributes([.modificationDate: attrs[.modificationDate] as Any], ofItemAtPath: dst.path)
            }
            if move && !job.cancelled { _ = Darwin.rmdir(src.path) }   // fails, harmlessly, if anything is left
        } else {
            job.currentName = src.lastPathComponent
            try copyFile(src, dst, job: job)
            if move && !job.cancelled { try fm.removeItem(at: src) }
        }
    }

    /// Replaces `dst` with a copy of `src`. The copy is built under a temporary name in the same folder and
    /// swapped in only when complete, so a failed or cancelled copy leaves the old item untouched.
    private func copyReplacing(_ src: URL, _ dst: URL, job: TransferJob, move: Bool) throws {
        let tmp = dst.deletingLastPathComponent().appendingPathComponent(".~w10tmp-\(UUID().uuidString)")
        do {
            try copyTree(src, tmp, job: job, move: false, conflict: { _ in .replace })
            if job.cancelled { try? fm.removeItem(at: tmp); return }
            try replaceKeepingOld(dst, with: tmp)
        } catch {
            try? fm.removeItem(at: tmp)
            throw error
        }
        if move { try fm.removeItem(at: src) }
    }

    private func copyFile(_ src: URL, _ dst: URL, job: TransferJob) throws {
        let size = Int64((try? src.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        job.fileBase = job.doneBytes
        let state = copyfile_state_alloc()
        defer { copyfile_state_free(state) }
        let ctx = Unmanaged.passUnretained(job).toOpaque()
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CB), unsafeBitCast(copyCallback, to: UnsafeRawPointer.self))
        copyfile_state_set(state, UInt32(COPYFILE_STATE_STATUS_CTX), ctx)
        var flags = copyfile_flags_t(COPYFILE_ALL | COPYFILE_NOFOLLOW_SRC | COPYFILE_EXCL)
        if (try? src.resourceValues(forKeys: [.isPackageKey]).isPackage) == true || (try? src.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            flags |= copyfile_flags_t(COPYFILE_RECURSIVE)
        } else {
            flags |= copyfile_flags_t(COPYFILE_CLONE)
        }
        let r = copyfile(src.path, dst.path, state, flags)
        if job.cancelled {
            try? fm.removeItem(at: dst)
            return
        }
        if r != 0 {
            let code = errno
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [NSLocalizedDescriptionKey: String(cString: strerror(code))])
        }
        job.doneBytes = job.fileBase + size
    }
}
