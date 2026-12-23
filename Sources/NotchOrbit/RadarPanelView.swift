import AppKit
import QuartzCore

/// The panel's Radar tab: a dial with a sweeping beam on the left and, on the right,
/// how many devices of each kind are around and the nearest ones by name. A blip's
/// distance from the centre is its signal strength; its direction means nothing (see
/// `RadarMath`). Devices on the network have no strength and sit on a dashed ring.
/// The three counts are also the filter: click one to hide or show that kind. Click a
/// device, in the list or on the dial, for its details. Flipped (y down).
final class RadarPanelView: PanelCanvasView {
    private let sweep = CAGradientLayer()
    private var observer: NSObjectProtocol?
    private var isActive = false
    /// What is drawn. Set from the scanner; tests and previews can set it directly.
    var field = RadarField() {
        didSet {
            guard field != oldValue else { return }
            if let id = selected?.id, let current = field.devices[id] { selected = current }
            needsDisplay = true
        }
    }
    var notes: [String] = [] { didSet { if notes != oldValue { needsDisplay = true } } }
    /// Kinds the filter hides, on the dial and in the list.
    private(set) var hiddenKinds: Set<RadarDevice.Kind> = [] { didSet { needsDisplay = true } }
    /// The device whose details are showing; its last known state, so the details stay
    /// up when it drops out of range.
    private(set) var selected: RadarDevice? { didSet { needsDisplay = true } }

    /// What a click lands on.
    enum Target: Equatable {
        case filter(RadarDevice.Kind)
        case device(String)
        case back
    }

    struct Layout {
        let dial: CGRect
        let legend: [(kind: RadarDevice.Kind, rect: CGRect)]
        /// List rows (or detail lines) that fit between the legend and the notes.
        let rows: [CGRect]
        let back: CGRect
    }

    private static let legendHeight: CGFloat = 34
    private static let listTop: CGFloat = 40
    private static let rowHeight: CGFloat = 19
    private static let detailRowHeight: CGFloat = 15
    private static let noteHeight: CGFloat = 14

    static func layout(in bounds: CGRect, notes: Int, details: Bool) -> Layout {
        let dial = dial(in: bounds).insetBy(dx: 1, dy: 1)
        let left = dial.maxX + 18
        let width = max(0, bounds.maxX - left)
        let column = width / CGFloat(RadarDevice.Kind.allCases.count)
        let legend = RadarDevice.Kind.allCases.enumerated().map { i, kind in
            (kind: kind, rect: CGRect(x: left + CGFloat(i) * column, y: bounds.minY, width: column - 4, height: legendHeight))
        }
        let back = CGRect(x: left, y: bounds.minY + listTop, width: 50, height: 18)
        let top = bounds.minY + listTop + (details ? back.height + 5 : 0)
        let height = details ? detailRowHeight : rowHeight
        let count = max(0, Int(((bounds.maxY - CGFloat(notes) * noteHeight - top) / height).rounded(.down)))
        let rows = (0 ..< count).map { CGRect(x: left, y: top + CGFloat($0) * height, width: width, height: height) }
        return Layout(dial: dial, legend: legend, rows: rows, back: back)
    }

    /// Where a device's blip is drawn on the dial.
    static func blipPoint(of device: RadarDevice, dial: CGRect) -> CGPoint {
        let p = RadarMath.position(of: device)
        let reach = dial.width / 2 - 5
        return CGPoint(x: dial.midX + p.x * reach, y: dial.midY + p.y * reach)
    }

    /// `devices` are the ones showing (filtered), nearest first. A click on the dial
    /// picks the closest blip within reach, preferring the nearer device on a tie.
    static func target(at point: CGPoint, in bounds: CGRect, notes: Int, devices: [RadarDevice], details: Bool) -> Target? {
        let layout = layout(in: bounds, notes: notes, details: details)
        if let hit = layout.legend.first(where: { $0.rect.contains(point) }) { return .filter(hit.kind) }
        var best: (id: String, distance: CGFloat)?
        for device in devices {
            let blip = blipPoint(of: device, dial: layout.dial)
            let distance = hypot(blip.x - point.x, blip.y - point.y)
            if distance <= 10, distance < (best?.distance ?? .infinity) { best = (device.id, distance) }
        }
        if let best { return .device(best.id) }
        if details { return layout.back.contains(point) || layout.dial.contains(point) ? .back : nil }
        if let index = layout.rows.firstIndex(where: { $0.contains(point) }), index < devices.count { return .device(devices[index].id) }
        return nil
    }

    private var shown: [RadarDevice] { field.nearestFirst(hiding: hiddenKinds) }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        switch Self.target(at: point, in: bounds, notes: notes.count, devices: shown, details: selected != nil) {
        case .filter(let kind): toggleFilter(kind)
        case .device(let id):   select(id)
        case .back:             select(nil)
        case nil:               break
        }
    }

    /// Hides or shows a kind. Hiding the kind of the open device closes its details.
    func toggleFilter(_ kind: RadarDevice.Kind) {
        if hiddenKinds.contains(kind) { hiddenKinds.remove(kind) } else { hiddenKinds.insert(kind) }
        if let selected, hiddenKinds.contains(selected.kind) { self.selected = nil }
    }

    func select(_ id: String?) {
        selected = id.flatMap { field.devices[$0] }
    }

    static func color(for kind: RadarDevice.Kind) -> NSColor {
        switch kind {
        case .bluetooth: return NSColor(srgbRed: 0.40, green: 0.78, blue: 1.0, alpha: 1)
        case .wifi:      return NSColor(srgbRed: 0.35, green: 0.92, blue: 0.55, alpha: 1)
        case .network:   return NSColor(srgbRed: 1.0, green: 0.8, blue: 0.35, alpha: 1)
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        let green = Self.color(for: .wifi).cgColor
        sweep.type = .conic
        sweep.startPoint = CGPoint(x: 0.5, y: 0.5)
        sweep.endPoint = CGPoint(x: 0.5, y: 0)
        sweep.colors = [green.copy(alpha: 0) as Any, green.copy(alpha: 0) as Any, green.copy(alpha: 0.4) as Any]
        sweep.locations = [0, 0.72, 1]
        sweep.isHidden = true
        layer?.addSublayer(sweep)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit { setActive(false) }

    override var isFlipped: Bool { true }

    /// The dial: a circle at the left, as tall as the view.
    static func dial(in bounds: CGRect) -> CGRect {
        let side = max(0, min(bounds.height, bounds.width * 0.45))
        return CGRect(x: bounds.minX + 4, y: bounds.midY - side / 2, width: side, height: side)
    }

    override func layout() {
        super.layout()
        let dial = Self.dial(in: bounds).insetBy(dx: 1, dy: 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sweep.bounds = CGRect(origin: .zero, size: dial.size)
        sweep.position = CGPoint(x: dial.midX, y: dial.midY)
        sweep.cornerRadius = dial.width / 2
        sweep.masksToBounds = true
        CATransaction.commit()
    }

    /// Scans and sweeps only while the tab is showing.
    func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        let scanner = RadarScanner.shared
        sweep.isHidden = !active
        if active {
            observer = NotificationCenter.default.addObserver(forName: RadarScanner.didChange, object: scanner, queue: .main) { [weak self] _ in
                self?.pull()
            }
            scanner.retain()
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = 0
            spin.toValue = 2 * Double.pi
            spin.duration = 4
            spin.repeatCount = .infinity
            sweep.add(spin, forKey: "sweep")
            pull()
        } else {
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            sweep.removeAnimation(forKey: "sweep")
            scanner.release()
        }
    }

    private func pull() {
        let scanner = RadarScanner.shared
        field = scanner.field
        notes = Self.notes(bluetooth: scanner.bluetooth, wifiOff: scanner.wifiOff, networkHidden: scanner.networkHidden,
                           wifiNamesHidden: field.count(.wifi) > 0 && !field.devices.values.contains { $0.kind == .wifi && RadarField.isNamed($0) })
    }

    /// Why something is missing from the dial, in the user's terms.
    static func notes(bluetooth: RadarScanner.BluetoothState, wifiOff: Bool, networkHidden: Bool = false, wifiNamesHidden: Bool) -> [String] {
        var notes: [String] = []
        switch bluetooth {
        case .off:         notes.append("Bluetooth is off.")
        case .denied:      notes.append("Allow Bluetooth for NotchOrbit in System Settings › Privacy & Security.")
        case .unavailable: notes.append("Bluetooth is not available.")
        case .waitingForPermission: notes.append("Waiting for Bluetooth access: answer the macOS prompt, then reopen this tab.")
        case .unknown, .scanning: break
        }
        if wifiOff { notes.append("Wi-Fi is off.") }
        else if wifiNamesHidden { notes.append("Allow Location for NotchOrbit to see Wi-Fi network names.") }
        if networkHidden, !wifiOff { notes.append("Allow Local Network for NotchOrbit to see devices on your network.") }
        return notes
    }

    override func draw(_ dirtyRect: NSRect) {
        guard bounds.width > 260, bounds.height > 100 else { return }
        let layout = Self.layout(in: bounds, notes: notes.count, details: selected != nil)
        let dial = layout.dial
        let center = CGPoint(x: dial.midX, y: dial.midY)
        let radius = dial.width / 2
        let devices = shown

        // Dial: rings, cross hairs, the ring for devices on the network.
        NSColor(srgbRed: 0.05, green: 0.16, blue: 0.10, alpha: 0.9).setFill()
        NSBezierPath(ovalIn: dial).fill()
        let lines = NSBezierPath()
        for share in [1.0, 0.66, 0.33] as [CGFloat] {
            lines.appendOval(in: CGRect(x: center.x - radius * share, y: center.y - radius * share, width: radius * share * 2, height: radius * share * 2))
        }
        lines.move(to: CGPoint(x: dial.minX, y: center.y)); lines.line(to: CGPoint(x: dial.maxX, y: center.y))
        lines.move(to: CGPoint(x: center.x, y: dial.minY)); lines.line(to: CGPoint(x: center.x, y: dial.maxY))
        lines.lineWidth = 0.75
        Self.color(for: .wifi).withAlphaComponent(0.28).setStroke()
        lines.stroke()
        if devices.contains(where: { $0.kind == .network }) {
            let r = radius * RadarMath.networkRing
            let ring = NSBezierPath(ovalIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
            ring.lineWidth = 0.75
            ring.setLineDash([2, 3], count: 2, phase: 0)
            Self.color(for: .network).withAlphaComponent(0.4).setStroke()
            ring.stroke()
        }
        // This Mac
        NSColor.white.setFill()
        NSBezierPath(ovalIn: CGRect(x: center.x - 2.5, y: center.y - 2.5, width: 5, height: 5)).fill()

        // Blips: farthest first so the near ones end up on top.
        for device in devices.reversed() {
            let point = Self.blipPoint(of: device, dial: dial)
            let size: CGFloat = RadarField.isNamed(device) ? 6.5 : 4.5
            let color = Self.color(for: device.kind)
            color.withAlphaComponent(0.25).setFill()
            NSBezierPath(ovalIn: CGRect(x: point.x - size, y: point.y - size, width: size * 2, height: size * 2)).fill()
            color.setFill()
            NSBezierPath(ovalIn: CGRect(x: point.x - size / 2, y: point.y - size / 2, width: size, height: size)).fill()
        }
        if let selected, field.devices[selected.id] != nil {
            let point = Self.blipPoint(of: selected, dial: dial)
            let mark = NSBezierPath(ovalIn: CGRect(x: point.x - 9, y: point.y - 9, width: 18, height: 18))
            mark.lineWidth = 1.5
            NSColor.white.setStroke()
            mark.stroke()
        }

        // Right: counts per kind, which are also the filter.
        guard let first = layout.legend.first, first.rect.width > 36 else { return }
        for (kind, rect) in layout.legend {
            let on = !hiddenKinds.contains(kind)
            NSColor.white.withAlphaComponent(on ? 0.09 : 0.03).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7).fill()
            let color = Self.color(for: kind)
            let dot = NSBezierPath(ovalIn: CGRect(x: rect.minX + 7, y: rect.minY + 8, width: 7, height: 7))
            if on { color.setFill(); dot.fill() } else { color.withAlphaComponent(0.6).setStroke(); dot.lineWidth = 1; dot.stroke() }
            PanelDrawing.draw("\(field.count(kind))", at: CGPoint(x: rect.minX + 19, y: rect.minY + 2), size: 14, weight: .bold,
                              color: NSColor.white.withAlphaComponent(on ? 1 : 0.4), align: .left)
            PanelDrawing.draw(on ? kind.title : "Hidden", at: CGPoint(x: rect.minX + 7, y: rect.minY + 20), size: 8.5, weight: .semibold,
                              color: NSColor.white.withAlphaComponent(on ? 0.55 : 0.35), align: .left, maxWidth: rect.width - 12)
        }

        let left = first.rect.minX
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        func line(_ string: String, in rect: CGRect, size: CGFloat, weight: NSFont.Weight, alpha: CGFloat) {
            var attributes = PanelDrawing.attributes(size: size, weight: weight, color: NSColor.white.withAlphaComponent(alpha))
            attributes[.paragraphStyle] = style
            NSAttributedString(string: string, attributes: attributes).draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }

        if let selected {
            // Details of one device.
            NSColor.white.withAlphaComponent(0.1).setFill()
            NSBezierPath(roundedRect: layout.back, xRadius: 6, yRadius: 6).fill()
            PanelDrawing.draw("‹ Back", centeredIn: layout.back, size: 10, weight: .semibold, color: NSColor.white.withAlphaComponent(0.85))
            Self.color(for: selected.kind).setFill()
            NSBezierPath(ovalIn: CGRect(x: layout.back.maxX + 10, y: layout.back.midY - 3.5, width: 7, height: 7)).fill()
            line(selected.name, in: CGRect(x: layout.back.maxX + 22, y: layout.back.minY + 1, width: bounds.maxX - layout.back.maxX - 24, height: 16),
                 size: 12, weight: .bold, alpha: 1)
            var rows = selected.detailRows(at: Date())
            if field.devices[selected.id] == nil { rows.insert(RadarDetail("Now", "Out of range"), at: 1) }
            for (detail, rect) in zip(rows, layout.rows) {
                PanelDrawing.draw(detail.label, at: CGPoint(x: rect.minX, y: rect.minY + 1), size: 9.5, weight: .semibold,
                                  color: NSColor.white.withAlphaComponent(0.5), align: .left)
                let labelWidth: CGFloat = 104
                line(detail.value, in: CGRect(x: rect.minX + labelWidth, y: rect.minY, width: rect.width - labelWidth, height: rect.height),
                     size: 10.5, weight: .medium, alpha: 0.92)
            }
        } else {
            // The nearest devices.
            if devices.isEmpty, let row = layout.rows.first {
                let message = field.devices.isEmpty ? "Looking around…" : "Everything found is filtered out."
                PanelDrawing.draw(message, at: CGPoint(x: left, y: row.minY + 6), size: 11, weight: .medium,
                                  color: NSColor.white.withAlphaComponent(0.5), align: .left)
            }
            for (device, rect) in zip(devices, layout.rows) {
                Self.color(for: device.kind).setFill()
                NSBezierPath(ovalIn: CGRect(x: rect.minX, y: rect.minY + 6, width: 6, height: 6)).fill()
                line(device.name, in: CGRect(x: rect.minX + 12, y: rect.minY + 2, width: rect.width - 12 - 74, height: 15), size: 11, weight: .medium, alpha: 0.9)
                PanelDrawing.draw((device.rssi.map { "\(Int($0.rounded())) dBm" } ?? "connected") + " ›", at: CGPoint(x: bounds.maxX - 2, y: rect.minY + 3),
                                  size: 9.5, weight: .semibold, color: NSColor.white.withAlphaComponent(0.5), align: .right)
            }
        }
        var noteY = bounds.maxY - CGFloat(notes.count) * Self.noteHeight
        for note in notes {
            PanelDrawing.draw(note, at: CGPoint(x: left, y: noteY), size: 9.5, weight: .medium,
                              color: NSColor(srgbRed: 1.0, green: 0.7, blue: 0.3, alpha: 1), align: .left, maxWidth: bounds.maxX - left)
            noteY += Self.noteHeight
        }
    }
}
