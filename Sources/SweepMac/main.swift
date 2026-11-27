import AppKit
import SwiftUI

// Options: --screenshot <file.png>  start, draw ~120 frames (2 s), save the window as PNG, quit (never takes focus)
//          --section <name>         start on a section (e.g. cleanup, "space lens", settings)
//          --scan                   start scanning the section at once (the screenshot waits for it)
//          --anonymous              leave the computer's name out (for public screenshots)
//          --show-done              with --scan: picture the finished screen afterwards (nothing is deleted)
//          --mid-scan               with --scan: take the picture while the scan is still running
//          --indicator <menubar|notch>  use this place for the live stats in this run (not saved)
//          --menu-panel             with --screenshot: picture of the summary panel alone
//          --notch-strip            with --screenshot: picture of the notch strip alone
//          --open-panel             with --notch-strip: open the summary panel from the strip and picture that
//          --click-strip            with --open-panel: open it by sending the strip a mouse click
let args = CommandLine.arguments
func value(after flag: String) -> String? {
    guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
    return args[i + 1]
}
let shotPath = value(after: "--screenshot")
let indicatorArg = value(after: "--indicator")
let sectionArg = value(after: "--section")?.lowercased().replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "-", with: "")
let startSection = Section.allCases.first { $0.title.lowercased().replacingOccurrences(of: " ", with: "") == sectionArg }

// `--write-icon <dir.iconset>`: write the app icon images for packaging, then exit (used by build-app.sh).
if let dir = value(after: "--write-icon") { exit(writeIconset(to: dir) ? 0 : 1) }

final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    let model = AppModel(start: startSection)
    let monitor = SystemMonitor()
    var menuBar: MenuBarController?

    func applicationDidFinishLaunching(_ note: Notification) {
        buildMenu()
        NSApp.applicationIconImage = drawAppIcon(size: 512)
        // Pictures of the panel sample faster so its graphs have something to draw.
        monitor.start(every: shotPath != nil && args.contains("--menu-panel") ? 0.12 : 2)
        if let i = indicatorArg { model.settings.menuBarOn = true; model.settings.indicatorMode = i == "notch" ? 1 : 0 }
        menuBar = MenuBarController(model: model, monitor: monitor) { [weak self] section, settings in self?.showWindow(section: section, settings: settings) }
        model.onMenuBarChange = { [weak self] in self?.menuBar?.sync() }
        menuBar?.sync()
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 760),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.title = "SweepMac"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.minSize = NSSize(width: 1000, height: 660)
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(srgbRed: 0x0B / 255.0, green: 0x0C / 255.0, blue: 0x10 / 255.0, alpha: 1)
        window.contentView = NSHostingView(rootView: RootView().environmentObject(model))
        window.isReleasedWhenClosed = false
        window.center()
        if sectionArg == "settings" { model.showSettings = true }
        if args.contains("--scan") { model.startScan(model.current) }

        if let shot = shotPath, args.contains("--menu-panel") {
            // Picture of the menu bar panel alone (for checking its look).
            let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 380, height: 420), styleMask: [.borderless], backing: .buffered, defer: false)
            panel.appearance = NSAppearance(named: .darkAqua)
            panel.contentView = NSHostingView(rootView: MenuPanel(open: { _, _ in }).environmentObject(monitor).environmentObject(model))
            panel.setContentSize(panel.contentView!.fittingSize)
            panel.center()
            panel.orderFrontRegardless()
            window = panel
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.2) { exit(saveWindow(panel, to: shot) ? 0 : 1) }
            return
        }
        if let shot = shotPath, args.contains("--notch-strip") {
            // Picture of the notch strip where it really sits (needs --indicator notch).
            // With --open-panel the summary panel is opened from the strip and pictured instead.
            let openPanel = args.contains("--open-panel")
            if openPanel {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                    // --click-strip sends the strip a mouse click, the way a person opens the panel.
                    if args.contains("--click-strip"), let strip = self.menuBar?.notchWindow,
                       let click = NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: 30, y: 16), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                      windowNumber: strip.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                        strip.sendEvent(click)
                    } else { self.menuBar?.openPanel() }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) {
                guard let target = openPanel ? self.menuBar?.panelWindow : self.menuBar?.notchWindow else { exit(1) }
                FileHandle.standardError.write("frame \(target.frame) level \(target.level.rawValue) visible \(target.isVisible)\n".data(using: .utf8)!)
                if openPanel, let strip = self.menuBar?.notchWindow { _ = saveWindow(strip, to: shot.replacingOccurrences(of: ".png", with: "-strip.png")) }
                exit(saveWindow(target, to: shot) ? 0 : 1)
            }
            return
        }
        if let shot = shotPath {
            // Show without activating, so a check never steals focus from what the person is doing.
            window.orderFrontRegardless()
            takeScreenshot(to: shot)
        } else {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    /// With the menu bar item on, closing the window keeps SweepMac running in the menu bar.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !model.settings.menuBarOn }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showWindow(section: nil, settings: false) }
        return true
    }

    func showWindow(section: Section?, settings: Bool) {
        if let s = section { model.current = s; model.showSettings = false }
        if settings { model.showSettings = true }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func buildMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit SweepMac", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        let editItem = NSMenuItem()
        main.addItem(editItem)
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        NSApp.mainMenu = main
    }

    /// Keeps redrawing for ~120 frames (and until a requested scan finishes), then saves the window.
    private func takeScreenshot(to path: String) {
        var frames = 0
        var waited = 0
        Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] t in
            guard let self else { return }
            frames += 1
            self.model.tick += 1
            self.window.contentView?.needsDisplay = true
            self.window.displayIfNeeded()
            if frames < 120 { return }
            if self.model.busy && !args.contains("--mid-scan") && waited < 60 * 180 { waited += 1; return }
            // --show-done: picture the finished screen after the scan (nothing is deleted).
            if args.contains("--show-done"), case .results = self.model.phase[self.model.current] ?? .intro {
                self.model.finish(self.model.current, "Deleted", "Sample of the finished screen; nothing was deleted.", true)
                frames = 60
                return
            }
            t.invalidate()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                let ok = saveWindow(self.window, to: path)
                FileHandle.standardError.write((ok ? "saved \(path)\n" : "screenshot failed\n").data(using: .utf8)!)
                exit(ok ? 0 : 1)
            }
        }
    }
}

/// Our own window's pixels. CGWindowListCreateImage needs no permission for the app's own window;
/// it is looked up at run time because newer SDKs hide it from Swift. Falls back to AppKit's cache.
func saveWindow(_ window: NSWindow, to path: String) -> Bool {
    let url = URL(fileURLWithPath: path)
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    var rep: NSBitmapImageRep?
    typealias CreateImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    if let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") {
        let fn = unsafeBitCast(sym, to: CreateImage.self)
        // kCGWindowListOptionIncludingWindow = 1<<3, kCGWindowImageBoundsIgnoreFraming = 1<<0
        if let img = fn(.null, 1 << 3, UInt32(window.windowNumber), 1 << 0)?.takeRetainedValue() {
            rep = NSBitmapImageRep(cgImage: img)
        }
    }
    if rep == nil, let view = window.contentView, let r = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
        view.cacheDisplay(in: view.bounds, to: r)
        rep = r
    }
    guard let data = rep?.representation(using: .png, properties: [:]) else { return false }
    return (try? data.write(to: url)) != nil
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
