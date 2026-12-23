import AppKit

/// Content of the expanded notch. The tab row holds the widgets chosen in Settings ›
/// Widgets: a Stats tab (graph of the chosen reading with a strip of all readings
/// above it, and network speed as one more chip), a Weather tab (when weather mode is on), a Mic tab (voice effects,
/// playthrough, recording), a Camera tab (webcam preview + mic meter), Clock, Timer,
/// Notes and Clipboard tabs, and screenshot, record / stop and keep-awake buttons. It
/// ends with the maximize button:
/// a larger panel with all the settings below the tab content, which stays open when
/// you click elsewhere. Flipped (y down) like the overlay. Handles its own clicks.
///
/// Tab content is built when its tab is first opened. The camera tab (capture
/// session, audio engine, preview layer) is released again whenever the panel closes.
final class StatsPanelView: PanelCanvasView {
    enum Tab: String, Equatable, CaseIterable {
        case stats, weather, mic, camera, clock, timer, notes, clipboard, radar, colors

        var widget: PanelWidget {
            switch self {
            case .stats:   return .stats
            case .weather: return .weather
            case .mic:     return .mic
            case .camera:  return .camera
            case .clock:   return .clock
            case .timer:   return .timer
            case .notes:   return .notes
            case .clipboard: return .clipboard
            case .radar:   return .radar
            case .colors:  return .colors
            }
        }
    }

    /// Something in the tab row: a tab, or a button.
    enum RowItem: Equatable { case tab(Tab), screenshot, record, keepAwake, maximize }

    /// Posted by a tab that wants the settings shown ("Open Settings" in a message). From
    /// inside the panel the overlay maximizes it; otherwise the app delegate opens the window.
    static let openSettingsRequested = Notification.Name("NotchOrbit.openSettingsRequested")

    /// Panel content height below the notch for the Stats, Weather, Mic and Camera tabs.
    static let baseHeight: CGFloat = 190
    static let weatherHeight: CGFloat = 252
    static let micHeight: CGFloat = 444
    static let cameraHeight: CGFloat = 265
    /// Extra height of the Camera tab for the Face Transform control row.
    static let faceBarHeight: CGFloat = 36
    static let clockHeight: CGFloat = 200
    static let timerHeight: CGFloat = 200
    static let notesHeight: CGFloat = 230
    static let clipboardHeight: CGFloat = 230
    static let colorsHeight: CGFloat = 200
    /// Tall enough for every line of a device's details.
    static let radarHeight: CGFloat = 290
    /// Height of the settings shown below the tab content while the panel is maximized,
    /// and the gap above them.
    static let settingsHeight: CGFloat = 400
    static let settingsGap: CGFloat = 12

    var history: [StatSnapshot] = [] { didSet { needsDisplay = true } }
    var snapshot = StatSnapshot() { didSet { if snapshot != oldValue { needsDisplay = true } } }
    var settings = StatsSettings() {
        didSet {
            guard settings != oldValue else { return }
            needsDisplay = true
            if settings.cameraShape != oldValue.cameraShape || settings.photoDirectory != oldValue.photoDirectory {
                needsLayout = true
            }
            faceBar?.settings = settings.face
            if settings.widgets != oldValue.widgets {
                needsLayout = true
                ensureAvailableTab()
            }
            if settings.face.enabled != oldValue.face.enabled {
                syncCamera()
                needsLayout = true
                if tab == .camera { onPreferredHeightChange?() }
            }
            micView?.settings = settings.mic
            micView?.saveDirectory = settings.photoDirectoryURL
        }
    }
    var interval: Double = 2 { didSet { if interval != oldValue { needsDisplay = true } } }
    /// Latest forecast, its status and the weather settings (drives the Weather tab).
    var weather: (reading: WeatherReading?, status: WeatherService.Status, settings: WeatherSettings)
        = (nil, .idle, WeatherSettings()) {
        didSet {
            let enabledChanged = weather.settings.enabled != oldValue.settings.enabled
            weatherView?.update(reading: weather.reading, status: weather.status, settings: weather.settings)
            if enabledChanged {
                ensureAvailableTab()
                needsLayout = true
            }
            needsDisplay = true
        }
    }
    /// Reading shown in the graph.
    var selected: StatMetric = .cpu { didSet { if selected != oldValue { needsDisplay = true } } }
    /// Which tab's content is showing.
    private(set) var tab: Tab = .stats
    /// Webcam tab selected instead of the stats graph.
    var showingCamera: Bool { tab == .camera }
    /// Called after a user tab click changes `preferredHeight`, so the overlay can re-layout.
    var onPreferredHeightChange: (() -> Void)?

    /// Called when the maximize button is clicked; the overlay owns the panel's size.
    var onToggleMaximize: (() -> Void)?
    /// The overlay is showing the larger panel (set by the overlay).
    var isMaximized = false {
        didSet {
            guard isMaximized != oldValue else { return }
            needsLayout = true
            needsDisplay = true
            syncSettings()
        }
    }

    var preferredHeight: CGFloat {
        Self.preferredHeight(tab: tab, faceEnabled: settings.face.enabled, maximized: isMaximized)
    }

    static func preferredHeight(tab: Tab, faceEnabled: Bool, maximized: Bool) -> CGFloat {
        let extra = maximized ? settingsHeight + settingsGap : 0
        switch tab {
        case .stats:   return baseHeight + extra
        case .weather: return weatherHeight + extra
        case .mic:     return micHeight + extra
        case .camera:  return cameraHeight + (faceEnabled ? faceBarHeight : 0) + extra
        case .clock:   return clockHeight + extra
        case .timer:   return timerHeight + extra
        case .notes:   return notesHeight + extra
        case .clipboard: return clipboardHeight + extra
        case .radar:   return radarHeight + extra
        case .colors:  return colorsHeight + extra
        }
    }

    /// Tabs the panel offers, in the widgets' own order: the chosen widgets that are tabs. The
    /// Weather tab also needs weather mode on. Never empty: Stats is the fallback.
    static func tabs(widgets: [PanelWidget], weatherEnabled: Bool) -> [Tab] {
        var chosen: [Tab] = []
        for widget in widgets {
            guard let tab = Tab(rawValue: widget.rawValue), !chosen.contains(tab), tab != .weather || weatherEnabled else { continue }
            chosen.append(tab)
        }
        return chosen.isEmpty ? [.stats] : chosen
    }

    /// Frames of the tab row for a panel `width` wide, left to right: the tabs and the
    /// screenshot, record and keep-awake buttons in the widgets' order, then the maximize
    /// button. The Stats tab
    /// takes the spare width, and in a crowded row the icon items narrow so it keeps room
    /// for its reading; without it the other items share the row equally.
    static func rowLayout(tabs: [Tab], widgets: [PanelWidget], width: CGFloat) -> [(item: RowItem, rect: CGRect)] {
        var items: [RowItem] = []
        for widget in widgets {
            let item: RowItem?
            switch widget {
            case .screenshot: item = .screenshot
            case .record:     item = .record
            case .keepAwake:  item = .keepAwake
            default:          item = Tab(rawValue: widget.rawValue).flatMap { tabs.contains($0) ? .tab($0) : nil }
            }
            if let item, !items.contains(item) { items.append(item) }
        }
        // A tab that is showing without its widget (the Stats fallback) leads the row.
        items.insert(contentsOf: tabs.map { RowItem.tab($0) }.filter { !items.contains($0) }, at: 0)
        items.append(.maximize)
        let hasStats = tabs.contains(.stats)
        var iconWidth = iconTabWidth
        var statsTakesSpare = hasStats
        if hasStats, items.count > 2 {
            let room = width - maximizeWidth - statsMinWidth - tabGap * CGFloat(items.count - 1)
            let each = room / CGFloat(items.count - 2)
            // Too many widgets for that: Stats becomes an icon like the rest and all share the row.
            if each < minIconTabWidth { statsTakesSpare = false } else { iconWidth = min(iconTabWidth, each) }
        }
        func isFlexible(_ item: RowItem) -> Bool { statsTakesSpare ? item == .tab(.stats) : item != .maximize }
        func fixedWidth(_ item: RowItem) -> CGFloat { item == .maximize ? maximizeWidth : iconWidth }
        let fixed = items.filter { !isFlexible($0) }.map(fixedWidth).reduce(0, +)
        let flexibleCount = CGFloat(items.filter(isFlexible).count)
        let spare = width - fixed - tabGap * CGFloat(items.count - 1)
        let flexible = flexibleCount > 0 ? max(0, spare / flexibleCount) : 0
        var x: CGFloat = 0
        return items.map { item in
            let w = isFlexible(item) ? flexible : fixedWidth(item)
            defer { x += w + tabGap }
            return (item, CGRect(x: x, y: 0, width: w, height: tabHeight))
        }
    }

    private var camera: CameraPreviewView?
    private var faceOutput: FaceOutputView?
    private var faceBar: FaceControlBar?
    private var mic: MicLevelView?
    private var micView: MicPanelView?
    private var weatherView: WeatherPanelView?
    private var clockView: ClockPanelView?
    private var timerView: TimerPanelView?
    private var notesView: NotesPanelView?
    private var notesActive = false
    /// Redraws the Timer tab's time left while a countdown runs and the panel is open.
    private var timerTick: Timer?
    private var clipboardView: ClipboardPanelView?
    private var radarView: RadarPanelView?
    private var colorView: ColorPanelView?
    private var networkView: NetworkPanelView?
    /// The NET chip is selected: the Stats tab shows network speed in place of the graph.
    private(set) var showingNetwork = false
    private var networkObserver: NSObjectProtocol?
    /// All the settings, below the tab content while the panel is maximized.
    private var settingsView: NSView?
    private var toastView: ToastView?
    private var captureObserver: NSObjectProtocol?
    private var timerObservers: [NSObjectProtocol] = []
    private var recTimer: Timer?
    private var screenshotInFlight = false

    private let micWidth: CGFloat = 44
    private static let tabHeight: CGFloat = 36
    private static let tabGap: CGFloat = 4
    private static let iconTabWidth: CGFloat = 44
    private static let minIconTabWidth: CGFloat = 24
    /// Room the Stats tab keeps for its icon and reading in a crowded row.
    private static let statsMinWidth: CGFloat = 104
    private static let maximizeWidth: CGFloat = 36
    private var tabHeight: CGFloat { Self.tabHeight }
    private var tabGap: CGFloat { Self.tabGap }
    private let chipHeight: CGFloat = 26
    private let hotColor = NSColor(srgbRed: 1.0, green: 0.36, blue: 0.22, alpha: 1)
    private let coldColor = NSColor(srgbRed: 0.40, green: 0.78, blue: 1.0, alpha: 1)
    private let recordColor = NSColor(srgbRed: 1.0, green: 0.30, blue: 0.30, alpha: 1)
    private let micAccent = NSColor(srgbRed: 0.62, green: 0.80, blue: 1.0, alpha: 1)
    private let weatherAccent = NSColor(srgbRed: 1.0, green: 0.8, blue: 0.35, alpha: 1)

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        captureObserver = NotificationCenter.default.addObserver(forName: ScreenCaptureService.stateDidChange, object: nil,
                                                                 queue: .main) { [weak self] _ in self?.syncRecordingState() }
        syncRecordingState()
        let center = NotificationCenter.default
        // The NET chip's reading.
        networkObserver = center.addObserver(forName: NetworkSpeedMonitor.didChange, object: nil, queue: .main) { [weak self] _ in
            guard let self, self.tab == .stats else { return }
            self.needsDisplay = true
        }
        timerObservers = [
            center.addObserver(forName: TimerCenter.didChange, object: nil, queue: .main) { [weak self] _ in self?.syncTimerTick() },
            center.addObserver(forName: TimerCenter.didFinish, object: nil, queue: .main) { [weak self] _ in
                guard let self, self.isShowing else { return }
                self.toast.show("Time's up", duration: 4)
            },
        ]
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit {
        if let captureObserver { NotificationCenter.default.removeObserver(captureObserver) }
        timerObservers.forEach(NotificationCenter.default.removeObserver)
        if let networkObserver { NotificationCenter.default.removeObserver(networkObserver) }
        recTimer?.invalidate()
        timerTick?.invalidate()
    }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// The overlay hides the panel when it collapses; that must switch the camera,
    /// the mic tab and the weather backdrop off.
    override var isHidden: Bool {
        didSet { syncTabs() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        syncTabs()
    }

    override func layout() {
        super.layout()
        let area = contentArea
        mic?.frame = CGRect(x: area.maxX - micWidth, y: area.minY, width: micWidth, height: area.height)
        if let camera {
            var cameraArea = CGRect(x: area.minX, y: area.minY, width: max(0, area.width - micWidth - 8), height: area.height)
            camera.shape = settings.cameraShape
            camera.saveDirectory = settings.photoDirectoryURL
            if let faceOutput, let faceBar {
                // Face Transform: input and output feeds side by side, controls in a row below them.
                let barHeight = Self.faceBarHeight - 8
                faceBar.frame = CGRect(x: area.minX, y: area.maxY - barHeight, width: area.width, height: barHeight)
                cameraArea.size.height = max(0, area.height - Self.faceBarHeight)
                mic?.frame.size.height = cameraArea.height
                let paneWidth = max(0, (cameraArea.width - 8) / 2)
                let outputArea = CGRect(x: cameraArea.minX + paneWidth + 8, y: cameraArea.minY, width: paneWidth, height: cameraArea.height)
                cameraArea.size.width = paneWidth
                faceOutput.shape = settings.cameraShape
                faceOutput.frame = settings.cameraShape.frame(in: outputArea)
            }
            camera.frame = settings.cameraShape.frame(in: cameraArea)
        }
        micView?.frame = area
        weatherView?.frame = area
        clockView?.frame = area
        timerView?.frame = area
        notesView?.frame = area
        clipboardView?.frame = area
        radarView?.frame = area
        colorView?.frame = area
        networkView?.frame = graphArea
        settingsView?.frame = settingsArea
        if let toastView {
            let toastSize = toastView.fittingSize(maxWidth: bounds.width - 24)
            toastView.frame = CGRect(x: bounds.midX - toastSize.width / 2, y: area.maxY - toastSize.height - 6,
                                     width: toastSize.width, height: toastSize.height)
        }
    }

    // MARK: Tabs

    /// Show a reading's graph (used when the panel opens). Does not notify the overlay.
    func show(metric: StatMetric) {
        selected = metric
        setTab(availableTabs[0], notify: false)
    }

    /// Debug aid (`NOTCHORBIT_DEBUG_TAB=stats|weather|mic|camera|clock|timer|notes|clipboard|radar|colors`):
    /// select a tab by name.
    func debugSelectTab(named name: String) {
        setTab(Tab(rawValue: name) ?? .stats, notify: true)
    }

    /// The open tab takes typing, so the overlay has to make its window key.
    var wantsKeyboard: Bool { tab == .notes }

    private var availableTabs: [Tab] { Self.tabs(widgets: settings.widgets, weatherEnabled: weather.settings.enabled) }

    /// The open tab's widget was removed (or weather mode switched off): show the first one left.
    private func ensureAvailableTab() {
        let tabs = availableTabs
        if !tabs.contains(tab) { setTab(tabs[0], notify: true) }
        needsDisplay = true
    }

    private func setTab(_ new: Tab, notify: Bool) {
        guard new != tab, availableTabs.contains(new) else { return }
        tab = new
        needsLayout = true
        needsDisplay = true
        syncTabs()
        // The new tab's content fades in rather than snapping.
        let fade = CATransition()
        fade.type = .fade
        fade.duration = 0.12
        layer?.add(fade, forKey: "tab")
        if notify { onPreferredHeightChange?() }
    }

    /// The panel is on screen and showing content.
    private var isShowing: Bool { !isHidden && window != nil }

    private func syncTabs() {
        syncCamera()
        syncMic()
        syncWeather()
        syncClock()
        syncWidgetTabs()
        syncSettings()
    }

    private func syncTimerTick() {
        needsDisplay = true
        let wanted = isShowing && TimerCenter.shared.timer.isRunning
        guard wanted != (timerTick != nil) else { return }
        timerTick?.invalidate()
        timerTick = nil
        guard wanted else { return }
        timerTick = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.needsDisplay = true }
    }

    private func syncWidgetTabs() {
        let showing = isShowing
        syncTimerTick()
        let showToast: (String) -> Void = { [weak self] message in self?.toast.show(message) }

        let showTimer = tab == .timer && showing
        if showTimer, timerView == nil { timerView = install(TimerPanelView(frame: .zero)) }
        timerView?.isHidden = !showTimer
        timerView?.setActive(showTimer)

        let showNotes = tab == .notes && showing
        if showNotes, notesView == nil {
            let view = install(NotesPanelView(frame: .zero))
            view.onToast = showToast
            notesView = view
        }
        if let notesView, notesActive != showNotes {
            notesActive = showNotes
            notesView.isHidden = !showNotes
            notesView.setActive(showNotes)   // loads on show, saves on hide
        }

        let showClipboard = tab == .clipboard && showing
        if showClipboard, clipboardView == nil {
            let view = install(ClipboardPanelView(frame: .zero))
            view.onToast = showToast
            clipboardView = view
        }
        clipboardView?.isHidden = !showClipboard

        let showRadar = tab == .radar && showing
        if showRadar, radarView == nil { radarView = install(RadarPanelView(frame: .zero)) }
        radarView?.isHidden = !showRadar
        radarView?.setActive(showRadar)

        let showColors = tab == .colors && showing
        if showColors, colorView == nil {
            let view = install(ColorPanelView(frame: .zero))
            view.onToast = showToast
            colorView = view
        }
        colorView?.isHidden = !showColors

        // Network speed lives in the Stats tab: sampled while that tab is open (its chip
        // shows the download speed), drawn in place of the graph when the chip is selected.
        let showStats = tab == .stats && showing
        if showStats, networkView == nil { networkView = install(NetworkPanelView(frame: .zero)) }
        networkView?.setActive(showStats)
        networkView?.isHidden = !(showStats && showingNetwork)
    }

    private func syncClock() {
        let show = tab == .clock && isShowing
        if show, clockView == nil { clockView = install(ClockPanelView(frame: .zero)) }
        clockView?.isHidden = !show
        clockView?.setActive(show)
    }

    /// What to do about the settings view when the panel is maximized, restored or closed.
    enum SettingsStep: Equatable { case nothing, reveal, buildAfterMorph, hideThenRemoveAfterMorph }

    /// Building the settings takes 50–280 ms and removing them 20–50 ms (measured). Done
    /// in the click that maximizes or restores the panel, that froze the app before the
    /// morph could start; both now wait until the morph has played.
    static func settingsStep(wanted: Bool, built: Bool) -> SettingsStep {
        switch (wanted, built) {
        case (true, true): return .reveal
        case (true, false): return .buildAfterMorph
        case (false, true): return .hideThenRemoveAfterMorph
        case (false, false): return .nothing
        }
    }

    private var settingsWork: DispatchWorkItem?
    /// What the pending `settingsWork` was scheduled for.
    private var settingsPending: Bool?

    /// The settings exist only while the maximized panel is on screen.
    private func syncSettings() {
        let wanted = isMaximized && isShowing
        let step = Self.settingsStep(wanted: wanted, built: settingsView != nil)
        if step == .nothing || step == .reveal || settingsPending != wanted {
            settingsWork?.cancel()
            settingsWork = nil
            settingsPending = nil
        }
        switch step {
        case .nothing: return
        case .reveal: settingsView?.isHidden = false; return
        case .hideThenRemoveAfterMorph: settingsView?.isHidden = true
        case .buildAfterMorph: break
        }
        guard settingsWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.settingsWork = nil
            self.settingsPending = nil
            if self.isMaximized, self.isShowing {
                guard self.settingsView == nil, let view = InlineSettings.makeView() else { return }
                self.settingsView = self.install(view)
                self.layoutSubtreeIfNeeded()
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 0; fade.toValue = 1
                fade.duration = 0.15
                view.layer?.add(fade, forKey: "fade")
            } else if let view = self.settingsView {
                view.removeFromSuperview()
                self.settingsView = nil
            }
        }
        settingsWork = work
        settingsPending = wanted
        DispatchQueue.main.asyncAfter(deadline: .now() + OverlayView.settleDelay, execute: work)
    }

    /// Adds a tab view underneath the toast, so messages stay on top.
    private func install<V: NSView>(_ view: V) -> V {
        if let toastView { addSubview(view, positioned: .below, relativeTo: toastView) } else { addSubview(view) }
        needsLayout = true
        return view
    }

    private var toast: ToastView {
        if let toastView { return toastView }
        let toast = ToastView(frame: .zero)
        addSubview(toast)
        toastView = toast
        return toast
    }

    private func syncCamera() {
        guard showingCamera, isShowing else {
            // Not just stopped: dropped, so the capture pipeline and audio engine don't
            // stay resident between uses.
            removeFaceViews()
            camera?.stop(); camera?.removeFromSuperview(); camera = nil
            mic?.stop(); mic?.removeFromSuperview(); mic = nil
            return
        }
        if camera == nil { camera = install(CameraPreviewView(frame: .zero)) }
        if mic == nil { mic = install(MicLevelView(frame: .zero)) }
        camera?.start()
        mic?.start()
        if settings.face.enabled {
            if faceBar == nil {
                let output = install(FaceOutputView(frame: .zero))
                let bar = install(FaceControlBar(frame: .zero))
                bar.output = output
                bar.camera = camera
                bar.onToast = { [weak self] message, duration in self?.toast.show(message, duration: duration) }
                bar.settings = settings.face
                faceOutput = output
                faceBar = bar
                camera?.caption = "INPUT"
                bar.setActive(true)
            }
        } else {
            removeFaceViews()
        }
    }

    /// Ends the session with the panel, unless it is pinned to the virtual camera.
    private func removeFaceViews() {
        guard faceBar != nil else { return }
        faceBar?.setActive(false)
        faceBar?.removeFromSuperview(); faceBar = nil
        faceOutput?.removeFromSuperview(); faceOutput = nil
        camera?.caption = nil
        needsLayout = true
    }

    private func syncMic() {
        let show = tab == .mic && isShowing
        if show, micView == nil {
            let view = install(MicPanelView(frame: .zero))
            view.settings = settings.mic
            view.saveDirectory = settings.photoDirectoryURL
            micView = view
        }
        micView?.isHidden = !show
        micView?.setActive(show)
    }

    private func syncWeather() {
        let show = tab == .weather && isShowing
        if show, weatherView == nil {
            let view = install(WeatherPanelView(frame: .zero))
            view.update(reading: weather.reading, status: weather.status, settings: weather.settings)
            weatherView = view
        }
        weatherView?.isHidden = !show
        weatherView?.setActive(show)
    }

    /// The open tab's content. While maximized it keeps its usual height and the
    /// settings take the rest of the panel below it.
    private var contentArea: CGRect {
        var height = bounds.height - tabHeight - 8
        if isMaximized {
            // The panel is 10 pt shorter than `preferredHeight` (the overlay's bottom margin).
            let usual = Self.preferredHeight(tab: tab, faceEnabled: settings.face.enabled, maximized: false) - 10
            height = min(height, usual - tabHeight - 8)
        }
        return CGRect(x: 0, y: tabHeight + 8, width: bounds.width, height: max(0, height))
    }

    private var settingsArea: CGRect {
        let top = contentArea.maxY + Self.settingsGap
        return CGRect(x: 0, y: top, width: bounds.width, height: max(0, bounds.height - top))
    }

    private var row: [(item: RowItem, rect: CGRect)] {
        Self.rowLayout(tabs: availableTabs, widgets: settings.widgets, width: bounds.width)
    }

    /// A chip above the Stats graph: one of the readings, or network speed.
    enum Chip: Equatable {
        case metric(StatMetric)
        case network

        static let all: [Chip] = StatMetric.allCases.map { .metric($0) } + [.network]
    }

    /// Chips along the top of the Stats tab content, equal widths across `area`.
    static func chipRects(in area: CGRect, height: CGFloat) -> [(chip: Chip, rect: CGRect)] {
        let width = (area.width - tabGap * CGFloat(Chip.all.count - 1)) / CGFloat(Chip.all.count)
        return Chip.all.enumerated().map { i, chip in
            (chip, CGRect(x: area.minX + CGFloat(i) * (width + tabGap), y: area.minY, width: width, height: height))
        }
    }

    private func chipRects() -> [(chip: Chip, rect: CGRect)] { Self.chipRects(in: contentArea, height: chipHeight) }

    /// Shows a reading's graph, or network speed, in the Stats tab.
    func select(_ chip: Chip) {
        switch chip {
        case .metric(let metric):
            selected = metric
            showingNetwork = false
        case .network:
            showingNetwork = true
        }
        syncWidgetTabs()
        needsDisplay = true
    }

    private var graphArea: CGRect {
        let area = contentArea
        return CGRect(x: area.minX, y: area.minY + chipHeight + 6, width: area.width, height: max(0, area.height - chipHeight - 6))
    }

    // MARK: Interaction

    // MARK: Hover and press feedback

    /// The tab-row item under the pointer, and the one just clicked.
    private var hoveredRect: CGRect? {
        didSet { if hoveredRect != oldValue { setNeedsDisplay(rowBand) } }
    }
    private var pressedRect: CGRect? {
        didSet { if pressedRect != oldValue { setNeedsDisplay(rowBand) } }
    }
    private var rowBand: CGRect { CGRect(x: 0, y: 0, width: bounds.width, height: tabHeight + 2) }
    private var hoverArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        hoverArea = area
    }

    /// How strongly a tab-row item's background shows: the open tab, one being clicked,
    /// one under the pointer, or at rest.
    static func tabBackgroundAlpha(selected: Bool, pressed: Bool, hovered: Bool) -> CGFloat {
        if pressed { return 0.26 }
        if selected { return hovered ? 0.2 : 0.16 }
        return hovered ? 0.12 : 0.06
    }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        hoveredRect = row.first { $0.rect.contains(p) }?.rect
    }

    override func mouseExited(with event: NSEvent) { hoveredRect = nil }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let hit = row.first(where: { $0.rect.contains(p) }) {
            // A brief flash so every click is seen to land, whatever it starts.
            pressedRect = hit.rect
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in self?.pressedRect = nil }
            switch hit.item {
            case .tab(let tab): setTab(tab, notify: true)
            case .screenshot:   takeScreenshot()
            case .record:       toggleRecording()
            case .keepAwake:    toggleKeepAwake()
            case .maximize:     onToggleMaximize?()
            }
        } else if tab == .stats, let hit = chipRects().first(where: { $0.rect.contains(p) }) {
            select(hit.chip)
        }
        if Debug.enabled { debugLog("[debug] panel click at", p, "frame:", frame, "selected:", selected, "tab:", tab) }
    }

    // MARK: Screenshot & recording

    private func takeScreenshot() {
        guard !screenshotInFlight else { return }
        screenshotInFlight = true
        needsDisplay = true
        let directory = settings.photoDirectoryURL
        ScreenCaptureService.shared.takeScreenshot(into: directory) { [weak self] result in
            guard let self else { return }
            self.screenshotInFlight = false
            self.needsDisplay = true
            switch result {
            case .success(let url):
                self.toast.show("Screenshot saved to \(directory.lastPathComponent) › \(url.lastPathComponent)")
            case .failure(let error):
                self.toast.show(error.localizedDescription, duration: 4)
            }
        }
    }

    private func toggleKeepAwake() {
        let keepAwake = KeepAwake.shared
        if keepAwake.set(!keepAwake.isOn) {
            toast.show(keepAwake.isOn ? "Keeping the display awake until you switch this off." : "The display can sleep again.")
        } else {
            toast.show("Keep Awake could not be switched on.", duration: 4)
        }
        needsDisplay = true
    }

    private func toggleRecording() {
        let service = ScreenCaptureService.shared
        if service.isRecording {
            let directory = settings.photoDirectoryURL
            service.stopRecording { [weak self] result in
                guard let self else { return }
                switch result {
                case .success(let url):
                    self.toast.show("Recording saved to \(directory.lastPathComponent) › \(url.lastPathComponent)")
                case .failure(let error):
                    self.toast.show(error.localizedDescription, duration: 4)
                }
            }
        } else if let error = service.startRecording(into: settings.photoDirectoryURL) {
            toast.show(error.localizedDescription, duration: 4)
        } else {
            toast.show("Recording the screen. Click ■ to stop.")
        }
    }

    /// Redraw the record button and keep its timer ticking while a recording runs.
    private func syncRecordingState() {
        recTimer?.invalidate()
        recTimer = nil
        if ScreenCaptureService.shared.isRecording {
            recTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.needsDisplay = true }
        }
        needsDisplay = true
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard bounds.width > 40, bounds.height > tabHeight + 30 else { return }
        for (item, rect) in row {
            switch item {
            case .tab(.stats):   drawStatsTab(rect)
            case .tab(.weather): drawIconTab(rect, symbol: weatherTabSymbol, selected: tab == .weather, accent: weatherAccent)
            case .tab(.mic):     drawIconTab(rect, symbol: micTabSymbol, selected: tab == .mic, accent: micAccent)
            case .tab(.camera):  drawIconTab(rect, symbol: cameraTabSymbol, selected: tab == .camera, accent: coldColor)
            case .tab(.clock):   drawIconTab(rect, symbol: "clock.fill", selected: tab == .clock, accent: coldColor)
            case .screenshot:    drawIconTab(rect, symbol: "camera.viewfinder", selected: false, accent: coldColor,
                                             dimmed: screenshotInFlight)
            case .tab(.timer):   drawTimerTab(rect)
            case .tab(.notes):   drawIconTab(rect, symbol: "note.text", selected: tab == .notes, accent: coldColor)
            case .tab(.clipboard): drawIconTab(rect, symbol: "doc.on.clipboard", selected: tab == .clipboard, accent: coldColor)
            case .tab(.radar):   drawIconTab(rect, symbol: "dot.radiowaves.left.and.right", selected: tab == .radar, accent: coldColor)
            case .tab(.colors):  drawIconTab(rect, symbol: "eyedropper", selected: tab == .colors, accent: coldColor)
            case .record:        drawRecordTab(rect)
            case .keepAwake:     drawIconTab(rect, symbol: "cup.and.saucer.fill", selected: KeepAwake.shared.isOn, accent: weatherAccent)
            case .maximize:
                drawIconTab(rect, symbol: isMaximized ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                            selected: isMaximized, accent: coldColor)
            }
        }
        if tab == .stats {
            drawChips()
            if !showingNetwork { drawGraph(in: graphArea) }
        }
    }

    /// The tab shows the live condition when there is one.
    private var weatherTabSymbol: String { weather.reading?.symbolName() ?? "cloud.sun.fill" }
    /// The camera tab shows masks while a face session keeps running for the virtual camera.
    private var cameraTabSymbol: String { FaceTransform.current?.sessionState == .live && tab != .camera ? "theatermasks.fill" : "video.fill" }
    /// The mic tab shows a badge while the voice changer keeps running in the background.
    private var micTabSymbol: String { VoiceChanger.current?.state == .running && tab != .mic ? "mic.badge.plus" : "mic.fill" }

    private func tabBackground(_ rect: CGRect, selected: Bool) {
        let background = NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9)
        NSColor.white.withAlphaComponent(Self.tabBackgroundAlpha(selected: selected, pressed: pressedRect == rect, hovered: hoveredRect == rect)).setFill()
        background.fill()
    }

    private func selectionBar(_ rect: CGRect, color: NSColor) {
        let bar = NSBezierPath(roundedRect: CGRect(x: rect.minX + 10, y: rect.maxY - 2.5, width: rect.width - 20, height: 2.5),
                               xRadius: 1.25, yRadius: 1.25)
        color.setFill()
        bar.fill()
    }

    /// Single Stats tab: chart icon, "Stats", and the gauge reading on the right.
    private func drawStatsTab(_ rect: CGRect) {
        guard rect.width > 60 else {   // a full row: just the icon
            drawIconTab(rect, symbol: "chart.xyaxis.line", selected: tab == .stats, accent: coldColor)
            return
        }
        let isSelected = tab == .stats
        let metric = settings.metric
        let value = snapshot.value(for: metric)
        let hot = settings.isHot(value)
        tabBackground(rect, selected: isSelected)
        if isSelected { selectionBar(rect, color: hot ? hotColor : coldColor) }
        PanelDrawing.drawSymbol("chart.xyaxis.line", in: CGRect(x: rect.minX + 10, y: rect.minY, width: 18, height: rect.height),
                                pointSize: 12, color: NSColor.white.withAlphaComponent(isSelected ? 0.95 : 0.7))
        if rect.width >= 150 {   // a crowded row has room for the icon and the reading only
            PanelDrawing.draw("Stats", at: CGPoint(x: rect.minX + 34, y: rect.midY - 8), size: 12.5, weight: .semibold,
                              color: NSColor.white.withAlphaComponent(isSelected ? 1 : 0.75), align: .left)
        }
        PanelDrawing.draw("\(metric.shortLabel) \(metric.format(value))", at: CGPoint(x: rect.maxX - 12, y: rect.midY - 8),
                          size: 12.5, weight: .semibold, color: hot ? hotColor : NSColor.white.withAlphaComponent(0.85), align: .right,
                          maxWidth: rect.width - 44)
    }

    /// Timer tab: the icon, or the time left under it while the countdown runs or has ended.
    private func drawTimerTab(_ rect: CGRect) {
        let timer = TimerCenter.shared.timer
        let isSelected = tab == .timer
        guard timer.isRunning || timer.phase == .finished else {
            drawIconTab(rect, symbol: "timer", selected: isSelected, accent: coldColor)
            return
        }
        let tint = timer.phase == .finished ? hotColor : coldColor
        tabBackground(rect, selected: isSelected)
        if isSelected { selectionBar(rect, color: tint) }
        PanelDrawing.drawSymbol("timer", in: CGRect(x: rect.minX, y: rect.minY + 3, width: rect.width, height: 16), pointSize: 11, color: tint)
        PanelDrawing.draw(CountdownTimer.format(timer.remaining(at: Date())), at: CGPoint(x: rect.midX, y: rect.minY + 20),
                          size: 8.5, weight: .bold, color: .white, align: .center, maxWidth: rect.width - 4)
    }

    /// A tab that holds a single SF Symbol (camera tab, screenshot, settings gear).
    private func drawIconTab(_ rect: CGRect, symbol: String, selected isSelected: Bool, accent: NSColor, dimmed: Bool = false) {
        tabBackground(rect, selected: isSelected)
        if isSelected { selectionBar(rect, color: accent) }
        PanelDrawing.drawSymbol(symbol, in: rect, pointSize: 13,
                                color: NSColor.white.withAlphaComponent(dimmed ? 0.35 : (isSelected ? 1 : 0.75)))
    }

    /// Record button: red dot when idle, red stop square with elapsed time while recording.
    private func drawRecordTab(_ rect: CGRect) {
        let service = ScreenCaptureService.shared
        if service.isRecording, let start = service.recordingStartedAt {
            let background = NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9)
            recordColor.withAlphaComponent(0.28).setFill()
            background.fill()
            selectionBar(rect, color: recordColor)
            PanelDrawing.drawSymbol("stop.fill", in: CGRect(x: rect.minX, y: rect.minY + 3, width: rect.width, height: 16),
                                    pointSize: 11, color: recordColor)
            let seconds = Int(Date().timeIntervalSince(start))
            PanelDrawing.draw(String(format: "%02d:%02d", seconds / 60, seconds % 60),
                              centeredIn: CGRect(x: rect.minX, y: rect.minY + 20, width: rect.width, height: 12),
                              size: 8.5, weight: .bold, color: .white)
        } else {
            tabBackground(rect, selected: false)
            PanelDrawing.drawSymbol("record.circle", in: rect, pointSize: 13, color: recordColor.withAlphaComponent(0.9))
        }
    }

    /// All readings in a row; the highlighted one feeds the graph.
    private func drawChips() {
        for (chip, rect) in chipRects() {
            let isSelected: Bool, hot: Bool, name: String, reading: String
            switch chip {
            case .metric(let metric):
                let value = snapshot.value(for: metric)
                isSelected = metric == selected && !showingNetwork
                hot = settings.isHot(value) && value != nil
                name = metric.shortLabel
                reading = metric.format(value)
            case .network:
                isSelected = showingNetwork
                hot = false
                name = "NET"
                reading = "↓" + NetworkSpeedMath.compact(bytesPerSecond: NetworkSpeedMonitor.shared.current.down)
            }
            let background = NSBezierPath(roundedRect: rect, xRadius: 7, yRadius: 7)
            NSColor.white.withAlphaComponent(isSelected ? 0.16 : 0.05).setFill()
            background.fill()
            if isSelected {
                let bar = NSBezierPath(roundedRect: CGRect(x: rect.minX + 8, y: rect.maxY - 2, width: rect.width - 16, height: 2),
                                       xRadius: 1, yRadius: 1)
                (hot ? hotColor : coldColor).setFill()
                bar.fill()
            }
            let label = PanelDrawing.text(name, size: 8, weight: .semibold,
                                          color: NSColor.white.withAlphaComponent(isSelected ? 0.8 : 0.5))
            let number = PanelDrawing.text(reading, size: 11, weight: .semibold,
                                           color: hot ? hotColor : (isSelected ? .white : NSColor.white.withAlphaComponent(0.85)))
            let labelSize = label.size(), numberSize = number.size()
            let total = labelSize.width + 5 + numberSize.width
            var x = rect.midX - total / 2
            label.draw(at: CGPoint(x: x, y: rect.midY - labelSize.height / 2 + 1))
            x += labelSize.width + 5
            number.draw(at: CGPoint(x: x, y: rect.midY - numberSize.height / 2))
        }
    }

    private func drawGraph(in area: CGRect) {
        let metric = selected
        let values = history.map { $0.value(for: metric) }
        let current = snapshot.value(for: metric)
        let threshold = settings.threshold(for: metric)
        let hot = current.map { $0 > threshold } ?? false
        let accent = hot ? hotColor : coldColor

        // Title row
        let titleY = area.minY
        let title = "\(metric.title)  \(metric.format(current))"
        PanelDrawing.draw(title, at: CGPoint(x: area.minX + 2, y: titleY), size: 11, weight: .semibold, color: .white, align: .left)
        let span = Double(SystemStatsMonitor.historyCapacity) * interval
        let spanText = span >= 120 ? "\(Int((span / 60).rounded())) min window" : "\(Int(span)) s window"
        PanelDrawing.draw(spanText, at: CGPoint(x: area.maxX - 2, y: titleY + 1), size: 9, weight: .medium,
                          color: NSColor.white.withAlphaComponent(0.5), align: .right)

        // Plot rect: room for y labels on the right and time labels at the bottom.
        let plot = CGRect(x: area.minX + 2, y: titleY + 20, width: area.width - 36, height: area.height - 20 - 12)
        guard plot.height > 20 else { return }
        let labelX = plot.maxX + 6

        let known = values.compactMap { $0 }
        let fullScale: Double = metric.isPercent ? 100 : max(metric.fullScale, ((known.max() ?? 0) * 1.25 / 5).rounded(.up) * 5)
        func yFor(_ v: Double) -> CGFloat { plot.maxY - CGFloat(min(1, max(0, v / fullScale))) * plot.height }

        // Grid + labels
        let grid = NSBezierPath()
        grid.lineWidth = 0.5
        for step in 0...4 {
            let frac = Double(step) / 4
            let y = (yFor(frac * fullScale)).rounded() + 0.25
            grid.move(to: CGPoint(x: plot.minX, y: y))
            grid.line(to: CGPoint(x: plot.maxX, y: y))
            let label = metric.isPercent ? "\(Int(frac * 100))%" : "\(Int((frac * fullScale).rounded()))"
            PanelDrawing.draw(label, at: CGPoint(x: labelX, y: y - 5.5), size: 8, weight: .medium,
                              color: NSColor.white.withAlphaComponent(0.45), align: .left)
        }
        NSColor.white.withAlphaComponent(0.12).setStroke()
        grid.stroke()

        // Threshold
        if threshold > 0, threshold < fullScale {
            let y = yFor(threshold).rounded() + 0.25
            let line = NSBezierPath()
            line.move(to: CGPoint(x: plot.minX, y: y)); line.line(to: CGPoint(x: plot.maxX, y: y))
            line.lineWidth = 1
            line.setLineDash([3, 3], count: 2, phase: 0)
            hotColor.withAlphaComponent(0.55).setStroke()
            line.stroke()
        }

        // Time labels
        PanelDrawing.draw(spanAgoLabel(span), at: CGPoint(x: plot.minX, y: plot.maxY + 2), size: 8, weight: .medium,
                          color: NSColor.white.withAlphaComponent(0.4), align: .left)
        PanelDrawing.draw("now", at: CGPoint(x: plot.maxX, y: plot.maxY + 2), size: 8, weight: .medium,
                          color: NSColor.white.withAlphaComponent(0.4), align: .right)

        // Series: newest sample at the right edge, fixed spacing per sample.
        let n = values.count
        let step = plot.width / CGFloat(max(1, SystemStatsMonitor.historyCapacity - 1))
        var points: [CGPoint] = []
        for (i, v) in values.enumerated() {
            guard let v else { continue }
            points.append(CGPoint(x: plot.maxX - CGFloat(n - 1 - i) * step, y: yFor(v)))
        }
        guard points.count >= 2 else {
            let message = known.isEmpty && n > 2 ? "Not available on this Mac" : "Collecting…"
            PanelDrawing.draw(message, at: CGPoint(x: plot.midX, y: plot.midY - 6), size: 10, weight: .medium,
                              color: NSColor.white.withAlphaComponent(0.5), align: .center)
            return
        }

        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: plot).addClip()
        let line = NSBezierPath()
        line.move(to: points[0])
        for p in points.dropFirst() { line.line(to: p) }

        let fill = line.copy() as! NSBezierPath
        fill.line(to: CGPoint(x: points[points.count - 1].x, y: plot.maxY))
        fill.line(to: CGPoint(x: points[0].x, y: plot.maxY))
        fill.close()
        if let gradient = NSGradient(starting: accent.withAlphaComponent(0.4), ending: accent.withAlphaComponent(0.02)) {
            gradient.draw(in: fill, angle: 270)   // top → bottom in a flipped view
        }

        line.lineWidth = 1.8
        line.lineJoinStyle = .round
        line.lineCapStyle = .round
        accent.setStroke()
        line.stroke()
        NSGraphicsContext.restoreGraphicsState()

        // Current value marker
        let last = points[points.count - 1]
        let dot = NSBezierPath(ovalIn: CGRect(x: last.x - 3, y: last.y - 3, width: 6, height: 6))
        accent.setFill(); dot.fill()
        NSColor.white.setStroke(); dot.lineWidth = 1.2; dot.stroke()
    }

    private func spanAgoLabel(_ span: Double) -> String {
        span >= 120 ? "−\(Int((span / 60).rounded())) min" : "−\(Int(span)) s"
    }
}
