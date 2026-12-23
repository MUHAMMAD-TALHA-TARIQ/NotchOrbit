import XCTest
@testable import NotchOrbit

/// The panel's maximize button: a larger panel that stays open when you click elsewhere.
final class MaximizedPanelTests: XCTestCase {
    func testOutsideClickCollapsesOnlyAnOpenPanelThatIsNotMaximized() {
        XCTAssertTrue(OverlayView.collapsesOnOutsideClick(expanded: true, maximized: false))
        XCTAssertFalse(OverlayView.collapsesOnOutsideClick(expanded: true, maximized: true))
        XCTAssertFalse(OverlayView.collapsesOnOutsideClick(expanded: false, maximized: false))
        XCTAssertFalse(OverlayView.collapsesOnOutsideClick(expanded: false, maximized: true))
    }

    func testMaximizedPanelIsWiderAndTheWindowTaller() {
        XCTAssertEqual(OverlayView.panelWidth(maximized: false), OverlayView.panelWidth)
        XCTAssertGreaterThan(OverlayView.panelWidth(maximized: true), OverlayView.panelWidth)
        XCTAssertEqual(OverlayView.expandedHeight(maximized: false), OverlayView.expandedHeight)
        XCTAssertEqual(OverlayView.expandedHeight(maximized: true),
                       OverlayView.expandedHeight + StatsPanelView.settingsHeight + StatsPanelView.settingsGap)
    }

    func testWindowIsAlwaysWideEnoughForTheMaximizedPanel() {
        let notch = CGRect(x: 0, y: 0, width: 185, height: 32)
        XCTAssertGreaterThanOrEqual(OverlayView.requiredWidth(settings: AppSettings(), rect: notch),
                                    OverlayView.maximizedPanelWidth)
    }

    func testEveryTabMakesRoomForTheSettingsWhenMaximized() {
        let room = StatsPanelView.settingsHeight + StatsPanelView.settingsGap
        for tab in [StatsPanelView.Tab.stats, .weather, .mic, .camera, .clock] {
            for face in [false, true] {
                XCTAssertEqual(StatsPanelView.preferredHeight(tab: tab, faceEnabled: face, maximized: true),
                               StatsPanelView.preferredHeight(tab: tab, faceEnabled: face, maximized: false) + room)
            }
        }
    }

    func testHeightsAreUnchangedWhenNotMaximized() {
        XCTAssertEqual(StatsPanelView.preferredHeight(tab: .stats, faceEnabled: false, maximized: false), StatsPanelView.baseHeight)
        XCTAssertEqual(StatsPanelView.preferredHeight(tab: .weather, faceEnabled: false, maximized: false), StatsPanelView.weatherHeight)
        XCTAssertEqual(StatsPanelView.preferredHeight(tab: .mic, faceEnabled: false, maximized: false), StatsPanelView.micHeight)
        XCTAssertEqual(StatsPanelView.preferredHeight(tab: .camera, faceEnabled: false, maximized: false), StatsPanelView.cameraHeight)
        XCTAssertEqual(StatsPanelView.preferredHeight(tab: .camera, faceEnabled: true, maximized: false),
                       StatsPanelView.cameraHeight + StatsPanelView.faceBarHeight)
    }

    func testTallestMaximizedTabFitsInTheWindow() {
        // Notch (up to about 40 pt) + 10 pt gap above the panel + 4 pt window margin.
        // Every tab, not only the camera: the Mic tab outgrew it once and was cut off.
        let tallest = StatsPanelView.Tab.allCases.map { StatsPanelView.preferredHeight(tab: $0, faceEnabled: true, maximized: true) }.max() ?? 0
        XCTAssertLessThanOrEqual(40 + 10 + tallest + 4, OverlayView.expandedHeight(maximized: true))
    }
}

final class PanelFeelTests: XCTestCase {
    func testTheMaximizedPanelIsWiderThanBefore() {
        XCTAssertEqual(OverlayView.maximizedPanelWidth, 960)
        XCTAssertGreaterThan(OverlayView.maximizedPanelWidth, OverlayView.panelWidth)
    }

    /// The window is only resized after a closing morph has finished, or the shape
    /// would be cut off mid-animation; and the content has faded in by the time it ends.
    func testTheWindowSettlesAfterTheMorphAndTheContentFadesInsideIt() {
        XCTAssertGreaterThan(OverlayView.settleDelay, OverlayView.morphDuration)
        XCTAssertLessThanOrEqual(OverlayView.contentFadeDelay + OverlayView.contentFadeDuration, OverlayView.morphDuration)
        XCTAssertLessThanOrEqual(OverlayView.morphDuration, 0.25)
    }

    func testEscapeStepsBackOneLevel() {
        XCTAssertEqual(OverlayView.escapeAction(expanded: true, maximized: true), .restore)
        XCTAssertEqual(OverlayView.escapeAction(expanded: true, maximized: false), .collapse)
        XCTAssertEqual(OverlayView.escapeAction(expanded: false, maximized: false), .none)
    }

    func testATabShowsItIsUnderThePointerAndThatAClickLanded() {
        let rest = StatsPanelView.tabBackgroundAlpha(selected: false, pressed: false, hovered: false)
        let hover = StatsPanelView.tabBackgroundAlpha(selected: false, pressed: false, hovered: true)
        let open = StatsPanelView.tabBackgroundAlpha(selected: true, pressed: false, hovered: false)
        let press = StatsPanelView.tabBackgroundAlpha(selected: false, pressed: true, hovered: true)
        XCTAssertLessThan(rest, hover)
        XCTAssertLessThan(hover, open)
        XCTAssertLessThan(open, press)
    }
}

final class InlineSettingsTimingTests: XCTestCase {
    /// The settings are never built or torn down in the click itself (that froze the
    /// panel for up to 280 ms): only shown, hidden, or left for after the morph.
    func testTheSettingsAreBuiltAndRemovedAfterTheMorphNotInTheClick() {
        XCTAssertEqual(StatsPanelView.settingsStep(wanted: true, built: false), .buildAfterMorph)
        XCTAssertEqual(StatsPanelView.settingsStep(wanted: false, built: true), .hideThenRemoveAfterMorph)
        XCTAssertEqual(StatsPanelView.settingsStep(wanted: true, built: true), .reveal)
        XCTAssertEqual(StatsPanelView.settingsStep(wanted: false, built: false), .nothing)
    }
}
