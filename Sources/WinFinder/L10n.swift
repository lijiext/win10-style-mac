import AppKit

/// UI language: Simplified Chinese (the source language) or English.
/// The choice is shared by the file manager and the task manager, and applies after a relaunch.
enum Lang {
    static let store = UserDefaults(suiteName: "com.win10style.shared") ?? .standard

    /// "system", "zh" or "en".
    static var setting: String {
        get { store.string(forKey: "language") ?? "system" }
        set { store.set(newValue, forKey: "language") }
    }

    static let isEnglish: Bool = {
        if let a = CommandLine.arguments.firstIndex(of: "--lang"), a + 1 < CommandLine.arguments.count {
            return CommandLine.arguments[a + 1] == "en"
        }
        switch setting {
        case "en": return true
        case "zh": return false
        default: return !(Locale.preferredLanguages.first ?? "zh").lowercased().hasPrefix("zh")
        }
    }()

    static var locale: Locale { Locale(identifier: isEnglish ? "en_US" : "zh_CN") }
}

/// Look up a UI string. Keys are the Chinese text; an optional "§tag" suffix tells apart
/// identical Chinese words that need different English words, and is dropped in Chinese.
func L(_ key: String) -> String {
    if Lang.isEnglish, let e = EN.table[key] { return e }
    if let r = key.range(of: "§") { return String(key[..<r.lowerBound]) }
    return key
}

/// L() with arguments: "%@" takes the next argument, "%2$@" a given one.
func Lf(_ key: String, _ args: String...) -> String {
    let t = Array(L(key))
    var out = ""
    var next = 0
    var last = ""
    var i = 0
    while i < t.count {
        // English plural marker: "{s}" is "s" unless the last argument was 1.
        if t[i] == "{", i + 2 < t.count, t[i + 1] == "s", t[i + 2] == "}" {
            if last != "1" { out += "s" }
            i += 3
            continue
        }
        if t[i] == "%" && i + 1 < t.count {
            if t[i + 1] == "@" {
                last = next < args.count ? args[next] : ""
                out += last
                next += 1
                i += 2
                continue
            }
            var j = i + 1
            var n = 0
            while j < t.count, let d = t[j].wholeNumberValue { n = n * 10 + d; j += 1 }
            if j > i + 1, j + 1 < t.count, t[j] == "$", t[j + 1] == "@" {
                last = n >= 1 && n <= args.count ? args[n - 1] : ""
                out += last
                i = j + 2
                continue
            }
        }
        out.append(t[i])
        i += 1
    }
    return out
}

/// Same as L(), for code where a local variable is named L.
func L10n(_ key: String) -> String { L(key) }

extension Lang {
    private static func english(for value: String) -> Bool {
        switch value {
        case "en": return true
        case "zh": return false
        default: return !(Locale.preferredLanguages.first ?? "zh").lowercased().hasPrefix("zh")
        }
    }

    /// 查看 › 语言 submenu: follow macOS / 简体中文 / English. Language names stay in their own language.
    static func menuItem() -> NSMenuItem {
        let m = NSMenu(title: L("语言"))
        m.delegate = MenuStateUpdater.shared
        for (value, title) in [("system", L("跟随系统")), ("zh", "简体中文"), ("en", "English")] {
            m.addItem(ClosureMenuItem(title, isOn: { setting == value }) { choose(value) })
        }
        let it = NSMenuItem(title: L("语言"), action: nil, keyEquivalent: "")
        it.submenu = m
        return it
    }

    static func choose(_ value: String) {
        guard value != setting else { return }
        setting = value
        guard english(for: value) != isEnglish else { return }
        let r = MessageBox.run(L("语言"), L("需要重新启动才能更改显示语言。要立即重新启动吗?"), icon: .info,
                               buttons: [L("立即重新启动"), L("稍后")], parent: NSApp.keyWindow)
        if r == 0 { relaunch() }
    }

    /// Start a fresh copy of this app once the current one has quit, then quit.
    static func relaunch() {
        let app = Bundle.main.bundleURL
        if app.pathExtension == "app" {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = ["-c", "while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$0\"", app.path]
            try? p.run()
        }
        NSApp.terminate(nil)
    }
}
