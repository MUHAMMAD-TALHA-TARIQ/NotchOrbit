import AppKit
import CoreBluetooth
import CoreWLAN
import IOBluetooth
import Network

/// Finds what is around for the Radar widget, and only while its tab is open:
/// Bluetooth devices (advertising ones through CoreBluetooth, connected ones through
/// IOBluetooth), Wi-Fi networks in range (CoreWLAN) and the devices this Mac has seen
/// on its own network (the system's ARP table). Nothing is sent to any of them, apart
/// from one byte to the router that brings up the Local Network prompt (see
/// `touchLocalNetwork`), and nothing is kept after the tab closes. Main thread only; the slow Wi-Fi scan and the
/// `arp` call run on a background queue.
final class RadarScanner: NSObject, CBCentralManagerDelegate {
    static let shared = RadarScanner()
    static let didChange = Notification.Name("NotchOrbit.radarDidChange")

    /// `waitingForPermission`: macOS is asking whether NotchOrbit may use Bluetooth and
    /// reports nothing until the prompt is answered.
    enum BluetoothState: Equatable { case unknown, waitingForPermission, scanning, off, denied, unavailable }

    private(set) var field = RadarField()
    private(set) var bluetooth: BluetoothState = .unknown
    /// Wi-Fi is switched off, or there is no Wi-Fi interface.
    private(set) var wifiOff = false
    /// The system returned no devices on the network at all, not even the router. macOS
    /// hands an app an empty table until it is allowed under Privacy › Local Network.
    private(set) var networkHidden = false

    private var central: CBCentralManager?
    private var timer: Timer?
    private var users = 0
    private var tick = 0
    private var surveyRunning = false
    private let queue = DispatchQueue(label: "NotchOrbit.RadarScanner", qos: .utility)

    /// CoreBluetooth ends the process if the app has no usage description (a bare
    /// debug binary without its bundle), so Bluetooth is left out there.
    private static let canUseBluetooth = Bundle.main.object(forInfoDictionaryKey: "NSBluetoothAlwaysUsageDescription") != nil

    /// One call per open Radar tab; scanning runs while at least one is open.
    func retain() {
        users += 1
        guard users == 1 else { return }
        if Self.canUseBluetooth {
            // Creating the manager is what asks for the Bluetooth permission the first time.
            central = CBCentralManager(delegate: self, queue: .main)
            bluetooth = Self.initialState(authorization: CBCentralManager.authorization)
            if Debug.enabled { debugLog("[debug] radar: started; bluetooth authorization", CBCentralManager.authorization.rawValue) }
        } else {
            bluetooth = .unavailable
        }
        touchLocalNetwork()
        tick = 0
        let timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.step() }
        timer.tolerance = 0.5
        self.timer = timer
        step()
    }

    func release() {
        guard users > 0 else { return }
        users -= 1
        guard users == 0 else { return }
        timer?.invalidate()
        timer = nil
        if central?.state == .poweredOn { central?.stopScan() }
        central = nil
        bluetooth = .unknown
        networkHidden = false
        field.clear()
    }

    /// Every 2 s: connected Bluetooth devices and stale entries. Every 16 s: Wi-Fi and the network.
    private func step() {
        let now = Date()
        if Self.canUseBluetooth, bluetooth == .scanning { connectedBluetooth(at: now) }
        field.prune(olderThan: 20, at: now)
        if tick % 8 == 0 { survey() }
        if Debug.enabled, tick % 4 == 0 { debugLog("[debug] radar: on the dial", RadarDevice.Kind.allCases.map { "\($0) \(field.count($0))" }, "bluetooth:", bluetooth) }
        tick += 1
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    // MARK: Bluetooth

    /// What to show before CoreBluetooth has reported a state.
    static func initialState(authorization: CBManagerAuthorization) -> BluetoothState {
        switch authorization {
        case .notDetermined:        return .waitingForPermission
        case .denied, .restricted:  return .denied
        default:                    return .unknown
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            bluetooth = .scanning
            central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        case .poweredOff:    bluetooth = .off
        case .unauthorized:  bluetooth = .denied
        case .unsupported:   bluetooth = .unavailable
        default:             bluetooth = Self.initialState(authorization: CBCentralManager.authorization)
        }
        if Debug.enabled { debugLog("[debug] radar: bluetooth state", central.state.rawValue, "authorization", CBCentralManager.authorization.rawValue, "->", bluetooth) }
        if bluetooth != .scanning {
            let now = Date()
            field.replace(kind: .bluetooth, with: [], at: now)
        }
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let rssi = RSSI.doubleValue
        guard users > 0, rssi < 0, rssi > -110 else { return }   // 127 means "not available"
        let name = peripheral.name ?? advertisementData[CBAdvertisementDataLocalNameKey] as? String
        var details = [RadarDetail("Status", "Advertising nearby")]
        if let data = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data, data.count >= 2 {
            let company = UInt16(data[data.startIndex]) | UInt16(data[data.startIndex + 1]) << 8
            details.append(RadarDetail("Maker", RadarMath.bluetoothMaker(companyID: company) ?? String(format: "Company 0x%04X", company)))
        }
        if let connectable = advertisementData[CBAdvertisementDataIsConnectable] as? Bool {
            details.append(RadarDetail("Accepts connections", connectable ? "Yes" : "No"))
        }
        if let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID], !services.isEmpty {
            details.append(RadarDetail("Services", services.prefix(3).map(\.uuidString).joined(separator: ", ")))
        }
        details.append(RadarDetail("Identifier", peripheral.identifier.uuidString))
        field.sighted(id: "bt:" + peripheral.identifier.uuidString, kind: .bluetooth, name: name, rssi: rssi, details: details, at: Date())
    }

    /// Paired devices that are connected now (keyboards, headphones): they often don't advertise.
    private func connectedBluetooth(at now: Date) {
        for case let device as IOBluetoothDevice in IOBluetoothDevice.pairedDevices() ?? [] where device.isConnected() {
            guard let address = device.addressString else { continue }
            let raw = Double(device.rawRSSI())
            field.sighted(id: "bt:" + address, kind: .bluetooth, name: device.name, rssi: raw < 0 && raw > -110 ? raw : -45,
                          details: [RadarDetail("Status", "Connected to this Mac"), RadarDetail("Address", address.uppercased())], at: now)
        }
    }

    // MARK: Wi-Fi and the network

    private func survey() {
        guard !surveyRunning else { return }
        surveyRunning = true
        queue.async { [weak self] in
            let interface = CWWiFiClient.shared().interface()
            let wifiOff = interface?.powerOn() != true
            var networks: [RadarSighting] = []
            if let interface, !wifiOff {
                // A fresh scan takes a few seconds; fall back to the system's last one.
                let found = (try? interface.scanForNetworks(withSSID: nil)) ?? interface.cachedScanResults() ?? []
                var strongest: [String: RadarSighting] = [:]
                for (index, network) in found.enumerated() {
                    // Without the Location permission macOS hides names and addresses.
                    let id = "wifi:" + (network.ssid ?? network.bssid ?? "ch\(network.wlanChannel?.channelNumber ?? 0)#\(index)")
                    let rssi = Double(network.rssiValue)
                    if let known = strongest[id], (known.rssi ?? -200) >= rssi { continue }
                    strongest[id] = RadarSighting(id, network.ssid, rssi, details: Self.details(of: network))
                }
                networks = Array(strongest.values)
            }
            let hosts = RadarMath.parseARP(Self.run("/usr/sbin/arp", ["-an"]) ?? "")
            DispatchQueue.main.async {
                guard let self else { return }
                self.surveyRunning = false
                guard self.users > 0 else { return }
                let now = Date()
                if Debug.enabled { debugLog("[debug] radar: survey found", networks.count, "Wi-Fi networks,", hosts.count, "network devices; Wi-Fi off:", wifiOff) }
                self.wifiOff = wifiOff
                self.networkHidden = hosts.isEmpty && !wifiOff && !networks.isEmpty
                self.field.replace(kind: .wifi, with: networks, at: now)
                self.field.replace(kind: .network, with: hosts.map { host in
                    var details = [RadarDetail("IP address", host.ip), RadarDetail("Hardware address", host.mac.uppercased())]
                    if RadarMath.isPrivateAddress(mac: host.mac) { details.append(RadarDetail("Address type", "Private (randomised)")) }
                    if let interface = host.interface { details.append(RadarDetail("Reached through", interface)) }
                    return RadarSighting("net:" + host.mac, host.ip, nil, details: details)
                }, at: now)
                NotificationCenter.default.post(name: Self.didChange, object: self)
            }
        }
    }

    /// macOS only shows an app the devices on the network once it is allowed under
    /// Privacy › Local Network, and only offers that choice after the app itself has
    /// reached for the network. One empty datagram to the router's discard port does
    /// that; asking the system for its table (the `arp` call) does not.
    private func touchLocalNetwork() {
        queue.async {
            guard let route = Self.run("/sbin/route", ["-n", "get", "default"]),
                  let gateway = RadarMath.gateway(inRoute: route) else { return }
            let connection = NWConnection(host: NWEndpoint.Host(gateway), port: 9, using: .udp)
            connection.start(queue: self.queue)
            connection.send(content: Data([0]), completion: .contentProcessed { _ in connection.cancel() })
            self.queue.asyncAfter(deadline: .now() + 3) { connection.cancel() }
        }
    }

    private static func details(of network: CWNetwork) -> [RadarDetail] {
        var details: [RadarDetail] = []
        if let channel = network.wlanChannel {
            let band: String
            switch channel.channelBand {
            case .band2GHz: band = "2.4 GHz"
            case .band5GHz: band = "5 GHz"
            case .band6GHz: band = "6 GHz"
            default:        band = "unknown band"
            }
            details.append(RadarDetail("Channel", "\(channel.channelNumber) (\(band))"))
        }
        let securities: [(CWSecurity, String)] = [
            (.wpa3Personal, "WPA3 Personal"), (.wpa3Enterprise, "WPA3 Enterprise"), (.wpa3Transition, "WPA2/WPA3"),
            (.wpa2Personal, "WPA2 Personal"), (.wpa2Enterprise, "WPA2 Enterprise"), (.wpaPersonalMixed, "WPA/WPA2"),
            (.wpaPersonal, "WPA Personal"), (.wpaEnterprise, "WPA Enterprise"), (.dynamicWEP, "WEP"), (.WEP, "WEP"),
            (.OWE, "Enhanced Open"), (.none, "Open (no password)"),
        ]
        if let security = securities.first(where: { network.supportsSecurity($0.0) }) {
            details.append(RadarDetail("Security", security.1))
        }
        if network.noiseMeasurement != 0 { details.append(RadarDetail("Noise", "\(network.noiseMeasurement) dBm")) }
        if let bssid = network.bssid { details.append(RadarDetail("Access point", bssid.uppercased())) }
        if network.ibss { details.append(RadarDetail("Kind", "Computer-to-computer")) }
        return details
    }

    private static func run(_ path: String, _ arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(data: data, encoding: .utf8)
    }
}
