import Foundation

/// One line of a device's details: "Channel" / "36 (5 GHz)".
struct RadarDetail: Equatable {
    let label: String
    let value: String

    init(_ label: String, _ value: String) {
        self.label = label
        self.value = value
    }
}

/// One report of a device from a scan.
struct RadarSighting {
    let id: String
    var name: String?
    var rssi: Double?
    /// What the source knows about it; `nil` keeps what was known before.
    var details: [RadarDetail]?

    init(_ id: String, _ name: String?, _ rssi: Double?, details: [RadarDetail]? = nil) {
        self.id = id
        self.name = name
        self.rssi = rssi
        self.details = details
    }
}

/// Something the Radar widget found nearby.
struct RadarDevice: Equatable, Identifiable {
    enum Kind: Int, CaseIterable {
        /// A Bluetooth device in range (advertising, or connected to this Mac).
        case bluetooth
        /// A Wi-Fi network (access point or hotspot) in range.
        case wifi
        /// A device on the network this Mac is connected to.
        case network

        var title: String {
            switch self {
            case .bluetooth: return "Bluetooth"
            case .wifi:      return "Wi-Fi networks"
            case .network:   return "On this network"
            }
        }

        /// For one device, in its details.
        var singular: String {
            switch self {
            case .bluetooth: return "Bluetooth device"
            case .wifi:      return "Wi-Fi network"
            case .network:   return "Device on this network"
            }
        }
    }

    let id: String
    var kind: Kind
    var name: String
    /// Signal strength in dBm, smoothed. `nil` when the source has none (devices on the network).
    var rssi: Double?
    var lastSeen: Date
    var firstSeen: Date?
    /// What its source reported (address, channel, security, …).
    var details: [RadarDetail] = []

    /// Everything the details view lists, top to bottom.
    func detailRows(at now: Date) -> [RadarDetail] {
        var rows = [RadarDetail("Type", kind.singular)]
        if let rssi {
            rows.append(RadarDetail("Signal", "\(Int(rssi.rounded())) dBm · \(RadarMath.quality(rssi: rssi))"))
            if kind == .bluetooth { rows.append(RadarDetail("Distance", RadarMath.roughDistance(rssi: rssi))) }
        }
        rows += details
        if let firstSeen { rows.append(RadarDetail("On the radar for", RadarMath.span(now.timeIntervalSince(firstSeen)))) }
        let age = now.timeIntervalSince(lastSeen)
        rows.append(RadarDetail("Last seen", age < 5 ? "just now" : RadarMath.span(age) + " ago"))
        return rows
    }
}

/// The devices on the radar: merges sightings, smooths signal strength and forgets
/// what has not been seen for a while.
struct RadarField: Equatable {
    /// Share of a new reading in the smoothed strength; raw RSSI jumps by several dB.
    static let smoothing = 0.3

    private(set) var devices: [String: RadarDevice] = [:]

    mutating func sighted(id: String, kind: RadarDevice.Kind, name: String?, rssi: Double?, details: [RadarDetail]? = nil, at now: Date) {
        if var known = devices[id] {
            if let name, !name.isEmpty { known.name = name }
            if let details { known.details = details }
            if let rssi { known.rssi = known.rssi.map { $0 + (rssi - $0) * Self.smoothing } ?? rssi }
            known.lastSeen = now
            devices[id] = known
        } else {
            devices[id] = RadarDevice(id: id, kind: kind, name: name.flatMap { $0.isEmpty ? nil : $0 } ?? Self.fallbackName(kind),
                                      rssi: rssi, lastSeen: now, firstSeen: now, details: details ?? [])
        }
    }

    /// Replaces everything of one kind with a complete list (a Wi-Fi scan, the network table).
    mutating func replace(kind: RadarDevice.Kind, with found: [RadarSighting], at now: Date) {
        let ids = Set(found.map(\.id))
        devices = devices.filter { $0.value.kind != kind || ids.contains($0.key) }
        for entry in found { sighted(id: entry.id, kind: kind, name: entry.name, rssi: entry.rssi, details: entry.details, at: now) }
    }

    mutating func prune(olderThan age: TimeInterval, at now: Date) {
        devices = devices.filter { now.timeIntervalSince($0.value.lastSeen) <= age }
    }

    mutating func clear() { devices = [:] }

    func count(_ kind: RadarDevice.Kind) -> Int { devices.values.filter { $0.kind == kind }.count }

    /// Nearest first: by signal strength, then devices without one, named before unnamed.
    var nearestFirst: [RadarDevice] { nearestFirst(hiding: []) }

    /// The same, without the kinds that are filtered out.
    func nearestFirst(hiding hidden: Set<RadarDevice.Kind>) -> [RadarDevice] {
        devices.values.filter { !hidden.contains($0.kind) }.sorted { a, b in
            let (ra, rb) = (a.rssi ?? -200, b.rssi ?? -200)
            if ra != rb { return ra > rb }
            let (na, nb) = (Self.isNamed(a), Self.isNamed(b))
            if na != nb { return na }
            return a.id < b.id
        }
    }

    static func fallbackName(_ kind: RadarDevice.Kind) -> String {
        switch kind {
        case .bluetooth: return "Bluetooth device"
        case .wifi:      return "Hidden network"
        case .network:   return "Network device"
        }
    }

    static func isNamed(_ device: RadarDevice) -> Bool { device.name != fallbackName(device.kind) }
}

/// Where a device goes on the dial. Radios report how strong a signal is, not where it
/// comes from: the distance from the centre is the strength, and the direction is only
/// a fixed slot per device so blips stay put and don't pile up.
enum RadarMath {
    /// 0 (at the centre, very strong) to 1 (the rim, barely heard), from dBm.
    static func distance(rssi: Double) -> Double {
        let (near, far) = (-35.0, -95.0)
        return min(1, max(0.08, (near - rssi) / (near - far)))
    }

    /// Devices on the network have no strength: they sit on one ring.
    static let networkRing = 0.62

    /// A direction in radians that is the same for an id on every launch (FNV-1a;
    /// Swift's own hashing is seeded per process).
    static func angle(id: String) -> Double {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in id.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return Double(hash % 3600) / 3600 * 2 * .pi
    }

    /// Offset from the dial's centre, as a share of its radius (x right, y down).
    static func position(of device: RadarDevice) -> (x: Double, y: Double) {
        let d = device.rssi.map(distance(rssi:)) ?? networkRing
        let a = angle(id: device.id)
        return (cos(a) * d, sin(a) * d)
    }

    /// A word for a signal strength.
    static func quality(rssi: Double) -> String {
        switch rssi {
        case (-50)...:        return "excellent"
        case (-65) ..< (-50): return "good"
        case (-80) ..< (-65): return "fair"
        default:              return "weak"
        }
    }

    /// A very rough distance for a Bluetooth signal (free-space model, −59 dBm at one
    /// metre). Walls, bodies and the sender's power move it a lot, hence the "about".
    static func roughDistance(rssi: Double) -> String {
        let metres = pow(10, (-59 - rssi) / 25)
        if metres < 1 { return "about \(max(10, Int((metres * 10).rounded()) * 10)) cm (rough)" }
        return "about \(Int(metres.rounded())) m (rough)"
    }

    /// "40 s", "3 min", "2 h".
    static func span(_ seconds: TimeInterval) -> String {
        let s = Int(max(0, seconds).rounded())
        if s < 60 { return "\(s) s" }
        if s < 3600 { return "\(s / 60) min" }
        return "\(s / 3600) h"
    }

    /// A hardware address a device made up for this network (the "locally administered"
    /// bit), as phones do with Private Wi-Fi Address, instead of the one from the factory.
    static func isPrivateAddress(mac: String) -> Bool {
        guard let first = mac.split(separator: ":").first, let octet = UInt8(first, radix: 16) else { return false }
        return octet & 0x02 != 0
    }

    /// Who registered a Bluetooth company identifier, for the common ones.
    static func bluetoothMaker(companyID: UInt16) -> String? {
        [0x004C: "Apple", 0x0006: "Microsoft", 0x0075: "Samsung", 0x00E0: "Google", 0x0087: "Garmin",
         0x009E: "Bose", 0x012D: "Sony"][companyID]
    }

    /// The router's address in `route -n get default` output ("    gateway: 192.168.1.1").
    static func gateway(inRoute output: String) -> String? {
        for line in output.split(separator: "\n") {
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2, parts[0] == "gateway", !parts[1].isEmpty { return parts[1] }
        }
        return nil
    }

    /// Hosts in `arp -an` output: "? (192.168.1.7) at a4:83:e7:1:2:3 on en0 ifscope [ethernet]".
    /// Entries without an address yet, broadcast and multicast are left out.
    static func parseARP(_ output: String) -> [(ip: String, mac: String, interface: String?)] {
        var seen = Set<String>()
        return output.split(separator: "\n").compactMap { line in
            guard let open = line.firstIndex(of: "("), let close = line.firstIndex(of: ")"), open < close else { return nil }
            let ip = String(line[line.index(after: open) ..< close])
            let words = line[close...].split(separator: " ")
            guard words.count >= 3, words[1] == "at" else { return nil }
            let mac = String(words[2]).lowercased()
            guard mac.contains(":"), mac != "ff:ff:ff:ff:ff:ff", !mac.hasPrefix("1:0:5e"), !mac.hasPrefix("01:00:5e"),
                  !mac.hasPrefix("33:33"), !ip.hasPrefix("224."), !ip.hasPrefix("239."), !ip.hasSuffix(".255"),
                  seen.insert(mac).inserted else { return nil }
            let interface = words.firstIndex(of: "on").flatMap { $0 + 1 < words.endIndex ? String(words[$0 + 1]) : nil }
            return (ip, mac, interface)
        }
    }
}
