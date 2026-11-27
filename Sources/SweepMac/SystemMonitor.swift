// Live readings for the menu bar panel: storage, memory, CPU, battery, network, uptime.

import Foundation
import Darwin
import IOKit.ps

final class SystemMonitor: ObservableObject {
    struct CPU { var user = 0.0, system = 0.0, idle = 1.0; var load: Double { user + system } }
    struct Memory { var total: UInt64 = 0, used: UInt64 = 0, free: UInt64 = 0, active: UInt64 = 0, wired: UInt64 = 0, compressed: UInt64 = 0, swap: UInt64 = 0, pressure = "Normal" }
    struct Battery { var percent = 0; var charging = false; var plugged = false; var minutesLeft: Int? }

    @Published var disk: (free: UInt64, total: UInt64) = (0, 0)
    @Published var cpu = CPU()
    @Published var mem = Memory()
    @Published var battery: Battery?
    @Published var down: UInt64 = 0
    @Published var up: UInt64 = 0
    @Published var uptime: TimeInterval = 0
    @Published var freeingRAM = false
    /// Recent CPU load and memory use (0...1), oldest first, for the small graphs in the panel.
    @Published var cpuHistory: [Double] = []
    @Published var memHistory: [Double] = []
    /// Recent download speeds in bytes per second, oldest first.
    @Published var downHistory: [Double] = []
    static let historyLength = 45

    private var lastTicks: [UInt64]?
    private var lastNet: (UInt64, UInt64, Date)?
    private var timer: Timer?

    init() { refresh() }

    func start(every seconds: TimeInterval = 2) {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func refresh() {
        let d = SweepMac.disk()
        disk = (d.free, d.total)
        cpu = readCPU()
        mem = readMemory()
        battery = readBattery()
        readNetwork()
        uptime = readUptime()
        cpuHistory = Array((cpuHistory + [cpu.load]).suffix(Self.historyLength))
        downHistory = Array((downHistory + [Double(down)]).suffix(Self.historyLength))
        memHistory = Array((memHistory + [mem.total > 0 ? Double(mem.used) / Double(mem.total) : 0]).suffix(Self.historyLength))
    }

    func freeUpRAMNow() {
        guard !freeingRAM else { return }
        freeingRAM = true
        DispatchQueue.global(qos: .utility).async {
            freeUpRAM()
            DispatchQueue.main.async { self.freeingRAM = false; self.refresh() }
        }
    }

    // CPU load from tick deltas (host_statistics HOST_CPU_LOAD_INFO).
    private func readCPU() -> CPU {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count) }
        }
        guard kr == KERN_SUCCESS else { return cpu }
        let t = info.cpu_ticks
        let ticks = [UInt64(t.0), UInt64(t.1), UInt64(t.2), UInt64(t.3)] // user, system, idle, nice
        defer { lastTicks = ticks }
        guard let last = lastTicks else { return cpu }
        let d = zip(ticks, last).map { $0 >= $1 ? $0 - $1 : 0 }
        let total = Double(d.reduce(0, +))
        guard total > 0 else { return cpu }
        return CPU(user: Double(d[0] + d[3]) / total, system: Double(d[1]) / total, idle: Double(d[2]) / total)
    }

    private func readMemory() -> Memory {
        var m = Memory()
        m.total = ProcessInfo.processInfo.physicalMemory
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        if kr == KERN_SUCCESS {
            let page = UInt64(vm_kernel_page_size)
            m.active = UInt64(stats.active_count) * page
            m.wired = UInt64(stats.wire_count) * page
            m.compressed = UInt64(stats.compressor_page_count) * page
            m.used = m.active + m.wired + m.compressed
            m.free = m.total > m.used ? m.total - m.used : 0
        }
        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 { m.swap = swap.xsu_used }
        var level: Int32 = 0
        size = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 {
            m.pressure = level >= 4 ? "High" : level >= 2 ? "Elevated" : "Normal"
        }
        return m
    }

    private func readBattery() -> Battery? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any],
                  (d[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
            var b = Battery()
            let cur = d[kIOPSCurrentCapacityKey] as? Int ?? 0, max = d[kIOPSMaxCapacityKey] as? Int ?? 100
            b.percent = max > 0 ? cur * 100 / max : cur
            b.charging = d[kIOPSIsChargingKey] as? Bool ?? false
            b.plugged = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            let mins = (b.charging ? d[kIOPSTimeToFullChargeKey] : d[kIOPSTimeToEmptyKey]) as? Int ?? -1
            b.minutesLeft = mins > 0 ? mins : nil
            return b
        }
        return nil
    }

    // Bytes per second across physical interfaces (getifaddrs counters).
    private func readNetwork() {
        var ifap: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifap) == 0, let first = ifap else { return }
        defer { freeifaddrs(ifap) }
        var inB: UInt64 = 0, outB: UInt64 = 0
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let p = ptr {
            let name = String(cString: p.pointee.ifa_name)
            if let addr = p.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK), name.hasPrefix("en"),
               let data = p.pointee.ifa_data?.assumingMemoryBound(to: if_data.self) {
                inB += UInt64(data.pointee.ifi_ibytes); outB += UInt64(data.pointee.ifi_obytes)
            }
            ptr = p.pointee.ifa_next
        }
        let now = Date()
        if let (li, lo, lt) = lastNet {
            let dt = now.timeIntervalSince(lt)
            if dt > 0 {
                down = UInt64(Double(inB >= li ? inB - li : 0) / dt)
                up = UInt64(Double(outB >= lo ? outB - lo : 0) / dt)
            }
        }
        lastNet = (inB, outB, now)
    }

    private func readUptime() -> TimeInterval {
        var tv = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &tv, &size, nil, 0) == 0 else { return 0 }
        return Date().timeIntervalSince1970 - TimeInterval(tv.tv_sec)
    }
}

func uptimeText(_ t: TimeInterval) -> String {
    let d = Int(t) / 86_400, h = Int(t) % 86_400 / 3600, m = Int(t) % 3600 / 60
    return d > 0 ? "\(d)d \(h)h" : "\(h)h \(m)m"
}

/// `--anonymous`: screenshots for the public leave out the computer's name and file paths.
let anonymousMode = CommandLine.arguments.contains("--anonymous")

func macModelName() -> String {
    var size = 0
    sysctlbyname("hw.model", nil, &size, nil, 0)
    var buf = [CChar](repeating: 0, count: max(size, 1))
    sysctlbyname("hw.model", &buf, &size, nil, 0)
    let model = String(cString: buf)
    let v = ProcessInfo.processInfo.operatingSystemVersion
    // `--anonymous` (for screenshots) leaves out the computer's name.
    let name = anonymousMode ? "MacBook Pro" : (Host.current().localizedName ?? model)
    return "\(name) · macOS \(v.majorVersion).\(v.minorVersion)"
}
