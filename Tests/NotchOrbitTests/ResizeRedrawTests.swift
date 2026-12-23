import AppKit
import XCTest
@testable import NotchOrbit

/// Maximizing or restoring the panel changes the size of the open tab. The tabs keep
/// their drawing until asked to redraw, and nothing asked: in the Mic tab only the
/// header (the level meter) was redrawn, so the chips and buttons on screen were the
/// old drawing stretched, while clicks were tested against the new layout.
final class ResizeRedrawTests: XCTestCase {
    private final class Canvas: PanelCanvasView {
        var redrawsAsked = 0
        override var needsDisplay: Bool {
            get { super.needsDisplay }
            set { if newValue { redrawsAsked += 1 }; super.needsDisplay = newValue }
        }
    }

    func testAChangeOfSizeAsksForARedrawOfTheWholeView() {
        let view = Canvas(frame: CGRect(x: 0, y: 0, width: 468, height: 390))
        view.redrawsAsked = 0
        view.frame = CGRect(x: 0, y: 0, width: 928, height: 390)
        XCTAssertEqual(view.redrawsAsked, 1, "maximized")
        view.frame = CGRect(x: 0, y: 0, width: 468, height: 390)
        XCTAssertEqual(view.redrawsAsked, 2, "restored")
        view.frame = CGRect(x: 40, y: 10, width: 468, height: 390)
        XCTAssertEqual(view.redrawsAsked, 2, "moving it changes nothing that is drawn")
    }

    func testEveryCustomDrawnTabRedrawsOnAChangeOfSize() {
        let views: [NSView] = [
            MicPanelView(frame: .zero), StatsPanelView(frame: .zero), ClockPanelView(frame: .zero), TimerPanelView(frame: .zero),
            RadarPanelView(frame: .zero), ClipboardPanelView(frame: .zero), ColorPanelView(frame: .zero), NetworkPanelView(frame: .zero),
        ]
        for view in views { XCTAssertTrue(view is PanelCanvasView, "\(type(of: view))") }
    }
}
