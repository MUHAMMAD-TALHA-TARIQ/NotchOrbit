import XCTest
@testable import NotchOrbit

/// Adding and removing the panel's widgets, and the tab row they produce.
final class PanelWidgetTests: XCTestCase {
    func testDefaultsLeaveTheExtraWidgetsToBeAdded() {
        let stats = StatsSettings()
        XCTAssertEqual(stats.widgets, [.stats, .weather, .mic, .camera, .screenshot, .record])
        XCTAssertEqual(stats.availableWidgets, [.clock, .timer, .notes, .clipboard, .radar, .colors, .keepAwake])
    }

    func testAddingGoesToTheEndAndIgnoresDuplicates() {
        var stats = StatsSettings()
        stats.addWidget(.clock)
        stats.addWidget(.clock)
        XCTAssertEqual(stats.widgets, [.stats, .weather, .mic, .camera, .screenshot, .record, .clock])
        XCTAssertEqual(stats.availableWidgets, [.timer, .notes, .clipboard, .radar, .colors, .keepAwake])
        for widget in stats.availableWidgets.reversed() { stats.addWidget(widget) }
        XCTAssertEqual(Set(stats.widgets), Set(PanelWidget.allCases))
        XCTAssertEqual(stats.widgets.last, .timer)
        XCTAssertTrue(stats.availableWidgets.isEmpty)
    }

    func testRemovingAndAddingBack() {
        var stats = StatsSettings()
        stats.removeWidget(.mic)
        stats.removeWidget(.record)
        XCTAssertEqual(stats.widgets, [.stats, .weather, .camera, .screenshot])
        XCTAssertEqual(stats.availableWidgets, [.mic, .clock, .timer, .notes, .clipboard, .radar, .colors, .record, .keepAwake])
        stats.addWidget(.mic)
        XCTAssertEqual(stats.widgets, [.stats, .weather, .camera, .screenshot, .mic])
    }

    func testTheLastTabCannotBeRemovedButButtonsCan() {
        var stats = StatsSettings()
        for widget in [PanelWidget.stats, .weather, .mic] { stats.removeWidget(widget) }
        XCTAssertEqual(stats.widgets, [.camera, .screenshot, .record])
        XCTAssertFalse(stats.canRemoveWidget(.camera))
        stats.removeWidget(.camera)
        XCTAssertEqual(stats.widgets, [.camera, .screenshot, .record])
        stats.removeWidget(.screenshot)
        stats.removeWidget(.record)
        XCTAssertEqual(stats.widgets, [.camera])
    }

    func testRemovingAWidgetThatIsNotThereDoesNothing() {
        var stats = StatsSettings()
        XCTAssertFalse(stats.canRemoveWidget(.clock))
        stats.removeWidget(.clock)
        XCTAssertEqual(stats.widgets, PanelWidget.defaults)
    }

    func testWidgetsSurviveEncodingAndOldSettingsGetTheDefaults() throws {
        var stats = StatsSettings()
        stats.removeWidget(.weather)
        stats.addWidget(.clock)
        stats.moveWidget(.clock, onto: .stats)
        let decoded = try JSONDecoder().decode(StatsSettings.self, from: JSONEncoder().encode(stats))
        XCTAssertEqual(decoded.widgets, [.clock, .stats, .mic, .camera, .screenshot, .record])
    }

    func testWeatherTabNeedsWeatherMode() {
        XCTAssertEqual(StatsPanelView.tabs(widgets: PanelWidget.defaults, weatherEnabled: false), [.stats, .mic, .camera])
        XCTAssertEqual(StatsPanelView.tabs(widgets: PanelWidget.defaults, weatherEnabled: true), [.stats, .weather, .mic, .camera])
    }

    func testTabsFallBackToStatsWhenNothingElseCanShow() {
        XCTAssertEqual(StatsPanelView.tabs(widgets: [.weather, .record], weatherEnabled: false), [.stats])
        XCTAssertEqual(StatsPanelView.tabs(widgets: [], weatherEnabled: true), [.stats])
    }

    func testRowFillsTheWidthInOrderWithoutOverlap() {
        let widgets = PanelWidget.allCases
        let tabs = StatsPanelView.tabs(widgets: widgets, weatherEnabled: true)
        for width in [468.0, 768.0] as [CGFloat] {
            let row = StatsPanelView.rowLayout(tabs: tabs, widgets: widgets, width: width)
            XCTAssertEqual(row.map(\.item), [.tab(.stats), .tab(.weather), .tab(.mic), .tab(.camera), .tab(.clock),
                                             .tab(.timer), .tab(.notes), .tab(.clipboard), .tab(.radar),
                                             .tab(.colors),
                                             .screenshot, .record, .keepAwake, .maximize])
            XCTAssertEqual(row.first?.rect.minX, 0)
            XCTAssertEqual(row.last?.rect.maxX ?? 0, width, accuracy: 0.01)
            for (a, b) in zip(row, row.dropFirst()) { XCTAssertLessThan(a.rect.maxX, b.rect.minX) }
            // Every item stays wide enough for its symbol, even with every widget in the normal panel.
            for entry in row { XCTAssertGreaterThanOrEqual(entry.rect.width, 22) }
        }
        // With a usual number of widgets the Stats tab keeps room for its reading.
        let usual: [PanelWidget] = PanelWidget.defaults + [.clock, .timer, .radar, .colors]
        for width in [468.0, 768.0] as [CGFloat] {
            let row = StatsPanelView.rowLayout(tabs: StatsPanelView.tabs(widgets: usual, weatherEnabled: true), widgets: usual, width: width)
            XCTAssertGreaterThan(row[0].rect.width, 100)
            for entry in row.dropFirst() { XCTAssertGreaterThanOrEqual(entry.rect.width, 24) }
        }
    }

    func testRowWithoutStatsSharesTheWidthAndKeepsMaximize() {
        let widgets: [PanelWidget] = [.mic, .camera]
        let row = StatsPanelView.rowLayout(tabs: [.mic, .camera], widgets: widgets, width: 468)
        XCTAssertEqual(row.map(\.item), [.tab(.mic), .tab(.camera), .maximize])
        XCTAssertEqual(row[0].rect.width, row[1].rect.width, accuracy: 0.01)
        XCTAssertEqual(row[2].rect.maxX, 468, accuracy: 0.01)
        XCTAssertGreaterThan(row[0].rect.width, row[2].rect.width)
    }

    // MARK: Order

    func testDraggingARowOntoAnotherPutsItThere() {
        var stats = StatsSettings()   // stats, weather, mic, camera, screenshot, record
        stats.moveWidget(.record, onto: .weather)   // up
        XCTAssertEqual(stats.widgets, [.stats, .record, .weather, .mic, .camera, .screenshot])
        stats.moveWidget(.stats, onto: .camera)     // down
        XCTAssertEqual(stats.widgets, [.record, .weather, .mic, .camera, .stats, .screenshot])
        stats.moveWidget(.mic, onto: .mic)
        stats.moveWidget(.clock, onto: .mic)        // not in the panel
        stats.moveWidget(.mic, onto: .clock)
        XCTAssertEqual(stats.widgets, [.record, .weather, .mic, .camera, .stats, .screenshot])
    }

    func testTabRowFollowsTheWidgetOrderWithButtonsBetweenTabs() {
        let widgets: [PanelWidget] = [.camera, .record, .weather, .stats, .keepAwake, .mic]
        let tabs = StatsPanelView.tabs(widgets: widgets, weatherEnabled: true)
        XCTAssertEqual(tabs, [.camera, .weather, .stats, .mic], "the panel opens on the first tab in the list")
        let row = StatsPanelView.rowLayout(tabs: tabs, widgets: widgets, width: 468)
        XCTAssertEqual(row.map(\.item), [.tab(.camera), .record, .tab(.weather), .tab(.stats), .keepAwake, .tab(.mic), .maximize])
        XCTAssertEqual(row.last?.rect.maxX ?? 0, 468, accuracy: 0.01)
        for (a, b) in zip(row, row.dropFirst()) { XCTAssertLessThan(a.rect.maxX, b.rect.minX) }

        // Weather mode off: its tab drops out, the rest keep their order.
        let without = StatsPanelView.tabs(widgets: widgets, weatherEnabled: false)
        XCTAssertEqual(StatsPanelView.rowLayout(tabs: without, widgets: widgets, width: 468).map(\.item),
                       [.tab(.camera), .record, .tab(.stats), .keepAwake, .tab(.mic), .maximize])
        // The Stats fallback leads a row that has no tab of its own.
        XCTAssertEqual(StatsPanelView.rowLayout(tabs: [.stats], widgets: [.record, .weather], width: 468).map(\.item),
                       [.tab(.stats), .record, .maximize])
    }
}
