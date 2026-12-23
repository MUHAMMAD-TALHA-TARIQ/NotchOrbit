import XCTest
@testable import NotchOrbit

/// The Colour Picker widget and network speed in the Stats tab.
final class CoolWidgetTests: XCTestCase {
    // MARK: Colours

    func testColourNotations() {
        let orange = PickedColor(red: 255, green: 128, blue: 0)
        XCTAssertEqual(orange.hex, "#FF8000")
        XCTAssertEqual(orange.rgb, "rgb(255, 128, 0)")
        XCTAssertEqual(orange.hsl, "hsl(30, 100%, 50%)")
        XCTAssertEqual(PickedColor(red: 0, green: 0, blue: 0).hsl, "hsl(0, 0%, 0%)")
        XCTAssertEqual(PickedColor(red: 255, green: 255, blue: 255).hsl, "hsl(0, 0%, 100%)")
        XCTAssertEqual(PickedColor(red: 64, green: 128, blue: 191).hsl, "hsl(210, 50%, 50%)")
        XCTAssertEqual(PickedColor(red: 300, green: -4, blue: 12).hex, "#FF000C")
        XCTAssertEqual(PickedColor(hex: "#ff8000"), orange)
        XCTAssertEqual(PickedColor(hex: "FF8000"), orange)
        XCTAssertNil(PickedColor(hex: "#12"))
        XCTAssertNil(PickedColor(hex: "#GGGGGG"))
        XCTAssertEqual(PickedColor(NSColor(srgbRed: 1, green: 0.5, blue: 0, alpha: 1)), orange)
        XCTAssertTrue(PickedColor(red: 250, green: 250, blue: 200).isLight)
        XCTAssertFalse(PickedColor(red: 20, green: 30, blue: 90).isLight)
    }

    func testSwatchesAreNewestFirstWithoutRepeatsAndSurviveARelaunch() throws {
        let suite = "NotchOrbitTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let center = ColorPickerCenter(defaults: defaults)
        XCTAssertTrue(center.history.colors.isEmpty)
        center.select(PickedColor(red: 1, green: 2, blue: 3))
        center.select(PickedColor(red: 9, green: 9, blue: 9))
        center.select(PickedColor(red: 1, green: 2, blue: 3))
        XCTAssertEqual(center.history.hexes, ["#010203", "#090909"])
        XCTAssertEqual(ColorPickerCenter(defaults: defaults).history.hexes, ["#010203", "#090909"])
        center.clear()
        XCTAssertTrue(ColorPickerCenter(defaults: defaults).history.colors.isEmpty)

        var history = ColorHistory()
        for i in 0 ..< 30 { history.add(PickedColor(red: i, green: 0, blue: 0)) }
        XCTAssertEqual(history.colors.count, ColorHistory.capacity)
        XCTAssertEqual(history.colors.first?.red, 29)
        XCTAssertEqual(ColorHistory(hexes: ["#000001", "junk", "#000002"]).hexes, ["#000001", "#000002"])
    }

    func testColourTabClickTargets() {
        let bounds = CGRect(x: 0, y: 44, width: 468, height: 146)
        let layout = ColorPanelView.layout(in: bounds, swatches: 14)
        func mid(_ rect: CGRect) -> CGPoint { CGPoint(x: rect.midX, y: rect.midY) }
        XCTAssertEqual(ColorPanelView.target(at: mid(layout.pick), in: bounds, swatches: 14), .pick)
        XCTAssertEqual(ColorPanelView.target(at: mid(layout.values[2]), in: bounds, swatches: 14), .copy(2))
        XCTAssertEqual(ColorPanelView.target(at: mid(layout.swatches[3]), in: bounds, swatches: 14), .swatch(3))
        XCTAssertEqual(ColorPanelView.target(at: mid(layout.clear), in: bounds, swatches: 14), .clear)
        XCTAssertNil(ColorPanelView.target(at: mid(layout.values[0]), in: bounds, swatches: 0), "nothing to copy yet")
        XCTAssertNil(ColorPanelView.target(at: mid(layout.clear), in: bounds, swatches: 0))
        // Swatches stop before the Clear button and stay inside the view.
        XCTAssertLessThanOrEqual(layout.swatches.last?.maxX ?? 0, layout.clear.minX)
        for rect in layout.values + layout.swatches + [layout.pick, layout.preview] { XCTAssertTrue(bounds.contains(rect)) }
        XCTAssertFalse(layout.values[2].intersects(layout.swatches[0]))
    }

    // MARK: Network

    func testTrafficBetweenReadingsSurvivesACounterWrap() {
        let old = ["en0": InterfaceCounters(received: 1_000, sent: 500), "en5": InterfaceCounters(received: UInt32.max - 99, sent: 0)]
        let new = ["en0": InterfaceCounters(received: 3_000, sent: 700), "en5": InterfaceCounters(received: 100, sent: 0),
                   "en9": InterfaceCounters(received: 9_999_999, sent: 9_999_999)]
        let moved = NetworkSpeedMath.delta(from: old, to: new)
        XCTAssertEqual(moved.received, 2_000 + 200)
        XCTAssertEqual(moved.sent, 200, "an interface that just appeared is not counted as traffic")
        XCTAssertEqual(NetworkSpeedMath.rate(from: old, to: new, interval: 2), NetworkRate(down: 1_100, up: 100))
        XCTAssertEqual(NetworkSpeedMath.rate(from: old, to: new, interval: 0), NetworkRate())
    }

    func testSpeedFormatAndGraphScale() {
        XCTAssertEqual(NetworkSpeedMath.format(bytesPerSecond: 0), "0 B/s")
        XCTAssertEqual(NetworkSpeedMath.format(bytesPerSecond: 999), "999 B/s")
        XCTAssertEqual(NetworkSpeedMath.format(bytesPerSecond: 840_300), "840 KB/s")
        XCTAssertEqual(NetworkSpeedMath.format(bytesPerSecond: 12_440_000), "12.4 MB/s")
        XCTAssertEqual(NetworkSpeedMath.format(bytes: 3_250_000_000), "3.25 GB")
        XCTAssertEqual(NetworkSpeedMath.scale(for: 0), 10_000)
        XCTAssertEqual(NetworkSpeedMath.scale(for: 10_001), 20_000)
        XCTAssertEqual(NetworkSpeedMath.scale(for: 430_000), 500_000)
        XCTAssertEqual(NetworkSpeedMath.scale(for: 7_000_000), 10_000_000)
    }

    func testCountersAreReadFromThisMac() {
        let counters = NetworkSpeedMonitor.readCounters()
        XCTAssertFalse(counters.isEmpty, "a Mac has at least one en interface")
        XCTAssertTrue(counters.keys.allSatisfy { $0.hasPrefix("en") || $0.hasPrefix("pdp_ip") })
    }

    func testNetworkSpeedIsAChipInTheStatsTab() {
        let chips = StatsPanelView.chipRects(in: CGRect(x: 0, y: 44, width: 468, height: 136), height: 26)
        XCTAssertEqual(chips.map(\.chip), StatMetric.allCases.map { .metric($0) } + [.network])
        XCTAssertEqual(chips.first?.rect.minX, 0)
        XCTAssertEqual(chips.last?.rect.maxX ?? 0, 468, accuracy: 0.01)
        for (a, b) in zip(chips, chips.dropFirst()) { XCTAssertLessThan(a.rect.maxX, b.rect.minX) }

        let panel = StatsPanelView(frame: CGRect(x: 0, y: 0, width: 468, height: 180))
        XCTAssertFalse(panel.showingNetwork)
        panel.select(.network)
        XCTAssertTrue(panel.showingNetwork)
        panel.select(.metric(.memory))
        XCTAssertFalse(panel.showingNetwork)
        XCTAssertEqual(panel.selected, .memory)

        XCTAssertEqual(NetworkSpeedMath.compact(bytesPerSecond: 0), "0")
        XCTAssertEqual(NetworkSpeedMath.compact(bytesPerSecond: 512), "512B")
        XCTAssertEqual(NetworkSpeedMath.compact(bytesPerSecond: 840_300), "840K")
        XCTAssertEqual(NetworkSpeedMath.compact(bytesPerSecond: 999_800), "1.0M")
        XCTAssertEqual(NetworkSpeedMath.compact(bytesPerSecond: 12_440_000), "12.4M")
    }

    func testWidgetsRemovedFromTheAppAreDroppedFromSavedSettingsWithoutLosingTheRest() throws {
        var stats = StatsSettings()
        stats.metric = .memory
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(stats)) as? [String: Any])
        json["widgets"] = ["game", "clock", "network", "stats", "clock", "colors"]
        let decoded = try JSONDecoder().decode(StatsSettings.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(decoded.widgets, [.clock, .stats, .colors])
        XCTAssertEqual(decoded.metric, .memory)
        XCTAssertNil(PanelWidget(rawValue: "game"))
        XCTAssertNil(PanelWidget(rawValue: "network"))
    }

    func testNewTabsHaveHeights() {
        XCTAssertEqual(StatsPanelView.preferredHeight(tab: .colors, faceEnabled: false, maximized: false), 200)
        XCTAssertEqual(StatsPanelView.tabs(widgets: [.colors, .stats], weatherEnabled: false), [.colors, .stats])
    }
}
