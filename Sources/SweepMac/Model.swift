import SwiftUI
import AppKit

// MARK: - Sections

enum Section: Int, CaseIterable, Identifiable {
    case smart, cleanup, protection, performance, apps, clutter, lens
    var id: Int { rawValue }
    var title: String {
        ["Checkup", "Cleanup", "Security", "Maintenance", "Apps", "Files", "Storage Map"][rawValue]
    }
    var introTitle: String { title }
    var subtitle: String {
        switch self {
        case .smart: return "One scan across junk, startup items, apps and large files, with a list of what to do next."
        case .cleanup: return "Find caches, logs and other leftovers that apps make again on their own, and clear them out."
        case .protection: return "Look for startup items in odd places, and clear browser history, cookies and caches."
        case .performance: return "Run macOS housekeeping tasks and review what starts when you log in."
        case .apps: return "Delete apps with their settings and caches, check versions, and clear files left by apps you already removed."
        case .clutter: return "Find big files, old downloads and duplicate copies that take up space."
        case .lens: return "See which folders in your Home folder use the most space, and delete what you don't need."
        }
    }
    var categories: [String] {
        switch self {
        case .smart: return ["Junk to clear", "Startup items to check", "Tasks to run"]
        case .cleanup: return ["Caches and logs", "Trash", "Mail downloads"]
        case .protection: return ["Startup items", "Browser data", "Privacy settings"]
        case .performance: return ["Housekeeping tasks", "Login items", "Background services"]
        case .apps: return ["Uninstall apps", "Installed versions", "Leftover files"]
        case .clutter: return ["Large files", "Old downloads", "Duplicate copies"]
        case .lens: return ["Folder map", "Biggest folders first", "Hidden folders included"]
        }
    }
    var scanTitle: String {
        ["Checking your Mac...", "Finding junk...", "Checking startup items...", "Checking maintenance tasks...",
         "Reading your apps...", "Finding large files...", "Measuring folders..."][rawValue]
    }
    var scanSubtitle: String {
        ["Junk, startup items, apps and large files.", "Caches, logs and other leftovers.",
         "Startup items and browser data.", "Startup items, snapshots and memory.",
         "Apps and the files they leave behind.", "Large files, downloads and duplicate copies.",
         "Every folder in your Home folder."][rawValue]
    }
    /// The app's own accent for each section: orchid, mint, rose, amber, azure, teal, indigo.
    var accentHex: UInt32 { [0xB45CFF, 0x2FD27A, 0xFF5C8A, 0xFF9F3D, 0x3D8BFF, 0x22C7C7, 0x6E6BFF][rawValue] }
    /// Short label above the title on the intro screen.
    var eyebrow: String { ["Overview", "Free up space", "Stay safe", "Keep it running", "Your apps", "Your files", "Where space goes"][rawValue] }
    var accent: Color { Color(hex: accentHex) }
}

enum Phase: Equatable { case intro, scanning, results, working, done(title: String, detail: String, ok: Bool) }
enum AppTab { case uninstaller, versions, leftovers }
enum ClutterTab { case large, downloads, duplicates }
enum SizeBand { case all, small, average, huge }
enum Age { case all, lastWeek, week, month, halfYear, year }

struct SmartSummary {
    var junk: [JunkGroup] = []
    var suspicious = 0, broken = 0, apps = 0, largeCount = 0, snapshots = 0
    var privacy: UInt64 = 0, leftovers: UInt64 = 0, largeSize: UInt64 = 0
    var mem: (used: UInt64, total: UInt64, free: UInt64) = (0, 0, 0)
    var disk: (free: UInt64, total: UInt64) = (0, 0)
}

// MARK: - Model

final class AppModel: ObservableObject {
    @Published var current: Section
    @Published var phase: [Section: Phase] = Dictionary(uniqueKeysWithValues: Section.allCases.map { ($0, .intro) })
    @Published var tick = 0
    @Published var diskInfo = disk()
    @Published var smart = SmartSummary()
    @Published var junk: [JunkGroup] = []
    @Published var agents: [Agent] = []
    @Published var privacy: [PrivacyItem] = []
    @Published var tasks: [(MaintenanceTask, Bool)] = MaintenanceTask.allCases.map { ($0, $0.recommended) }
    @Published var snapshots = 0
    @Published var mem: (used: UInt64, total: UInt64, free: UInt64) = (0, 0, 0)
    @Published var apps: [AppInfo] = []
    @Published var leftovers: [Item] = []
    @Published var appTab: AppTab = .uninstaller
    @Published var large: [FileInfo] = []
    @Published var downloads: [FileInfo] = []
    @Published var dups: [[FileInfo]] = []
    @Published var clutterTab: ClutterTab = .large
    @Published var band: SizeBand = .all
    @Published var age: Age = .all
    @Published var tree: Node?
    @Published var lensPath: [Int] = []
    @Published var hoverTile: Int?
    @Published var settings = Settings.load()
    @Published var showSettings = false
    @Published var trashSize: UInt64 = sizeOf(p(home, ".Trash"))
    var progress: [Section: ScanProgress] = [:]
    /// Called when menu bar settings change (set by the app delegate).
    var onMenuBarChange: (() -> Void)?
    private var timer: Timer?

    init(start: Section?) { current = start ?? .smart }

    var busy: Bool { phase.values.contains { $0 == .scanning || $0 == .working } }

    /// Runs `job` on a worker thread, keeps the window ticking while it runs, then hands the result to `done`.
    func run<R>(_ s: Section, scanning: Bool, _ job: @escaping (ScanProgress) -> R, done: @escaping (AppModel, R) -> Void) {
        let prog = ScanProgress()
        progress[s] = prog
        phase[s] = scanning ? .scanning : .working
        startTicking()
        let started = Date()
        DispatchQueue.global(qos: .userInitiated).async {
            let r = job(prog)
            // Give the progress screen a moment so it doesn't flash.
            let spent = Date().timeIntervalSince(started)
            if spent < 0.9 { Thread.sleep(forTimeInterval: 0.9 - spent) }
            DispatchQueue.main.async {
                done(self, r)
                self.diskInfo = disk()
                if !self.busy { self.timer?.invalidate(); self.timer = nil }
            }
        }
    }

    private func startTicking() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in self?.tick += 1 }
    }

    func startScan(_ s: Section) {
        switch s {
        case .smart:
            run(s, scanning: true, { prog -> SmartSummary in
                let agents = scanAgents(prog)
                let apps = scanApps(prog)
                let large = scanLargeFiles(prog)
                var r = SmartSummary()
                r.junk = scanJunk(prog)
                r.privacy = scanPrivacy(prog).reduce(0) { $0 + $1.size }
                r.leftovers = scanLeftovers(apps, prog).reduce(0) { $0 + $1.size }
                r.suspicious = agents.filter { $0.suspicious != nil }.count
                r.broken = agents.filter(\.broken).count
                r.apps = apps.count
                r.largeCount = large.count
                r.largeSize = large.reduce(0) { $0 + $1.size }
                r.snapshots = localSnapshotCount()
                r.mem = memory()
                r.disk = disk()
                return r
            }, done: { m, r in
                m.smart = r; m.phase[.smart] = .results
                m.settings.lastSmartCare = nowSecs(); m.settings.save()
            })
        case .cleanup:
            run(s, scanning: true, scanJunk, done: { m, r in m.junk = r; m.phase[.cleanup] = .results })
        case .protection:
            run(s, scanning: true, { (scanAgents($0), scanPrivacy($0)) }, done: { m, r in
                // Flag only: the person decides what goes (local checks can't tell their own tools from threats).
                m.agents = r.0; m.privacy = r.1; m.phase[.protection] = .results
            })
        case .performance:
            run(s, scanning: true, { (scanAgents($0), localSnapshotCount(), memory()) }, done: { m, r in
                m.agents = r.0; m.snapshots = r.1; m.mem = r.2; m.phase[.performance] = .results
            })
        case .apps:
            run(s, scanning: true, { prog -> ([AppInfo], [Item]) in let a = scanApps(prog); return (a, scanLeftovers(a, prog)) }, done: { m, r in
                m.apps = r.0; m.leftovers = r.1; m.phase[.apps] = .results
            })
        case .clutter:
            run(s, scanning: true, { (scanLargeFiles($0), scanDownloads($0), scanDuplicates($0)) }, done: { m, r in
                m.large = r.0; m.downloads = r.1; m.dups = r.2; m.phase[.clutter] = .results
            })
        case .lens:
            run(s, scanning: true, { scanTree(home, $0) }, done: { m, r in m.tree = r; m.lensPath = []; m.phase[.lens] = .results })
        }
    }

    func finish(_ s: Section, _ title: String, _ detail: String, _ ok: Bool) { phase[s] = .done(title: title, detail: detail, ok: ok) }

    static func failures(_ failed: [String]) -> String {
        guard let first = failed.first else { return "" }
        return " \(failed.count) item(s) couldn't be removed (e.g. \(first))."
    }

    func clean(_ s: Section) {
        switch s {
        case .smart, .cleanup:
            let items = (s == .smart ? smart.junk : junk).flatMap(\.items)
            run(s, scanning: false, { _ in deleteItems(items) }, done: { m, r in
                let title = r.0 > 0 || r.1.isEmpty ? "Cleaned up" : "Nothing was cleaned"
                m.finish(s, title, "\(human(r.0)) cleaned.\(AppModel.failures(r.1))", r.0 > 0 || r.1.isEmpty)
                m.junk = []; m.smart.junk = []
                m.trashSize = sizeOf(p(home, ".Trash"))
            })
        case .protection:
            let a = agents, pr = privacy
            run(s, scanning: false, { _ -> (Int, UInt64, [String]) in let x = removeAgents(a); let y = removePrivacy(pr); return (x.0, y.0, x.1 + y.1) }, done: { m, r in
                m.finish(s, r.2.isEmpty ? "Removed" : "Some items were left",
                         "\(r.0) startup item(s) removed and \(human(r.1)) of privacy traces wiped.\(AppModel.failures(r.2))", r.2.isEmpty)
            })
        case .performance:
            let t = tasks.filter(\.1).map(\.0), a = agents
            run(s, scanning: false, { _ -> (Int, String?, Int, [String]) in let e = runTasks(t); let x = removeAgents(a); return (t.count, e, x.0, x.1) }, done: { m, r in
                if let e = r.1 {
                    m.finish(s, "Tasks didn't run", e.contains("-128") ? "The administrator prompt was cancelled." : e, false)
                } else {
                    m.finish(s, "Tasks finished", "\(r.0) maintenance task(s) ran and \(r.2) startup item(s) removed.\(AppModel.failures(r.3))", true)
                }
            })
        case .apps:
            let paths: [(String, UInt64)] = appTab == .leftovers
                ? leftovers.filter(\.selected).map { ($0.path, $0.size) }
                : apps.filter(\.selected).flatMap { [($0.path, $0.size)] + $0.related }
            // Deleted for good; apps owned by the system are deleted after one administrator prompt.
            run(s, scanning: false, { _ in deletePaths(paths, adminFallback: true) }, done: { m, r in
                m.finish(s, r.1.isEmpty ? "Deleted" : "Some items weren't deleted",
                         "\(human(r.0)) deleted permanently.\(AppModel.failures(r.1))", r.1.isEmpty)
            })
        case .clutter:
            var seen = Set<String>()
            let paths = (large + downloads + dups.flatMap { $0 }).filter { $0.selected && seen.insert($0.path).inserted }.map { ($0.path, $0.size) }
            run(s, scanning: false, { _ in deletePaths(paths) }, done: { m, r in
                m.finish(s, r.1.isEmpty ? "Deleted" : "Some items weren't deleted",
                         "\(human(r.0)) deleted permanently.\(AppModel.failures(r.1))", r.1.isEmpty)
            })
        case .lens:
            // Storage Map deletes for good; nothing goes to the Trash.
            let paths = lensSelection()
            run(s, scanning: false, { _ in deletePaths(paths) }, done: { m, r in
                m.pruneLens()
                m.finish(s, r.1.isEmpty ? "Deleted" : "Some items weren't deleted",
                         "\(human(r.0)) deleted permanently.\(AppModel.failures(r.1))", r.1.isEmpty)
            })
        }
    }

    /// Ticked items in the storage map (a ticked folder stands for everything inside it).
    func lensSelection() -> [(String, UInt64)] {
        var paths: [(String, UInt64)] = []
        func collect(_ n: Node) { if n.selected { paths.append((n.path, n.size)) } else { n.children.forEach(collect) } }
        tree?.children.forEach(collect)
        return paths
    }

    /// What the delete warning lists: name and size of each ticked item in Apps, Files or Storage Map.
    func deleteSummary(_ s: Section) -> [(String, UInt64)] {
        switch s {
        case .apps:
            return appTab == .leftovers ? leftovers.filter(\.selected).map { ($0.name, $0.size) } : apps.filter(\.selected).map { ($0.name, $0.total) }
        case .clutter:
            var seen = Set<String>()
            return (large + downloads + dups.flatMap { $0 }).filter { $0.selected && seen.insert($0.path).inserted }.map { ($0.name, $0.size) }
        case .lens:
            return lensSelection().map { (($0.0 as NSString).lastPathComponent, $0.1) }
        default: return []
        }
    }

    func confirmAndClean(_ s: Section) {
        if [.apps, .clutter, .lens].contains(s) {
            let picked = deleteSummary(s)
            let shown = picked.prefix(6).map { "• \($0.0) (\(human($0.1)))" }
            let more = picked.count > 6 ? ["…and \(picked.count - 6) more"] : []
            let apps = s == .apps && appTab != .leftovers
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = apps ? "Delete \(picked.count) app\(picked.count == 1 ? "" : "s") permanently?" : "Delete \(human(selectedSize(s))) permanently?"
            alert.informativeText = (shown + more).joined(separator: "\n")
                + (apps ? "\n\nEach app is deleted with its settings, caches and support files. Apps installed from the App Store ask for your administrator password." : "")
                + "\n\nThese items are deleted right away and don't go to the Trash, so they can't be recovered."
            let delete = alert.addButton(withTitle: "Delete")
            delete.hasDestructiveAction = true
            let cancel = alert.addButton(withTitle: "Cancel")
            // Return cancels; deleting takes a deliberate click.
            delete.keyEquivalent = ""
            cancel.keyEquivalent = "\r"
            if alert.runModal() == .alertFirstButtonReturn { clean(s) }
            return
        }
        guard [.smart, .cleanup, .protection].contains(s) else { clean(s); return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = s == .protection ? "Remove the selected items?" : "Clean \(human(selectedSize(s)))?"
        alert.informativeText = "These files are removed for good, not moved to the Trash. Apps make caches and logs again when needed."
        alert.addButton(withTitle: "Clean")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { clean(s) }
    }

    func selectedSize(_ s: Section) -> UInt64 {
        switch s {
        case .smart: return smart.junk.reduce(0) { $0 + $1.selectedSize }
        case .cleanup: return junk.reduce(0) { $0 + $1.selectedSize }
        case .protection: return privacy.filter(\.selected).reduce(0) { $0 + $1.size }
        case .performance: return 0
        case .apps: return appTab == .leftovers ? leftovers.filter(\.selected).reduce(0) { $0 + $1.size } : apps.filter(\.selected).reduce(0) { $0 + $1.total }
        case .clutter:
            var seen = Set<String>()
            return (large + downloads + dups.flatMap { $0 }).filter { $0.selected && seen.insert($0.path).inserted }.reduce(0) { $0 + $1.size }
        case .lens:
            func sum(_ n: Node) -> UInt64 { n.selected ? n.size : n.children.reduce(0) { $0 + sum($1) } }
            return tree?.children.reduce(0) { $0 + sum($1) } ?? 0
        }
    }

    func selectedCount(_ s: Section) -> Int {
        switch s {
        case .protection: return agents.filter(\.selected).count + privacy.filter(\.selected).count
        case .performance: return tasks.filter(\.1).count + agents.filter(\.selected).count
        case .apps: return appTab == .leftovers ? leftovers.filter(\.selected).count : apps.filter(\.selected).count
        default: return selectedSize(s) > 0 ? 1 : 0
        }
    }

    // MARK: Storage Map navigation

    var lensNode: Node? {
        var n = tree
        for i in lensPath { n = n?.children.indices.contains(i) == true ? n?.children[i] : nil }
        return n
    }

    func lensOpen(_ i: Int) {
        guard let node = lensNode, node.children.indices.contains(i) else { return }
        let child = node.children[i]
        guard child.isDir else { return }
        if child.children.isEmpty && child.size > 0 {
            let path = lensPath + [i]
            run(.lens, scanning: true, { scanTree(child.path, $0) }, done: { m, t in
                if let parent = m.lensNode, parent.children.indices.contains(i) { parent.children[i] = t }
                m.lensPath = path
                m.phase[.lens] = .results
            })
        } else if !child.children.isEmpty {
            lensPath.append(i)
        }
        hoverTile = nil
    }

    /// Takes items that went to the Trash out of the storage map and shrinks the folders above them,
    /// so going back after a removal shows what is left. Items that couldn't be moved stay, unticked.
    func pruneLens() {
        guard let root = tree else { return }
        // Remember the folders being viewed by path: indices shift once items are removed.
        var viewing: [String] = []
        var n: Node? = root
        for i in lensPath {
            n = n.flatMap { $0.children.indices.contains(i) ? $0.children[i] : nil }
            if let path = n?.path { viewing.append(path) }
        }
        func prune(_ node: Node) -> UInt64 {
            var removed: UInt64 = 0
            node.children = node.children.filter { c in
                if c.selected {
                    c.selected = false
                    if !exists(c.path) { removed += c.size; return false }
                    return true
                }
                removed += prune(c)
                return true
            }
            node.size -= min(removed, node.size)
            node.children.sort { $0.size > $1.size }
            return removed
        }
        _ = prune(root)
        var path: [Int] = []
        var cur = root
        for p in viewing {
            guard let i = cur.children.firstIndex(where: { $0.path == p }) else { break }
            path.append(i); cur = cur.children[i]
        }
        lensPath = path
        hoverTile = nil
        objectWillChange.send()
    }

    func toggleLens(_ i: Int) {
        guard let n = lensNode, n.children.indices.contains(i) else { return }
        n.children[i].selected.toggle()
        objectWillChange.send()
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255, blue: Double(hex & 0xff) / 255, opacity: alpha)
    }
    /// Same hue as `hex`, with the given lightness (HSL).
    static func tone(_ hex: UInt32, _ l: Double, sat: Double = 1) -> Color {
        let r = Double((hex >> 16) & 0xff) / 255, g = Double((hex >> 8) & 0xff) / 255, b = Double(hex & 0xff) / 255
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        var h = 0.0
        if d > 0 {
            if mx == r { h = ((g - b) / d).truncatingRemainder(dividingBy: 6) } else if mx == g { h = (b - r) / d + 2 } else { h = (r - g) / d + 4 }
            h /= 6; if h < 0 { h += 1 }
        }
        let l0 = (mx + mn) / 2
        var s = d == 0 ? 0 : d / (1 - abs(2 * l0 - 1))
        s = min(s * sat, 1)
        let c = (1 - abs(2 * l - 1)) * s, x = c * (1 - abs((h * 6).truncatingRemainder(dividingBy: 2) - 1)), m = l - c / 2
        let (r1, g1, b1): (Double, Double, Double)
        switch Int(h * 6) % 6 {
        case 0: (r1, g1, b1) = (c, x, 0)
        case 1: (r1, g1, b1) = (x, c, 0)
        case 2: (r1, g1, b1) = (0, c, x)
        case 3: (r1, g1, b1) = (0, x, c)
        case 4: (r1, g1, b1) = (x, 0, c)
        default: (r1, g1, b1) = (c, 0, x)
        }
        return Color(.sRGB, red: r1 + m, green: g1 + m, blue: b1 + m, opacity: 1)
    }
    static func white(_ a: Double) -> Color { Color(.sRGB, white: 1, opacity: a) }
}
