// The notch strip: a black band that widens the notch, with CPU load on the left and memory in
// use on the right. On a display without a notch it is a small strip at the top centre instead.

import AppKit
import SwiftUI

/// Where the notch is on the display the strip uses.
struct NotchGeometry {
    var screen: NSScreen?
    var hasNotch = false
    /// Width of the camera housing (0 without a notch).
    var notchWidth: CGFloat = 0
    /// Height of the strip: the notch's height, or the menu bar's.
    var height: CGFloat = 24
    /// Horizontal centre of the notch, in screen coordinates.
    var midX: CGFloat = 0

    /// The display with a notch if there is one, otherwise the display with the menu bar.
    static func current() -> NotchGeometry {
        for s in NSScreen.screens where s.safeAreaInsets.top > 0 {
            if let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea, r.minX > l.maxX {
                return NotchGeometry(screen: s, hasNotch: true, notchWidth: r.minX - l.maxX, height: s.safeAreaInsets.top, midX: (l.maxX + r.minX) / 2)
            }
        }
        guard let s = NSScreen.screens.first else { return NotchGeometry() }
        let bar = s.frame.maxY - s.visibleFrame.maxY
        return NotchGeometry(screen: s, height: bar > 20 ? bar : 24, midX: s.frame.midX)
    }
}

final class NotchState: ObservableObject {
    @Published var hover = false
    @Published var open = false
    @Published var geometry = NotchGeometry()
}

/// Sizes of the strip. The window is a little larger than the resting strip so it can grow on hover.
enum NotchMetrics {
    static let wing: CGFloat = 62        // width of each side beside the notch
    static let grow: CGFloat = 5         // extra wing width while hovered or open
    static let drop: CGFloat = 3         // extra height while hovered or open
    static let gap: CGFloat = 4          // space between the two readings without a notch
    static func size(_ g: NotchGeometry) -> NSSize {
        NSSize(width: (g.hasNotch ? g.notchWidth : gap) + 2 * (wing + grow), height: g.height + drop)
    }
}

/// Takes the click and the hover for the whole strip (the SwiftUI drawing sits inside it).
final class NotchClickView: NSView {
    var onClick: (() -> Void)?
    var onHover: ((Bool) -> Void)?
    private var tracking: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func mouseDown(with event: NSEvent) { onClick?() }
    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(t)
        tracking = t
    }
}

/// The summary panel's window in notch mode. It takes the keyboard so Esc closes it.
final class DropPanel: NSPanel {
    var onCancel: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

final class NotchController: NSObject {
    let state = NotchState()
    private(set) var window: NSPanel?
    private var drop: DropPanel?
    private var monitors: [Any] = []
    private let monitor: SystemMonitor
    private let panelContent: () -> AnyView

    /// `panelContent` builds the summary shown when the strip is clicked.
    init(monitor: SystemMonitor, panelContent: @escaping () -> AnyView) {
        self.monitor = monitor; self.panelContent = panelContent
        super.init()
    }

    var panelWindow: NSWindow? { drop }

    func show() {
        guard window == nil else { return }
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: .darkAqua)
        // Above the menu bar, on every Space and beside full-screen apps.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]

        let click = NotchClickView()
        click.onClick = { [weak self] in self?.togglePanel() }
        click.onHover = { [weak self] in self?.state.hover = $0 }
        let host = NSHostingView(rootView: NotchStrip(state: state).environmentObject(monitor))
        host.frame = click.bounds
        host.autoresizingMask = [.width, .height]
        click.addSubview(host)
        panel.contentView = click
        window = panel
        layout()
        panel.orderFrontRegardless()
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func hide() {
        closePanel()
        NotificationCenter.default.removeObserver(self)
        window?.orderOut(nil)
        window = nil
    }

    @objc private func screensChanged() { closePanel(); layout() }

    /// Puts the strip over the notch (or at the top centre of the main display).
    private func layout() {
        let g = NotchGeometry.current()
        state.geometry = g
        guard let screen = g.screen, let window else { return }
        let size = NotchMetrics.size(g)
        window.setFrame(NSRect(x: (g.midX - size.width / 2).rounded(), y: screen.frame.maxY - size.height, width: size.width, height: size.height), display: true)
    }

    // MARK: Summary panel

    func togglePanel() { if drop == nil { openPanel() } else { closePanel() } }

    /// Drops the summary panel from the strip, centred under the notch.
    func openPanel() {
        guard drop == nil, let strip = window, let screen = state.geometry.screen else { return }
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let host = NSHostingView(rootView: panelContent().clipShape(shape).overlay(shape.strokeBorder(Color.white(0.12))))
        let size = host.fittingSize
        let p = DropPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.appearance = NSAppearance(named: .darkAqua)
        p.level = strip.level
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        p.contentView = host
        p.onCancel = { [weak self] in self?.closePanel() }
        let x = min(max(state.geometry.midX - size.width / 2, screen.frame.minX + 8), screen.frame.maxX - size.width - 8)
        let top = strip.frame.minY - 5
        p.setFrame(NSRect(x: x.rounded(), y: top - size.height + 8, width: size.width, height: size.height), display: true)
        p.alphaValue = 0
        p.makeKeyAndOrderFront(nil)
        // Fade in while settling the last few points down from the notch.
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            p.animator().alphaValue = 1
            p.animator().setFrame(NSRect(x: x.rounded(), y: top - size.height, width: size.width, height: size.height), display: true)
        }
        drop = p
        state.open = true

        // Close on a click anywhere else, in this app or another, and when the panel loses the keyboard.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown], handler: { [weak self] _ in self?.closePanel() }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] e in
            if let self, let w = e.window, w !== self.drop, w !== self.window { self.closePanel() }
            return e
        }) { monitors.append(m) }
        NotificationCenter.default.addObserver(self, selector: #selector(panelResignedKey), name: NSWindow.didResignKeyNotification, object: p)
    }

    @objc private func panelResignedKey() { closePanel() }

    func closePanel() {
        guard let p = drop else { return }
        drop = nil
        state.open = false
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors = []
        NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: p)
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.12
            p.animator().alphaValue = 0
        }, completionHandler: { p.orderOut(nil) })
    }
}

/// What the strip draws.
struct NotchStrip: View {
    @EnvironmentObject var mon: SystemMonitor
    @ObservedObject var state: NotchState

    var body: some View {
        let g = state.geometry
        let lit = state.hover || state.open
        let wing = NotchMetrics.wing + (lit ? NotchMetrics.grow : 0)
        let mem = mon.mem.total > 0 ? Double(mon.mem.used) / Double(mon.mem.total) : 0
        HStack(spacing: 0) {
            reading("cpu", mon.cpu.load, StatHue.cpu(mon.cpu.load), iconFirst: true).frame(width: wing)
            Color.clear.frame(width: g.hasNotch ? g.notchWidth : NotchMetrics.gap)
            reading("memorychip", mem, StatHue.memory(mon.mem.pressure), iconFirst: false).frame(width: wing)
        }
        .frame(height: g.height + (lit ? NotchMetrics.drop : 0))
        .background(UnevenRoundedRectangle(bottomLeadingRadius: 11, bottomTrailingRadius: 11, style: .continuous).fill(Color.black))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.3, dampingFraction: 0.72), value: lit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("SweepMac: CPU \(Int(mon.cpu.load * 100)) percent, memory \(Int(mem * 100)) percent")
    }

    private func reading(_ symbol: String, _ value: Double, _ hex: UInt32, iconFirst: Bool) -> some View {
        let icon = Image(systemName: symbol).font(.system(size: 10.5, weight: .semibold)).foregroundColor(Color.tone(hex, 0.72))
        let text = Text("\(Int((min(max(value, 0), 1) * 100).rounded()))%")
            .font(.system(size: 11.5, weight: .semibold, design: .rounded)).monospacedDigit().foregroundColor(Color.white(0.94))
        return HStack(spacing: 4) {
            if iconFirst { icon; text } else { text; icon }
        }
        .fixedSize()
    }
}
