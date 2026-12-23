import AppKit
import Combine

/// Where everything in the Mic tab sits for a given size, so the same tab works in the
/// small panel, the maximized one and anything between. Wider means more effect chips
/// per row and, once seven buttons fit side by side, one row of buttons instead of two;
/// the chips then take whatever height is left, between a symbol-only minimum and a
/// roomy maximum, and spare height is shared out between the sections.
struct MicLayout: Equatable {
    static let headerHeight: CGFloat = 24
    static let gap: CGFloat = 6
    static let sectionGap: CGFloat = 10
    static let sliderHeight: CGFloat = 22
    static let minChipWidth: CGFloat = 84
    static let minChipHeight: CGFloat = 28
    static let maxChipHeight: CGFloat = 68
    /// Chips at least this tall show the effect's name under its symbol.
    static let titledChipHeight: CGFloat = 40
    static let minButtonWidth: CGFloat = 100
    /// The list of sounds under the header: three rows, the rest scrolls.
    static let mediaHeight: CGFloat = 3 * MediaGrid.rowHeight + 2 * MediaGrid.gap
    static let maxColumns = 8

    let columns: Int
    let buttonRows: Int
    /// One rect per effect, in order.
    let chips: [CGRect]
    /// Pitch, effect amount, volume.
    let sliders: [CGRect]
    /// One rect per button, in order; the first three are the top row when there are two.
    let buttons: [CGRect]
    let meter: CGRect
    /// The scrollable list of sounds, music and videos.
    let media: CGRect

    init(size: CGSize, effects: Int, buttons count: Int) {
        let width = max(size.width, 1)
        let oneRowWidth = (width - Self.gap * CGFloat(count - 1)) / CGFloat(max(count, 1))
        buttonRows = oneRowWidth >= Self.minButtonWidth || count < 4 ? 1 : 2
        let buttonHeight: CGFloat = buttonRows == 1 ? 34 : 30
        let buttonsHeight = CGFloat(buttonRows) * buttonHeight + CGFloat(buttonRows - 1) * Self.gap

        media = CGRect(x: 0, y: Self.headerHeight + Self.sectionGap, width: width, height: Self.mediaHeight)
        let gridTop = media.maxY + Self.sectionGap
        let fixed = gridTop + Self.sectionGap + Self.sliderHeight + Self.sectionGap + buttonsHeight
        // As many chips per row as fit at a comfortable width; more (narrower ones) if
        // that many rows wouldn't fit the height even at their smallest.
        var perRow = max(2, min(Self.maxColumns, Int((width + Self.gap) / (Self.minChipWidth + Self.gap))))
        func rowsNeeded(_ perRow: Int) -> Int { max(1, (effects + perRow - 1) / perRow) }
        func fits(_ perRow: Int) -> Bool {
            let rows = CGFloat(rowsNeeded(perRow))
            return fixed + rows * Self.minChipHeight + (rows - 1) * Self.gap <= size.height
        }
        while perRow < effects, !fits(perRow) { perRow += 1 }
        columns = perRow
        let chipRows = rowsNeeded(perRow)
        let chipGaps = CGFloat(chipRows - 1) * Self.gap
        let chipHeight = min(Self.maxChipHeight, max(Self.minChipHeight, ((size.height - fixed - chipGaps) / CGFloat(chipRows)).rounded(.down)))
        let gridHeight = CGFloat(chipRows) * chipHeight + chipGaps
        // Height the chips didn't take goes into the two gaps around the sliders.
        let spare = max(0, size.height - fixed - gridHeight)
        let slidersTop = gridTop + gridHeight + Self.sectionGap + (spare / 2).rounded(.down)

        let chipWidth = (width - Self.gap * CGFloat(columns - 1)) / CGFloat(columns)
        chips = (0 ..< effects).map { i in
            CGRect(x: CGFloat(i % perRow) * (chipWidth + Self.gap), y: gridTop + CGFloat(i / perRow) * (chipHeight + Self.gap),
                   width: chipWidth, height: chipHeight)
        }

        let sliderWidth = (width - Self.sectionGap * 2) / 3
        sliders = (0 ..< 3).map { i in
            CGRect(x: CGFloat(i) * (sliderWidth + Self.sectionGap), y: slidersTop, width: sliderWidth, height: Self.sliderHeight)
        }

        // Two rows: the three voice switches above the four older buttons.
        let rows: [Range<Int>] = buttonRows == 1 ? [0 ..< count] : [0 ..< 3, 3 ..< count]
        var placed: [CGRect] = []
        for (r, row) in rows.enumerated() {
            let buttonWidth = (width - Self.gap * CGFloat(row.count - 1)) / CGFloat(max(row.count, 1))
            let below = CGFloat(rows.count - r)
            let y = size.height - below * buttonHeight - (below - 1) * Self.gap
            for i in 0 ..< row.count {
                placed.append(CGRect(x: CGFloat(i) * (buttonWidth + Self.gap), y: y, width: buttonWidth, height: buttonHeight))
            }
        }
        buttons = placed

        let meterWidth = min(128, (width * 0.28).rounded())
        meter = CGRect(x: width - meterWidth, y: 6, width: meterWidth, height: Self.headerHeight - 12)
    }
}

/// Content of the panel's Mic tab: the microphone in use with a live level meter,
/// a grid of voice effects, pitch / effect / volume sliders, and buttons for
/// playthrough, recording and stay-on. Choices go straight into the settings
/// store; `VoiceChanger.shared` does the audio work. Flipped (y down).
final class MicPanelView: PanelCanvasView {
    /// Mirrors `StatsSettings.mic`; the panel sets it whenever settings change.
    var settings = MicSettings() {
        didSet {
            guard settings != oldValue else { return }
            syncControls()
            if settings.mediaFolder != oldValue.mediaFolder, active { reloadMedia() }
            needsDisplay = true
        }
    }
    /// Where voice recordings go; the panel sets this from the user's settings.
    var saveDirectory = StatsSettings.defaultPhotoDirectory

    private let changer = VoiceChanger.shared
    private let toast = ToastView(frame: .zero)
    private let mediaList = MediaListView(frame: .zero)
    /// The folder the list was last filled from, to skip scans that would change nothing.
    private var scannedFolder: String?
    private let pitchSlider = PanelSlider(title: "Pitch", range: MicSettings.pitchRange)
    private let amountSlider = PanelSlider(title: "Effect", range: MicSettings.amountRange)
    private let volumeSlider = PanelSlider(title: "Volume", range: MicSettings.volumeRange)
    private var subscriptions = Set<AnyCancellable>()
    private var recTimer: Timer?
    private var active = false
    /// The size the chips and buttons were last drawn for.
    private(set) var drawnBodySize = CGSize.zero

    /// Smoothed level and held peak, 0…1 on a −60…0 dBFS scale.
    private var level: CGFloat = 0
    private var peak: CGFloat = 0
    private var peakHoldUntil: CFTimeInterval = 0

    private let accent = NSColor(srgbRed: 0.62, green: 0.80, blue: 1.0, alpha: 1)
    private let recordColor = NSColor(srgbRed: 1.0, green: 0.30, blue: 0.30, alpha: 1)

    private enum Button: CaseIterable { case mute, noiseGate, boost, playthrough, record, stayOn, useAsMic }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay

        pitchSlider.format = { v in
            let n = Int(v.rounded())
            return n > 0 ? "+\(n) st" : "\(n) st"
        }
        pitchSlider.snap = 1
        pitchSlider.onChange = { v in SettingsStore.shared.settings.stats.mic.pitch = v }
        amountSlider.format = { "\(Int($0.rounded()))%" }
        amountSlider.onChange = { v in SettingsStore.shared.settings.stats.mic.amount = v.rounded() }
        volumeSlider.format = { "\(Int($0.rounded()))%" }
        volumeSlider.onChange = { v in SettingsStore.shared.settings.stats.mic.volume = v.rounded() }
        for slider in [pitchSlider, amountSlider, volumeSlider] { addSubview(slider) }
        addSubview(mediaList)
        addSubview(toast)
        mediaList.onToggle = { [weak self] item in self?.toggle(item) }
        mediaList.onMessageClick = { [weak self] in
            guard let self else { return }
            NotificationCenter.default.post(name: StatsPanelView.openSettingsRequested, object: self)
        }
        changer.$nowPlaying.receive(on: DispatchQueue.main).sink { [weak self] url in self?.mediaList.playing = url }
            .store(in: &subscriptions)
        syncControls()

        changer.$state.receive(on: DispatchQueue.main).sink { [weak self] state in
            guard let self else { return }
            if case .failed(let message) = state, self.active { self.toast.show(message, duration: 4) }
            self.needsDisplay = true
        }.store(in: &subscriptions)
        changer.$inputName.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.needsDisplay = true }
            .store(in: &subscriptions)
        changer.$isRecording.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.syncRecordingTimer() }
            .store(in: &subscriptions)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit { recTimer?.invalidate() }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Control

    /// Listen while the tab is showing. Stopping hands over to the engine's own
    /// stay-on rule, so playthrough can continue after the panel closes.
    func setActive(_ on: Bool) {
        guard on != active else { return }
        active = on
        if on {
            changer.onLevel = { [weak self] rms, peak in self?.ingest(rms: rms, peak: peak) }
            changer.onMediaError = { [weak self] message in self?.toast.show(message, duration: 4) }
            changer.panelOpen = true
            reloadMedia()
        } else {
            changer.panelOpen = false
            changer.onLevel = nil
            changer.onMediaError = nil
            toast.hide()
            level = 0
            peak = 0
        }
        needsDisplay = true
    }

    private func syncControls() {
        pitchSlider.value = settings.pitch
        amountSlider.value = settings.amount
        volumeSlider.value = settings.volume
        volumeSlider.isDimmed = !settings.playthrough
    }

    // MARK: Sounds

    /// What the list says when it has nothing to list.
    static func mediaMessage(folder: String?, count: Int) -> String? {
        guard let folder else { return "Choose a folder of sounds, music or videos in Settings › Microphone" }
        return count == 0 ? "No audio or video files in “\(URL(fileURLWithPath: folder).lastPathComponent)”" : nil
    }

    /// Fills the list from the chosen folder. The folder is read off the main thread
    /// (it may be large, or on a slow disk) each time the tab opens, so new files show up.
    private func reloadMedia() {
        let folder = settings.mediaFolder
        guard let folder else {
            scannedFolder = nil
            mediaList.items = []
            mediaList.message = Self.mediaMessage(folder: nil, count: 0)
            return
        }
        if scannedFolder != folder { mediaList.items = [] }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let items = MediaLibrary.items(in: URL(fileURLWithPath: folder, isDirectory: true))
            DispatchQueue.main.async {
                guard let self, self.settings.mediaFolder == folder else { return }
                self.scannedFolder = folder
                self.mediaList.message = Self.mediaMessage(folder: folder, count: items.count)
                if self.mediaList.items != items { self.mediaList.items = items }
            }
        }
    }

    private func toggle(_ item: MediaItem) {
        if changer.nowPlaying == item.url {
            changer.stopMedia()
            return
        }
        changer.playMedia(item.url)
        guard changer.nowPlaying != nil else { return }
        if !settings.useAsMicrophone, !settings.playthrough {
            toast.show("“\(item.name)” is playing into your voice. Turn on Use as Mic to send it to a call, or Play Through to hear it.", duration: 5)
        }
    }

    private func syncRecordingTimer() {
        recTimer?.invalidate()
        recTimer = nil
        if changer.isRecording {
            recTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.needsDisplay = true }
        }
        needsDisplay = true
    }

    // MARK: Levels

    private static func normalized(_ linear: Float) -> CGFloat {
        let db = 20 * log10(max(Double(linear), 1e-6))
        return CGFloat(min(1, max(0, (db + 60) / 60)))
    }

    private func ingest(rms: Float, peak sample: Float) {
        guard active else { return }
        let now = CACurrentMediaTime()
        let target = Self.normalized(rms)
        level = target > level ? target : level * 0.82 + target * 0.18
        let instantPeak = Self.normalized(sample)
        if instantPeak >= peak {
            peak = instantPeak
            peakHoldUntil = now + 1.2
        } else if now > peakHoldUntil {
            peak = max(instantPeak, peak - 0.015)
        }
        setNeedsDisplay(headerRect)
    }

    // MARK: Geometry

    private var grid: MicLayout {
        MicLayout(size: bounds.size, effects: VoiceEffect.allCases.count, buttons: Button.allCases.count)
    }

    private var headerRect: CGRect { CGRect(x: 0, y: 0, width: bounds.width, height: MicLayout.headerHeight) }
    private var meterRect: CGRect { grid.meter }
    /// The microphone name / status in the header; click it to pick a microphone.
    private var microphoneRect: CGRect { CGRect(x: 0, y: 0, width: meterRect.minX - 10, height: MicLayout.headerHeight) }

    private func chipRects() -> [(VoiceEffect, CGRect)] { Array(zip(VoiceEffect.allCases, grid.chips)) }

    private func buttonRect(_ button: Button) -> CGRect {
        guard let index = Button.allCases.firstIndex(of: button) else { return .zero }
        return grid.buttons[index]
    }

    override func layout() {
        super.layout()
        let grid = self.grid
        for (slider, frame) in zip([pitchSlider, amountSlider, volumeSlider], grid.sliders) { slider.frame = frame }
        mediaList.frame = grid.media
        let toastSize = toast.fittingSize(maxWidth: bounds.width - 24)
        toast.frame = CGRect(x: bounds.midX - toastSize.width / 2, y: grid.media.maxY + 14,
                             width: toastSize.width, height: toastSize.height)
    }

    // MARK: Interaction

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if microphoneRect.contains(p) {
            showMicrophoneMenu(at: p)
            return
        }
        if let hit = chipRects().first(where: { $0.1.contains(p) }) {
            SettingsStore.shared.settings.stats.mic.effect = hit.0
            return
        }
        for button in Button.allCases where buttonRect(button).contains(p) {
            press(button)
            return
        }
    }

    // MARK: Microphone picker

    /// Lists the real input devices (never a loopback device) with the current choice
    /// ticked. "System default" follows System Settings › Sound › Input, except that a
    /// loopback device there is skipped in favour of a real microphone.
    private func showMicrophoneMenu(at point: CGPoint) {
        let inputs = AudioDevices.inputs().filter { !AudioDevices.isLoopback($0) }
        let menu = NSMenu()
        menu.autoenablesItems = false
        let header = NSMenuItem(title: "Microphone", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        let systemDefault = AudioDevices.defaultDevice(input: true).flatMap { id in inputs.first { $0.id == id } }
        let defaultTitle = systemDefault.map { "System default (\($0.name))" } ?? "System default"
        let defaultItem = NSMenuItem(title: defaultTitle, action: #selector(microphoneChosen(_:)), keyEquivalent: "")
        defaultItem.target = self
        defaultItem.state = settings.inputDeviceUID == nil ? .on : .off
        menu.addItem(defaultItem)
        menu.addItem(.separator())
        for device in inputs {
            let item = NSMenuItem(title: device.name, action: #selector(microphoneChosen(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = device.uid
            item.state = settings.inputDeviceUID == device.uid ? .on : .off
            menu.addItem(item)
        }
        if let chosen = settings.inputDeviceUID, !inputs.contains(where: { $0.uid == chosen }) {
            let missing = NSMenuItem(title: "Chosen microphone not connected (using the system default)", action: nil, keyEquivalent: "")
            missing.isEnabled = false
            menu.addItem(missing)
        }
        if inputs.isEmpty {
            let none = NSMenuItem(title: "No microphone found", action: nil, keyEquivalent: "")
            none.isEnabled = false
            menu.addItem(none)
        }
        menu.popUp(positioning: nil, at: CGPoint(x: microphoneRect.minX, y: microphoneRect.maxY + 2), in: self)
    }

    @objc private func microphoneChosen(_ sender: NSMenuItem) {
        let uid = sender.representedObject as? String
        guard uid != settings.inputDeviceUID else { return }
        SettingsStore.shared.settings.stats.mic.inputDeviceUID = uid
        let name = uid.flatMap { chosen in AudioDevices.inputs().first { $0.uid == chosen }?.name } ?? "the system default microphone"
        toast.show("Listening to \(name)")
    }

    private func press(_ button: Button) {
        switch button {
        case .mute:
            let on = !settings.muted
            SettingsStore.shared.settings.stats.mic.muted = on
            toast.show(on ? "Muted: your voice is off. Sounds and app sound keep playing." : "Unmuted")
        case .noiseGate:
            let on = !settings.noiseGate
            SettingsStore.shared.settings.stats.mic.noiseGate = on
            if on { toast.show("Noise gate on: background noise between words is cut") }
        case .boost:
            let on = !settings.boost
            SettingsStore.shared.settings.stats.mic.boost = on
            if on { toast.show("Boost on: your voice is 6 dB louder, limited so it can't clip") }
        case .playthrough:
            let on = !settings.playthrough
            SettingsStore.shared.settings.stats.mic.playthrough = on
            if on, settings.useAsMicrophone {
                toast.show("You now hear what the call hears, a moment late. Use headphones so the microphone doesn't pick it up.", duration: 5)
            } else if on, settings.outputDeviceUID == nil {
                toast.show("Playing your voice through the speakers — use headphones to avoid feedback")
            }
        case .stayOn:
            let on = !settings.stayOn
            SettingsStore.shared.settings.stats.mic.stayOn = on
            if on {
                toast.show(settings.playthrough ? "Mic stays on after the panel closes (while playthrough is on)"
                                                : "Turn on Play Through to keep the mic running after the panel closes")
            }
        case .useAsMic:
            if VirtualMicrophone.isOn {
                VirtualMicrophone.disable()
                toast.show("Your real microphone is the system mic again")
            } else {
                do {
                    try VirtualMicrophone.enable()
                    let name = VirtualMicrophone.device?.name ?? "the loopback device"
                    toast.show("“\(name)” is now the system mic with your \(settings.effect.title) voice. " + VirtualMicrophone.instructions(deviceName: name), duration: 7)
                } catch VirtualMicrophone.Failure.noLoopbackDevice {
                    toast.show(VirtualMicrophone.Failure.noLoopbackDevice.localizedDescription, duration: 4)
                    NotificationCenter.default.post(name: StatsPanelView.openSettingsRequested, object: self)
                } catch {
                    toast.show(error.localizedDescription, duration: 4)
                }
            }
        case .record:
            if changer.isRecording {
                if let url = changer.finishRecording() {
                    toast.show("Recording saved to \(saveDirectory.lastPathComponent) › \(url.lastPathComponent)")
                }
            } else if let error = changer.startRecording(into: saveDirectory) {
                toast.show(error.localizedDescription, duration: 4)
            } else {
                toast.show("Recording your voice with the \(settings.effect.title) effect. Click ■ to stop.")
            }
        }
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard bounds.width > 100, bounds.height > 100 else { return }
        drawHeader()
        // Level-meter ticks only invalidate the header; skip the rest of the panel then.
        if Debug.enabled, bounds.size != drawnBodySize, dirtyRect.maxY <= headerRect.maxY {
            debugLog("[debug] mic tab: only the header was redrawn at", bounds.size, "— the chips and buttons are still drawn for", drawnBodySize)
        }
        guard dirtyRect.maxY > headerRect.maxY else { return }
        drawnBodySize = bounds.size
        for (effect, rect) in chipRects() { drawChip(effect, in: rect) }
        drawButton(.mute, symbol: settings.muted ? "mic.slash.fill" : "mic.fill", title: settings.muted ? "Muted" : "Mute",
                   on: settings.muted, tint: recordColor)
        drawButton(.noiseGate, symbol: "waveform.badge.minus", title: "Noise Gate", on: settings.noiseGate, tint: accent)
        drawButton(.boost, symbol: "speaker.plus.fill", title: "Boost", on: settings.boost, tint: accent)
        drawButton(.playthrough, symbol: settings.playthrough ? "speaker.wave.2.fill" : "speaker.slash.fill",
                   title: "Play Through", on: settings.playthrough, tint: accent)
        drawRecordButton()
        drawButton(.stayOn, symbol: "pin.fill", title: "Stay On", on: settings.stayOn, tint: accent)
        drawButton(.useAsMic, symbol: settings.useAsMicrophone ? "phone.connection.fill" : "phone.fill", title: "Use as Mic",
                   on: settings.useAsMicrophone, tint: NSColor(srgbRed: 0.55, green: 0.9, blue: 0.6, alpha: 1))
    }

    private func drawHeader() {
        let rect = headerRect
        let running = changer.state == .running
        let symbol: String
        let text: String
        let color: NSColor
        switch changer.state {
        case .running:
            symbol = "mic.fill"
            text = changer.inputName ?? "Microphone"
            color = NSColor.white.withAlphaComponent(0.9)
        case .starting:
            symbol = "mic"
            text = "Starting microphone…"
            color = NSColor.white.withAlphaComponent(0.6)
        case .idle:
            symbol = "mic"
            text = "Microphone off"
            color = NSColor.white.withAlphaComponent(0.6)
        case .failed(let message):
            symbol = "mic.slash.fill"
            text = message
            color = NSColor(srgbRed: 1.0, green: 0.55, blue: 0.5, alpha: 1)
        }
        PanelDrawing.drawSymbol(symbol, in: CGRect(x: 0, y: rect.minY, width: 20, height: rect.height), pointSize: 12, color: color)
        // Name, then a chevron right after it: the header is a microphone picker.
        let attrs = PanelDrawing.attributes(size: 11.5, weight: .semibold, color: color)
        let maxTextWidth = microphoneRect.width - 24 - 18
        let measured = min(NSAttributedString(string: text, attributes: attrs).size().width, maxTextWidth)
        let textRect = CGRect(x: 24, y: rect.minY + 4, width: maxTextWidth, height: rect.height - 8)
        draw(text, in: textRect, size: 11.5, weight: .semibold, color: color, truncating: true)
        PanelDrawing.drawSymbol("chevron.down", in: CGRect(x: 24 + measured + 2, y: rect.minY, width: 14, height: rect.height),
                   pointSize: 8, color: color.withAlphaComponent(0.7))
        drawMeter(in: meterRect, lit: running)
    }

    /// Horizontal segmented meter: green → yellow → red, with a peak-hold marker.
    private func drawMeter(in rect: CGRect, lit: Bool) {
        let segments = 16
        let gap: CGFloat = 2
        let width = (rect.width - gap * CGFloat(segments - 1)) / CGFloat(segments)
        for i in 0..<segments {
            let fraction = CGFloat(i) / CGFloat(segments)
            let x = rect.minX + CGFloat(i) * (width + gap)
            let segment = NSBezierPath(roundedRect: CGRect(x: x, y: rect.minY, width: width, height: rect.height),
                                       xRadius: 1.5, yRadius: 1.5)
            let on = lit && fraction < level
            meterColor(forFraction: fraction).withAlphaComponent(on ? 1 : 0.14).setFill()
            segment.fill()
        }
        if lit, peak > 0.02 {
            let x = rect.minX + peak * rect.width
            let marker = NSBezierPath(roundedRect: CGRect(x: min(rect.maxX - 2, x - 1), y: rect.minY, width: 2, height: rect.height),
                                      xRadius: 1, yRadius: 1)
            NSColor.white.withAlphaComponent(0.9).setFill()
            marker.fill()
        }
    }

    private func meterColor(forFraction f: CGFloat) -> NSColor {
        if f >= 0.85 { return NSColor(srgbRed: 1.0, green: 0.36, blue: 0.30, alpha: 1) }
        if f >= 0.60 { return NSColor(srgbRed: 1.0, green: 0.80, blue: 0.25, alpha: 1) }
        return NSColor(srgbRed: 0.35, green: 0.85, blue: 0.50, alpha: 1)
    }

    private func drawChip(_ effect: VoiceEffect, in rect: CGRect) {
        let isSelected = effect == settings.effect
        let background = NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10)
        NSColor.white.withAlphaComponent(isSelected ? 0.18 : 0.06).setFill()
        background.fill()
        if isSelected {
            background.lineWidth = 1
            accent.withAlphaComponent(0.8).setStroke()
            background.stroke()
        }
        let symbolColor = isSelected ? accent : NSColor.white.withAlphaComponent(0.75)
        // A short chip (a small panel) only has room for the symbol; a tall one (the
        // maximized panel) gets a larger symbol and title.
        guard rect.height >= MicLayout.titledChipHeight else {
            PanelDrawing.drawSymbol(effect.symbolName, in: rect, pointSize: 12, color: symbolColor)
            return
        }
        let roomy = rect.height >= 58
        let symbolHeight: CGFloat = roomy ? 26 : 20
        let titleHeight: CGFloat = roomy ? 16 : 14
        let top = rect.minY + (rect.height - symbolHeight - titleHeight - 2) / 2
        PanelDrawing.drawSymbol(effect.symbolName, in: CGRect(x: rect.minX, y: top, width: rect.width, height: symbolHeight),
                   pointSize: roomy ? 16 : 13, color: symbolColor)
        draw(effect.title, in: CGRect(x: rect.minX + 2, y: top + symbolHeight + 2, width: rect.width - 4, height: titleHeight),
             size: roomy ? 11 : 9.5, weight: .semibold, color: NSColor.white.withAlphaComponent(isSelected ? 1 : 0.7), truncating: true)
    }

    private func drawButton(_ button: Button, symbol: String, title: String, on: Bool, tint: NSColor) {
        let rect = buttonRect(button)
        let background = NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9)
        (on ? tint.withAlphaComponent(0.28) : NSColor.white.withAlphaComponent(0.06)).setFill()
        background.fill()
        let color = on ? NSColor.white : NSColor.white.withAlphaComponent(0.75)
        let label = NSAttributedString(string: title, attributes: PanelDrawing.attributes(size: 10.5, weight: .semibold, color: color))
        let symbolWidth: CGFloat = 18
        let total = symbolWidth + 6 + label.size().width
        guard total <= rect.width - 8 else {
            // Too narrow for the words: the symbol alone, centred.
            PanelDrawing.drawSymbol(symbol, in: rect, pointSize: 12, color: on ? tint : color)
            return
        }
        let x = rect.midX - total / 2
        PanelDrawing.drawSymbol(symbol, in: CGRect(x: x, y: rect.minY, width: symbolWidth, height: rect.height), pointSize: 12,
                   color: on ? tint : color)
        label.draw(at: CGPoint(x: x + symbolWidth + 6, y: rect.midY - label.size().height / 2))
    }

    private func drawRecordButton() {
        let rect = buttonRect(.record)
        if changer.isRecording, let start = changer.recordingStartedAt {
            let background = NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9)
            recordColor.withAlphaComponent(0.28).setFill()
            background.fill()
            let seconds = Int(Date().timeIntervalSince(start))
            let label = NSAttributedString(string: String(format: "Stop  %02d:%02d", seconds / 60, seconds % 60),
                                           attributes: PanelDrawing.attributes(size: 11, weight: .bold, color: .white))
            let total = 18 + 6 + label.size().width
            let x = rect.midX - total / 2
            PanelDrawing.drawSymbol("stop.fill", in: CGRect(x: x, y: rect.minY, width: 18, height: rect.height), pointSize: 11, color: recordColor)
            label.draw(at: CGPoint(x: x + 24, y: rect.midY - label.size().height / 2))
        } else {
            drawButton(.record, symbol: "record.circle", title: "Record", on: false, tint: recordColor)
        }
    }

    // MARK: Text helpers

    /// Vertically centred in `rect`; left-aligned when truncating, centred otherwise.
    private func draw(_ text: String, in rect: CGRect, size: CGFloat, weight: NSFont.Weight, color: NSColor, truncating: Bool) {
        var attrs = PanelDrawing.attributes(size: size, weight: weight, color: color)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        paragraph.alignment = truncating && rect.minX < 30 ? .left : .center
        attrs[.paragraphStyle] = paragraph
        let a = NSAttributedString(string: text, attributes: attrs)
        let height = a.size().height
        a.draw(in: CGRect(x: rect.minX, y: rect.midY - height / 2, width: rect.width, height: height))
    }
}

/// Compact slider drawn to match the panel: title on the left, track with a knob,
/// value on the right. Drag anywhere on the track to set it.
final class PanelSlider: PanelCanvasView {
    let title: String
    let range: ClosedRange<Double>
    var value: Double = 0 { didSet { needsDisplay = true } }
    /// Round to multiples of this while dragging (nil = continuous).
    var snap: Double?
    var format: (Double) -> String = { String(Int($0.rounded())) }
    var onChange: ((Double) -> Void)?
    var isDimmed = false { didSet { alphaValue = isDimmed ? 0.45 : 1 } }

    private let titleWidth: CGFloat = 44
    private let valueWidth: CGFloat = 40
    private let accent = NSColor(srgbRed: 0.62, green: 0.80, blue: 1.0, alpha: 1)

    init(title: String, range: ClosedRange<Double>) {
        self.title = title
        self.range = range
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var trackRect: CGRect {
        CGRect(x: titleWidth, y: bounds.midY - 2, width: max(0, bounds.width - titleWidth - valueWidth - 6), height: 4)
    }

    override func mouseDown(with event: NSEvent) { update(with: event) }
    override func mouseDragged(with event: NSEvent) { update(with: event) }

    private func update(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let track = trackRect
        guard track.width > 0 else { return }
        let fraction = min(1, max(0, (p.x - track.minX) / track.width))
        var v = range.lowerBound + Double(fraction) * (range.upperBound - range.lowerBound)
        if let snap { v = (v / snap).rounded() * snap }
        guard v != value else { return }
        value = v
        onChange?(v)
    }

    override func draw(_ dirtyRect: NSRect) {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .semibold)
        let titleText = NSAttributedString(string: title, attributes: [.font: font, .foregroundColor: NSColor.white.withAlphaComponent(0.6)])
        titleText.draw(at: CGPoint(x: 0, y: bounds.midY - titleText.size().height / 2))

        let track = trackRect
        let base = NSBezierPath(roundedRect: track, xRadius: 2, yRadius: 2)
        NSColor.white.withAlphaComponent(0.14).setFill()
        base.fill()
        let fraction = CGFloat((value - range.lowerBound) / (range.upperBound - range.lowerBound))
        let knobX = track.minX + fraction * track.width
        // Fill from the neutral point (0 when the range straddles it) to the knob.
        let zeroX = range.contains(0) ? track.minX + CGFloat(-range.lowerBound / (range.upperBound - range.lowerBound)) * track.width : track.minX
        let fill = NSBezierPath(roundedRect: CGRect(x: min(zeroX, knobX), y: track.minY, width: abs(knobX - zeroX), height: track.height),
                                xRadius: 2, yRadius: 2)
        accent.withAlphaComponent(0.8).setFill()
        fill.fill()
        let knob = NSBezierPath(ovalIn: CGRect(x: knobX - 6, y: track.midY - 6, width: 12, height: 12))
        NSColor.white.setFill()
        knob.fill()

        let valueText = NSAttributedString(string: format(value), attributes: [.font: font, .foregroundColor: NSColor.white.withAlphaComponent(0.85)])
        valueText.draw(at: CGPoint(x: bounds.width - valueText.size().width, y: bounds.midY - valueText.size().height / 2))
    }
}
