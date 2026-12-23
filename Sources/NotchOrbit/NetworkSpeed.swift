import AppKit
import Darwin

/// Bytes an interface has received and sent since it came up. The system keeps these
/// as 32-bit counters, which wrap every 4 GB.
struct InterfaceCounters: Equatable {
    var received: UInt32
    var sent: UInt32
}

/// One second of traffic, in bytes per second.
struct NetworkRate: Equatable {
    var down: Double = 0
    var up: Double = 0
}

enum NetworkSpeedMath {
    /// Bytes moved between two readings, per interface, surviving a counter wrap.
    /// An interface that was not in the earlier reading counts from zero.
    static func delta(from old: [String: InterfaceCounters], to new: [String: InterfaceCounters]) -> (received: UInt64, sent: UInt64) {
        var received: UInt64 = 0, sent: UInt64 = 0
        for (name, now) in new {
            guard let before = old[name] else { continue }
            received += UInt64(now.received &- before.received)
            sent += UInt64(now.sent &- before.sent)
        }
        return (received, sent)
    }

    static func rate(from old: [String: InterfaceCounters], to new: [String: InterfaceCounters], interval: TimeInterval) -> NetworkRate {
        guard interval > 0 else { return NetworkRate() }
        let moved = delta(from: old, to: new)
        return NetworkRate(down: Double(moved.received) / interval, up: Double(moved.sent) / interval)
    }

    /// "0 B/s", "840 KB/s", "12.4 MB/s".
    static func format(bytesPerSecond: Double) -> String { format(bytes: bytesPerSecond) + "/s" }

    /// For a chip: "0", "840K", "12.4M".
    static func compact(bytesPerSecond: Double) -> String {
        let value = max(0, bytesPerSecond)
        if value < 1000 { return value < 1 ? "0" : "\(Int(value.rounded()))B" }
        if value < 999_500 { return "\(Int((value / 1000).rounded()))K" }
        if value < 1_000_000_000 { return String(format: "%.1fM", value / 1_000_000) }
        return String(format: "%.1fG", value / 1_000_000_000)
    }

    static func format(bytes: Double) -> String {
        let value = max(0, bytes)
        if value < 1000 { return "\(Int(value.rounded())) B" }
        if value < 1_000_000 { return "\(Int((value / 1000).rounded())) KB" }
        if value < 1_000_000_000 { return String(format: "%.1f MB", value / 1_000_000) }
        return String(format: "%.2f GB", value / 1_000_000_000)
    }

    /// Top of the graph for the fastest sample: the next of 1, 2, 5 × a power of ten, at least 10 KB/s.
    static func scale(for peak: Double) -> Double {
        var step = 10_000.0
        while true {
            for factor in [1.0, 2, 5] where step * factor >= peak { return step * factor }
            step *= 10
        }
    }
}

/// Samples the Mac's traffic once a second for the Stats tab, and only while that tab
/// is open. Reads the system's own interface counters; nothing is sent anywhere.
final class NetworkSpeedMonitor {
    static let shared = NetworkSpeedMonitor()
    static let didChange = Notification.Name("NotchOrbit.networkSpeedDidChange")
    static let historyCapacity = 60

    private(set) var history: [NetworkRate] = []
    private(set) var totalDown: UInt64 = 0
    private(set) var totalUp: UInt64 = 0
    /// "en0 · 192.168.1.20", when there is an address.
    private(set) var address: String?

    private var users = 0
    private var timer: Timer?
    private var last: (counters: [String: InterfaceCounters], at: Date)?

    var current: NetworkRate { history.last ?? NetworkRate() }

    func retain() {
        users += 1
        guard users == 1 else { return }
        last = (Self.readCounters(), Date())
        address = Self.primaryAddress()
        let timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.sample() }
        timer.tolerance = 0.1
        self.timer = timer
    }

    func release() {
        guard users > 0 else { return }
        users -= 1
        guard users == 0 else { return }
        timer?.invalidate()
        timer = nil
        last = nil
        history = []
        totalDown = 0
        totalUp = 0
    }

    private func sample() {
        let now = Date()
        let counters = Self.readCounters()
        if let last {
            let moved = NetworkSpeedMath.delta(from: last.counters, to: counters)
            totalDown += moved.received
            totalUp += moved.sent
            history.append(NetworkSpeedMath.rate(from: last.counters, to: counters, interval: now.timeIntervalSince(last.at)))
            if history.count > Self.historyCapacity { history.removeFirst(history.count - Self.historyCapacity) }
            if history.count % 10 == 0 { address = Self.primaryAddress() }
        }
        last = (counters, now)
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    /// Counters of the real network interfaces (Wi-Fi, Ethernet, iPhone tethering).
    static func readCounters() -> [String: InterfaceCounters] {
        var result: [String: InterfaceCounters] = [:]
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return result }
        defer { freeifaddrs(list) }
        var entry = list
        while let item = entry {
            defer { entry = item.pointee.ifa_next }
            guard let address = item.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_LINK),
                  let data = item.pointee.ifa_data else { continue }
            let name = String(cString: item.pointee.ifa_name)
            guard name.hasPrefix("en") || name.hasPrefix("pdp_ip") else { continue }
            let stats = data.assumingMemoryBound(to: if_data.self).pointee
            result[name] = InterfaceCounters(received: stats.ifi_ibytes, sent: stats.ifi_obytes)
        }
        return result
    }

    /// The first Wi-Fi / Ethernet interface with an IPv4 address.
    static func primaryAddress() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        var found: [(name: String, address: String)] = []
        var entry = list
        while let item = entry {
            defer { entry = item.pointee.ifa_next }
            guard let address = item.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
                  Int32(item.pointee.ifa_flags) & IFF_UP != 0 else { continue }
            let name = String(cString: item.pointee.ifa_name)
            guard name.hasPrefix("en") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            found.append((name, String(cString: host)))
        }
        return found.sorted { $0.name < $1.name }.first.map { "\($0.name) · \($0.address)" }
    }
}

/// Network speed in the Stats tab (shown in place of the graph when the NET chip is
/// selected): download and upload speed now, a minute of both as a graph, and how much
/// moved while the tab was open. In a short area the two speeds share one line.
/// Flipped (y down).
final class NetworkPanelView: PanelCanvasView {
    private var observer: NSObjectProtocol?
    private var isActive = false
    /// What is drawn; set from the monitor, or directly by tests and previews.
    var history: [NetworkRate] = [] { didSet { needsDisplay = true } }
    var totals: (down: UInt64, up: UInt64) = (0, 0)
    var address: String?

    private let downColor = NSColor(srgbRed: 0.40, green: 0.78, blue: 1.0, alpha: 1)
    private let upColor = NSColor(srgbRed: 1.0, green: 0.8, blue: 0.35, alpha: 1)

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit { setActive(false) }

    override var isFlipped: Bool { true }

    func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        let monitor = NetworkSpeedMonitor.shared
        if active {
            observer = NotificationCenter.default.addObserver(forName: NetworkSpeedMonitor.didChange, object: monitor, queue: .main) { [weak self] _ in
                self?.pull()
            }
            monitor.retain()
            pull()
        } else {
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            monitor.release()
        }
    }

    private func pull() {
        let monitor = NetworkSpeedMonitor.shared
        totals = (monitor.totalDown, monitor.totalUp)
        address = monitor.address
        history = monitor.history
    }

    override func draw(_ dirtyRect: NSRect) {
        guard bounds.width > 260, bounds.height > 70 else { return }
        let now = history.last ?? NetworkRate()
        let half = bounds.width / 2
        let compact = bounds.height < 130
        let header: CGFloat = compact ? 22 : 52

        // Now
        for (i, entry) in [("arrow.down", "Download", now.down, downColor, totals.down), ("arrow.up", "Upload", now.up, upColor, totals.up)].enumerated() {
            let x = bounds.minX + CGFloat(i) * half
            if compact {
                PanelDrawing.drawSymbol(entry.0, in: CGRect(x: x, y: bounds.minY, width: 14, height: 16), pointSize: 10, weight: .bold, color: entry.3)
                let speed = PanelDrawing.text(NetworkSpeedMath.format(bytesPerSecond: entry.2), size: 12.5, weight: .bold, color: .white)
                speed.draw(at: CGPoint(x: x + 18, y: bounds.minY))
                PanelDrawing.draw("\(NetworkSpeedMath.format(bytes: Double(entry.4))) since opened", at: CGPoint(x: x + 26 + speed.size().width, y: bounds.minY + 3),
                                  size: 9, weight: .medium, color: NSColor.white.withAlphaComponent(0.5), align: .left, maxWidth: half - 36 - speed.size().width)
                continue
            }
            PanelDrawing.drawSymbol(entry.0, in: CGRect(x: x + 2, y: bounds.minY + 4, width: 20, height: 24), pointSize: 15, weight: .bold, color: entry.3)
            PanelDrawing.draw(NetworkSpeedMath.format(bytesPerSecond: entry.2), at: CGPoint(x: x + 28, y: bounds.minY), size: 22, weight: .bold,
                              color: .white, align: .left, maxWidth: half - 36)
            PanelDrawing.draw("\(entry.1) · \(NetworkSpeedMath.format(bytes: Double(entry.4))) since opened", at: CGPoint(x: x + 28, y: bounds.minY + 29),
                              size: 9.5, weight: .medium, color: NSColor.white.withAlphaComponent(0.5), align: .left, maxWidth: half - 36)
        }

        // Graph: the last minute, newest at the right.
        let plot = CGRect(x: bounds.minX + 2, y: bounds.minY + header, width: bounds.width - 62, height: bounds.height - header - 16)
        guard plot.height > 24 else { return }
        let peak = history.map { max($0.down, $0.up) }.max() ?? 0
        let scale = NetworkSpeedMath.scale(for: peak)
        let grid = NSBezierPath()
        grid.lineWidth = 0.5
        for step in 0 ... 2 {
            let y = (plot.maxY - plot.height * CGFloat(step) / 2).rounded() + 0.25
            grid.move(to: CGPoint(x: plot.minX, y: y)); grid.line(to: CGPoint(x: plot.maxX, y: y))
            PanelDrawing.draw(NetworkSpeedMath.format(bytes: scale * Double(step) / 2), at: CGPoint(x: plot.maxX + 6, y: y - 5.5), size: 8, weight: .medium,
                              color: NSColor.white.withAlphaComponent(0.45), align: .left)
        }
        NSColor.white.withAlphaComponent(0.12).setStroke()
        grid.stroke()
        PanelDrawing.draw("−60 s", at: CGPoint(x: plot.minX, y: plot.maxY + 2), size: 8, weight: .medium, color: NSColor.white.withAlphaComponent(0.4), align: .left)
        PanelDrawing.draw(address ?? "now", at: CGPoint(x: plot.maxX, y: plot.maxY + 2), size: 8, weight: .medium,
                          color: NSColor.white.withAlphaComponent(0.4), align: .right)
        guard history.count >= 2 else {
            PanelDrawing.draw("Measuring…", at: CGPoint(x: plot.midX, y: plot.midY - 6), size: 10, weight: .medium,
                              color: NSColor.white.withAlphaComponent(0.5), align: .center)
            return
        }
        let step = plot.width / CGFloat(NetworkSpeedMonitor.historyCapacity - 1)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: plot.insetBy(dx: 0, dy: -1)).addClip()
        for (value, color) in [({ (r: NetworkRate) in r.down }, downColor), ({ (r: NetworkRate) in r.up }, upColor)] {
            let points = history.enumerated().map { i, rate in
                CGPoint(x: plot.maxX - CGFloat(history.count - 1 - i) * step, y: plot.maxY - CGFloat(min(1, value(rate) / scale)) * plot.height)
            }
            let line = NSBezierPath()
            line.move(to: points[0])
            for point in points.dropFirst() { line.line(to: point) }
            let fill = line.copy() as! NSBezierPath
            fill.line(to: CGPoint(x: points[points.count - 1].x, y: plot.maxY))
            fill.line(to: CGPoint(x: points[0].x, y: plot.maxY))
            fill.close()
            NSGradient(starting: color.withAlphaComponent(0.3), ending: color.withAlphaComponent(0.02))?.draw(in: fill, angle: 270)
            line.lineWidth = 1.6
            line.lineJoinStyle = .round
            color.setStroke()
            line.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()
    }
}
