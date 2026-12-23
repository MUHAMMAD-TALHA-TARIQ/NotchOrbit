import XCTest
@testable import NotchOrbit

final class ClockPanelTests: XCTestCase {
    private func calendar(firstWeekday: Int) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = firstWeekday
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, in calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    func testDecember2026StartsOnTuesdayWithSundayWeeks() {
        let calendar = calendar(firstWeekday: 1)
        let grid = ClockPanelView.monthGrid(for: date(2026, 12, 11, in: calendar), calendar: calendar)
        XCTAssertEqual(grid.count, 5)
        XCTAssertEqual(grid[0], [nil, nil, 1, 2, 3, 4, 5])
        XCTAssertEqual(grid[4], [27, 28, 29, 30, 31, nil, nil])
    }

    func testMondayWeeksShiftTheFirstRow() {
        let calendar = calendar(firstWeekday: 2)
        let grid = ClockPanelView.monthGrid(for: date(2026, 12, 11, in: calendar), calendar: calendar)
        XCTAssertEqual(grid[0], [nil, 1, 2, 3, 4, 5, 6])
        XCTAssertEqual(ClockPanelView.weekdayHeaders(calendar: calendar).first, "M")
    }

    func testFebruaryThatFillsExactlyFourWeeks() {
        let calendar = calendar(firstWeekday: 1)
        let grid = ClockPanelView.monthGrid(for: date(2026, 2, 1, in: calendar), calendar: calendar)
        XCTAssertEqual(grid.count, 4)
        XCTAssertEqual(grid[0], [1, 2, 3, 4, 5, 6, 7])
        XCTAssertEqual(grid[3], [22, 23, 24, 25, 26, 27, 28])
    }

    func testLeapFebruaryAndASixWeekMonth() {
        let calendar = calendar(firstWeekday: 1)
        let leap = ClockPanelView.monthGrid(for: date(2028, 2, 10, in: calendar), calendar: calendar)
        XCTAssertEqual(leap.flatMap { $0 }.compactMap { $0 }.count, 29)
        let long = ClockPanelView.monthGrid(for: date(2026, 8, 1, in: calendar), calendar: calendar)
        XCTAssertEqual(long.count, 6)
        XCTAssertTrue(long.allSatisfy { $0.count == 7 })
    }
}
