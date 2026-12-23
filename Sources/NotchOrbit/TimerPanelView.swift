import AppKit

/// The panel's Timer tab: a ring with the time left on the left; on the right the preset
/// lengths, −/+ a minute, and Start / Pause and Reset. The countdown itself lives in
/// `TimerCenter`, so it carries on when the panel closes. Flipped (y down).
final class TimerPanelView: PanelCanvasView {
    struct Layout {
        let ring: CGRect
        let presets: [(minutes: Int, rect: CGRect)]
        let minus: CGRect
        let length: CGRect
        let plus: CGRect
        let primary: CGRect
        let reset: CGRect
    }

    enum Action: Equatable {
        case preset(minutes: Int)
        case adjust(minutes: Int)
        case toggle
        case reset
    }

    private var redraw: Timer?
    private var observer: NSObjectProtocol?
    private let accent = NSColor(srgbRed: 0.40, green: 0.78, blue: 1.0, alpha: 1)
    private let doneColor = NSColor(srgbRed: 1.0, green: 0.36, blue: 0.22, alpha: 1)

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        observer = NotificationCenter.default.addObserver(forName: TimerCenter.didChange, object: nil, queue: .main) { [weak self] _ in
            self?.syncRedraw()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit {
        redraw?.invalidate()
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var isActive = false

    func setActive(_ active: Bool) {
        isActive = active
        syncRedraw()
    }

    /// Ticks only while the tab is showing a running countdown.
    private func syncRedraw() {
        needsDisplay = true
        let wanted = isActive && TimerCenter.shared.timer.isRunning
        guard wanted != (redraw != nil) else { return }
        redraw?.invalidate()
        redraw = nil
        guard wanted else { return }
        redraw = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.needsDisplay = true }
    }

    static func layout(in bounds: CGRect) -> Layout {
        let side = max(0, min(bounds.height - 4, 132))
        let ring = CGRect(x: bounds.minX + 10, y: bounds.midY - side / 2, width: side, height: side)
        let left = ring.maxX + 22
        let width = max(0, bounds.maxX - left)
        let gap: CGFloat = 4
        let count = CGFloat(CountdownTimer.presets.count)
        let chip = (width - gap * (count - 1)) / count
        let presets = CountdownTimer.presets.enumerated().map { i, minutes in
            (minutes: minutes, rect: CGRect(x: left + CGFloat(i) * (chip + gap), y: bounds.minY + 16, width: chip, height: 26))
        }
        let stepY = bounds.minY + 52
        let step: CGFloat = 40
        let minus = CGRect(x: left, y: stepY, width: step, height: 28)
        let plus = CGRect(x: left + width - step, y: stepY, width: step, height: 28)
        let length = CGRect(x: minus.maxX + gap, y: stepY, width: max(0, width - 2 * (step + gap)), height: 28)
        let buttonY = bounds.maxY - 34
        let resetWidth = min(92, width * 0.3)
        let primary = CGRect(x: left, y: buttonY, width: max(0, width - resetWidth - 6), height: 32)
        let reset = CGRect(x: primary.maxX + 6, y: buttonY, width: resetWidth, height: 32)
        return Layout(ring: ring, presets: presets, minus: minus, length: length, plus: plus, primary: primary, reset: reset)
    }

    static func action(at point: CGPoint, in bounds: CGRect) -> Action? {
        let layout = layout(in: bounds)
        if let preset = layout.presets.first(where: { $0.rect.contains(point) }) { return .preset(minutes: preset.minutes) }
        if layout.minus.contains(point) { return .adjust(minutes: -1) }
        if layout.plus.contains(point) { return .adjust(minutes: 1) }
        if layout.primary.contains(point) { return .toggle }
        if layout.reset.contains(point) { return .reset }
        return nil
    }

    override func mouseDown(with event: NSEvent) {
        guard let action = Self.action(at: convert(event.locationInWindow, from: nil), in: bounds) else { return }
        let center = TimerCenter.shared
        switch action {
        case .preset(let minutes): center.setDuration(Double(minutes) * 60)
        case .adjust(let minutes): center.setDuration(center.timer.duration + Double(minutes) * 60)
        case .toggle:              center.timer.isRunning ? center.pause() : center.start()
        case .reset:               center.reset()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard bounds.width > 260, bounds.height > 100 else { return }
        let now = Date()
        let timer = TimerCenter.shared.timer
        let layout = Self.layout(in: bounds)
        let finished = timer.phase == .finished
        let tint = finished ? doneColor : accent

        // Ring: what is left of the countdown, emptying clockwise from the top.
        let ring = layout.ring.insetBy(dx: 5, dy: 5)
        let center = CGPoint(x: ring.midX, y: ring.midY)
        let track = NSBezierPath(ovalIn: ring)
        track.lineWidth = 7
        NSColor.white.withAlphaComponent(0.1).setStroke()
        track.stroke()
        let fraction = finished ? 1 : timer.fractionLeft(at: now)
        if fraction > 0 {
            let arc = NSBezierPath()
            // Flipped view: 270° is the top and growing angles run clockwise.
            arc.appendArc(withCenter: center, radius: ring.width / 2, startAngle: 270, endAngle: 270 + 360 * fraction, clockwise: false)
            arc.lineWidth = 7
            arc.lineCapStyle = .round
            tint.setStroke()
            arc.stroke()
        }
        let caption: String
        switch timer.phase {
        case .idle:     caption = "Ready"
        case .running:  caption = "Running"
        case .paused:   caption = "Paused"
        case .finished: caption = "Time's up"
        }
        PanelDrawing.draw(CountdownTimer.format(timer.remaining(at: now)), at: CGPoint(x: center.x, y: center.y - 20), size: 26,
                          weight: .bold, color: finished ? doneColor : .white, align: .center, maxWidth: ring.width - 22)
        PanelDrawing.draw(caption, at: CGPoint(x: center.x, y: center.y + 14), size: 10, weight: .semibold,
                          color: NSColor.white.withAlphaComponent(0.55), align: .center)

        // Presets
        PanelDrawing.draw("MINUTES", at: CGPoint(x: layout.minus.minX + 2, y: bounds.minY), size: 8.5, weight: .semibold,
                          color: NSColor.white.withAlphaComponent(0.45), align: .left)
        for preset in layout.presets {
            let chosen = Double(preset.minutes) * 60 == timer.duration
            button(preset.rect, title: "\(preset.minutes)", fill: chosen ? accent.withAlphaComponent(0.3) : NSColor.white.withAlphaComponent(0.07),
                   color: chosen ? .white : NSColor.white.withAlphaComponent(0.8), size: 11.5)
        }

        // Length, a minute at a time
        button(layout.minus, title: "−", fill: NSColor.white.withAlphaComponent(0.07), color: .white, size: 15)
        button(layout.plus, title: "+", fill: NSColor.white.withAlphaComponent(0.07), color: .white, size: 15)
        let minutes = Int((timer.duration / 60).rounded())
        PanelDrawing.draw("\(minutes) min", centeredIn: layout.length, size: 12, weight: .semibold,
                          color: NSColor.white.withAlphaComponent(0.85))

        // Start / Pause, Reset
        let title: String
        switch timer.phase {
        case .idle:     title = "Start"
        case .running:  title = "Pause"
        case .paused:   title = "Resume"
        case .finished: title = "Start again"
        }
        button(layout.primary, title: title, fill: tint.withAlphaComponent(timer.isRunning ? 0.22 : 0.85),
               color: timer.isRunning ? .white : .black, size: 12.5)
        button(layout.reset, title: "Reset", fill: NSColor.white.withAlphaComponent(0.07),
               color: NSColor.white.withAlphaComponent(timer.phase == .idle ? 0.35 : 0.85), size: 12)
    }

    private func button(_ rect: CGRect, title: String, fill: NSColor, color: NSColor, size: CGFloat) {
        fill.setFill()
        NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8).fill()
        PanelDrawing.draw(title, centeredIn: rect, size: size, weight: .semibold, color: color)
    }
}
