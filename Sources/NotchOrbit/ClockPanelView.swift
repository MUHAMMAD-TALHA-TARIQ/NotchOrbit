import AppKit

/// The panel's Clock tab: the time and date on the left, this month's calendar on the
/// right with today marked. Redraws once a second, and only while the tab is showing.
final class ClockPanelView: PanelCanvasView {
    private var timer: Timer?
    private let accent = NSColor(srgbRed: 0.40, green: 0.78, blue: 1.0, alpha: 1)

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit { timer?.invalidate() }

    override var isFlipped: Bool { true }

    func setActive(_ active: Bool) {
        guard active != (timer != nil) else { return }
        timer?.invalidate()
        timer = nil
        guard active else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.needsDisplay = true }
        needsDisplay = true
    }

    /// The days of `date`'s month laid out in weeks that start on the calendar's first
    /// weekday; `nil` pads the days before the 1st and after the last.
    static func monthGrid(for date: Date, calendar: Calendar) -> [[Int?]] {
        guard let days = calendar.range(of: .day, in: .month, for: date),
              let first = calendar.date(from: calendar.dateComponents([.year, .month], from: date)) else { return [] }
        let lead = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        var cells: [Int?] = Array(repeating: nil, count: lead) + days.map { Optional($0) }
        while cells.count % 7 != 0 { cells.append(nil) }
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0 ..< $0 + 7]) }
    }

    /// Short weekday names in the calendar's own week order.
    static func weekdayHeaders(calendar: Calendar) -> [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        return (0 ..< 7).map { symbols[($0 + calendar.firstWeekday - 1) % 7] }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard bounds.width > 200, bounds.height > 80 else { return }
        let now = Date()
        let calendar = Calendar.current
        let formatter = DateFormatter()
        formatter.locale = .current

        // Left: time, seconds, weekday and date.
        let leftWidth = (bounds.width * 0.46).rounded()
        formatter.dateFormat = DateFormatter.dateFormat(fromTemplate: "jmm", options: 0, locale: .current) ?? "HH:mm"
        let time = PanelDrawing.text(formatter.string(from: now), size: 40, weight: .bold, color: .white)
        let timeY = bounds.midY - 44
        time.draw(at: CGPoint(x: 6, y: timeY))
        formatter.dateFormat = "ss"
        PanelDrawing.draw(formatter.string(from: now), at: CGPoint(x: 6 + time.size().width + 6, y: timeY + 8), size: 14,
                          weight: .semibold, color: accent, align: .left)
        formatter.dateFormat = "EEEE"
        PanelDrawing.draw(formatter.string(from: now), at: CGPoint(x: 8, y: timeY + 52), size: 13, weight: .semibold,
                          color: .white, align: .left, maxWidth: leftWidth - 16)
        formatter.dateFormat = nil
        formatter.dateStyle = .long
        PanelDrawing.draw(formatter.string(from: now), at: CGPoint(x: 8, y: timeY + 70), size: 11, weight: .medium,
                          color: NSColor.white.withAlphaComponent(0.6), align: .left, maxWidth: leftWidth - 16)

        // Right: month calendar.
        let grid = Self.monthGrid(for: now, calendar: calendar)
        guard !grid.isEmpty else { return }
        let area = CGRect(x: leftWidth, y: 0, width: bounds.width - leftWidth, height: bounds.height)
        let today = calendar.component(.day, from: now)
        formatter.dateStyle = .none
        formatter.dateFormat = DateFormatter.dateFormat(fromTemplate: "MMMM yyyy", options: 0, locale: .current) ?? "MMMM yyyy"
        PanelDrawing.draw(formatter.string(from: now), at: CGPoint(x: area.minX + 4, y: 0), size: 11, weight: .semibold,
                          color: .white, align: .left)
        let columnWidth = area.width / 7
        let headerY: CGFloat = 20
        for (i, name) in Self.weekdayHeaders(calendar: calendar).enumerated() {
            PanelDrawing.draw(name, at: CGPoint(x: area.minX + (CGFloat(i) + 0.5) * columnWidth, y: headerY), size: 9,
                              weight: .semibold, color: NSColor.white.withAlphaComponent(0.45), align: .center)
        }
        let rowsTop = headerY + 16
        let rowHeight = min(22, (area.height - rowsTop) / CGFloat(grid.count))
        for (r, week) in grid.enumerated() {
            for (c, day) in week.enumerated() {
                guard let day else { continue }
                let cell = CGRect(x: area.minX + CGFloat(c) * columnWidth, y: rowsTop + CGFloat(r) * rowHeight,
                                  width: columnWidth, height: rowHeight)
                if day == today {
                    let side = min(cell.width, cell.height) - 2
                    let mark = NSBezierPath(ovalIn: CGRect(x: cell.midX - side / 2, y: cell.midY - side / 2, width: side, height: side))
                    accent.setFill()
                    mark.fill()
                }
                PanelDrawing.draw("\(day)", centeredIn: cell, size: 10.5, weight: day == today ? .bold : .medium,
                                  color: day == today ? .black : NSColor.white.withAlphaComponent(0.85))
            }
        }
    }
}
