import AppKit

/// A picked colour as 8-bit sRGB, with the notations a designer or developer pastes.
struct PickedColor: Equatable {
    let red: Int
    let green: Int
    let blue: Int

    init(red: Int, green: Int, blue: Int) {
        self.red = min(255, max(0, red))
        self.green = min(255, max(0, green))
        self.blue = min(255, max(0, blue))
    }

    init?(_ color: NSColor) {
        guard let c = color.usingColorSpace(.sRGB) else { return nil }
        self.init(red: Int((c.redComponent * 255).rounded()), green: Int((c.greenComponent * 255).rounded()),
                  blue: Int((c.blueComponent * 255).rounded()))
    }

    /// "#RRGGBB", or `nil` for anything else.
    init?(hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let value = Int(digits, radix: 16) else { return nil }
        self.init(red: value >> 16 & 0xFF, green: value >> 8 & 0xFF, blue: value & 0xFF)
    }

    var hex: String { String(format: "#%02X%02X%02X", red, green, blue) }
    var rgb: String { "rgb(\(red), \(green), \(blue))" }

    var hsl: String {
        let (r, g, b) = (Double(red) / 255, Double(green) / 255, Double(blue) / 255)
        let (high, low) = (max(r, g, b), min(r, g, b))
        let lightness = (high + low) / 2
        var hue = 0.0, saturation = 0.0
        if high != low {
            let spread = high - low
            saturation = spread / (1 - abs(2 * lightness - 1))
            switch high {
            case r:  hue = ((g - b) / spread).truncatingRemainder(dividingBy: 6)
            case g:  hue = (b - r) / spread + 2
            default: hue = (r - g) / spread + 4
            }
            hue *= 60
            if hue < 0 { hue += 360 }
        }
        return "hsl(\(Int(hue.rounded())), \(Int((saturation * 100).rounded()))%, \(Int((lightness * 100).rounded()))%)"
    }

    var nsColor: NSColor { NSColor(srgbRed: CGFloat(red) / 255, green: CGFloat(green) / 255, blue: CGFloat(blue) / 255, alpha: 1) }

    /// Dark text reads better on it than white.
    var isLight: Bool { 0.299 * Double(red) + 0.587 * Double(green) + 0.114 * Double(blue) > 150 }
}

/// The colours picked so far, newest first, without repeats.
struct ColorHistory: Equatable {
    static let capacity = 14
    private(set) var colors: [PickedColor] = []

    init(hexes: [String] = []) {
        for hex in hexes.reversed() { if let color = PickedColor(hex: hex) { add(color) } }
    }

    mutating func add(_ color: PickedColor) {
        colors.removeAll { $0 == color }
        colors.insert(color, at: 0)
        if colors.count > Self.capacity { colors.removeLast(colors.count - Self.capacity) }
    }

    mutating func clear() { colors = [] }

    var hexes: [String] { colors.map(\.hex) }
}

/// The Colour Picker widget's state: runs the system eyedropper, copies the result and
/// remembers the swatches between launches. Main thread only.
final class ColorPickerCenter {
    static let shared = ColorPickerCenter()
    static let didChange = Notification.Name("NotchOrbit.colorsDidChange")
    private static let key = "NotchOrbit.pickedColors"

    private let defaults: UserDefaults
    private(set) var history: ColorHistory
    /// The eyedropper is up: the click that picks a colour must not close the panel.
    private(set) var isSampling = false
    private var sampler: NSColorSampler?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        history = ColorHistory(hexes: defaults.stringArray(forKey: Self.key) ?? [])
    }

    /// Shows the system eyedropper; the picked colour's hex goes on the clipboard.
    func pick(completion: @escaping (PickedColor?) -> Void) {
        guard !isSampling else { return }
        isSampling = true
        let sampler = NSColorSampler()
        self.sampler = sampler
        sampler.show { [weak self] color in
            guard let self else { return }
            self.sampler = nil
            // The picking click reaches the overlay's click monitor in the same event; let it pass first.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.isSampling = false }
            let picked = color.flatMap(PickedColor.init)
            if let picked { self.record(picked) }
            completion(picked)
        }
    }

    /// Adds a colour to the swatches and copies its hex.
    func record(_ color: PickedColor) {
        history.add(color)
        save()
        copy(color.hex)
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func select(_ color: PickedColor) {
        history.add(color)
        save()
    }

    func clear() {
        history.clear()
        save()
    }

    private func save() {
        defaults.set(history.hexes, forKey: Self.key)
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }
}

/// The panel's Colours tab: an eyedropper button, the current colour with its hex, RGB
/// and HSL (click one to copy it) and the recent swatches. Flipped (y down).
final class ColorPanelView: PanelCanvasView {
    enum Target: Equatable { case pick, copy(Int), swatch(Int), clear }

    struct Layout {
        let pick: CGRect
        let preview: CGRect
        let values: [CGRect]
        let swatches: [CGRect]
        let clear: CGRect
    }

    var onToast: ((String) -> Void)?
    private let center: ColorPickerCenter
    private var observer: NSObjectProtocol?

    init(frame: NSRect, center: ColorPickerCenter = .shared) {
        self.center = center
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        observer = NotificationCenter.default.addObserver(forName: ColorPickerCenter.didChange, object: center, queue: .main) { [weak self] _ in
            self?.needsDisplay = true
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    static func layout(in bounds: CGRect, swatches count: Int) -> Layout {
        let preview = CGRect(x: bounds.minX, y: bounds.minY, width: 120, height: max(0, bounds.height - 46))
        let pick = CGRect(x: bounds.minX, y: bounds.maxY - 36, width: 120, height: 36)
        let left = preview.maxX + 14
        let width = max(0, bounds.maxX - left)
        let values = (0 ..< 3).map { CGRect(x: left, y: bounds.minY + CGFloat($0) * 30, width: width, height: 26) }
        let side: CGFloat = 26, gap: CGFloat = 5
        let fits = max(0, Int(((width - 44 + gap) / (side + gap)).rounded(.down)))
        let swatches = (0 ..< min(count, fits)).map { CGRect(x: left + CGFloat($0) * (side + gap), y: bounds.maxY - side - 5, width: side, height: side) }
        let clear = CGRect(x: bounds.maxX - 40, y: bounds.maxY - side - 5, width: 40, height: side)
        return Layout(pick: pick, preview: preview, values: values, swatches: swatches, clear: clear)
    }

    static func target(at point: CGPoint, in bounds: CGRect, swatches count: Int) -> Target? {
        let layout = layout(in: bounds, swatches: count)
        if layout.pick.contains(point) || layout.preview.contains(point) { return .pick }
        if count > 0, let index = layout.values.firstIndex(where: { $0.contains(point) }) { return .copy(index) }
        if let index = layout.swatches.firstIndex(where: { $0.contains(point) }) { return .swatch(index) }
        if count > 0, layout.clear.contains(point) { return .clear }
        return nil
    }

    private func notations(_ color: PickedColor) -> [(label: String, value: String)] {
        [("HEX", color.hex), ("RGB", color.rgb), ("HSL", color.hsl)]
    }

    override func mouseDown(with event: NSEvent) {
        let colors = center.history.colors
        switch Self.target(at: convert(event.locationInWindow, from: nil), in: bounds, swatches: colors.count) {
        case .pick:
            center.pick { [weak self] color in
                if let color { self?.onToast?("\(color.hex) copied") }
            }
        case .copy(let index):
            guard let color = colors.first else { return }
            let value = notations(color)[index].value
            center.copy(value)
            onToast?("\(value) copied")
        case .swatch(let index):
            center.select(colors[index])
        case .clear:
            center.clear()
        case nil:
            break
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard bounds.width > 260, bounds.height > 90 else { return }
        let colors = center.history.colors
        let layout = Self.layout(in: bounds, swatches: colors.count)
        let current = colors.first

        // Current colour
        let preview = NSBezierPath(roundedRect: layout.preview, xRadius: 12, yRadius: 12)
        (current?.nsColor ?? NSColor.white.withAlphaComponent(0.06)).setFill()
        preview.fill()
        NSColor.white.withAlphaComponent(0.18).setStroke()
        preview.lineWidth = 1
        preview.stroke()
        if let current {
            PanelDrawing.draw(current.hex, centeredIn: layout.preview, size: 13, weight: .bold, color: current.isLight ? .black : .white)
        } else {
            PanelDrawing.draw("No colour yet", centeredIn: layout.preview, size: 10.5, weight: .medium, color: NSColor.white.withAlphaComponent(0.5))
        }

        // Eyedropper
        NSColor(srgbRed: 0.40, green: 0.78, blue: 1.0, alpha: 0.85).setFill()
        NSBezierPath(roundedRect: layout.pick, xRadius: 9, yRadius: 9).fill()
        PanelDrawing.drawSymbol("eyedropper", in: CGRect(x: layout.pick.minX + 8, y: layout.pick.minY, width: 22, height: layout.pick.height),
                                pointSize: 12, color: .black)
        PanelDrawing.draw("Pick a colour", at: CGPoint(x: layout.pick.minX + 34, y: layout.pick.midY - 7.5), size: 11.5, weight: .semibold,
                          color: .black, align: .left)

        // Notations
        guard let current else {
            PanelDrawing.draw("Click Pick a colour, then click anything on the screen.", at: CGPoint(x: layout.values[0].minX, y: layout.values[0].minY + 6),
                              size: 11, weight: .medium, color: NSColor.white.withAlphaComponent(0.5), align: .left, maxWidth: layout.values[0].width)
            return
        }
        for (entry, rect) in zip(notations(current), layout.values) {
            NSColor.white.withAlphaComponent(0.06).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7).fill()
            PanelDrawing.draw(entry.label, at: CGPoint(x: rect.minX + 9, y: rect.midY - 6), size: 9, weight: .semibold,
                              color: NSColor.white.withAlphaComponent(0.45), align: .left)
            PanelDrawing.draw(entry.value, at: CGPoint(x: rect.minX + 42, y: rect.midY - 7.5), size: 12, weight: .semibold, color: .white, align: .left,
                              maxWidth: rect.width - 96)
            PanelDrawing.draw("copy", at: CGPoint(x: rect.maxX - 9, y: rect.midY - 6), size: 9, weight: .semibold,
                              color: NSColor.white.withAlphaComponent(0.4), align: .right)
        }

        // Swatches
        for (index, rect) in layout.swatches.enumerated() {
            let swatch = NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7)
            colors[index].nsColor.setFill()
            swatch.fill()
            NSColor.white.withAlphaComponent(index == 0 ? 0.9 : 0.2).setStroke()
            swatch.lineWidth = index == 0 ? 1.5 : 1
            swatch.stroke()
        }
        PanelDrawing.draw("Clear", centeredIn: layout.clear, size: 9.5, weight: .semibold, color: NSColor.white.withAlphaComponent(0.55))
    }
}
