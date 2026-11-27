import SwiftUI
import AppKit

// MARK: - Theme

/// The window's own palette: a graphite base that each section lights with its accent.
enum Ink {
    static let baseHex: UInt32 = 0x0B0C10
    static let base = Color(hex: baseHex)
    /// Text that sits on a bright accent fill.
    static let onAccent = Color(hex: 0x0B0C10)
}

extension Font {
    /// Headings and big numbers.
    static func display(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font { .system(size: size, weight: weight, design: .rounded) }
}

/// Small spaced-out label above a heading or a group of rows.
struct Eyebrow: View {
    let text: String
    var hex: UInt32?
    var body: some View {
        Text(text.uppercased()).font(.system(size: 11, weight: .semibold)).tracking(1.3)
            .foregroundColor(hex.map { Color.tone($0, 0.74) } ?? Color.white(0.5))
    }
}

/// Soft accent light behind everything; it moves to the new colour when the section changes.
struct Backdrop: View {
    let accent: UInt32
    var body: some View {
        ZStack {
            Ink.base
            RadialGradient(colors: [Color.tone(accent, 0.50).opacity(0.40), Color.tone(accent, 0.40).opacity(0)],
                           center: UnitPoint(x: 0.92, y: -0.05), startRadius: 0, endRadius: 760)
            RadialGradient(colors: [Color.tone(accent, 0.40).opacity(0.16), Color.tone(accent, 0.40).opacity(0)],
                           center: UnitPoint(x: 0.25, y: 1.15), startRadius: 0, endRadius: 560)
        }
        .animation(.easeInOut(duration: 0.5), value: accent)
    }
}

// MARK: - Building blocks

struct CheckBox: View {
    let on: Bool
    let accent: UInt32
    var body: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(on ? Color.tone(accent, 0.68) : Color.white(0.04))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(on ? Color.tone(accent, 0.78) : Color.white(0.30), lineWidth: 1))
            .overlay(Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundColor(Ink.onAccent).opacity(on ? 1 : 0))
            .frame(width: 18, height: 18)
            .animation(.easeOut(duration: 0.12), value: on)
    }
}

struct Pill: View {
    let label: String
    let active: Bool
    @State private var hover = false
    var body: some View {
        Text(label).font(.system(size: 12.5, weight: active ? .semibold : .regular))
            .padding(.horizontal, 13).padding(.vertical, 6)
            .background(Capsule().fill(Color.white(active ? 0.17 : hover ? 0.09 : 0.05)))
            .overlay(Capsule().stroke(Color.white(active ? 0.22 : 0.07)))
            .foregroundColor(Color.white(active ? 1 : 0.72))
            .contentShape(Capsule())
            .onHover { hover = $0 }
    }
}

struct GhostButton: View {
    let label: String
    var symbol: String?
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.system(size: 11, weight: .semibold)) }
                Text(label).font(.system(size: 13, weight: .medium))
            }
            .foregroundColor(Color.white(0.92))
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(Capsule().fill(Color.white(hover ? 0.14 : 0.08)))
            .overlay(Capsule().stroke(Color.white(0.10)))
        }
        .buttonStyle(PressScale()).onHover { hover = $0 }
    }
}

struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// The main action on every screen: a bright accent pill with dark text.
struct PrimaryButton: View {
    let label: String
    var symbol: String?
    let accent: UInt32
    var enabled = true
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        let lit = hover && enabled
        Button(action: action) {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol).font(.system(size: 13, weight: .bold)) }
                Text(label).font(.system(size: 15, weight: .semibold))
            }
            .foregroundColor(Ink.onAccent)
            .padding(.horizontal, 26).frame(height: 44)
            .background(Capsule().fill(LinearGradient(colors: [Color.tone(accent, lit ? 0.80 : 0.75), Color.tone(accent, lit ? 0.66 : 0.60)], startPoint: .top, endPoint: .bottom)))
            .overlay(Capsule().strokeBorder(LinearGradient(colors: [Color.white(0.65), Color.white(0.05)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .shadow(color: Color.tone(accent, 0.55).opacity(enabled ? (lit ? 0.65 : 0.40) : 0), radius: lit ? 20 : 14, y: 6)
            .opacity(enabled ? 1 : 0.35)
            .scaleEffect(lit ? 1.03 : 1)
        }
        .buttonStyle(PressScale()).disabled(!enabled)
        .onHover { hover = $0 }
        .animation(.spring(response: 0.28, dampingFraction: 0.75), value: hover)
    }
}

/// Colour around a ring: it brightens along the arc and returns to the start colour at the top,
/// so the rounded cap where the arc begins doesn't pick up the end colour.
func ringGradient(_ hex: UInt32) -> AngularGradient {
    AngularGradient(gradient: Gradient(stops: [.init(color: Color.tone(hex, 0.56), location: 0), .init(color: Color.tone(hex, 0.80), location: 0.90),
                                               .init(color: Color.tone(hex, 0.56), location: 1)]), center: .center)
}

/// A ring that fills clockwise from the top. Used for storage, memory and the notch.
struct RingGauge: View {
    let value: Double
    let hex: UInt32
    var lineWidth: CGFloat = 4
    var body: some View {
        ZStack {
            Circle().stroke(Color.white(0.10), lineWidth: lineWidth)
            Circle().trim(from: 0, to: min(max(value, 0.012), 1))
                .stroke(ringGradient(hex), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(lineWidth / 2)
        .animation(.easeOut(duration: 0.5), value: value)
    }
}

/// The picture for each section: a dial with the section's mark in the middle. `value` draws a
/// reading as an arc; `sweeping` turns a radar-style beam around it while a scan runs.
struct HeroDial: View {
    let section: Section
    let size: CGFloat
    var value: Double?
    var sweeping = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        let a = section.accentHex
        let track = size * 0.74
        ZStack {
            Circle().fill(RadialGradient(colors: [Color.tone(a, 0.55).opacity(0.30), Color.tone(a, 0.55).opacity(0)],
                                         center: .center, startRadius: size * 0.08, endRadius: size * 0.52))
            Circle().strokeBorder(Color.white(0.17), style: StrokeStyle(lineWidth: size * 0.02, dash: [1.5, size * 0.0245]))
                .frame(width: size * 0.96, height: size * 0.96)
            if sweeping && !reduceMotion {
                TimelineView(.animation) { t in
                    let turn = t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.4) / 2.4
                    Circle().fill(AngularGradient(gradient: Gradient(stops: [
                        .init(color: Color.tone(a, 0.6).opacity(0), location: 0), .init(color: Color.tone(a, 0.6).opacity(0), location: 0.62),
                        .init(color: Color.tone(a, 0.7).opacity(0.55), location: 1)]), center: .center))
                        .frame(width: track, height: track)
                        .rotationEffect(.degrees(turn * 360))
                }
            }
            Circle().stroke(Color.white(0.08), lineWidth: size * 0.04).frame(width: track, height: track)
            if let v = value {
                Circle().trim(from: 0, to: min(max(v, 0.012), 1))
                    .stroke(ringGradient(a), style: StrokeStyle(lineWidth: size * 0.04, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: track, height: track)
                    .shadow(color: Color.tone(a, 0.6).opacity(0.6), radius: size * 0.03)
            }
            RoundedRectangle(cornerRadius: size * 0.085, style: .continuous)
                .fill(LinearGradient(colors: [Color.tone(a, 0.72), Color.tone(a, 0.46)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: size * 0.085, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [Color.white(0.7), Color.white(0.1)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
                .overlay(Image(systemName: section.symbol).font(.system(size: size * 0.125, weight: .semibold)).foregroundColor(.white)
                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1))
                .frame(width: size * 0.30, height: size * 0.30)
                .shadow(color: Color.tone(a, 0.5).opacity(0.65), radius: size * 0.08, y: size * 0.035)
        }
        .frame(width: size, height: size)
    }
}

struct SectionIcon: View {
    let section: Section
    let active: Bool
    var body: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(LinearGradient(colors: [Color.tone(section.accentHex, 0.70), Color.tone(section.accentHex, 0.46)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white(active ? 0.55 : 0.22)))
            .overlay(Image(systemName: section.symbol).font(.system(size: 12.5, weight: .semibold)).foregroundColor(.white)
                .shadow(color: .black.opacity(0.25), radius: 1, y: 1))
            .frame(width: 26, height: 26)
            .shadow(color: Color.tone(section.accentHex, 0.5).opacity(active ? 0.6 : 0), radius: 6, y: 2)
    }
}

struct Panel<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 2) { content }
            .padding(6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white(0.08)))
    }
}

struct Row<Content: View>: View {
    var indent: CGFloat = 14
    var vpad: CGFloat = 9
    let action: () -> Void
    @ViewBuilder let content: Content
    @State private var hover = false
    var body: some View {
        HStack(spacing: 12) { content }
            .padding(.leading, indent).padding(.trailing, 14).padding(.vertical, vpad)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white(hover ? 0.06 : 0)))
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .onTapGesture(perform: action)
    }
}

struct SubHeading: View {
    let text: String
    var body: some View {
        Eyebrow(text: text).padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 4)
    }
}

/// Message shown where a list would be when there is nothing in it.
struct EmptyNote: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 14)).foregroundColor(Color.white(0.66)).padding(.horizontal, 14).padding(.vertical, 22)
    }
}

func sizeLabel(_ b: UInt64) -> some View {
    Text(human(b)).font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundColor(Color.white(0.88))
}

/// Name of the startup disk as Finder shows it.
let startupDiskName = FileManager.default.displayName(atPath: "/")

// MARK: - Root

struct RootView: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        HStack(spacing: 0) {
            Sidebar().padding(.leading, 10).padding(.vertical, 10)
            MainArea().frame(maxWidth: .infinity, maxHeight: .infinity).padding(.top, 30)
        }
        .foregroundColor(Color.white(0.95))
        .background(Backdrop(accent: m.current.accentHex))
        .frame(minWidth: 1000, minHeight: 660)
        .ignoresSafeArea()
    }
}

struct SidebarItem: View {
    @EnvironmentObject var m: AppModel
    let section: Section
    @State private var hover = false
    var body: some View {
        let s = section
        let active = s == m.current && !m.showSettings
        let ph = m.phase[s] ?? .intro
        let busy = ph == .scanning || ph == .working
        let ready: Bool = { if case .done = ph { return true }; return ph == .results }()
        HStack(spacing: 10) {
            SectionIcon(section: s, active: active)
            Text(s.title).font(.system(size: 13.5, weight: active ? .semibold : .regular)).foregroundColor(Color.white(active ? 1 : 0.78))
            Spacer(minLength: 0)
            if busy { ProgressView().controlSize(.small).scaleEffect(0.6).frame(width: 14, height: 14) }
            else if ready { Circle().fill(Color.tone(s.accentHex, 0.70)).frame(width: 6, height: 6).padding(.trailing, 4) }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous)
            .fill(active ? Color.tone(s.accentHex, 0.55).opacity(0.20) : Color.white(hover ? 0.06 : 0)))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Color.tone(s.accentHex, 0.72).opacity(active ? 0.32 : 0)))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { m.current = s; m.showSettings = false }
    }
}

struct Sidebar: View {
    @EnvironmentObject var m: AppModel
    @State private var hoverSettings = false
    var body: some View {
        let (free, total) = m.diskInfo
        let used = total > 0 ? 1 - Double(free) / Double(total) : 0
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Section.allCases) { s in
                if s == .cleanup || s == .lens { Spacer().frame(height: 12) }
                SidebarItem(section: s)
            }
            Spacer()
            if m.settings.trashAlertOn && m.trashSize > m.settings.trashLimit {
                Label("Trash holds \(human(m.trashSize)), over your \(human(m.settings.trashLimit)) limit. Empty it in Cleanup.", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12)).padding(10)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.orange.opacity(0.18)))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.orange.opacity(0.45)))
                    .onTapGesture { m.current = .cleanup; m.showSettings = false }
                    .padding(.bottom, 6)
            }
            HStack(spacing: 10) {
                Image(systemName: "gearshape.fill").font(.system(size: 13)).foregroundColor(Color.white(m.showSettings ? 0.95 : 0.6)).frame(width: 26, height: 26)
                Text("Settings").font(.system(size: 13.5, weight: m.showSettings ? .semibold : .regular)).foregroundColor(Color.white(m.showSettings ? 1 : 0.78))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white(m.showSettings ? 0.12 : hoverSettings ? 0.06 : 0)))
            .contentShape(Rectangle())
            .onHover { hoverSettings = $0 }
            .onTapGesture { m.showSettings.toggle() }
            .padding(.bottom, 8)
            HStack(spacing: 10) {
                RingGauge(value: used, hex: m.current.accentHex, lineWidth: 4).frame(width: 36, height: 36)
                    .overlay(Image(systemName: "internaldrive").font(.system(size: 11, weight: .medium)).foregroundColor(Color.white(0.75)))
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(human(free)) free").font(.system(size: 12.5, weight: .semibold)).monospacedDigit()
                    Text("of \(human(total))").font(.system(size: 11)).monospacedDigit().foregroundColor(Color.white(0.55)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color.white(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(Color.white(0.07)))
            .help("\(startupDiskName): \(human(free)) free of \(human(total))")
        }
        .padding(.top, 46).padding(.bottom, 10).padding(.horizontal, 10)
        .frame(width: 226)
        .frame(maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white(0.045)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white(0.08)))
    }
}

struct MainArea: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        let s = m.current
        Group {
            if m.showSettings { SettingsView() }
            else {
                switch m.phase[s] ?? .intro {
                case .intro: IntroView(section: s)
                case .scanning: ProgressScreen(section: s, title: s.scanTitle, subtitle: s.scanSubtitle)
                case .working:
                    let t = [.performance: "Running tasks...", .apps: "Deleting files...", .clutter: "Deleting files...",
                             .lens: "Deleting files...", .protection: "Removing items..."][s] ?? "Cleaning up..."
                    ProgressScreen(section: s, title: t, subtitle: "Please keep the app open until it finishes.")
                case .done(let title, let detail, let ok): DoneView(section: s, title: title, detail: detail, ok: ok)
                case .results:
                    switch s {
                    case .smart: SmartResults()
                    case .cleanup: JunkResults()
                    case .protection: ProtectionResults()
                    case .performance: PerformanceResults()
                    case .apps: AppsResults()
                    case .clutter: ClutterResults()
                    case .lens: LensResults()
                    }
                }
            }
        }
    }
}

// MARK: - Screens

struct IntroView: View {
    @EnvironmentObject var m: AppModel
    let section: Section

    /// What the dial measures on this screen: memory for Maintenance, nothing for Security, storage elsewhere.
    private var reading: (value: Double, label: String, detail: String)? {
        switch section {
        case .protection: return nil
        case .performance:
            let mem = memory()
            guard mem.total > 0 else { return nil }
            let f = Double(mem.used) / Double(mem.total)
            return (f, "Memory", "\(Int(f * 100))% in use · \(human(mem.used)) of \(human(mem.total))")
        default:
            let (free, total) = m.diskInfo
            guard total > 0 else { return nil }
            let f = 1 - Double(free) / Double(total)
            return (f, "Storage", "\(Int(f * 100))% used · \(human(free)) free")
        }
    }

    var body: some View {
        let r = reading
        HStack(spacing: 64) {
            VStack(alignment: .leading, spacing: 0) {
                if section == .smart && m.settings.smartCareDue && m.settings.lastSmartCare > 0 {
                    Label("A checkup is due. The last one was \((nowSecs() - m.settings.lastSmartCare) / 86_400) days ago.", systemImage: "bell.badge.fill")
                        .font(.system(size: 12.5)).padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Capsule().fill(Color.tone(section.accentHex, 0.5).opacity(0.28)))
                        .overlay(Capsule().stroke(Color.tone(section.accentHex, 0.7).opacity(0.4)))
                        .padding(.bottom, 18)
                }
                Eyebrow(text: section.eyebrow, hex: section.accentHex).padding(.bottom, 10)
                Text(section.introTitle).font(.display(42)).tracking(-0.6)
                Text(section.subtitle).font(.system(size: 15.5)).foregroundColor(Color.white(0.70)).lineSpacing(5).padding(.top, 10)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 11) {
                    ForEach(section.categories, id: \.self) { c in
                        HStack(spacing: 12) {
                            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white(0.07))
                                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Color.white(0.10)))
                                .overlay(Image(systemName: categorySymbol(c)).font(.system(size: 12.5, weight: .semibold)).foregroundColor(Color.tone(section.accentHex, 0.74)))
                                .frame(width: 30, height: 30)
                            Text(c).font(.system(size: 14.5)).foregroundColor(Color.white(0.9))
                        }
                    }
                }.padding(.top, 26)
                PrimaryButton(label: "Scan", symbol: "dot.viewfinder", accent: section.accentHex) { m.startScan(section) }.padding(.top, 34)
            }.frame(width: 380, alignment: .leading)
            VStack(spacing: 14) {
                HeroDial(section: section, size: 300, value: r?.value ?? 1)
                VStack(spacing: 3) {
                    Eyebrow(text: r?.label ?? "On this Mac only")
                    Text(r?.detail ?? "Checks run locally; nothing leaves your Mac.").font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundColor(Color.white(0.82))
                }
            }
        }
        .padding(.horizontal, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 24)
    }
}

struct ProgressScreen: View {
    @EnvironmentObject var m: AppModel
    let section: Section
    let title: String
    let subtitle: String
    var body: some View {
        let prog = m.progress[section]
        let _ = m.tick
        VStack(spacing: 0) {
            HeroDial(section: section, size: 270, sweeping: true)
            Text(title).font(.display(27)).padding(.top, 22)
            Text(subtitle).font(.system(size: 14)).foregroundColor(Color.white(0.68)).padding(.top, 6)
            Text("\((prog?.files ?? 0).formatted()) files · \(human(prog?.bytes ?? 0))")
                .font(.system(size: 12.5, weight: .medium)).monospacedDigit().foregroundColor(Color.white(0.85))
                .padding(.horizontal, 14).padding(.vertical, 6)
                .background(Capsule().fill(Color.white(0.07))).overlay(Capsule().stroke(Color.white(0.09)))
                .padding(.top, 18)
            Text(anonymousMode ? " " : prog?.current ?? " ").font(.system(size: 11.5, design: .monospaced)).foregroundColor(Color.white(0.40)).lineLimit(1).truncationMode(.middle)
                .frame(width: 520).padding(.top, 10)
        }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(.bottom, 24)
    }
}

struct DoneView: View {
    @EnvironmentObject var m: AppModel
    let section: Section
    let title: String, detail: String
    let ok: Bool
    var body: some View {
        let hex: UInt32 = ok ? section.accentHex : 0xFF5A5F
        VStack(spacing: 0) {
            RingGauge(value: 1, hex: hex, lineWidth: 8).frame(width: 132, height: 132)
                .overlay(Image(systemName: ok ? "checkmark" : "exclamationmark").font(.system(size: 46, weight: .bold)).foregroundColor(Color.tone(hex, 0.78)))
                .shadow(color: Color.tone(hex, 0.55).opacity(0.5), radius: 26)
            Text(title).font(.display(30)).padding(.top, 26)
            Text(detail).font(.system(size: 15)).foregroundColor(Color.white(0.70)).multilineTextAlignment(.center).lineSpacing(3).frame(maxWidth: 560).padding(.top, 8)
            GhostButton(label: "Start over", symbol: "arrow.counterclockwise") { m.phase[section] = .intro }.padding(.top, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).padding(.bottom, 30)
        // Storage Map can also go back to the storage map, where the deleted items are already gone.
        .overlay(alignment: .topLeading) {
            if section == .lens && m.tree != nil {
                GhostButton(label: "Back", symbol: "chevron.left") { m.phase[.lens] = .results }
                    .padding(.leading, 32).padding(.top, 14)
            }
        }
    }
}

/// Common results layout: header, body, and a bar at the bottom with what is selected and the action.
struct ResultsFrame<Body: View>: View {
    @EnvironmentObject var m: AppModel
    let section: Section
    let title: String
    let subtitle: String
    let action: String
    @ViewBuilder let content: Body
    var body: some View {
        let size = m.selectedSize(section), count = m.selectedCount(section)
        let enabled = size > 0 || count > 0
        let symbol = ["Clean": "sparkles", "Remove": "trash.fill", "Delete": "trash.fill", "Run": "play.fill"][action]
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.display(26)).tracking(-0.3)
                    Text(subtitle).font(.system(size: 13.5)).foregroundColor(Color.white(0.64))
                }
                Spacer()
                GhostButton(label: "Start over", symbol: "arrow.counterclockwise") { m.phase[section] = .intro }
            }
            content.frame(maxHeight: .infinity)
            HStack(spacing: 10) {
                Image(systemName: enabled ? "checkmark.circle.fill" : "circle.dashed").font(.system(size: 16))
                    .foregroundColor(enabled ? Color.tone(section.accentHex, 0.72) : Color.white(0.35))
                Text(size > 0 ? "\(human(size)) selected" : count > 0 ? "\(count) selected" : "Nothing selected")
                    .font(.system(size: 14, weight: .medium)).monospacedDigit().foregroundColor(Color.white(enabled ? 0.92 : 0.55))
                Spacer()
                PrimaryButton(label: action, symbol: symbol, accent: section.accentHex, enabled: enabled) { m.confirmAndClean(section) }
            }
            .padding(.leading, 18).padding(.trailing, 8).padding(.vertical, 8)
            .background(Capsule().fill(Color.white(0.055)))
            .overlay(Capsule().stroke(Color.white(0.09)))
        }.padding(.horizontal, 32).padding(.top, 14).padding(.bottom, 20)
    }
}

struct SmartCard: View {
    @EnvironmentObject var m: AppModel
    let section: Section
    let title: String, value: String, note: String
    @State private var hover = false
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                SectionIcon(section: section, active: true)
                Text(title).font(.system(size: 13.5, weight: .medium)).foregroundColor(Color.white(0.82))
                Spacer()
                Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .bold)).foregroundColor(Color.white(hover ? 0.95 : 0.38))
            }
            Spacer(minLength: 16)
            Text(value).font(.display(23)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(note).font(.system(size: 12)).foregroundColor(Color.white(0.58)).padding(.top, 3)
        }
        .padding(16).frame(maxWidth: .infinity, minHeight: 140, alignment: .topLeading)
        .background(shape.fill(RadialGradient(colors: [Color.tone(section.accentHex, 0.5).opacity(hover ? 0.42 : 0.30), Color.tone(section.accentHex, 0.5).opacity(0)],
                                              center: .topLeading, startRadius: 0, endRadius: 240)))
        .background(shape.fill(Color.white(0.045)))
        .overlay(shape.stroke(Color.tone(section.accentHex, 0.72).opacity(hover ? 0.50 : 0.16)))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { m.current = section; if m.phase[section] == .intro { m.startScan(section) } }
        .animation(.easeOut(duration: 0.15), value: hover)
    }
}

struct SmartResults: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        let s = m.smart
        let junk = s.junk.reduce(0) { $0 + $1.size }
        let cards: [(Section, String, String, String)] = [
            (.cleanup, Section.cleanup.title, "\(human(junk)) of junk", "to clean"),
            (.protection, Section.protection.title, s.suspicious == 0 ? "Startup items look normal" : "\(s.suspicious) startup item\(s.suspicious == 1 ? "" : "s") to check", "\(human(s.privacy)) of browser data"),
            (.performance, Section.performance.title, "\(2 + (s.snapshots > 0 ? 1 : 0) + (s.broken > 0 ? 1 : 0)) tasks to run",
             s.mem.total > 0 ? "RAM \(human(s.mem.used)) of \(human(s.mem.total)) in use" : "Suggested"),
            (.apps, Section.apps.title, "\(s.apps) apps", "\(human(s.leftovers)) of leftovers"),
            (.clutter, Section.clutter.title, "\(human(s.largeSize)) of large files", "\(s.largeCount) files to review"),
            (.lens, Section.lens.title, "\(human(s.disk.free)) free", "of \(human(s.disk.total))"),
        ]
        ResultsFrame(section: .smart, title: "Here's what the checkup found", subtitle: "Run clears the junk below. Open a card to look at the rest.", action: "Run") {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 14)], spacing: 14) {
                    ForEach(cards, id: \.1) { c in SmartCard(section: c.0, title: c.1, value: c.2, note: c.3) }
                }.padding(.top, 4).padding(.horizontal, 1)
            }
        }
    }
}

struct JunkResults: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        let total = m.junk.reduce(0) { $0 + $1.size }
        let accent = Section.cleanup.accentHex
        ResultsFrame(section: .cleanup, title: "\(human(total)) of junk found",
                     subtitle: "Caches and logs are deleted for good; apps make them again when needed.", action: "Clean") {
            Panel {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if m.junk.isEmpty { EmptyNote(text: "No junk found. There's nothing to clean right now.") }
                        ForEach(m.junk.indices, id: \.self) { gi in
                            let g = m.junk[gi]
                            Row(action: { m.junk[gi].expanded.toggle() }) {
                                CheckBox(on: g.allSelected, accent: accent).onTapGesture {
                                    let v = !m.junk[gi].allSelected
                                    for i in m.junk[gi].items.indices { m.junk[gi].items[i].selected = v }
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(g.title).font(.system(size: 15, weight: .semibold))
                                    Text(g.denied ? "No access — give this app Full Disk Access in System Settings to include it." : g.detail)
                                        .font(.system(size: 12)).foregroundColor(Color.white(0.55)).lineLimit(1)
                                }
                                Spacer()
                                Text("\(g.items.count) item\(g.items.count == 1 ? "" : "s")").font(.system(size: 12)).monospacedDigit().foregroundColor(Color.white(0.5))
                                sizeLabel(g.size)
                                Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundColor(Color.white(0.45))
                                    .rotationEffect(.degrees(g.expanded ? 90 : 0)).animation(.easeOut(duration: 0.15), value: g.expanded)
                            }
                            if g.expanded {
                                ForEach(g.items.prefix(200).indices, id: \.self) { ii in
                                    let it = g.items[ii]
                                    Row(indent: 46, vpad: 5, action: { m.junk[gi].items[ii].selected.toggle() }) {
                                        CheckBox(on: it.selected, accent: accent)
                                        Text(it.name).font(.system(size: 13)).foregroundColor(Color.white(0.85)).lineLimit(1)
                                        Spacer()
                                        sizeLabel(it.size)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

struct ProtectionResults: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        let accent = Section.protection.accentHex
        let flagged = m.agents.indices.filter { m.agents[$0].suspicious != nil || m.agents[$0].broken }
        let perms = [("Camera", "Privacy_Camera"), ("Microphone", "Privacy_Microphone"), ("Screen Recording", "Privacy_ScreenCapture"),
                     ("Full Disk Access", "Privacy_AllFiles"), ("Accessibility", "Privacy_Accessibility"), ("Input Monitoring", "Privacy_ListenEvent"),
                     ("Location Services", "Privacy_LocationServices"), ("Contacts", "Privacy_Contacts"), ("Photos", "Privacy_Photos")]
        ResultsFrame(section: .protection, title: flagged.isEmpty ? "Startup items look normal" : "\(flagged.count) startup item\(flagged.count == 1 ? "" : "s") to check",
                     subtitle: "Startup items are checked locally for programs hiding in temporary, shared or hidden folders.", action: "Remove") {
            Panel {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        SubHeading(text: "STARTUP ITEMS")
                        if flagged.isEmpty {
                            Label("All \(m.agents.count) startup items run from normal places.", systemImage: "checkmark.shield.fill").font(.system(size: 14)).foregroundColor(Color.white(0.78)).padding(.horizontal, 14).padding(.vertical, 8)
                        }
                        ForEach(flagged, id: \.self) { i in
                            let a = m.agents[i]
                            Row(action: { m.agents[i].selected.toggle() }) {
                                CheckBox(on: a.selected, accent: accent)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(a.label.isEmpty ? a.plist : a.label).font(.system(size: 14, weight: .medium)).lineLimit(1)
                                    Text("\(a.suspicious ?? "Points to a program that no longer exists") · \(a.program)").font(.system(size: 12)).foregroundColor(Color.white(0.55)).lineLimit(1)
                                }
                                Spacer()
                                Text(a.scope).font(.system(size: 12)).foregroundColor(.orange)
                            }
                        }
                        SubHeading(text: "BROWSER DATA")
                        if m.privacy.isEmpty { Text("No browser data found.").font(.system(size: 14)).foregroundColor(Color.white(0.66)).padding(.horizontal, 14).padding(.vertical, 8) }
                        ForEach(m.privacy.indices, id: \.self) { i in
                            let pv = m.privacy[i]
                            Row(action: { m.privacy[i].selected.toggle() }) {
                                CheckBox(on: pv.selected, accent: accent)
                                Text(pv.browser).font(.system(size: 13)).foregroundColor(Color.white(0.6)).frame(width: 130, alignment: .leading)
                                Text(pv.what).font(.system(size: 14))
                                Spacer()
                                sizeLabel(pv.size)
                            }
                        }
                        SubHeading(text: "PRIVACY SETTINGS")
                        FlowRow(items: perms.map(\.0)) { name in
                            Label(name, systemImage: "arrow.up.forward.square").font(.system(size: 12.5)).foregroundColor(Color.white(0.8))
                                .padding(.horizontal, 12).padding(.vertical, 7).frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white(0.06)))
                                .contentShape(Rectangle()).help("Open \(name) in System Settings").onTapGesture {
                                if let anchor = perms.first(where: { $0.0 == name })?.1,
                                   let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") { NSWorkspace.shared.open(url) }
                            }
                        }.padding(.horizontal, 14).padding(.vertical, 6)
                    }
                }
            }
        }
    }
}

/// Simple wrapping row of small views.
struct FlowRow<V: View>: View {
    let items: [String]
    let make: (String) -> V
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 8) {
            ForEach(items, id: \.self) { make($0) }
        }
    }
}

struct PerformanceResults: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        let accent = Section.performance.accentHex
        ResultsFrame(section: .performance, title: "Housekeeping tasks and startup items",
                     subtitle: "Most tasks need your administrator password once. Removing a startup item moves its file to the Trash.", action: "Run") {
            Panel {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        SubHeading(text: "TASKS")
                        ForEach(m.tasks.indices, id: \.self) { i in
                            let (t, on) = m.tasks[i]
                            let note: String = {
                                if t == .freeRam && m.mem.total > 0 { return "\(human(m.mem.used)) of \(human(m.mem.total)) in use" }
                                if t == .thinSnapshots { return "\(m.snapshots) local snapshot(s)" }
                                return t.recommended ? "Suggested" : ""
                            }()
                            Row(action: { m.tasks[i].1.toggle() }) {
                                CheckBox(on: on, accent: accent)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(t.title).font(.system(size: 14, weight: .medium))
                                    Text(t.detail).font(.system(size: 12)).foregroundColor(Color.white(0.55))
                                }
                                Spacer()
                                Text(note).font(.system(size: 12)).foregroundColor(Color.white(0.6))
                            }
                        }
                        SubHeading(text: "LOGIN ITEMS AND BACKGROUND SERVICES (\(m.agents.count))")
                        ForEach(m.agents.indices.prefix(300), id: \.self) { i in
                            let a = m.agents[i]
                            Row(action: { m.agents[i].selected.toggle() }) {
                                CheckBox(on: a.selected, accent: accent)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(a.label.isEmpty ? a.plist : a.label).font(.system(size: 14)).lineLimit(1)
                                    Text(a.program).font(.system(size: 12)).foregroundColor(Color.white(0.5)).lineLimit(1)
                                }
                                Spacer()
                                if a.broken { Text("Broken").font(.system(size: 11, weight: .semibold)).foregroundColor(.orange).padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(Color.orange.opacity(0.16))) }
                                Text(a.scope).font(.system(size: 12)).foregroundColor(Color.white(0.55)).frame(width: 130, alignment: .leading)
                            }
                        }
                    }
                }
            }
        }
    }
}

struct AppsResults: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        let accent = Section.apps.accentHex
        let removable = m.apps.filter { !$0.system }.count
        ResultsFrame(section: .apps, title: "\(m.apps.count) applications on your Mac",
                     subtitle: "\(removable) can be deleted with all their related files. Deleted apps don't go to the Trash.", action: "Delete") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Pill(label: "Uninstall", active: m.appTab == .uninstaller).onTapGesture { m.appTab = .uninstaller }
                    Pill(label: "Versions", active: m.appTab == .versions).onTapGesture { m.appTab = .versions }
                    Pill(label: "Leftovers (\(m.leftovers.count))", active: m.appTab == .leftovers).onTapGesture { m.appTab = .leftovers }
                }
                Panel {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            switch m.appTab {
                            case .uninstaller:
                                ForEach(m.apps.indices.filter { !m.apps[$0].system }, id: \.self) { i in
                                    let a = m.apps[i]
                                    Row(action: { m.apps[i].selected.toggle() }) {
                                        CheckBox(on: a.selected, accent: accent)
                                        AppIconView(path: a.path)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(a.name).font(.system(size: 14, weight: .medium)).lineLimit(1)
                                            Text("\(a.related.count) related file(s)\(a.idleDays > 90 && a.idleDays < 3650 ? " · not opened for \(a.idleDays) days" : "")")
                                                .font(.system(size: 12)).foregroundColor(Color.white(0.5))
                                        }
                                        Spacer()
                                        sizeLabel(a.total)
                                    }
                                }
                            case .versions:
                                HStack {
                                    Text("Installed versions. App Store apps update from the App Store.").font(.system(size: 13)).foregroundColor(Color.white(0.6))
                                    Spacer()
                                    GhostButton(label: "Open App Store updates") { NSWorkspace.shared.open(URL(string: "macappstore://showUpdatesPage")!) }
                                }.padding(.horizontal, 14).padding(.vertical, 8)
                                ForEach(m.apps.sorted { $0.name.lowercased() < $1.name.lowercased() }) { a in
                                    HStack(spacing: 12) {
                                        Text(a.name).font(.system(size: 14)).lineLimit(1)
                                        Spacer()
                                        Text(a.version.isEmpty ? "—" : a.version).font(.system(size: 13)).foregroundColor(Color.white(0.8)).frame(width: 120, alignment: .leading)
                                        Text(a.appStore ? "App Store" : a.system ? "macOS" : "Other source").font(.system(size: 12)).foregroundColor(Color.white(0.5)).frame(width: 110, alignment: .leading)
                                    }.padding(.horizontal, 14).padding(.vertical, 7)
                                }
                            case .leftovers:
                                if m.leftovers.isEmpty { EmptyNote(text: "No leftovers from removed apps were found.") }
                                ForEach(m.leftovers.indices, id: \.self) { i in
                                    let it = m.leftovers[i]
                                    Row(action: { m.leftovers[i].selected.toggle() }) {
                                        CheckBox(on: it.selected, accent: accent)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(it.name).font(.system(size: 14)).lineLimit(1)
                                            Text(it.note).font(.system(size: 12)).foregroundColor(Color.white(0.5))
                                        }
                                        Spacer()
                                        sizeLabel(it.size)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

/// The app's own icon, read from the system (not copied anywhere).
struct AppIconView: View {
    let path: String
    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 30, height: 30)
    }
}

struct ClutterResults: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        let accent = Section.clutter.accentHex
        let total = m.large.reduce(0) { $0 + $1.size }
        ResultsFrame(section: .clutter, title: "\(human(total)) in large files", subtitle: "Pick what you no longer need. Ticked files are deleted permanently, not moved to the Trash.", action: "Delete") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Pill(label: "Large files (\(m.large.count))", active: m.clutterTab == .large).onTapGesture { m.clutterTab = .large }
                    Pill(label: "Downloads (\(m.downloads.count))", active: m.clutterTab == .downloads).onTapGesture { m.clutterTab = .downloads }
                    Pill(label: "Duplicate copies (\(m.dups.count))", active: m.clutterTab == .duplicates).onTapGesture { m.clutterTab = .duplicates }
                }
                if m.clutterTab == .large {
                    HStack(spacing: 6) {
                        Text("Size").font(.system(size: 12)).foregroundColor(Color.white(0.55))
                        ForEach([(SizeBand.all, "All"), (.small, "Under 100 MB"), (.average, "100 MB – 1 GB"), (.huge, "Over 1 GB")], id: \.1) { b in
                            Pill(label: b.1, active: m.band == b.0).onTapGesture { m.band = b.0 }
                        }
                        Spacer().frame(width: 14)
                        Text("Last opened").font(.system(size: 12)).foregroundColor(Color.white(0.55))
                        ForEach([(Age.all, "All"), (.lastWeek, "This week"), (.week, "1+ week ago"), (.month, "1+ month ago"), (.halfYear, "6+ months ago"), (.year, "1+ year ago")], id: \.1) { a in
                            Pill(label: a.1, active: m.age == a.0).onTapGesture { m.age = a.0 }
                        }
                    }
                }
                Panel {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            switch m.clutterTab {
                            case .large:
                                let shown = m.large.indices.filter { i in
                                    let f = m.large[i]
                                    let sizeOK: Bool = { switch m.band { case .all: return true; case .small: return f.size < Rules.bandAverage
                                        case .average: return f.size >= Rules.bandAverage && f.size < Rules.bandHuge; case .huge: return f.size >= Rules.bandHuge } }()
                                    let ageOK: Bool = { switch m.age { case .all: return true; case .lastWeek: return f.idleDays < 7; case .week: return f.idleDays >= 7
                                        case .month: return f.idleDays >= 30; case .halfYear: return f.idleDays >= 182; case .year: return f.idleDays >= 365 } }()
                                    return sizeOK && ageOK
                                }.prefix(300)
                                if shown.isEmpty { EmptyNote(text: "No large files match these filters.") }
                                ForEach(Array(shown), id: \.self) { i in FileRow(f: m.large[i], accent: accent) { m.large[i].selected.toggle() } }
                            case .downloads:
                                if m.downloads.isEmpty { EmptyNote(text: "Your Downloads folder is empty.") }
                                ForEach(m.downloads.indices.prefix(300), id: \.self) { i in FileRow(f: m.downloads[i], accent: accent) { m.downloads[i].selected.toggle() } }
                            case .duplicates:
                                if m.dups.isEmpty { EmptyNote(text: "No duplicate copies found.") }
                                ForEach(m.dups.indices.prefix(150), id: \.self) { gi in
                                    let g = m.dups[gi]
                                    Text("\(g.count) copies · \(human(g[0].size)) each — the oldest copy is kept")
                                        .font(.system(size: 12, weight: .semibold)).foregroundColor(Color.white(0.6)).padding(.horizontal, 14).padding(.top, 10)
                                    ForEach(g.indices, id: \.self) { fi in FileRow(f: g[fi], accent: accent) { m.dups[gi][fi].selected.toggle() } }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

struct FileRow: View {
    let f: FileInfo
    let accent: UInt32
    let toggle: () -> Void
    var body: some View {
        Row(action: toggle) {
            CheckBox(on: f.selected, accent: accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(f.name).font(.system(size: 14)).lineLimit(1)
                Text((f.path as NSString).deletingLastPathComponent).font(.system(size: 12)).foregroundColor(Color.white(0.5)).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Text(f.kind.rawValue).font(.system(size: 12)).foregroundColor(Color.white(0.55)).frame(width: 80, alignment: .leading)
            Text(f.idleDays == 0 ? "Opened today" : "\(f.idleDays) days ago").font(.system(size: 12)).foregroundColor(Color.white(0.55)).frame(width: 110, alignment: .leading)
            sizeLabel(f.size)
        }
    }
}

struct LensResults: View {
    @EnvironmentObject var m: AppModel
    var body: some View {
        let accent = Section.lens.accentHex
        if let node = m.lensNode {
            let crumbs: String = {
                var names = [m.tree?.name ?? ""]
                var n = m.tree
                for i in m.lensPath { n = n?.children[i]; names.append(n?.name ?? "") }
                return names.joined(separator: "  ›  ")
            }()
            let shown = Array(node.children.prefix(60))
            ResultsFrame(section: .lens, title: "\(human(node.size)) in \(node.name)", subtitle: "Click a folder to look inside. Ticked items are deleted permanently, not moved to the Trash.", action: "Delete") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        if !m.lensPath.isEmpty { GhostButton(label: "Back", symbol: "chevron.left") { m.lensPath.removeLast(); m.hoverTile = nil } }
                        Text(crumbs).font(.system(size: 13)).foregroundColor(Color.white(0.7)).lineLimit(1)
                    }
                    HStack(alignment: .top, spacing: 16) {
                        Panel {
                            ScrollView {
                                LazyVStack(alignment: .leading, spacing: 1) {
                                    ForEach(node.children.indices.prefix(200), id: \.self) { i in
                                        let c = node.children[i]
                                        let frac = node.size > 0 ? Double(c.size) / Double(node.size) : 0
                                        HStack(spacing: 8) {
                                            CheckBox(on: c.selected, accent: accent).onTapGesture { m.toggleLens(i) }
                                            VStack(alignment: .leading, spacing: 3) {
                                                HStack(spacing: 4) {
                                                    Text(c.name).font(.system(size: 13)).lineLimit(1)
                                                    if c.isDir { Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold)).foregroundColor(Color.white(0.4)) }
                                                }
                                                GeometryReader { g in
                                                    ZStack(alignment: .leading) {
                                                        Capsule().fill(Color.white(0.08))
                                                        Capsule().fill(Color.tone(accent, 0.65)).frame(width: g.size.width * max(frac, 0.01))
                                                    }
                                                }.frame(height: 3)
                                            }
                                            Text(human(c.size)).font(.system(size: 12)).monospacedDigit().foregroundColor(Color.white(0.75))
                                        }
                                        .padding(.horizontal, 8).padding(.vertical, 6)
                                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white(m.hoverTile == i ? 0.10 : 0)))
                                        .contentShape(Rectangle())
                                        .onTapGesture { m.lensOpen(i) }
                                    }
                                }
                            }
                        }.frame(width: 302)
                        // The map fills whatever room the window gives it.
                        GeometryReader { geo in
                        let mw = Double(geo.size.width), mh = Double(geo.size.height)
                        ZStack(alignment: .topLeading) {
                            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white(0.04))
                            ForEach(treemap(shown.map(\.size), mw, mh), id: \.0) { t in
                                let (idx, x, y, w, h) = t
                                let c = shown[idx]
                                let col = c.selected ? Color(white: 0.85) : Color.tone(accent, 0.30 + 0.26 * Double(idx % 5) / 4, sat: 0.55)
                                RoundedRectangle(cornerRadius: min(w, h) / 4 > 10 ? 10 : min(w, h) / 4)
                                    .fill(col)
                                    .overlay(RoundedRectangle(cornerRadius: min(min(w, h) / 4, 10)).stroke(Color.white(m.hoverTile == idx ? 0.8 : 0.15)))
                                    .overlay(alignment: .bottomLeading) {
                                        if w > 70 && h > 36 {
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(c.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                                                Text(human(c.size)).font(.system(size: 11)).opacity(0.8)
                                            }.foregroundColor(c.selected ? Color(white: 0.1) : .white).padding(8)
                                        }
                                    }
                                    .frame(width: max(w - 4, 1), height: max(h - 4, 1))
                                    .offset(x: x + 2, y: y + 2)
                                    .onHover { m.hoverTile = $0 ? idx : nil }
                                    .onTapGesture { m.lensOpen(idx) }
                            }
                        }
                        .frame(width: mw, height: mh).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        } else {
            ResultsFrame(section: .lens, title: "Nothing to show", subtitle: "", action: "Delete") { EmptyView() }
        }
    }
}

/// One group of settings: a title with an optional switch, then the choices under it.
struct SettingsCard<Content: View>: View {
    let symbol: String
    let title: String
    var on: Binding<Bool>?
    let accent: UInt32
    @ViewBuilder let content: Content
    var body: some View {
        let enabled = on?.wrappedValue ?? true
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundColor(Color.tone(accent, 0.74))
                    .frame(width: 28, height: 28).background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white(0.07)))
                Text(title).font(.system(size: 15, weight: .semibold))
                Spacer()
                if let on { Toggle("", isOn: on).toggleStyle(.switch).labelsHidden().tint(Color.tone(accent, 0.62)) }
            }
            VStack(alignment: .leading, spacing: 12) { content }.opacity(enabled ? 1 : 0.4).allowsHitTesting(enabled)
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white(0.045)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white(0.08)))
    }
}

/// A choice between the menu bar item and the notch, with a small picture of where the stats sit.
struct IndicatorChoice: View {
    let mode: IndicatorMode
    let active: Bool
    let accent: UInt32
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white(0.06))
                Rectangle().fill(Color.white(0.09)).frame(height: 13)
                if mode == .menuBar {
                    HStack(spacing: 4) {
                        ForEach(0..<3, id: \.self) { _ in Capsule().fill(Color.white(0.28)).frame(width: 14, height: 3) }
                        Spacer()
                        Capsule().fill(Color.tone(accent, 0.72)).frame(width: 30, height: 5)
                        Circle().fill(Color.white(0.28)).frame(width: 4, height: 4)
                    }.padding(.horizontal, 8).frame(height: 13)
                } else {
                    HStack(spacing: 0) {
                        Capsule().fill(Color.tone(accent, 0.72)).frame(width: 14, height: 4).frame(width: 24)
                        Color.clear.frame(width: 44)
                        Capsule().fill(Color.tone(accent, 0.72)).frame(width: 14, height: 4).frame(width: 24)
                    }
                    .frame(height: 13)
                    .background(UnevenRoundedRectangle(bottomLeadingRadius: 5, bottomTrailingRadius: 5, style: .continuous).fill(Color.black))
                }
            }
            .frame(height: 46).clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(mode.label).font(.system(size: 13.5, weight: .semibold))
                Text(mode.detail).font(.system(size: 11.5)).foregroundColor(Color.white(0.58)).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .topLeading)
        .background(shape.fill(active ? Color.tone(accent, 0.55).opacity(0.16) : Color.white(0.03)))
        .overlay(shape.stroke(active ? Color.tone(accent, 0.72).opacity(0.7) : Color.white(0.09), lineWidth: active ? 1.5 : 1))
        .contentShape(Rectangle())
    }
}

struct SettingsView: View {
    @EnvironmentObject var m: AppModel

    private func setting(_ key: WritableKeyPath<Settings, Bool>, menuBar: Bool = false) -> Binding<Bool> {
        Binding(get: { m.settings[keyPath: key] }, set: { m.settings[keyPath: key] = $0; m.settings.save(); if menuBar { m.onMenuBarChange?() } })
    }

    var body: some View {
        let accent = m.current.accentHex
        let days = (nowSecs() - min(m.settings.lastSmartCare, nowSecs())) / 86_400
        let last = m.settings.lastSmartCare == 0 ? "No checkup has run yet." : days == 0 ? "Last checkup: today." : "Last checkup: \(days) day\(days == 1 ? "" : "s") ago."
        let mode = IndicatorMode(rawValue: m.settings.indicatorMode) ?? .menuBar
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Settings").font(.display(26)).tracking(-0.3)
                    Text("Changes are saved right away.").font(.system(size: 13.5)).foregroundColor(Color.white(0.64))
                }.padding(.bottom, 6)
                SettingsCard(symbol: "waveform.path.ecg", title: "Live stats", on: setting(\.menuBarOn, menuBar: true), accent: accent) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(IndicatorMode.allCases, id: \.rawValue) { o in
                            IndicatorChoice(mode: o, active: mode == o, accent: accent)
                                .onTapGesture { m.settings.indicatorMode = o.rawValue; m.settings.save(); m.onMenuBarChange?() }
                        }
                    }
                    if mode == .menuBar {
                        HStack(spacing: 8) {
                            Text("Show").font(.system(size: 12)).foregroundColor(Color.white(0.55))
                            ForEach(MenuBarShows.allCases, id: \.rawValue) { o in
                                Pill(label: o.label, active: m.settings.menuBarShows == o.rawValue)
                                    .onTapGesture { m.settings.menuBarShows = o.rawValue; m.settings.save(); m.onMenuBarChange?() }
                            }
                        }
                    } else {
                        Text(NotchGeometry.current().hasNotch
                             ? "CPU load sits to the left of the notch and memory in use to the right."
                             : "This display has no notch, so CPU and memory sit in a small strip at the top centre of the screen.")
                            .font(.system(size: 12)).foregroundColor(Color.white(0.62))
                    }
                    Text("Click it for a summary of storage, memory, CPU, battery and network. With live stats on, SweepMac keeps running after you close this window.")
                        .font(.system(size: 12)).foregroundColor(Color.white(0.5)).fixedSize(horizontal: false, vertical: true)
                }
                SettingsCard(symbol: "bell.badge.fill", title: "Remind me to run a checkup", on: setting(\.reminderOn), accent: accent) {
                    HStack(spacing: 8) {
                        ForEach(Rules.reminderLabels.indices, id: \.self) { i in
                            Pill(label: Rules.reminderLabels[i], active: m.settings.reminder == i).onTapGesture { m.settings.reminder = i; m.settings.save() }
                        }
                    }
                    Text(last).font(.system(size: 12)).foregroundColor(Color.white(0.5))
                }
                SettingsCard(symbol: "trash.fill", title: "Warn when the Trash is bigger than", on: setting(\.trashAlertOn), accent: accent) {
                    let all = Array(Rules.trashAlertOptions.indices)
                    ForEach([Array(all.prefix(6)), Array(all.dropFirst(6))], id: \.self) { row in
                        HStack(spacing: 8) {
                            ForEach(row, id: \.self) { i in
                                Pill(label: human(Rules.trashAlertOptions[i]).replacingOccurrences(of: ".00", with: "").replacingOccurrences(of: ".0 ", with: " "),
                                     active: m.settings.trashAlert == i).onTapGesture { m.settings.trashAlert = i; m.settings.save() }
                            }
                        }
                    }
                    Text("Your Trash now holds \(human(m.trashSize)).").font(.system(size: 12)).foregroundColor(Color.white(0.5))
                }
            }
            .frame(maxWidth: 760, alignment: .leading)
            .padding(.horizontal, 32).padding(.top, 14).padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
