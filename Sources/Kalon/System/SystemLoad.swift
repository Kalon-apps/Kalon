import Foundation
import IOKit

/// How busy the Mac is. macOS does not announce this, so it is read every two seconds, only while something shows it.
final class SystemSource: Source {
    static let shared = SystemSource()
    struct Load: Equatable {
        var processor = 0.0, graphics: Double?, memory = 0.0, memoryUsed: UInt64 = 0, swap: UInt64 = 0, disk = 0.0, diskFree: Int64 = 0, down = 0.0, up = 0.0
    }
    @Published private(set) var load = Load()
    /// The last minute, oldest first.
    @Published private(set) var history: [LoadTrail.Moment] = []
    /// Asked for once: each time counts as one more hold on it.
    private static let host = mach_host_self()
    static let memory = ProcessInfo.processInfo.physicalMemory
    private var timer: Timer?, ticks: (busy: UInt64, all: UInt64)?, traffic: (at: Date, down: UInt64, up: UInt64)?

    override func start() {
        ticks = Self.ticks()
        traffic = Self.traffic()
        read(first: true)
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.read() }
        timer.tolerance = 0.4
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
    override func stop() {
        timer?.invalidate()
        timer = nil
        history = []
    }

    /// What the bar noticed before the panel opened.
    func begin(with past: [LoadTrail.Moment]) {
        history = past
        if let last = past.last { load.processor = Double(last.processor) }
    }

    private func read(first: Bool = false) {
        var new = load
        if let now = Self.ticks() {
            if let old = ticks, now.all > old.all, !first || history.isEmpty { new.processor = Double(now.busy &- old.busy) / Double(now.all - old.all) }
            ticks = now
        }
        let now = Self.traffic()
        if let old = traffic, now.at.timeIntervalSince(old.at) > 0.5 {
            let time = now.at.timeIntervalSince(old.at)
            new.down = now.down >= old.down ? Double(now.down - old.down) / time : 0
            new.up = now.up >= old.up ? Double(now.up - old.up) / time : 0
        }
        traffic = now
        if let used = Self.memoryUsed() {
            new.memoryUsed = used
            new.memory = Double(used) / Double(Self.memory)
        }
        new.swap = Self.swap()
        new.graphics = Self.graphics()
        if let space = try? FileManager.default.attributesOfFileSystem(forPath: "/System/Volumes/Data"), let size = space[.systemSize] as? Int64,
            let free = space[.systemFreeSize] as? Int64, size > 0
        {
            new.disk = 1 - Double(free) / Double(size)
            new.diskFree = free
        }
        load = new
        // The first reading has no time to compare with, so it is no news after a past.
        if !first || history.isEmpty {
            history = (history + [.init(processor: Float(new.processor), memory: Float(new.memory), graphics: new.graphics.map(Float.init))]).suffix(
                LoadTrail.length)
        }
        changed()
    }

    fileprivate static func ticks() -> (busy: UInt64, all: UInt64)? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        let (user, system, idle, nice) = info.cpu_ticks
        let busy = UInt64(user) + UInt64(system) + UInt64(nice)
        return (busy, busy + UInt64(idle))
    }
    /// What Activity Monitor calls "Memory Used": what apps hold, what cannot be moved, and what is squeezed together.
    fileprivate static func memoryUsed() -> UInt64? {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(host, HOST_VM_INFO64, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        let apps = UInt64(info.internal_page_count) - min(UInt64(info.internal_page_count), UInt64(info.purgeable_count))
        return (apps + UInt64(info.wire_count) + UInt64(info.compressor_page_count)) * UInt64(vm_kernel_page_size)
    }
    private static func swap() -> UInt64 {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        return sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 ? usage.xsu_used : 0
    }
    fileprivate static func graphics() -> Double? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        let facts = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, nil, 0)?.takeRetainedValue() as? Table
        return (facts?["Device Utilization %"] as? NSNumber).map { $0.doubleValue / 100 }
    }
    /// Everything that went through real network connections since the Mac started.
    private static func traffic() -> (at: Date, down: UInt64, up: UInt64) {
        var path: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var size = 0
        var down: UInt64 = 0
        var up: UInt64 = 0
        guard sysctl(&path, 6, nil, &size, nil, 0) == 0 else { return (Date(), 0, 0) }
        var data = [UInt8](repeating: 0, count: size)
        guard sysctl(&path, 6, &data, &size, nil, 0) == 0 else { return (Date(), 0, 0) }
        data.withUnsafeBytes { bytes in
            var at = 0
            while at + MemoryLayout<if_msghdr>.size <= size {
                let head = bytes.loadUnaligned(fromByteOffset: at, as: if_msghdr.self)
                guard head.ifm_msglen > 0 else { break }
                if Int32(head.ifm_type) == RTM_IFINFO2, at + MemoryLayout<if_msghdr2>.size <= size {
                    let info = bytes.loadUnaligned(fromByteOffset: at, as: if_msghdr2.self)
                    var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                    // Cables and Wi-Fi. What a virtual machine or a VPN sends passes through one of those as well.
                    if info.ifm_data.ifi_type == UInt8(IFT_ETHER), if_indextoname(UInt32(info.ifm_index), &name) != nil, String(cString: name).hasPrefix("en") {
                        down += info.ifm_data.ifi_ibytes
                        up += info.ifm_data.ifi_obytes
                    }
                }
                at += Int(head.ifm_msglen)
            }
        }
        return (Date(), down, up)
    }
    static var started: Date {
        var time = timeval()
        var size = MemoryLayout<timeval>.size
        return sysctlbyname("kern.boottime", &time, &size, nil, 0) == 0 ? Date(timeIntervalSince1970: Double(time.tv_sec)) : Date()
    }
    static let model: String = {
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        var text = [CChar](repeating: 0, count: max(1, size))
        sysctlbyname("machdep.cpu.brand_string", &text, &size, nil, 0)
        return String(cString: text)
    }()
}

/// Lets the graphs start with a past. The bar takes three numbers every two seconds, which costs it some millionths of a second
/// and less than a kilobyte. Everything else about the system waits until a panel is open.
final class LoadTrail {
    static let length = 31
    struct Moment: Codable, Equatable { var processor: Float, memory: Float, graphics: Float? }
    private(set) var past: [Moment] = []
    private var ticks = SystemSource.ticks(), timer: DispatchSourceTimer?

    static func wanted(_ config: Config) -> Bool {
        config.flag("control", "remember") && (config.root.get(["control", "pages"]) as? [Any] ?? []).contains { $0 as? String == "system" }
    }
    func use(_ config: Config) {
        guard Self.wanted(config) else {
            timer?.cancel()
            timer = nil
            past = []
            return
        }
        guard timer == nil else { return }
        let new = DispatchSource.makeTimerSource(queue: .main)
        new.schedule(deadline: .now() + 2, repeating: 2, leeway: .milliseconds(500))  // macOS may do it together with other work
        new.setEventHandler { [weak self] in
            self?.note()
            MenuBarIconsSource.shared.awake()
        }
        new.resume()
        timer = new
    }
    func note() {
        guard let now = SystemSource.ticks() else { return }
        let passed = now.all - min(now.all, ticks?.all ?? now.all)
        let busy = passed == 0 ? Double(past.last?.processor ?? 0) : Double(now.busy &- (ticks?.busy ?? 0)) / Double(passed)
        ticks = now
        if past.count >= Self.length { past.removeFirst(past.count - Self.length + 1) }
        past.append(
            Moment(
                processor: Float(busy), memory: Float(Double(SystemSource.memoryUsed() ?? 0) / Double(SystemSource.memory)),
                graphics: SystemSource.graphics().map(Float.init)))
    }
}
