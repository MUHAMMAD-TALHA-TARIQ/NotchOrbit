import XCTest
@testable import NotchOrbit

final class RadarTests: XCTestCase {
    private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)

    func testStrongerSignalsSitCloserToTheCentre() {
        XCTAssertLessThan(RadarMath.distance(rssi: -45), RadarMath.distance(rssi: -70))
        XCTAssertLessThan(RadarMath.distance(rssi: -70), RadarMath.distance(rssi: -90))
        XCTAssertEqual(RadarMath.distance(rssi: -120), 1)
        XCTAssertEqual(RadarMath.distance(rssi: -10), 0.08, "never on top of the centre dot")
        XCTAssertEqual(RadarMath.distance(rssi: -65), 0.5, accuracy: 0.001)
    }

    func testADeviceKeepsItsDirectionAndStaysOnTheDial() {
        XCTAssertEqual(RadarMath.angle(id: "bt:AA"), RadarMath.angle(id: "bt:AA"))
        XCTAssertNotEqual(RadarMath.angle(id: "bt:AA"), RadarMath.angle(id: "bt:AB"))
        // Fixed across launches (FNV-1a of "a" is 0xaf63dc4c8601ec8c).
        XCTAssertEqual(RadarMath.angle(id: "a"), Double(0xaf63dc4c8601ec8c as UInt64 % 3600) / 3600 * 2 * .pi, accuracy: 1e-9)
        for (i, rssi) in [-30.0, -60, -99, nil].enumerated() {
            let p = RadarMath.position(of: RadarDevice(id: "d\(i)", kind: .bluetooth, name: "x", rssi: rssi, lastSeen: t0))
            XCTAssertLessThanOrEqual((p.x * p.x + p.y * p.y).squareRoot(), 1.0001)
        }
        let host = RadarMath.position(of: RadarDevice(id: "net:1", kind: .network, name: "x", rssi: nil, lastSeen: t0))
        XCTAssertEqual((host.x * host.x + host.y * host.y).squareRoot(), RadarMath.networkRing, accuracy: 0.0001)
    }

    func testSightingsMergeSmoothAndKeepTheBestName() {
        var field = RadarField()
        field.sighted(id: "bt:1", kind: .bluetooth, name: nil, rssi: -60, at: t0)
        XCTAssertEqual(field.devices["bt:1"]?.name, "Bluetooth device")
        field.sighted(id: "bt:1", kind: .bluetooth, name: "Headphones", rssi: -80, at: t0.addingTimeInterval(1))
        field.sighted(id: "bt:1", kind: .bluetooth, name: nil, rssi: nil, at: t0.addingTimeInterval(2))
        let device = field.devices["bt:1"]
        XCTAssertEqual(device?.name, "Headphones")
        XCTAssertEqual(device?.rssi ?? 0, -66, accuracy: 0.001, "one jumpy reading moves it part of the way")
        XCTAssertEqual(device?.lastSeen, t0.addingTimeInterval(2))
        XCTAssertEqual(field.devices.count, 1)
    }

    func testOldSightingsAreForgottenAndAScanReplacesItsKind() {
        var field = RadarField()
        field.sighted(id: "bt:old", kind: .bluetooth, name: "Old", rssi: -50, at: t0)
        field.sighted(id: "bt:new", kind: .bluetooth, name: "New", rssi: -50, at: t0.addingTimeInterval(15))
        field.replace(kind: .wifi, with: [RadarSighting("wifi:Home", "Home", -40), RadarSighting("wifi:Cafe", "Cafe", -80)], at: t0)
        field.replace(kind: .wifi, with: [RadarSighting("wifi:Home", "Home", -40)], at: t0.addingTimeInterval(16))
        XCTAssertEqual(field.count(.wifi), 1)
        XCTAssertEqual(field.count(.bluetooth), 2, "a Wi-Fi scan leaves the other kinds alone")
        field.prune(olderThan: 20, at: t0.addingTimeInterval(21))
        XCTAssertEqual(Set(field.devices.keys), ["bt:new", "wifi:Home"])
        field.clear()
        XCTAssertTrue(field.devices.isEmpty)
    }

    func testNearestFirstPutsStrengthThenNamesFirst() {
        var field = RadarField()
        field.sighted(id: "net:b", kind: .network, name: "192.168.1.9", rssi: nil, at: t0)
        field.sighted(id: "bt:far", kind: .bluetooth, name: "Far", rssi: -88, at: t0)
        field.sighted(id: "bt:anon", kind: .bluetooth, name: nil, rssi: -50, at: t0)
        field.sighted(id: "net:a", kind: .network, name: nil, rssi: nil, at: t0)
        field.sighted(id: "wifi:near", kind: .wifi, name: "Home", rssi: -41, at: t0)
        XCTAssertEqual(field.nearestFirst.map(\.id), ["wifi:near", "bt:anon", "bt:far", "net:b", "net:a"])
    }

    func testARPTableKeepsRealHostsOnce() {
        let output = """
        ? (192.168.1.1) at a4:83:e7:1:2:3 on en0 ifscope [ethernet]
        ? (192.168.1.7) at (incomplete) on en0 ifscope [ethernet]
        ? (192.168.1.23) at 3C:22:FB:aa:bb:cc on en0 ifscope [ethernet]
        ? (192.168.1.24) at 3c:22:fb:aa:bb:cc on en0 ifscope [ethernet]
        ? (192.168.1.255) at ff:ff:ff:ff:ff:ff on en0 ifscope [ethernet]
        ? (224.0.0.251) at 1:0:5e:0:0:fb on en0 ifscope permanent [ethernet]
        garbage line
        """
        let hosts = RadarMath.parseARP(output)
        XCTAssertEqual(hosts.map(\.ip), ["192.168.1.1", "192.168.1.23"])
        XCTAssertEqual(hosts.map(\.mac), ["a4:83:e7:1:2:3", "3c:22:fb:aa:bb:cc"])
        XCTAssertTrue(RadarMath.parseARP("").isEmpty)
    }

    func testAnUnansweredBluetoothPromptIsExplainedInsteadOfAnEmptyDial() {
        XCTAssertEqual(RadarScanner.initialState(authorization: .notDetermined), .waitingForPermission)
        XCTAssertEqual(RadarScanner.initialState(authorization: .denied), .denied)
        XCTAssertEqual(RadarScanner.initialState(authorization: .allowedAlways), .unknown)
        let notes = RadarPanelView.notes(bluetooth: .waitingForPermission, wifiOff: false, wifiNamesHidden: false)
        XCTAssertEqual(notes.count, 1)
        XCTAssertTrue(notes[0].contains("Bluetooth"))
    }

    func testGatewayIsReadFromTheRoute() {
        XCTAssertEqual(RadarMath.gateway(inRoute: "   route to: default\ndestination: default\n    gateway: 192.168.1.1\n  interface: en0\n"), "192.168.1.1")
        XCTAssertNil(RadarMath.gateway(inRoute: "route: writing to routing socket: not in table"))
    }

    func testNotesSayWhatIsMissing() {
        XCTAssertEqual(RadarPanelView.notes(bluetooth: .scanning, wifiOff: false, wifiNamesHidden: false), [])
        XCTAssertEqual(RadarPanelView.notes(bluetooth: .off, wifiOff: true, wifiNamesHidden: true), ["Bluetooth is off.", "Wi-Fi is off."])
        XCTAssertEqual(RadarPanelView.notes(bluetooth: .denied, wifiOff: false, wifiNamesHidden: true).count, 2)
        XCTAssertEqual(RadarPanelView.notes(bluetooth: .scanning, wifiOff: false, networkHidden: true, wifiNamesHidden: false),
                       ["Allow Local Network for NotchOrbit to see devices on your network."])
        XCTAssertEqual(RadarPanelView.notes(bluetooth: .scanning, wifiOff: true, networkHidden: true, wifiNamesHidden: false), ["Wi-Fi is off."])
    }

    func testDialFitsAndTheTabIsAWidget() {
        let bounds = CGRect(x: 0, y: 44, width: 468, height: 196)
        let dial = RadarPanelView.dial(in: bounds)
        XCTAssertTrue(bounds.contains(dial))
        XCTAssertEqual(dial.width, dial.height)
        XCTAssertEqual(StatsPanelView.preferredHeight(tab: .radar, faceEnabled: false, maximized: false), 290)
        XCTAssertEqual(StatsPanelView.tabs(widgets: [.radar], weatherEnabled: false), [.radar])
        XCTAssertTrue(PanelWidget.radar.isTab)
    }

    // MARK: Filter and details

    private func sampleField() -> RadarField {
        var field = RadarField()
        field.sighted(id: "bt:1", kind: .bluetooth, name: "Headphones", rssi: -45, at: t0)
        field.sighted(id: "bt:2", kind: .bluetooth, name: nil, rssi: -80, at: t0)
        field.replace(kind: .wifi, with: [RadarSighting("wifi:Home", "Home", -50, details: [RadarDetail("Channel", "36 (5 GHz)")])], at: t0)
        field.replace(kind: .network, with: [RadarSighting("net:a", "192.168.1.1", nil)], at: t0)
        return field
    }

    func testFilterHidesKindsFromTheList() {
        let field = sampleField()
        XCTAssertEqual(field.nearestFirst(hiding: []).map(\.id), ["bt:1", "wifi:Home", "bt:2", "net:a"])
        XCTAssertEqual(field.nearestFirst(hiding: [.bluetooth]).map(\.id), ["wifi:Home", "net:a"])
        XCTAssertTrue(field.nearestFirst(hiding: Set(RadarDevice.Kind.allCases)).isEmpty)
        XCTAssertEqual(field.count(.bluetooth), 2, "the counts still show what was found")
    }

    func testClicksLandOnFilterRowsBlipsAndBack() {
        let bounds = CGRect(x: 0, y: 44, width: 468, height: 236)   // the Radar tab's content area
        let devices = sampleField().nearestFirst
        let layout = RadarPanelView.layout(in: bounds, notes: 1, details: false)
        func mid(_ rect: CGRect) -> CGPoint { CGPoint(x: rect.midX, y: rect.midY) }
        func target(_ point: CGPoint, details: Bool = false) -> RadarPanelView.Target? {
            RadarPanelView.target(at: point, in: bounds, notes: 1, devices: devices, details: details)
        }
        XCTAssertEqual(layout.legend.map(\.kind), [.bluetooth, .wifi, .network])
        XCTAssertEqual(target(mid(layout.legend[1].rect)), .filter(.wifi))
        XCTAssertEqual(target(mid(layout.rows[0])), .device("bt:1"))
        XCTAssertEqual(target(mid(layout.rows[3])), .device("net:a"))
        XCTAssertNil(target(mid(layout.rows[4])), "an empty row is not a device")
        XCTAssertEqual(target(RadarPanelView.blipPoint(of: devices[2], dial: layout.dial)), .device("bt:2"))
        XCTAssertNil(target(CGPoint(x: layout.dial.midX, y: layout.dial.midY)))
        // Rows stop above the note line and inside the view.
        XCTAssertLessThanOrEqual(layout.rows.last?.maxY ?? 0, bounds.maxY - 14)

        let details = RadarPanelView.layout(in: bounds, notes: 1, details: true)
        XCTAssertEqual(target(mid(details.back), details: true), .back)
        XCTAssertEqual(target(CGPoint(x: details.dial.midX, y: details.dial.midY), details: true), .back)
        XCTAssertNil(target(mid(details.rows[2]), details: true), "detail lines are not clickable")
        XCTAssertEqual(target(mid(details.legend[0].rect), details: true), .filter(.bluetooth))
        XCTAssertGreaterThan(details.rows.first?.minY ?? 0, details.back.maxY)
        XCTAssertGreaterThanOrEqual(details.rows.count, 10, "room for every line a Bluetooth device can have")
    }

    func testSelectingFollowsTheDeviceAndFilteringItsKindClosesTheDetails() {
        let view = RadarPanelView(frame: CGRect(x: 0, y: 0, width: 468, height: 196))
        var field = sampleField()
        view.field = field
        view.select("wifi:Home")
        XCTAssertEqual(view.selected?.name, "Home")
        field.sighted(id: "wifi:Home", kind: .wifi, name: "Home", rssi: -90, at: t0.addingTimeInterval(1))
        view.field = field
        XCTAssertEqual(view.selected?.rssi ?? 0, -62, accuracy: 0.001, "details stay live")
        field.replace(kind: .wifi, with: [], at: t0.addingTimeInterval(2))
        view.field = field
        XCTAssertEqual(view.selected?.id, "wifi:Home", "details stay up after it drops out of range")

        view.toggleFilter(.bluetooth)
        XCTAssertNotNil(view.selected)
        view.toggleFilter(.wifi)
        XCTAssertNil(view.selected)
        XCTAssertEqual(view.hiddenKinds, [.bluetooth, .wifi])
        view.toggleFilter(.wifi)
        XCTAssertEqual(view.hiddenKinds, [.bluetooth])
        view.select("nope")
        XCTAssertNil(view.selected)
    }

    func testDetailRows() {
        let field = sampleField()
        let wifi = field.devices["wifi:Home"]!.detailRows(at: t0.addingTimeInterval(125))
        XCTAssertEqual(wifi, [RadarDetail("Type", "Wi-Fi network"), RadarDetail("Signal", "-50 dBm · excellent"),
                              RadarDetail("Channel", "36 (5 GHz)"), RadarDetail("On the radar for", "2 min"),
                              RadarDetail("Last seen", "2 min ago")])
        let bluetooth = field.devices["bt:2"]!.detailRows(at: t0)
        XCTAssertEqual(bluetooth.map(\.label), ["Type", "Signal", "Distance", "On the radar for", "Last seen"])
        XCTAssertEqual(bluetooth[1].value, "-80 dBm · fair")
        XCTAssertEqual(bluetooth.last?.value, "just now")
        XCTAssertEqual(field.devices["net:a"]!.detailRows(at: t0).map(\.label), ["Type", "On the radar for", "Last seen"])
    }

    func testDetailHelpers() {
        XCTAssertEqual(RadarMath.quality(rssi: -40), "excellent")
        XCTAssertEqual(RadarMath.quality(rssi: -60), "good")
        XCTAssertEqual(RadarMath.quality(rssi: -95), "weak")
        XCTAssertEqual(RadarMath.roughDistance(rssi: -59), "about 1 m (rough)")
        XCTAssertEqual(RadarMath.roughDistance(rssi: -84), "about 10 m (rough)")
        XCTAssertEqual(RadarMath.roughDistance(rssi: -40), "about 20 cm (rough)")
        XCTAssertEqual(RadarMath.span(59.4), "59 s")
        XCTAssertEqual(RadarMath.span(7300), "2 h")
        XCTAssertTrue(RadarMath.isPrivateAddress(mac: "da:a1:19:0:1:2"))
        XCTAssertFalse(RadarMath.isPrivateAddress(mac: "a4:83:e7:1:2:3"))
        XCTAssertFalse(RadarMath.isPrivateAddress(mac: "junk"))
        XCTAssertEqual(RadarMath.bluetoothMaker(companyID: 0x004C), "Apple")
        XCTAssertNil(RadarMath.bluetoothMaker(companyID: 0xFFFF))
        XCTAssertEqual(RadarMath.parseARP("? (192.168.1.1) at a4:83:e7:1:2:3 on en0 ifscope [ethernet]").first?.interface, "en0")
    }
}
