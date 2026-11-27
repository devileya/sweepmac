// Live stats outside the main window: a menu bar item or a strip beside the notch.
// Both open the same summary panel.

import AppKit
import SwiftUI

enum MenuBarShows: Int, CaseIterable {
    case storage, memory, cpu, iconOnly
    var label: String { ["Free space", "Memory used", "CPU load", "Icon only"][rawValue] }
}

/// Where the live stats sit.
enum IndicatorMode: Int, CaseIterable {
    case menuBar, notch
    var label: String { ["Menu bar", "Notch"][rawValue] }
    var detail: String {
        ["An item among your menu bar icons, showing one reading.", "CPU and memory on either side of the notch."][rawValue]
    }
}

/// Colours for each reading, shared by the panel and the notch.
enum StatHue {
    static let cpu: UInt32 = 0x3D8BFF, memory: UInt32 = 0xB45CFF, storage: UInt32 = 0x2FD27A
    static let battery: UInt32 = 0x22C7C7, network: UInt32 = 0x6E6BFF, trash: UInt32 = 0xFF5C8A
    static let warn: UInt32 = 0xFFB020, critical: UInt32 = 0xFF5A5F
    static func cpu(_ load: Double) -> UInt32 { load > 0.85 ? critical : load > 0.60 ? warn : cpu }
    static func memory(_ pressure: String) -> UInt32 { pressure == "High" ? critical : pressure == "Elevated" ? warn : memory }
}

final class MenuBarController: NSObject, NSPopoverDelegate {
    private var item: NSStatusItem?
    private var notch: NotchController?
    private let popover = NSPopover()
    private let monitor: SystemMonitor
    private let model: AppModel
    private let openApp: (Section?, Bool) -> Void
    private var timer: Timer?
    private var closedAt = Date.distantPast

    init(model: AppModel, monitor: SystemMonitor, openApp: @escaping (Section?, Bool) -> Void) {
        self.model = model; self.monitor = monitor; self.openApp = openApp
        super.init()
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.contentViewController = NSHostingController(rootView: panelView())
    }

    /// The summary panel. The menu bar item shows it in a popover, the notch strip in a panel that drops from the notch.
    private func panelView() -> AnyView {
        AnyView(MenuPanel(open: { [weak self] s, settings in
            self?.popover.performClose(nil); self?.notch?.closePanel(); self?.openApp(s, settings)
        }).environmentObject(monitor).environmentObject(model))
    }

    /// The notch strip's window and the open panel's window (for screenshots).
    var notchWindow: NSWindow? { notch?.window }
    var panelWindow: NSWindow? { notch?.panelWindow ?? popover.contentViewController?.view.window }

    /// Shows the menu bar item or the notch strip to match the settings, or neither.
    func sync() {
        let mode: IndicatorMode? = model.settings.menuBarOn ? (IndicatorMode(rawValue: model.settings.indicatorMode) ?? .menuBar) : nil
        if mode != .menuBar, let it = item {
            popover.performClose(nil)
            NSStatusBar.system.removeStatusItem(it)
            item = nil
            timer?.invalidate(); timer = nil
        }
        if mode != .notch, let n = notch {
            popover.performClose(nil)
            n.hide()
            notch = nil
        }
        switch mode {
        case .menuBar:
            if item == nil {
                let it = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                it.button?.target = self
                it.button?.action = #selector(itemClicked(_:))
                it.button?.imagePosition = .imageLeading
                item = it
                timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.updateTitle() }
            }
            updateTitle()
        case .notch:
            if notch == nil {
                let n = NotchController(monitor: monitor) { [weak self] in self?.panelView() ?? AnyView(EmptyView()) }
                n.show()
                notch = n
            }
        case nil: break
        }
    }

    private func updateTitle() {
        guard let button = item?.button else { return }
        let shows = MenuBarShows(rawValue: model.settings.menuBarShows) ?? .storage
        let symbol: String
        let text: String
        switch shows {
        case .storage: symbol = "internaldrive"; text = human(monitor.disk.free)
        case .memory: symbol = "memorychip"; text = monitor.mem.total > 0 ? "\(Int(Double(monitor.mem.used) / Double(monitor.mem.total) * 100))%" : ""
        case .cpu: symbol = "cpu"; text = "\(Int(monitor.cpu.load * 100))%"
        case .iconOnly: symbol = "sparkles"; text = ""
        }
        let img = NSImage(systemSymbolName: symbol, accessibilityDescription: "SweepMac")
        img?.isTemplate = true
        button.image = img
        button.title = text.isEmpty ? "" : " " + text
        button.toolTip = "SweepMac — \(human(monitor.disk.free)) free"
    }

    @objc private func itemClicked(_ sender: Any?) {
        if let button = item?.button { toggle(from: button) }
    }

    /// Opens the summary panel under `view`, or closes it if it is open.
    func toggle(from view: NSView) {
        if popover.isShown { popover.performClose(nil); return }
        // A click on the item while the panel is open closes it first; don't reopen it straight away.
        guard Date().timeIntervalSince(closedAt) > 0.25 else { return }
        popover.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    /// Opens the panel from whichever indicator is showing (for screenshots).
    func openPanel() {
        if let n = notch { n.openPanel() } else if let b = item?.button { toggle(from: b) }
    }

    func popoverDidClose(_ notification: Notification) { closedAt = Date() }
}

// MARK: - Panel

/// A small line graph of recent readings (0...1), newest at the right edge.
struct Sparkline: View {
    let values: [Double]
    let hex: UInt32
    var capacity = SystemMonitor.historyLength
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let step = w / CGFloat(max(capacity - 1, 1))
            let pts: [CGPoint] = values.enumerated().map { i, v in
                CGPoint(x: w - CGFloat(values.count - 1 - i) * step, y: h - 1.5 - CGFloat(min(max(v, 0), 1)) * (h - 3))
            }
            ZStack(alignment: .bottom) {
                Rectangle().fill(Color.white(0.08)).frame(height: 1)
                if pts.count > 1 {
                    Path { p in
                        p.move(to: CGPoint(x: pts[0].x, y: h))
                        pts.forEach { p.addLine(to: $0) }
                        p.addLine(to: CGPoint(x: w, y: h))
                        p.closeSubpath()
                    }.fill(LinearGradient(colors: [Color.tone(hex, 0.6).opacity(0.34), Color.tone(hex, 0.6).opacity(0)], startPoint: .top, endPoint: .bottom))
                    Path { p in
                        p.move(to: pts[0])
                        pts.dropFirst().forEach { p.addLine(to: $0) }
                    }.stroke(Color.tone(hex, 0.72), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                }
            }
        }
    }
}

struct MenuPanel: View {
    @EnvironmentObject var mon: SystemMonitor
    @EnvironmentObject var model: AppModel
    let open: (Section?, Bool) -> Void

    private let caption = Font.system(size: 10.5)
    private let dim = Color.white(0.55)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                AppIconImage(size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text("SweepMac").font(.display(14, .semibold))
                    Text(macModelName()).font(.system(size: 11)).foregroundColor(dim).lineLimit(1)
                }
                Spacer()
                IconButton(symbol: "gearshape.fill", help: "Settings") { open(nil, true) }
                IconButton(symbol: "power", help: "Quit SweepMac") { NSApp.terminate(nil) }
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                cpuTile
                memoryTile
                storageTile
                if let b = mon.battery { batteryTile(b) }
                networkTile
                trashTile
            }
            if model.settings.smartCareDue {
                HStack(spacing: 8) {
                    Image(systemName: "bell.badge.fill").foregroundColor(Color.tone(Section.smart.accentHex, 0.76))
                    Text(model.settings.lastSmartCare == 0 ? "Run your first checkup." : "A checkup is due.").font(.system(size: 12))
                    Spacer()
                    smallButton("Run") { open(.smart, false) }
                }
                .padding(.leading, 12).padding(.trailing, 8).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.tone(Section.smart.accentHex, 0.5).opacity(0.22)))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.tone(Section.smart.accentHex, 0.7).opacity(0.35)))
            }
            OpenAppButton { open(nil, false) }
        }
        .padding(14)
        .frame(width: 396)
        .foregroundColor(Color.white(0.95))
        .background(ZStack {
            Ink.base
            RadialGradient(colors: [Color.tone(Section.smart.accentHex, 0.5).opacity(0.30), Color.tone(Section.smart.accentHex, 0.5).opacity(0)],
                           center: UnitPoint(x: 0.9, y: 0), startRadius: 0, endRadius: 380)
        })
    }

    private func smallButton(_ t: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t).font(.system(size: 11, weight: .semibold)).lineLimit(1).fixedSize().padding(.horizontal, 10).padding(.vertical, 4)
                .background(Capsule().fill(Color.white(0.14))).overlay(Capsule().stroke(Color.white(0.10)))
        }.buttonStyle(PressScale()).layoutPriority(1)
    }

    /// A reading's card. `trailing` sits at the right of its heading: a button or a short note.
    private func tile<T: View, C: View>(_ title: String, _ symbol: String, _ hex: UInt32, @ViewBuilder trailing: () -> T, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 10.5, weight: .semibold)).foregroundColor(Color.tone(hex, 0.74))
                Text(title.uppercased()).font(.system(size: 10, weight: .semibold)).tracking(1.0).foregroundColor(dim).lineLimit(1)
                Spacer(minLength: 4)
                trailing()
            }.frame(height: 22)
            content()
        }
        .padding(11).frame(maxWidth: .infinity, minHeight: 116, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white(0.055)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white(0.08)))
    }

    private func value(_ text: String, unit: String = "") -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(text).font(.display(21)).monospacedDigit()
            if !unit.isEmpty { Text(unit).font(.system(size: 11)).foregroundColor(dim) }
        }.lineLimit(1).minimumScaleFactor(0.8)
    }

    private func note(_ text: String, hex: UInt32? = nil) -> some View {
        Text(text).font(caption).monospacedDigit().foregroundColor(hex.map { Color.tone($0, 0.72) } ?? dim).lineLimit(1)
    }

    private func bar(_ frac: Double, _ hex: UInt32) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white(0.10))
                Capsule().fill(LinearGradient(colors: [Color.tone(hex, 0.58), Color.tone(hex, 0.74)], startPoint: .leading, endPoint: .trailing))
                    .frame(width: g.size.width * min(max(frac, 0.02), 1))
            }
        }.frame(height: 5).padding(.vertical, 9)
    }

    private var cpuTile: some View {
        let hex = StatHue.cpu(mon.cpu.load)
        return tile("CPU", "cpu", hex, trailing: { note("up \(uptimeText(mon.uptime))") }) {
            value("\(Int(mon.cpu.load * 100))%", unit: "load")
            Sparkline(values: mon.cpuHistory, hex: hex).frame(height: 24)
            note("User \(Int(mon.cpu.user * 100))% · System \(Int(mon.cpu.system * 100))%")
        }
    }

    private var memoryTile: some View {
        let frac = mon.mem.total > 0 ? Double(mon.mem.used) / Double(mon.mem.total) : 0
        let hex = StatHue.memory(mon.mem.pressure)
        return tile("Memory", "memorychip", hex, trailing: { smallButton(mon.freeingRAM ? "Freeing…" : "Free up") { mon.freeUpRAMNow() }.disabled(mon.freeingRAM) }) {
            value("\(Int(frac * 100))%", unit: "in use")
            Sparkline(values: mon.memHistory, hex: hex).frame(height: 24)
            note(mon.mem.pressure == "Normal" ? "\(human(mon.mem.used)) of \(human(mon.mem.total))" : "Pressure \(mon.mem.pressure.lowercased()) · \(human(mon.mem.used)) used")
        }
    }

    private var storageTile: some View {
        let used = mon.disk.total > 0 ? 1 - Double(mon.disk.free) / Double(mon.disk.total) : 0
        return tile("Storage", "internaldrive", StatHue.storage, trailing: { smallButton("Free up") { open(.cleanup, false) } }) {
            value(human(mon.disk.free), unit: "free")
            bar(used, StatHue.storage)
            note("of \(human(mon.disk.total))")
        }
    }

    private func batteryTile(_ b: SystemMonitor.Battery) -> some View {
        tile("Battery", b.charging ? "battery.100.bolt" : "battery.75", StatHue.battery, trailing: { EmptyView() }) {
            value("\(b.percent)%")
            bar(Double(b.percent) / 100, StatHue.battery)
            note(b.charging ? "Charging\(b.minutesLeft.map { " · \($0 / 60)h \($0 % 60)m until full" } ?? "")"
                 : b.plugged ? "Fully charged" : "\(b.minutesLeft.map { "\($0 / 60)h \($0 % 60)m" } ?? "Calculating…") remaining")
        }
    }

    private var networkTile: some View {
        // The graph is scaled to the fastest recent download (at least 100 KB/s, so idle traffic stays flat).
        let peak = max(mon.downHistory.max() ?? 0, 100_000)
        return tile("Network", "network", StatHue.network, trailing: { EmptyView() }) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Image(systemName: "arrow.down").font(.system(size: 11, weight: .bold)).foregroundColor(Color.tone(StatHue.network, 0.76))
                value(human(mon.down), unit: "/s")
            }
            Sparkline(values: mon.downHistory.map { $0 / peak }, hex: StatHue.network).frame(height: 24)
            HStack(spacing: 4) {
                Image(systemName: "arrow.up").font(.system(size: 9, weight: .bold)).foregroundColor(dim)
                note("\(human(mon.up))/s")
            }
        }
    }

    private var trashTile: some View {
        let over = model.trashSize > model.settings.trashLimit
        return tile("Trash", "trash", over ? StatHue.warn : StatHue.trash, trailing: { smallButton("Review") { open(.cleanup, false) } }) {
            value(human(model.trashSize))
            bar(Double(model.trashSize) / Double(max(model.settings.trashLimit, 1)), over ? StatHue.warn : StatHue.trash)
            note(over ? "Over your \(human(model.settings.trashLimit)) alert" : "Under your \(human(model.settings.trashLimit)) alert", hex: over ? StatHue.warn : nil)
        }
    }
}

struct IconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11.5, weight: .semibold)).foregroundColor(Color.white(hover ? 0.95 : 0.7))
                .frame(width: 26, height: 26).background(Circle().fill(Color.white(hover ? 0.16 : 0.08)))
        }.buttonStyle(PressScale()).onHover { hover = $0 }.help(help)
    }
}

struct OpenAppButton: View {
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack {
                Text("Open SweepMac").font(.system(size: 12.5, weight: .semibold))
                Spacer()
                Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .bold)).foregroundColor(Color.white(hover ? 0.95 : 0.5))
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white(hover ? 0.12 : 0.07)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white(0.09)))
            .contentShape(Rectangle())
        }.buttonStyle(PressScale()).onHover { hover = $0 }
    }
}
