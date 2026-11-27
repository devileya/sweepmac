// Everything that looks at (and cleans) real files. No UI code here.

import Foundation
import Darwin

// MARK: - Limits and choices

enum Rules {
    /// Smallest file listed under Large files (50 MiB).
    static let largeFileMin: UInt64 = 52_428_800
    /// Size filter bands for Large files.
    static let bandAverage: UInt64 = 100 * 1024 * 1024
    static let bandHuge: UInt64 = 1024 * 1024 * 1024
    /// Smallest file compared for duplicates (100 KiB).
    static let duplicateMin: UInt64 = 102_400
    /// App log files this small (or smaller) are left alone.
    static let logMinFile: UInt64 = 10_240
    /// Trash size warning choices (decimal bytes); 2 GB by default.
    static let trashAlertOptions: [UInt64] = [500_000_000, 1_000_000_000, 2_000_000_000, 3_000_000_000, 5_000_000_000,
                                             10_000_000_000, 15_000_000_000, 20_000_000_000, 30_000_000_000, 50_000_000_000, 100_000_000_000]
    static let trashAlertDefault = 2
    /// Checkup reminder intervals in seconds; weekly by default.
    static let reminderSecs: [UInt64] = [259_200, 604_800, 1_209_600, 2_592_000]
    static let reminderLabels = ["Every 3 days", "Weekly", "Every 2 weeks", "Monthly"]
    static let reminderDefault = 1
    static let walkLimit: UInt64 = 600_000
}

let home = FileManager.default.homeDirectoryForCurrentUser.path
func p(_ parts: String...) -> String { parts.reduce("") { $0.isEmpty ? $1 : ($0 as NSString).appendingPathComponent($1) } }

/// Decimal units, as Finder shows sizes.
func human(_ bytes: UInt64) -> String {
    let b = Double(bytes)
    if b >= 1e9 { return String(format: "%.2f GB", b / 1e9) }
    if b >= 1e6 { return String(format: "%.1f MB", b / 1e6) }
    if b >= 1e3 { return String(format: "%.0f KB", b / 1e3) }
    if bytes == 0 { return "Zero KB" }
    return "\(bytes) bytes"
}

func nowSecs() -> UInt64 { UInt64(Date().timeIntervalSince1970) }

// MARK: - Progress shared with the UI

final class ScanProgress: @unchecked Sendable {
    private let lock = NSLock()
    private var _files: UInt64 = 0, _bytes: UInt64 = 0, _current = ""
    var cancelled = false
    var files: UInt64 { lock.lock(); defer { lock.unlock() }; return _files }
    var bytes: UInt64 { lock.lock(); defer { lock.unlock() }; return _bytes }
    var current: String { lock.lock(); defer { lock.unlock() }; return _current }
    func add(files f: UInt64 = 1, bytes b: UInt64) { lock.lock(); _files += f; _bytes += b; lock.unlock() }
    func at(_ path: String) { lock.lock(); _current = path; lock.unlock() }
}

// MARK: - Sizes

/// Size on disk of a file or folder, never following links. Files of `min` bytes or less
/// (and .DS_Store) don't count when `min` > 0.
func sizeOf(_ path: String, min: UInt64 = 0, progress: ScanProgress? = nil) -> UInt64 {
    var total: UInt64 = 0
    guard let c = strdup(path) else { return 0 }
    defer { free(c) }
    var argv: [UnsafeMutablePointer<CChar>?] = [c, nil]
    guard let fts = fts_open(&argv, FTS_PHYSICAL | FTS_NOCHDIR, nil) else { return 0 }
    defer { fts_close(fts) }
    var count = 0
    while let ent = fts_read(fts) {
        if progress?.cancelled == true { break }
        let info = Int32(ent.pointee.fts_info)
        if info == FTS_F, let st = ent.pointee.fts_statp?.pointee {
            let len = UInt64(max(st.st_size, 0))
            if min > 0 {
                if len <= min { continue }
                let name = String(cString: ent.pointee.fts_path).split(separator: "/").last.map(String.init) ?? ""
                if name == ".DS_Store" { continue }
            }
            let alloc = UInt64(max(st.st_blocks, 0)) * 512
            let s = alloc == 0 ? len : alloc
            total += s
            progress?.add(bytes: s)
        } else if info == FTS_D {
            count += 1
            if count % 64 == 1 { progress?.at(String(cString: ent.pointee.fts_path)) }
        }
    }
    return total
}

func children(_ dir: String) -> [String]? {
    try? FileManager.default.contentsOfDirectory(atPath: dir).map { p(dir, $0) }
}

func isDir(_ path: String) -> Bool {
    var st = stat()
    return lstat(path, &st) == 0 && (st.st_mode & S_IFMT) == S_IFDIR
}
func exists(_ path: String) -> Bool { var st = stat(); return lstat(path, &st) == 0 }

func daysSince(_ date: Date?) -> UInt64 {
    guard let d = date else { return 0 }
    return UInt64(max(0, Date().timeIntervalSince(d)) / 86_400)
}

@discardableResult
func run(_ exe: String, _ args: [String]) -> (ok: Bool, out: String, err: String) {
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: exe)
    proc.arguments = args
    let out = Pipe(), err = Pipe()
    proc.standardOutput = out; proc.standardError = err
    do { try proc.run() } catch { return (false, "", error.localizedDescription) }
    let o = out.fileHandleForReading.readDataToEndOfFile()
    let e = err.fileHandleForReading.readDataToEndOfFile()
    proc.waitUntilExit()
    return (proc.terminationStatus == 0, String(decoding: o, as: UTF8.self), String(decoding: e, as: UTF8.self))
}

func readPlist(_ path: String) -> [String: Any]? {
    guard let d = FileManager.default.contents(atPath: path) else { return nil }
    return (try? PropertyListSerialization.propertyList(from: d, format: nil)) as? [String: Any]
}

// MARK: - Cleanup

struct Item: Identifiable, Hashable {
    let id = UUID()
    var path: String
    var name: String
    var size: UInt64
    var selected = true
    var note = ""
    init(_ path: String, _ size: UInt64) { self.path = path; self.size = size; name = (path as NSString).lastPathComponent }
}

struct JunkGroup: Identifiable {
    let id = UUID()
    var title: String
    var detail: String
    var items: [Item] = []
    var expanded = false
    var denied = false
    var size: UInt64 { items.reduce(0) { $0 + $1.size } }
    var selectedSize: UInt64 { items.filter(\.selected).reduce(0) { $0 + $1.size } }
    var allSelected: Bool { !items.isEmpty && items.allSatisfy(\.selected) }
}

func childrenGroup(_ title: String, _ detail: String, _ dir: String, _ prog: ScanProgress,
                   skip: [String] = [], min: UInt64 = 0, selected: Bool = true) -> JunkGroup {
    var g = JunkGroup(title: title, detail: detail)
    do {
        for name in try FileManager.default.contentsOfDirectory(atPath: dir) {
            if name == ".DS_Store" || name == ".localized" || skip.contains(where: { name.hasPrefix($0) }) { continue }
            let path = p(dir, name)
            let s = sizeOf(path, min: min, progress: prog)
            if s > 0 { var it = Item(path, s); it.selected = selected; g.items.append(it) }
        }
    } catch {
        let ns = error as NSError
        g.denied = ns.code == NSFileReadNoPermissionError || (ns.userInfo[NSUnderlyingErrorKey] as? NSError)?.code == Int(EPERM)
    }
    g.items.sort { $0.size > $1.size }
    return g
}

/// Cleanup groups: caches, logs, developer leftovers, Trash and Mail downloads.
func scanJunk(_ prog: ScanProgress) -> [JunkGroup] {
    let lib = p(home, "Library")
    // Caches and logs are ticked by default.
    let skip = ["com.apple.nsurlsessiond", "SweepMac", "sweepmac", "CloudKit", "com.apple.containermanagerd", "com.apple.HomeKit", "FamilyCircle"]
    var v = [
        childrenGroup("App caches", "Files apps keep to load faster. Apps make them again when needed.", p(lib, "Caches"), prog, skip: skip),
        childrenGroup("App logs", "Records apps write while they run. Files under 10 KB are left alone.", p(lib, "Logs"), prog, min: Rules.logMinFile),
        childrenGroup("Xcode build files", "DerivedData folders Xcode rebuilds when needed.", p(lib, "Developer/Xcode/DerivedData"), prog),
        childrenGroup("iOS device logs", "Logs Xcode copied from connected iPhones and iPads.", p(lib, "Developer/Xcode/iOS Device Logs"), prog),
    ]
    // Electron app caches: ~/Library/Application Support/<app>/Cache for apps that ship Electron.
    var electron = JunkGroup(title: "Electron app caches", detail: "Web caches kept by apps built on Electron, such as Slack or VS Code.")
    for root in ["/Applications", p(home, "Applications")] {
        for app in children(root) ?? [] where app.hasSuffix(".app") {
            guard exists(p(app, "Contents/Frameworks/Electron Framework.framework")) else { continue }
            let name = ((app as NSString).lastPathComponent as NSString).deletingPathExtension
            let cache = p(lib, "Application Support", name, "Cache")
            guard exists(cache) else { continue }
            let s = sizeOf(cache, progress: prog)
            if s > 0 { var it = Item(cache, s); it.name = "\(name) Cache"; electron.items.append(it) }
        }
    }
    electron.items.sort { $0.size > $1.size }
    v.append(electron)
    // Gradle caches are slow to download again, so they are not ticked by default.
    v.append(childrenGroup("Gradle caches", "Build files Gradle downloads again when needed. Not ticked by default.", p(home, ".gradle/caches"), prog, selected: false))
    // Adobe media cache: not ticked by default.
    v.append(childrenGroup("Adobe media cache", "Preview files from Adobe video apps. Not ticked by default.",
                           p(lib, "Application Support/Adobe/Common/Media Cache Files"), prog, selected: false))
    var trash = childrenGroup("Trash", "Files in your Trash and in the Trash on connected drives.", p(home, ".Trash"), prog)
    let uid = getuid()
    for vol in children("/Volumes") ?? [] {
        for e in children(p(vol, ".Trashes", "\(uid)")) ?? [] {
            let s = sizeOf(e, progress: prog)
            if s > 0 { var it = Item(e, s); it.note = "Mounted volume"; trash.items.append(it) }
        }
    }
    v.append(trash)
    v.append(childrenGroup("Mail downloads", "Attachments Mail saved when you opened them. Not ticked by default.",
                           p(lib, "Containers/com.apple.mail/Data/Library/Mail Downloads"), prog, selected: false))
    return v.filter { !$0.items.isEmpty || $0.denied }
}

/// Removes the selected items for good. Returns (bytes freed, failures).
func deleteItems(_ items: [Item]) -> (UInt64, [String]) {
    var freed: UInt64 = 0
    var failed: [String] = []
    for it in items where it.selected {
        do { try FileManager.default.removeItem(atPath: it.path); freed += it.size }
        catch {
            let left = exists(it.path) ? sizeOf(it.path) : 0
            freed += it.size > left ? it.size - left : 0
            failed.append("\(it.name): \(error.localizedDescription)")
        }
    }
    return (freed, failed)
}

/// Deletes paths for good, without the Trash. Returns (bytes freed, failures).
/// With `adminFallback`, items the person can't delete (such as App Store apps, owned by the system)
/// are deleted together after one administrator password prompt.
func deletePaths(_ paths: [(String, UInt64)], adminFallback: Bool = false) -> (UInt64, [String]) {
    var freed: UInt64 = 0
    var failed: [String] = []
    var stuck: [(path: String, size: UInt64, error: String)] = []
    for (path, size) in paths {
        guard exists(path) else { failed.append("\((path as NSString).lastPathComponent): no longer there"); continue }
        do { try FileManager.default.removeItem(atPath: path); freed += size }
        catch { stuck.append((path, size, error.localizedDescription)) }
    }
    // Never hand the administrator delete a top-level folder or the Home folder itself.
    let safe = stuck.filter { $0.path.hasPrefix("/") && ($0.path as NSString).pathComponents.count > 3 && $0.path != home }
    if adminFallback && !safe.isEmpty {
        let quoted = safe.map { "'" + $0.path.replacingOccurrences(of: "'", with: "'\\''") + "'" }.joined(separator: " ")
        if let err = runAdmin("/bin/rm -rf -- \(quoted)") {
            for i in stuck.indices where safe.contains(where: { $0.path == stuck[i].path }) {
                stuck[i].error = err.contains("-128") ? "the administrator prompt was cancelled" : err
            }
        }
    }
    for item in stuck {
        // A folder can be partly deleted before something inside it fails; count what went.
        let gone = !exists(item.path)
        let left = gone ? 0 : sizeOf(item.path)
        freed += item.size > left ? item.size - left : 0
        if !gone { failed.append("\((item.path as NSString).lastPathComponent): \(item.error)") }
    }
    return (freed, failed)
}

/// Moves paths to the Trash (undoable). Returns (bytes moved, failures).
func moveToTrash(_ paths: [(String, UInt64)]) -> (UInt64, [String]) {
    var moved: UInt64 = 0
    var failed: [String] = []
    for (path, size) in paths {
        do { try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil); moved += size }
        catch {
            // Owned by the system: ask Finder, which can ask for a password.
            let script = "tell application \"Finder\" to delete (POSIX file \"\(path.replacingOccurrences(of: "\"", with: "\\\""))\")"
            if run("/usr/bin/osascript", ["-e", script]).ok { moved += size } else { failed.append((path as NSString).lastPathComponent) }
        }
    }
    return (moved, failed)
}

// MARK: - Files

enum Kind: String { case archives = "Archives", documents = "Documents", pictures = "Pictures", videos = "Videos", other = "Other"
    static func of(_ path: String) -> Kind {
        switch (path as NSString).pathExtension.lowercased() {
        case "zip", "dmg", "pkg", "gz", "tgz", "bz2", "xz", "rar", "7z", "tar", "iso", "xip": return .archives
        case "pdf", "doc", "docx", "pages", "key", "numbers", "xls", "xlsx", "ppt", "pptx", "txt", "csv", "epub", "json", "sql": return .documents
        case "jpg", "jpeg", "png", "heic", "heif", "gif", "tiff", "tif", "raw", "cr2", "nef", "psd", "webp", "bmp": return .pictures
        case "mov", "mp4", "m4v", "mkv", "avi", "wmv", "webm", "mpg", "mpeg": return .videos
        default: return .other
        }
    }
}

struct FileInfo: Identifiable {
    let id = UUID()
    var path: String
    var name: String
    var size: UInt64
    var kind: Kind
    var idleDays: UInt64
    var selected = false
}

private func statInfo(_ path: String) -> (isDir: Bool, isLink: Bool, size: UInt64, atime: Date, mtime: Date)? {
    var st = stat()
    guard lstat(path, &st) == 0 else { return nil }
    let mode = st.st_mode & S_IFMT
    return (mode == S_IFDIR, mode == S_IFLNK, UInt64(max(st.st_size, 0)),
            Date(timeIntervalSince1970: TimeInterval(st.st_atimespec.tv_sec)),
            Date(timeIntervalSince1970: TimeInterval(st.st_mtimespec.tv_sec)))
}

/// Large files: files ≥ 50 MiB under the home folder (Library and hidden folders skipped).
func scanLargeFiles(_ prog: ScanProgress) -> [FileInfo] {
    var out: [FileInfo] = []
    var stack = [home]
    var seen: UInt64 = 0
    while let dir = stack.popLast() {
        if prog.cancelled || seen > Rules.walkLimit { break }
        prog.at(dir)
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir) else { continue }
        for name in names where !name.hasPrefix(".") {
            let path = p(dir, name)
            if path == p(home, "Library") || name == "node_modules" { continue }
            guard let st = statInfo(path), !st.isLink else { continue }
            if st.isDir {
                if name.hasSuffix(".app") || name.hasSuffix(".photoslibrary") { continue }
                stack.append(path)
            } else {
                seen += 1
                prog.add(bytes: 0)
                if st.size >= Rules.largeFileMin {
                    out.append(FileInfo(path: path, name: name, size: st.size, kind: .of(path), idleDays: daysSince(st.atime)))
                }
            }
        }
    }
    return out.sorted { $0.size > $1.size }
}

func scanDownloads(_ prog: ScanProgress) -> [FileInfo] {
    let d = p(home, "Downloads")
    var out: [FileInfo] = []
    for name in (try? FileManager.default.contentsOfDirectory(atPath: d)) ?? [] where !name.hasPrefix(".") {
        let path = p(d, name)
        prog.at(path)
        guard let st = statInfo(path) else { continue }
        out.append(FileInfo(path: path, name: name, size: sizeOf(path, progress: prog), kind: .of(path), idleDays: daysSince(st.atime)))
    }
    return out.sorted { $0.size > $1.size }
}

/// Duplicates: same size and same content; ≥ 100 KiB; asset catalogs skipped.
func scanDuplicates(_ prog: ScanProgress) -> [[FileInfo]] {
    var bySize: [UInt64: [(String, Date)]] = [:]
    var seen: UInt64 = 0
    for root in ["Downloads", "Desktop", "Documents", "Movies", "Music", "Pictures"] {
        var stack = [p(home, root)]
        while let dir = stack.popLast() {
            if prog.cancelled || seen > Rules.walkLimit { break }
            prog.at(dir)
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir) else { continue }
            for name in names where !name.hasPrefix(".") {
                let path = p(dir, name)
                guard let st = statInfo(path), !st.isLink else { continue }
                if st.isDir {
                    if name.hasSuffix(".app") || name.hasSuffix(".photoslibrary") || name == "node_modules" || name.hasSuffix(".xcassets") { continue }
                    stack.append(path)
                } else {
                    seen += 1
                    prog.add(bytes: 0)
                    if st.size >= Rules.duplicateMin { bySize[st.size, default: []].append((path, st.mtime)) }
                }
            }
        }
    }
    var groups: [[FileInfo]] = []
    for (size, files) in bySize where files.count > 1 {
        var byHash: [UInt64: [(String, Date)]] = [:]
        for f in files {
            prog.at(f.0)
            if let h = contentHash(f.0) { byHash[h, default: []].append(f) }
            prog.add(files: 0, bytes: size)
        }
        for (_, same) in byHash where same.count > 1 {
            // Keep the oldest copy, pre-select the newer ones.
            var g = same.map { FileInfo(path: $0.0, name: ($0.0 as NSString).lastPathComponent, size: size, kind: .of($0.0), idleDays: daysSince($0.1)) }
            g.sort { $0.idleDays > $1.idleDays }
            for i in g.indices.dropFirst() { g[i].selected = true }
            groups.append(g)
        }
    }
    return groups.sorted { $0[0].size * UInt64($0.count) > $1[0].size * UInt64($1.count) }
}

private func contentHash(_ path: String) -> UInt64? {
    guard let fh = FileHandle(forReadingAtPath: path) else { return nil }
    defer { try? fh.close() }
    var h: UInt64 = 0xcbf29ce484222325
    while true {
        let data = fh.readData(ofLength: 1 << 16)
        if data.isEmpty { break }
        for b in data { h ^= UInt64(b); h = h &* 0x100000001b3 }
    }
    return h
}

// MARK: - Applications

struct AppInfo: Identifiable {
    let id = UUID()
    var path: String
    var name: String
    var bundleID: String
    var version: String
    var size: UInt64
    var appStore: Bool
    var system: Bool
    var related: [(String, UInt64)]
    var idleDays: UInt64
    var selected = false
    var total: UInt64 { size + related.reduce(0) { $0 + $1.1 } }
}

func scanApps(_ prog: ScanProgress) -> [AppInfo] {
    var apps: [AppInfo] = []
    for root in ["/Applications", p(home, "Applications")] {
        var entries = children(root) ?? []
        for sub in entries where isDir(sub) && (sub as NSString).pathExtension.isEmpty { entries += children(sub) ?? [] }
        for app in entries where app.hasSuffix(".app") {
            if prog.cancelled { break }
            prog.at(app)
            let info = readPlist(p(app, "Contents/Info.plist")) ?? [:]
            let bid = info["CFBundleIdentifier"] as? String ?? ""
            var name = info["CFBundleDisplayName"] as? String ?? ""
            if name.isEmpty { name = ((app as NSString).lastPathComponent as NSString).deletingPathExtension }
            var st = stat()
            let rootOwned = lstat(app, &st) == 0 && st.st_uid == 0
            apps.append(AppInfo(path: app, name: name, bundleID: bid, version: info["CFBundleShortVersionString"] as? String ?? "",
                                size: sizeOf(app, progress: prog), appStore: exists(p(app, "Contents/_MASReceipt")),
                                system: bid.hasPrefix("com.apple.") && rootOwned, related: relatedFiles(bid, name),
                                idleDays: daysSince(statInfo(app)?.atime)))
        }
    }
    return apps.sorted { $0.total > $1.total }
}

/// Files an app keeps in the Library (settings, caches, support files).
func relatedFiles(_ bid: String, _ name: String) -> [(String, UInt64)] {
    let lib = p(home, "Library")
    var cands: [String] = []
    if !bid.isEmpty {
        cands += [p(lib, "Caches", bid), p(lib, "Preferences", "\(bid).plist"), p(lib, "Saved Application State", "\(bid).savedState"),
                  p(lib, "Containers", bid), p(lib, "Application Support", bid), p(lib, "HTTPStorages", bid), p(lib, "WebKit", bid),
                  p(lib, "Cookies", "\(bid).binarycookies")]
    }
    if !name.isEmpty { cands += [p(lib, "Application Support", name), p(lib, "Logs", name), p(lib, "Caches", name)] }
    var seen = Set<String>()
    return cands.filter { seen.insert($0).inserted && exists($0) }.map { ($0, sizeOf($0)) }
}

/// Leftovers: Library entries named after a bundle id that no installed app has.
func scanLeftovers(_ apps: [AppInfo], _ prog: ScanProgress) -> [Item] {
    let lib = p(home, "Library")
    let ids = Set(apps.map { $0.bundleID.lowercased() })
    var out: [Item] = []
    for sub in ["Application Support", "Caches", "Preferences", "Containers", "Saved Application State", "HTTPStorages"] {
        for path in children(p(lib, sub)) ?? [] {
            let name = (path as NSString).lastPathComponent
            var bid = name.lowercased()
            for suf in [".plist", ".savedstate"] where bid.hasSuffix(suf) { bid = String(bid.dropLast(suf.count)) }
            let looksLikeID = bid.split(separator: ".").count >= 3 && ["com.", "org.", "io.", "net.", "de.", "co.", "app."].contains { bid.hasPrefix($0) }
            if !looksLikeID || bid.hasPrefix("com.apple.") || bid.contains("sweepmac") { continue }
            if ids.contains(where: { bid == $0 || bid.hasPrefix($0 + ".") || $0.hasPrefix(bid + ".") }) { continue }
            prog.at(path)
            var it = Item(path, sizeOf(path, progress: prog))
            it.selected = false
            it.note = sub
            out.append(it)
        }
    }
    return out.sorted { $0.size > $1.size }
}

// MARK: - Startup items (Maintenance & Security)

struct Agent: Identifiable {
    let id = UUID()
    var plist: String
    var label: String
    var program: String
    var scope: String
    var broken: Bool
    var suspicious: String?
    var selected = false
}

func scanAgents(_ prog: ScanProgress) -> [Agent] {
    var out: [Agent] = []
    for (dir, scope) in [(p(home, "Library/LaunchAgents"), "Your login"), ("/Library/LaunchAgents", "All users"), ("/Library/LaunchDaemons", "System background")] {
        for path in children(dir) ?? [] where path.hasSuffix(".plist") {
            prog.at(path)
            prog.add(bytes: 0)
            let v = readPlist(path) ?? [:]
            let label = v["Label"] as? String ?? ""
            let program = (v["Program"] as? String) ?? ((v["ProgramArguments"] as? [Any])?.first as? String) ?? ""
            let broken = program.hasPrefix("/") && !exists(program)
            out.append(Agent(plist: path, label: label, program: program, scope: scope, broken: broken, suspicious: suspiciousReason(program, label)))
        }
    }
    return out.sorted {
        let a = ($0.suspicious != nil ? 2 : 0) + ($0.broken ? 1 : 0), b = ($1.suspicious != nil ? 2 : 0) + ($1.broken ? 1 : 0)
        return a != b ? a > b : $0.label < $1.label
    }
}

/// Local stand-in for the threat database: places real software doesn't run from.
func suspiciousReason(_ program: String, _ label: String) -> String? {
    if program.isEmpty { return nil }
    let lp = program.lowercased()
    if ["/tmp/", "/private/tmp/", "/var/tmp/", "/private/var/tmp/"].contains(where: { lp.hasPrefix($0) }) { return "Runs from a temporary folder" }
    if lp.hasPrefix("/users/shared/") { return "Runs from the shared folder" }
    if program.split(separator: "/").contains(where: { $0.hasPrefix(".") && $0.count > 1 && $0 != ".." }) { return "Runs from a hidden folder" }
    if label.isEmpty { return "Has no name" }
    let scripts = lp.hasSuffix(".sh") || lp.hasSuffix(".py") || ["/bin/bash", "/bin/sh", "/bin/zsh"].contains(lp)
        || lp.hasSuffix("/python3") || lp.hasSuffix("/osascript") || lp.hasSuffix("/curl")
    if scripts && !label.hasPrefix("com.apple.") { return "Starts a script at login" }
    return nil
}

/// Removes startup items: stops them and moves their files to the Trash.
func removeAgents(_ agents: [Agent]) -> (Int, [String]) {
    var ok = 0
    var failed: [String] = []
    for a in agents where a.selected {
        if a.scope == "Your login" {
            run("/bin/launchctl", ["bootout", "gui/\(getuid())", a.plist])
            if moveToTrash([(a.plist, 0)]).1.isEmpty { ok += 1 } else { failed.append(a.label) }
        } else {
            let cmd = "/bin/launchctl bootout system '\(a.plist)' ; /bin/mv '\(a.plist)' '\(home)/.Trash/'"
            if runAdmin(cmd) == nil { ok += 1 } else { failed.append(a.label) }
        }
    }
    return (ok, failed)
}

// MARK: - Maintenance tasks

enum MaintenanceTask: CaseIterable {
    case freeRam, flushDns, thinSnapshots, spotlight, periodic, purgeable
    var title: String {
        switch self {
        case .freeRam: return "Release memory"
        case .flushDns: return "Flush DNS cache"
        case .spotlight: return "Rebuild Spotlight index"
        case .periodic: return "Run maintenance scripts"
        case .thinSnapshots: return "Thin Time Machine snapshots"
        case .purgeable: return "Release purgeable space"
        }
    }
    var detail: String {
        switch self {
        case .freeRam: return "Makes macOS release inactive memory so apps that need it get more room. No password needed."
        case .flushDns: return "Clears the saved list of website addresses; fixes some pages that won't load."
        case .spotlight: return "Rebuilds the search index when searches are slow or miss files."
        case .periodic: return "Runs the daily, weekly and monthly scripts macOS uses to tidy up."
        case .thinSnapshots: return "Removes local Time Machine snapshots to give back their space."
        case .purgeable: return "Asks macOS to give back space it holds for caches and snapshots."
        }
    }
    var recommended: Bool { [.freeRam, .flushDns, .thinSnapshots].contains(self) }
    var command: String {
        switch self {
        case .freeRam: return "" // done in-process, see freeUpRAM()
        case .flushDns: return "/usr/bin/dscacheutil -flushcache; /usr/bin/killall -HUP mDNSResponder"
        case .spotlight: return "/usr/bin/mdutil -E /"
        case .periodic: return "/usr/sbin/periodic daily weekly monthly"
        // Ask for up to 1 GiB back, urgency 3.
        case .thinSnapshots: return "/usr/bin/tmutil thinlocalsnapshots / 1073741824 3"
        case .purgeable: return "/usr/bin/tmutil thinlocalsnapshots / 999999999999 4"
        }
    }
}

/// Runs a shell command as administrator (one password prompt). Returns an error text or nil.
func runAdmin(_ cmd: String) -> String? {
    let escaped = cmd.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    let r = run("/usr/bin/osascript", ["-e", "do shell script \"\(escaped)\" with administrator privileges"])
    return r.ok ? nil : r.err.trimmingCharacters(in: .whitespacesAndNewlines)
}

func runTasks(_ tasks: [MaintenanceTask]) -> String? {
    if tasks.contains(.freeRam) { freeUpRAM() }
    let cmds = tasks.map(\.command).filter { !$0.isEmpty }
    return cmds.isEmpty ? nil : runAdmin(cmds.joined(separator: "; "))
}

/// Release memory: ten random 1 KiB blocks; total RAM / 256 MiB chunks; each chunk is 256 MiB filled with copies of a
/// random block, which pushes macOS to drop inactive memory; memory is re-read after each chunk and it
/// stops once pressure is seen twice; then everything is freed.
func freeUpRAM() {
    let chunk = 0x1000_0000, block = 0x400
    let chunks = Int(memory().total >> 28)
    let blocks: [[UInt8]] = (0..<10).map { _ in (0..<block).map { _ in UInt8.random(in: 0...255) } }
    var held: [UnsafeMutableRawPointer] = []
    var hits = 0
    for _ in 0..<chunks {
        guard let mem = valloc(chunk) else { break }
        held.append(mem)
        var off = 0
        while off < chunk {
            blocks[Int.random(in: 0..<10)].withUnsafeBytes { mem.advanced(by: off).copyMemory(from: $0.baseAddress!, byteCount: block) }
            off += block
        }
        if memory().free < UInt64(chunk) { hits += 1; if hits > 1 { break } }
    }
    held.forEach { free($0) }
}

/// Total and free memory and memory in use, from host_statistics64.
func memory() -> (used: UInt64, total: UInt64, free: UInt64) {
    let total = ProcessInfo.processInfo.physicalMemory
    var stats = vm_statistics64()
    var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
    let kr = withUnsafeMutablePointer(to: &stats) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
    }
    guard kr == KERN_SUCCESS else { return (0, total, 0) }
    let page = UInt64(vm_kernel_page_size)
    let used = (UInt64(stats.active_count) + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)) * page
    let free = (UInt64(stats.free_count) + UInt64(stats.speculative_count)) * page
    return (used, total, free)
}

/// Free and total space of the start-up disk.
func disk() -> (free: UInt64, total: UInt64) {
    let url = URL(fileURLWithPath: "/")
    let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
    return (UInt64(max(v?.volumeAvailableCapacityForImportantUsage ?? 0, 0)), UInt64(max(v?.volumeTotalCapacity ?? 0, 0)))
}

func localSnapshotCount() -> Int {
    run("/usr/bin/tmutil", ["listlocalsnapshots", "/"]).out.split(separator: "\n").filter { $0.contains("com.apple.TimeMachine") }.count
}

// MARK: - Privacy

struct PrivacyItem: Identifiable {
    let id = UUID()
    var browser: String
    var what: String
    var paths: [String]
    var size: UInt64
    var selected = false
}

func scanPrivacy(_ prog: ScanProgress) -> [PrivacyItem] {
    let lib = p(home, "Library")
    var out: [PrivacyItem] = []
    func add(_ browser: String, _ what: String, _ paths: [String]) {
        let found = paths.filter(exists)
        let size = found.reduce(0) { $0 + sizeOf($1, progress: prog) }
        if size > 0 { out.append(PrivacyItem(browser: browser, what: what, paths: found, size: size)) }
    }
    let chrome = p(lib, "Application Support/Google/Chrome/Default")
    add("Google Chrome", "Browsing history", [p(chrome, "History"), p(chrome, "History-journal")])
    add("Google Chrome", "Cookies", [p(chrome, "Cookies"), p(chrome, "Cookies-journal")])
    add("Google Chrome", "Autofill data", [p(chrome, "Web Data")])
    add("Google Chrome", "Last session's tabs", [p(chrome, "Sessions")])
    add("Google Chrome", "Cache", [p(lib, "Caches/Google/Chrome")])
    for prof in children(p(lib, "Application Support/Firefox/Profiles")) ?? [] {
        add("Firefox", "Browsing history", [p(prof, "places.sqlite"), p(prof, "places.sqlite-wal")])
        add("Firefox", "Cookies", [p(prof, "cookies.sqlite"), p(prof, "cookies.sqlite-wal")])
        add("Firefox", "Autofill data", [p(prof, "formhistory.sqlite")])
        add("Firefox", "Last session's tabs", [p(prof, "sessionstore.jsonlz4"), p(prof, "sessionstore-backups")])
    }
    add("Firefox", "Cache", [p(lib, "Caches/Firefox")])
    add("Safari", "Browsing history", [p(lib, "Safari/History.db"), p(lib, "Safari/History.db-wal")])
    add("Safari", "Cache", [p(lib, "Caches/com.apple.Safari")])
    add("System", "Recent items list", [p(lib, "Application Support/com.apple.sharedfilelist")])
    add("System", "Quick Look previews", [p(lib, "Caches/com.apple.QuickLook.thumbnailcache")])
    return out
}

func browserRunning(_ name: String) -> Bool {
    let proc = ["Google Chrome": "Google Chrome", "Firefox": "firefox", "Safari": "Safari"][name]
    guard let pn = proc else { return false }
    return run("/usr/bin/pgrep", ["-x", pn]).ok
}

func removePrivacy(_ items: [PrivacyItem]) -> (UInt64, [String]) {
    var freed: UInt64 = 0
    var failed: [String] = []
    for it in items where it.selected {
        if browserRunning(it.browser) { failed.append("\(it.browser) is open — quit it first"); continue }
        let (_, f) = deleteItems(it.paths.map { Item($0, 0) })
        if f.isEmpty { freed += it.size } else { failed.append("\(it.browser) \(it.what)") }
    }
    return (freed, failed)
}

// MARK: - Storage Map

final class Node: Identifiable {
    let id = UUID()
    let path: String
    let name: String
    var size: UInt64
    let isDir: Bool
    var children: [Node]
    var selected = false
    init(path: String, size: UInt64, isDir: Bool, children: [Node] = []) {
        self.path = path; self.size = size; self.isDir = isDir; self.children = children
        name = path == home ? (path as NSString).lastPathComponent : (path as NSString).lastPathComponent
    }
}

/// Size tree of a folder: two levels kept in memory, sizes complete. Skips system mount points and swap.
func scanTree(_ root: String, _ prog: ScanProgress, depth: Int = 2) -> Node {
    let skip = ["/System/Volumes/Data", "/private/var/vm", "/Volumes", "/dev"]
    let dir = isDir(root)
    if !dir || skip.contains(root) { return Node(path: root, size: dir ? 0 : sizeOf(root, progress: prog), isDir: dir) }
    if depth == 0 { return Node(path: root, size: sizeOf(root, progress: prog), isDir: true) }
    prog.at(root)
    let kids = (children(root) ?? []).map { scanTree($0, prog, depth: depth - 1) }.filter { $0.size > 0 }.sorted { $0.size > $1.size }
    return Node(path: root, size: kids.reduce(0) { $0 + $1.size }, isDir: true, children: kids)
}

/// Squarified treemap: (index, x, y, w, h) for each child in a w×h box.
func treemap(_ sizes: [UInt64], _ w: Double, _ h: Double) -> [(Int, Double, Double, Double, Double)] {
    let total = sizes.reduce(0.0) { $0 + Double($1) }
    guard total > 0, w > 0, h > 0 else { return [] }
    let scale = w * h / total
    let areas = sizes.enumerated().map { ($0.offset, Double($0.element) * scale) }.filter { $0.1 > 0 }
    var out: [(Int, Double, Double, Double, Double)] = []
    var (x, y, rw, rh) = (0.0, 0.0, w, h)
    func worst(_ row: [(Int, Double)], _ side: Double) -> Double {
        let s = row.reduce(0) { $0 + $1.1 }, mx = row.map(\.1).max()!, mn = row.map(\.1).min()!
        return max(side * side * mx / (s * s), s * s / (side * side * mn))
    }
    var i = 0
    while i < areas.count {
        let short = min(rw, rh)
        var row = [areas[i]]
        var j = i + 1
        while j < areas.count, worst(row + [areas[j]], short) <= worst(row, short) { row.append(areas[j]); j += 1 }
        let sum = row.reduce(0) { $0 + $1.1 }
        if rw >= rh {
            let cw = sum / rh
            var yy = y
            for (idx, a) in row { let hh = a / cw; out.append((idx, x, yy, cw, hh)); yy += hh }
            x += cw; rw -= cw
        } else {
            let rhh = sum / rw
            var xx = x
            for (idx, a) in row { let ww = a / rhh; out.append((idx, xx, y, ww, rhh)); xx += ww }
            y += rhh; rh -= rhh
        }
        i = j
    }
    return out
}

// MARK: - Settings & reminders

struct Settings: Codable {
    var reminder = Rules.reminderDefault
    var reminderOn = true
    var trashAlert = Rules.trashAlertDefault
    var trashAlertOn = true
    var lastSmartCare: UInt64 = 0
    /// Menu bar item: on by default, showing free storage by default.
    var menuBarOn = true
    var menuBarShows = 0
    /// Where the live stats sit: 0 = menu bar item, 1 = beside the notch.
    var indicatorMode = 0

    init() {}
    init(from decoder: Decoder) throws {
        // Older settings files lack newer keys; keep defaults for anything missing.
        let c = try decoder.container(keyedBy: CodingKeys.self)
        reminder = try c.decodeIfPresent(Int.self, forKey: .reminder) ?? Rules.reminderDefault
        reminderOn = try c.decodeIfPresent(Bool.self, forKey: .reminderOn) ?? true
        trashAlert = try c.decodeIfPresent(Int.self, forKey: .trashAlert) ?? Rules.trashAlertDefault
        trashAlertOn = try c.decodeIfPresent(Bool.self, forKey: .trashAlertOn) ?? true
        lastSmartCare = try c.decodeIfPresent(UInt64.self, forKey: .lastSmartCare) ?? 0
        menuBarOn = try c.decodeIfPresent(Bool.self, forKey: .menuBarOn) ?? true
        menuBarShows = try c.decodeIfPresent(Int.self, forKey: .menuBarShows) ?? 0
        indicatorMode = try c.decodeIfPresent(Int.self, forKey: .indicatorMode) ?? 0
    }

    static var path: String { p(home, "Library/Application Support/SweepMac/settings.json") }
    static func load() -> Settings {
        guard let d = FileManager.default.contents(atPath: path), var s = try? JSONDecoder().decode(Settings.self, from: d) else { return Settings() }
        s.reminder = min(max(s.reminder, 0), Rules.reminderSecs.count - 1)
        s.trashAlert = min(max(s.trashAlert, 0), Rules.trashAlertOptions.count - 1)
        return s
    }
    func save() {
        try? FileManager.default.createDirectory(atPath: (Settings.path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        if let d = try? JSONEncoder().encode(self) { FileManager.default.createFile(atPath: Settings.path, contents: d) }
    }
    /// A checkup is due once the chosen interval has passed since the last run.
    var smartCareDue: Bool { reminderOn && nowSecs() - min(lastSmartCare, nowSecs()) >= Rules.reminderSecs[reminder] }
    var trashLimit: UInt64 { Rules.trashAlertOptions[trashAlert] }
}
