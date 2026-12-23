import XCTest
@testable import NotchOrbit

final class MicLayoutTests: XCTestCase {
    private let effects = VoiceEffect.allCases.count
    private let buttons = 7
    /// The Mic tab's content in the small panel and in the maximized one.
    private let small = CGSize(width: 472, height: 384)
    private let maximized = CGSize(width: 932, height: 384)

    private func layout(_ size: CGSize) -> MicLayout { MicLayout(size: size, effects: effects, buttons: buttons) }

    func testTheSmallPanelHasFiveChipsPerRowAndTwoRowsOfButtons() {
        let small = layout(small)
        XCTAssertEqual(small.columns, 5)
        XCTAssertEqual(small.buttonRows, 2)
        XCTAssertGreaterThanOrEqual(small.chips[0].height, MicLayout.titledChipHeight)
    }

    func testTheMaximizedPanelSpreadsOutIntoEightChipsPerRowAndOneRowOfButtons() {
        let wide = layout(maximized)
        XCTAssertEqual(wide.columns, 8)
        XCTAssertEqual(wide.buttonRows, 1)
        XCTAssertEqual(Set(wide.buttons.map(\.minY)).count, 1)
        XCTAssertGreaterThan(wide.chips[0].height, layout(small).chips[0].height)
    }

    /// Whatever the size, every control is inside the tab and none overlaps another.
    func testNothingOverlapsOrLeavesTheTabAtAnySize() {
        for width in stride(from: CGFloat(260), through: 1000, by: 37) {
            for height in stride(from: CGFloat(324), through: 508, by: 23) {
                let size = CGSize(width: width, height: height)
                let made = layout(size)
                let all = made.chips + made.sliders + made.buttons + [made.meter, made.media]
                XCTAssertEqual(made.chips.count, effects)
                XCTAssertEqual(made.buttons.count, buttons)
                let bounds = CGRect(origin: .zero, size: size).insetBy(dx: -0.5, dy: -0.5)
                for rect in all { XCTAssertTrue(bounds.contains(rect), "\(rect) outside \(size)") }
                for i in all.indices {
                    for j in all.indices where j > i {
                        XCTAssertFalse(all[i].insetBy(dx: 0.5, dy: 0.5).intersects(all[j].insetBy(dx: 0.5, dy: 0.5)),
                                       "\(all[i]) overlaps \(all[j]) at \(size)")
                    }
                }
            }
        }
    }

    /// Too short for three rows of chips: more, narrower chips per row instead.
    func testAShortTabFitsEveryChipByPuttingMoreInARow() {
        let short = layout(CGSize(width: 472, height: 324))
        XCTAssertGreaterThan(short.columns, layout(small).columns)
        XCTAssertGreaterThanOrEqual(short.chips[0].height, MicLayout.minChipHeight)
    }
}
