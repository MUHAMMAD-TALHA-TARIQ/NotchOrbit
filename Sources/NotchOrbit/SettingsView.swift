import SwiftUI
import ServiceManagement
import AVFoundation
import CoreLocation

// MARK: - Pages

enum SettingsPage: String, CaseIterable, Identifiable {
    case general, notch, circles, island, widgets, stats, weather, mic, face, ripple

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "General"
        case .notch:   return "Notch Shape"
        case .circles: return "Circles"
        case .island:  return "Dynamic Island"
        case .widgets: return "Widgets"
        case .stats:   return "System Stats"
        case .weather: return "Weather"
        case .mic:     return "Microphone"
        case .face:    return "Camera & Face Swap"
        case .ripple:  return "Screen Ripple"
        }
    }

    var subtitle: String {
        switch self {
        case .general: return "Overlay, startup, captures, privacy and maintenance."
        case .notch:   return "Reshape the hardware notch with a coloured overlay."
        case .circles: return "The two discs that sit beside or inside the notch."
        case .island:  return "A virtual notch for displays that don't have one."
        case .widgets: return "Choose what the expanded notch holds: add widgets or remove them."
        case .stats:   return "Live readings, thresholds and the emoji in the circles."
        case .weather: return "Current conditions and temperature in the right circle."
        case .mic:     return "Voice effects, playthrough and the changed voice as a microphone for calls."
        case .face:    return "The Camera tab's preview, and appearing as an enrolled, consenting face."
        case .ripple:  return "A shockwave that bends the screen, and effects that follow your music."
        }
    }

    var icon: String {
        switch self {
        case .general: return "gearshape"
        case .notch:   return "rectangle.topthird.inset.filled"
        case .circles: return "circle.lefthalf.filled"
        case .island:  return "capsule.fill"
        case .widgets: return "square.grid.2x2.fill"
        case .stats:   return "gauge.medium"
        case .weather: return "cloud.sun.fill"
        case .mic:     return "mic.fill"
        case .face:    return "video.fill"
        case .ripple:  return "dot.radiowaves.left.and.right"
        }
    }

    static let appearance: [SettingsPage] = [.notch, .circles, .island]
    static let features: [SettingsPage] = [.widgets, .stats, .weather, .mic, .face, .ripple]
}

// MARK: - Root

struct SettingsView: View {
    let overlay: OverlayController
    @EnvironmentObject var store: SettingsStore
    @State private var page: SettingsPage = .notch

    var body: some View {
        NavigationSplitView {
            List(selection: $page) {
                Section("Appearance") {
                    ForEach(SettingsPage.appearance) { row($0) }
                }
                Section("Features") {
                    ForEach(SettingsPage.features) { row($0) }
                }
                Section {
                    row(.general)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 2) {
                    Text("NotchOrbit").font(.caption.weight(.semibold))
                    Text("Version \(AppInfo.version)").font(.caption2).foregroundStyle(.secondary)
                    Text("Developed by \(AppInfo.developer)").font(.caption2).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
            }
        } detail: {
            SettingsPageContainer(page: page) {
                SettingsPageContent(page: page, overlay: overlay)
            }
        }
        .frame(minWidth: 720, minHeight: 520)
    }

    private func row(_ page: SettingsPage) -> some View {
        Label(page.title, systemImage: page.icon).tag(page)
    }
}

/// The form of one settings page; shared by the Settings window and the notch panel.
struct SettingsPageContent: View {
    let page: SettingsPage
    let overlay: OverlayController

    var body: some View {
        switch page {
        case .general: GeneralPage(overlay: overlay)
        case .notch:   NotchPage()
        case .circles: CirclesPage()
        case .island:  IslandPage()
        case .widgets: WidgetsPage()
        case .stats:   StatsPage()
        case .weather: WeatherPage()
        case .mic:     MicPage()
        case .face:    FacePage()
        case .ripple:  RipplePage()
        }
    }
}

// MARK: - Settings inside the notch

/// All the settings, shown inside the notch panel while it is maximized: the pages
/// down the left, the chosen page's form on the right. The same pages as the window.
struct InlineSettingsView: View {
    let overlay: OverlayController
    @State private var page: SettingsPage = .widgets

    private static let groups: [(title: String, pages: [SettingsPage])] = [
        ("Features", SettingsPage.features), ("Appearance", SettingsPage.appearance), ("", [.general]),
    ]

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Self.groups, id: \.title) { group in
                        if !group.title.isEmpty {
                            Text(group.title.uppercased())
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 8)
                                .padding(.top, 8)
                        } else {
                            Divider().padding(.vertical, 4)
                        }
                        ForEach(group.pages) { pageButton($0) }
                    }
                }
                .padding(6)
            }
            .frame(width: 196)
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(page.title).font(.headline)
                    Text(page.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 2)
                SettingsPageContent(page: page, overlay: overlay)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .scrollContentBackground(.hidden)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .environment(\.colorScheme, .dark)
    }

    private func pageButton(_ item: SettingsPage) -> some View {
        Button { page = item } label: {
            Label(item.title, systemImage: item.icon)
                .font(.system(size: 12, weight: item == page ? .semibold : .regular))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.white.opacity(item == page ? 0.16 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Hosting view for the settings in the panel. The overlay is a non-activating panel,
/// so the first click on a control has to count.
final class InlineSettingsHostingView: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

enum InlineSettings {
    /// The settings as a view for the maximized panel (dark, to sit on the notch).
    static func makeView() -> NSView? {
        guard let overlay = OverlayController.current else { return nil }
        let root = InlineSettingsView(overlay: overlay).environmentObject(SettingsStore.shared)
        let host = InlineSettingsHostingView(rootView: AnyView(root))
        host.appearance = NSAppearance(named: .darkAqua)
        host.sizingOptions = []
        return host
    }
}

// MARK: - Widgets

/// What the expanded notch holds. Widgets are removed with − and added back (or added
/// for the first time, like the clock) with +. Dragging a row in the first list moves
/// the widget in the tab row.
struct WidgetsPage: View {
    @EnvironmentObject var store: SettingsStore
    /// The row being dragged in "In the notch".
    @State private var dragged: PanelWidget?

    var body: some View {
        let stats = store.settings.stats
        Form {
            if !stats.enabled {
                Section {
                    Toggle("System stats mode", isOn: $store.settings.stats.enabled)
                } footer: {
                    Text("The widgets live in the panel that opens when you click the gauge in the left circle, so stats mode has to be on.")
                }
            }
            Section {
                ForEach(stats.widgets) { widget in
                    WidgetRow(widget: widget, symbol: "minus.circle.fill", tint: .red, help: "Remove \(widget.title)",
                              note: note(for: widget), enabled: stats.canRemoveWidget(widget), draggable: true) {
                        store.settings.stats.removeWidget(widget)
                    }
                    .contentShape(Rectangle())
                    .onDrag {
                        dragged = widget
                        return NSItemProvider(object: widget.rawValue as NSString)
                    }
                    .onDrop(of: [.text], delegate: WidgetDropDelegate(target: widget, dragged: $dragged) { moving, target in
                        withAnimation(.easeInOut(duration: 0.15)) { store.settings.stats.moveWidget(moving, onto: target) }
                    })
                }
            } header: {
                Text("In the notch")
            } footer: {
                Text("Drag a widget to change its place in the tab row. The panel opens on the first tab in the list.")
            }
            Section {
                if stats.availableWidgets.isEmpty {
                    Text("Every widget is in the notch.").foregroundStyle(.secondary)
                }
                ForEach(stats.availableWidgets) { widget in
                    WidgetRow(widget: widget, symbol: "plus.circle.fill", tint: .green, help: "Add \(widget.title)",
                              note: nil, enabled: true) {
                        store.settings.stats.addWidget(widget)
                    }
                }
            } header: {
                Text("Add a widget")
            } footer: {
                Text("The panel always keeps at least one tab. The maximize button stays at the end of the row.")
            }
        }
        .formStyle(.grouped)
    }

    private func note(for widget: PanelWidget) -> String? {
        if widget == .weather, !store.settings.weather.enabled { return "Hidden until Weather is switched on." }
        return nil
    }
}

struct WidgetRow: View {
    let widget: PanelWidget
    let symbol: String
    let tint: Color
    let help: String
    let note: String?
    let enabled: Bool
    var draggable = false
    let action: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            if draggable {
                Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary).help("Drag to move")
            }
            Image(systemName: widget.icon).frame(width: 22).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(widget.title)
                Text(note ?? widget.detail).font(.caption).foregroundStyle(note == nil ? Color.secondary : Color.orange)
            }
            Spacer()
            Button(action: action) {
                Image(systemName: symbol).font(.title3).foregroundStyle(enabled ? tint : Color.secondary.opacity(0.4))
            }
            .buttonStyle(.plain)
            .disabled(!enabled)
            .help(enabled ? help : "The panel needs at least one tab.")
        }
    }
}

/// Reorders the widgets while a row is dragged over the others, so the list shows the
/// result before the drop.
struct WidgetDropDelegate: DropDelegate {
    let target: PanelWidget
    @Binding var dragged: PanelWidget?
    let move: (_ moving: PanelWidget, _ target: PanelWidget) -> Void

    func dropEntered(info: DropInfo) {
        guard let dragged, dragged != target else { return }
        move(dragged, target)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        dragged = nil
        return true
    }
}

/// Title block above each page's form.
struct SettingsPageContainer<Content: View>: View {
    let page: SettingsPage
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: page.icon)
                    .font(.title2)
                    .foregroundStyle(.secondary)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 3) {
                    Text(page.title).font(.title2.weight(.semibold))
                    Text(page.subtitle).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, 14)
            Divider()
            content()
        }
        .navigationTitle(page.title)
    }
}

enum AppInfo {
    static let developer = "Muhammad Talha Tariq"
    static let repository = URL(string: "https://github.com/MUHAMMAD-TALHA-TARIQ/NotchOrbit")!

    static var version: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        switch (short, build) {
        case let (s?, b?) where s != b: return "\(s) (\(b))"
        case let (s?, _): return s
        default: return "development build"
        }
    }
}

// MARK: - Notch shape

struct NotchPage: View {
    @EnvironmentObject var store: SettingsStore

    var body: some View {
        Form {
            PreviewSection {
                NotchPreview(params: store.settings.effectiveShape,
                             color: store.settings.notchColor.nsColor,
                             circles: store.settings.circles)
            }
            Section {
                Picker("Preset", selection: presetBinding) {
                    ForEach(NotchPreset.allCases) { Text($0.title).tag($0) }
                }
            } header: {
                Text("Style")
            }
            Section {
                ColorPicker("Overlay colour", selection: colorBinding($store.settings.notchColor))
            } footer: {
                Text("The hardware notch itself can't be hidden. NotchOrbit paints over the menu bar around it, so the notch appears wider, taller, squarer or more pill-shaped.")
            }
            Section {
                LabeledSlider("Extra width per side", value: shape(\.extraWidth), range: 0...200, unit: " pt")
                LabeledSlider("Extra height", value: shape(\.extraHeight), range: 0...60, unit: " pt")
                LabeledSlider("Bottom corner radius", value: shape(\.bottomRadius), range: 0...40, unit: " pt")
                LabeledSlider("Top ear radius", value: shape(\.earRadius), range: 0...30, unit: " pt")
            } header: {
                Text("Fine-tune")
            } footer: {
                Text(store.settings.preset == .original
                     ? "Choose a preset other than Original to adjust the shape."
                     : "Moving any slider switches the preset to Custom.")
            }
            .disabled(store.settings.preset == .original)
        }
        .formStyle(.grouped)
    }

    private var presetBinding: Binding<NotchPreset> {
        Binding(
            get: { store.settings.preset },
            set: { preset in
                store.settings.preset = preset
                if let params = preset.params { store.settings.shape = params }
            })
    }

    private func shape(_ keyPath: WritableKeyPath<NotchShapeParams, Double>) -> Binding<Double> {
        Binding(
            get: { store.settings.shape[keyPath: keyPath] },
            set: { value in
                store.settings.shape[keyPath: keyPath] = value
                store.settings.preset = .custom
            })
    }
}

// MARK: - Circles

struct CirclesPage: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject private var monitor = SystemStatsMonitor.shared
    @ObservedObject private var weather = WeatherService.shared

    var body: some View {
        let c = $store.settings.circles
        let statsOn = store.settings.stats.enabled
        let weatherOn = store.settings.weather.enabled
        Form {
            PreviewSection {
                NotchPreview(params: store.settings.effectiveShape,
                             color: store.settings.notchColor.nsColor,
                             circles: store.settings.circles,
                             stats: statsOn ? StatsPreview(settings: store.settings.stats, snapshot: monitor.snapshot) : nil,
                             weather: weatherOn ? WeatherPreview(settings: store.settings.weather, reading: weather.currentReading) : nil)
            }
            Section {
                Toggle("Show circles", isOn: c.enabled)
                Toggle("Left circle", isOn: c.showLeft)
                Toggle("Right circle", isOn: c.showRight)
            } header: {
                Text("Visibility")
            } footer: {
                Text(circlesFooter(statsOn: statsOn, weatherOn: weatherOn))
            }
            Section("Layout") {
                LabeledSlider("Size", value: c.size, range: 16...80, unit: " pt")
                LabeledSlider("Gap from notch", value: c.gap, range: 0...80, unit: " pt")
                LabeledSlider("Vertical offset", value: c.verticalOffset, range: -24...24, unit: " pt")
            }
            Section("Border") {
                LabeledSlider("Width", value: c.borderWidth, range: 0...6, unit: " pt")
                ColorPicker("Colour", selection: colorBinding(c.borderColor))
            }
            Section {
                Toggle("Make the circles part of the notch", isOn: c.attachToNotch)
                LabeledSlider("Padding around circles", value: c.attachPadding, range: 0...24, unit: " pt")
                    .disabled(!store.settings.circles.attachToNotch)
            } header: {
                Text("Attach to notch")
            } footer: {
                Text("The overlay stretches out to wrap the circles, so they sit inside the notch instead of beside it.")
            }
        }
        .formStyle(.grouped)
    }

    private func circlesFooter(statsOn: Bool, weatherOn: Bool) -> String {
        switch (statsOn, weatherOn) {
        case (true, true):   return "System stats mode is on: the left circle is the gauge. Weather is on: the right circle shows the current conditions."
        case (true, false):  return "System stats mode is on: the left circle is the gauge and the right one is the emoji."
        case (false, true):  return "Weather is on: the right circle shows the current conditions. The left circle is a plain tinted disc."
        case (false, false): return "Without system stats or weather the circles are plain tinted discs."
        }
    }
}

// MARK: - System stats

struct StatsPage: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject private var monitor = SystemStatsMonitor.shared
    @ObservedObject private var weather = WeatherService.shared

    var body: some View {
        let s = $store.settings.stats
        let stats = store.settings.stats
        let metric = stats.metric
        let value = monitor.snapshot.value(for: metric)
        let weatherOn = store.settings.weather.enabled
        Form {
            PreviewSection {
                NotchPreview(params: store.settings.effectiveShape,
                             color: store.settings.notchColor.nsColor,
                             circles: store.settings.circles,
                             stats: StatsPreview(settings: stats, snapshot: monitor.snapshot),
                             weather: weatherOn ? WeatherPreview(settings: store.settings.weather, reading: weather.currentReading) : nil)
            }
            Section {
                Toggle("Show system stats in the circles", isOn: s.enabled)
            } footer: {
                Text(weatherOn
                     ? "The left circle becomes a live gauge for the chosen reading. Weather is on, so the right circle shows the current conditions instead of the threshold emoji; turn weather off to get the emoji back. Click the gauge to open the panel."
                     : "The left circle becomes a live gauge for the chosen reading and the right circle shows an emoji that changes with your threshold. Click the gauge to open the panel; click the emoji for a full-screen burst.")
            }
            Section {
                Picker("Reading", selection: s.metric) {
                    ForEach(StatMetric.allCases) { Text($0.title).tag($0) }
                }
                LabeledContent("Current value") {
                    Text(metric.format(value)).monospacedDigit().foregroundStyle(.secondary)
                }
                Toggle("Show the reading's name inside the gauge", isOn: s.showLabel)
                LabeledSlider("Refresh every", value: s.refreshInterval, range: 1...10, unit: " s", step: 1)
            } header: {
                Text("Reading")
            } footer: {
                if metric == .apps {
                    Text("Counts apps that appear in the Dock and the ⌘-Tab switcher. The ring is full at 20 apps.")
                }
            }
            Section {
                LabeledSlider("Above", value: thresholdBinding, range: metric.thresholdRange, unit: metric.unit)
                EmojiField(title: "Emoji above threshold", emoji: s.hotEmoji,
                           fallback: "🔥", suggestions: ["🔥", "⚡️", "🌋", "🚀", "🥵", "💀", "🚨", "😤"])
                EmojiField(title: "Emoji at or below", emoji: s.coldEmoji,
                           fallback: "❄️", suggestions: ["❄️", "🧊", "😎", "🌙", "💤", "🍃", "✅", "🐢"])
            } header: {
                Text("Threshold")
            } footer: {
                Text("\(metric.title) is \(metric.format(value)) right now, so the circle shows \(stats.emoji(for: value)). Each reading remembers its own threshold. Leave an emoji empty to use the default.")
            }
            Section {
                Toggle("Animate the emoji", isOn: s.animateEmoji)
                LabeledSlider("Full-screen burst lasts", value: s.burstDuration, range: StatsSettings.burstDurationRange, unit: " s", step: 1)
            } header: {
                Text("Animation")
            } footer: {
                Text("Above the threshold the emoji flickers over rising embers; at or below it turns slowly while snow falls. Animation is paused automatically when Reduce Motion is on. Clicking the emoji fills the screen with the same effect for the chosen duration.")
            }
        }
        .formStyle(.grouped)
        .onAppear { monitor.sampleNow() }
    }

    private var thresholdBinding: Binding<Double> {
        Binding(
            get: { store.settings.stats.threshold },
            set: { value in
                let metric = store.settings.stats.metric
                store.settings.stats.setThreshold(value, for: metric)
            })
    }
}

/// Everything about the panel's Mic tab on a page of its own, so the voice engine and
/// the audio device lists are only touched when this page is opened.
struct MicPage: View {
    @EnvironmentObject var store: SettingsStore

    var body: some View {
        Form {
            if !store.settings.stats.enabled {
                Section {
                    Text("The Mic tab is part of the expanded panel, which needs System Stats mode to be on.")
                        .font(.caption).foregroundStyle(.orange)
                }
            }
            MicSection()
        }
        .formStyle(.grouped)
    }
}

/// The panel's Mic tab: effect, fine-tuning, playthrough and device choices.
struct MicSection: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject private var changer = VoiceChanger.shared
    @ObservedObject private var installer = BlackHoleInstaller.shared
    @State private var inputs = AudioDevices.inputs()
    @State private var outputs = AudioDevices.outputs()
    @State private var loopback = AudioDevices.virtualDevice()
    @State private var virtualMicError: String?

    var body: some View {
        let m = $store.settings.stats.mic
        let mic = store.settings.stats.mic
        Section {
            Picker("Voice effect", selection: m.effect) {
                ForEach(VoiceEffect.allCases) { Text($0.title).tag($0) }
            }
            LabeledContent("") {
                Text(mic.effect.summary).foregroundStyle(.secondary)
            }
            LabeledSlider("Pitch", value: m.pitch, range: MicSettings.pitchRange, unit: " st", step: 1)
            LabeledSlider("Effect amount", value: m.amount, range: MicSettings.amountRange, unit: "%", step: 5)
            LabeledContent("Status") {
                Text(statusText).foregroundStyle(.secondary)
            }
        } header: {
            Text("Mic tab · Voice")
        } footer: {
            Text("Pick an effect by clicking its chip in the panel or here. Pitch shifts the voice in semitones on top of the effect; Effect amount scales how strongly it is applied (0% is your plain voice). The mic only listens while the Mic tab is open.")
        }
        Section {
            Toggle("Play my voice through the output", isOn: m.playthrough)
            LabeledSlider("Playback volume", value: m.volume, range: MicSettings.volumeRange, unit: "%", step: 5)
            Toggle("Keep running after the panel closes", isOn: m.stayOn)
            Toggle("Echo cancellation", isOn: m.echoCancellation)
            Toggle("Noise gate (cut background noise between words)", isOn: m.noiseGate)
            Toggle("Boost (6 dB louder, limited so it can't clip)", isOn: m.boost)
            Toggle("Mute", isOn: m.muted)
            Picker("Microphone", selection: deviceBinding(m.inputDeviceUID, in: inputs.filter { !AudioDevices.isLoopback($0) })) {
                deviceOptions(mic.inputDeviceUID, in: inputs.filter { !AudioDevices.isLoopback($0) })
            }
            Picker("Play through", selection: deviceBinding(m.outputDeviceUID, in: outputs)) {
                deviceOptions(mic.outputDeviceUID, in: outputs)
            }
            LabeledContent("") {
                Button("Refresh device list") { refreshDevices() }.controlSize(.small)
            }
        } header: {
            Text("Mic tab · Playthrough & devices")
        } footer: {
            Text("Playthrough lets you hear the changed voice — wear headphones, or the speakers feed back into the mic. Echo cancellation runs the mic through Apple's voice processing, which removes what the speakers are playing (the other side of a call, or your own playthrough) from the mic signal. “System default” means your real microphone, never a loopback device. Recordings made with the Record button are saved as .m4a next to your photos.")
        }
        Section {
            AppSoundList(selected: m.convertedApps)
        } header: {
            Text("Mic tab · Change the sound of apps")
        } footer: {
            Text("Tick an app and whatever it plays — a video in a browser, music, a game — goes through the voice effect along with your voice, and out wherever your voice goes. Only ticked apps are heard, so a call in another app is left alone. Mute silences your microphone, not these. Needs Screen Recording access.")
        }
        Section {
            MediaFolderRow(path: m.mediaFolder)
            LabeledSlider("Sound volume", value: m.mediaVolume, range: MicSettings.mediaVolumeRange, unit: "%", step: 5)
        } header: {
            Text("Mic tab · Sounds, music & videos")
        } footer: {
            Text("The Mic tab lists every audio and video file in this folder and the folders inside it (up to \(MediaLibrary.limit)). Click one to play it into your voice: it goes wherever your voice goes — the call while Use as Mic is on, your speakers with Play Through, and a recording. Voice effects are not applied to it. Videos play their sound track only.")
        }
        Section {
            LabeledContent("Virtual audio device") {
                HStack(spacing: 8) {
                    if let loopback {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        Text(loopback.name).foregroundStyle(.secondary)
                    } else {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
                        Text("Not installed").foregroundStyle(.secondary)
                        Button(installer.state == .downloading ? "Downloading…" : "Install BlackHole…") { installer.install() }
                            .controlSize(.small)
                            .disabled(installer.state == .downloading)
                    }
                    Button {
                        refreshDevices()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .controlSize(.small)
                    .help("Check again")
                }
            }
            if loopback == nil {
                switch installer.state {
                case .opened:
                    Text("The BlackHole installer is open. Finish it (macOS asks for your password), then click ↻ here.")
                        .font(.caption).foregroundStyle(.secondary)
                case .failed(let message):
                    HStack {
                        Text(message).font(.caption).foregroundStyle(.red)
                        Link("Get it from existential.audio", destination: BlackHoleInstaller.homepage).font(.caption)
                    }
                default:
                    Text("BlackHole \(BlackHoleInstaller.version) is a free, open-source loopback driver by Existential Audio (about 100 KB). NotchOrbit downloads it, checks its checksum and opens the installer.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Toggle("Use the changed voice as my microphone", isOn: virtualMicBinding)
                .disabled(loopback == nil && !mic.useAsMicrophone)
            if let virtualMicError {
                Text(virtualMicError).font(.caption).foregroundStyle(.red)
            }
            if mic.useAsMicrophone, loopback != nil {
                let published = VirtualMicrophone.device?.name ?? AudioDevices.virtualMicrophoneName
                LabeledContent("Listening to") {
                    Text(changer.inputName ?? "your microphone").foregroundStyle(.secondary)
                }
                LabeledContent("System microphone") {
                    Text(published).foregroundStyle(.secondary)
                }
                LabeledContent("In the other app") {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("FaceTime: nothing to do (uses the system microphone)")
                        Text("Teams: Settings › Devices › Microphone › \(published) or Same as system")
                        Text("Zoom / Slack / Discord: pick \(published) in their microphone picker")
                        Text("WhatsApp does not list \(published); see the Voice changer guide")
                    }
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                }
            }
            if let out = AudioDevices.defaultDevice(input: false).flatMap(AudioDevices.name(of:)), AudioDevices.loopbackMarkers.contains(where: { out.localizedCaseInsensitiveContains($0) }) {
                Label("The system output is \(out), so you won't hear the call. Pick your speakers or headphones in System Settings › Sound › Output.", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
            }
        } header: {
            Text("Calls · FaceTime, Teams, Zoom…")
        } footer: {
            Text("Other apps can't read NotchOrbit's audio directly, so the changed voice is played into a virtual loopback device, which NotchOrbit publishes to the rest of macOS as “\(AudioDevices.virtualMicrophoneName)”. Turning this on makes that device the system microphone (FaceTime can only use the system one); your real microphone is put back when you turn it off or quit. NotchOrbit itself keeps listening to your real microphone — with echo cancellation, so the other side of the call isn't sent back to them — in the background, even with the panel closed, until you turn this off. Don't pick the loopback device as the speaker/output anywhere. You won't hear yourself while this is on; the people you call will.")
        }
        .onAppear(perform: refreshDevices)
    }

    private var virtualMicBinding: Binding<Bool> {
        Binding(
            get: { store.settings.stats.mic.useAsMicrophone },
            set: { on in
                virtualMicError = nil
                if on {
                    do { try VirtualMicrophone.enable() } catch { virtualMicError = error.localizedDescription }
                } else {
                    VirtualMicrophone.disable()
                }
            })
    }

    private var statusText: String {
        switch changer.state {
        case .idle:               return "Off (opens with the Mic tab)"
        case .starting:           return "Starting…"
        case .running:            return "Listening on \(changer.inputName ?? "the microphone")" + (changer.isRecording ? " · recording" : "")
        case .failed(let message): return message
        }
    }

    private func refreshDevices() {
        inputs = AudioDevices.inputs()
        outputs = AudioDevices.outputs()
        loopback = AudioDevices.virtualDevice()
    }

    /// "" stands for the system default; an unplugged device keeps its UID selectable.
    private func deviceBinding(_ uid: Binding<String?>, in list: [AudioDeviceInfo]) -> Binding<String> {
        Binding(get: { uid.wrappedValue ?? "" }, set: { uid.wrappedValue = $0.isEmpty ? nil : $0 })
    }

    @ViewBuilder private func deviceOptions(_ current: String?, in list: [AudioDeviceInfo]) -> some View {
        Text("System default").tag("")
        ForEach(list) { Text($0.name).tag($0.uid) }
        if let current, !list.contains(where: { $0.uid == current }) {
            Text("Not connected").tag(current)
        }
    }
}

/// Where shutter-button photos are saved, with a folder picker.
struct PhotoFolderRow: View {
    @Binding var directory: String?

    private var url: URL {
        directory.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? StatsSettings.defaultPhotoDirectory
    }

    var body: some View {
        LabeledContent("Save captures to") {
            HStack(spacing: 8) {
                Image(systemName: "folder.fill").foregroundStyle(.secondary)
                Text(displayPath)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(url.path)
                Button("Choose…", action: choose)
                    .controlSize(.small)
                if directory != nil {
                    Button("Use Downloads") { directory = nil }
                        .controlSize(.small)
                }
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                } label: {
                    Image(systemName: "arrow.up.forward.square")
                }
                .controlSize(.small)
                .help("Show in Finder")
            }
        }
    }

    private var displayPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let path = url.path
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.message = "Choose where NotchOrbit saves photos"
        panel.prompt = "Choose"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = url
        guard panel.runModal() == .OK, let chosen = panel.url else { return }
        directory = chosen.path == StatsSettings.defaultPhotoDirectory.path ? nil : chosen.path
    }
}

/// Miniature of the panel's camera area in the chosen outline.
struct CameraShapePreview: View {
    let shape: CameraShape

    var body: some View {
        let area = CGRect(x: 0, y: 0, width: 132, height: 72)
        let frame = shape.frame(in: area)
        let radius = shape.cornerRadius(for: frame.size)
        ZStack {
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.black.opacity(0.85))
            RoundedRectangle(cornerRadius: radius)
                .fill(LinearGradient(colors: [Color(red: 0.45, green: 0.55, blue: 0.70), Color(red: 0.25, green: 0.30, blue: 0.45)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: radius).stroke(.white.opacity(0.25)))
                .overlay(Image(systemName: "person.fill").font(.system(size: 20)).foregroundStyle(.white.opacity(0.7)))
                .frame(width: frame.width, height: frame.height)
                .position(x: frame.midX, y: frame.midY)
            RoundedRectangle(cornerRadius: 3)
                .fill(.white.opacity(0.12))
                .frame(width: 10, height: 56)
                .position(x: area.maxX + 12, y: area.midY)
        }
        .frame(width: area.width + 24, height: area.height)
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.85)))
    }
}

/// Single-emoji editor: large swatch, a text field limited to one character,
/// quick picks, and a button for the system emoji picker.
struct EmojiField: View {
    let title: String
    @Binding var emoji: String
    let fallback: String
    let suggestions: [String]
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Text(emoji.isEmpty ? fallback : emoji)
                    .font(.system(size: 26))
                    .frame(width: 44, height: 44)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.06)))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.12)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(emoji.isEmpty ? "Default (\(fallback))" : "Custom").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                TextField(fallback, text: $emoji)
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.center)
                    .frame(width: 56)
                    .focused($focused)
                    .onChange(of: emoji) { newValue in
                        // Keep a single grapheme cluster; a freshly typed emoji replaces the old one.
                        if newValue.count > 1 { emoji = String(newValue.suffix(1)) }
                    }
                Button {
                    focused = true
                    DispatchQueue.main.async { NSApp.orderFrontCharacterPalette(nil) }
                } label: {
                    Image(systemName: "face.smiling")
                }
                .help("Open the emoji picker")
            }
            HStack(spacing: 6) {
                ForEach(suggestions, id: \.self) { s in
                    Button(s) { emoji = s }
                        .buttonStyle(.plain)
                        .font(.system(size: 16))
                        .frame(width: 28, height: 28)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(emoji == s ? 0.14 : 0.05)))
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.accentColor.opacity(emoji == s ? 0.8 : 0)))
                        .help(s)
                }
                Spacer()
                if !emoji.isEmpty, emoji != fallback {
                    Button("Reset") { emoji = "" }
                        .buttonStyle(.link)
                        .font(.caption)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// What the previews need to draw stats mode.
struct StatsPreview {
    let settings: StatsSettings
    let snapshot: StatSnapshot
}

/// SwiftUI twin of `StatGaugeView` for the settings previews.
struct GaugePreviewContent: View {
    let metric: StatMetric
    let value: Double?
    let isHot: Bool
    let showLabel: Bool
    let size: CGFloat
    let borderWidth: CGFloat

    var body: some View {
        let ring = max(2, (size * 0.09).rounded())
        let inset = borderWidth + ring / 2 + 1
        let inner = size / 2 - inset - ring / 2 - 1
        let fraction = min(1, max(0, (value ?? 0) / metric.fullScale))
        let withLabel = showLabel && size >= 36
        let tint = isHot ? Color(red: 1.0, green: 0.36, blue: 0.22) : Color(red: 0.40, green: 0.78, blue: 1.0)
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.16), lineWidth: ring)
                .padding(inset)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(tint, style: StrokeStyle(lineWidth: ring, lineCap: fraction < 0.999 ? .round : .butt))
                .rotationEffect(.degrees(-90))
                .padding(inset)
            if inner > 2 {
                VStack(spacing: 0) {
                    Text(metric.format(value))
                        .font(.system(size: inner * (withLabel ? 0.66 : 0.78), weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white)
                    if withLabel {
                        Text(metric.shortLabel)
                            .font(.system(size: inner * 0.34, weight: .medium))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .frame(width: inner * 1.75)
            }
        }
    }
}

/// What the previews need to draw weather mode.
struct WeatherPreview {
    let settings: WeatherSettings
    let reading: WeatherReading?
}

/// SwiftUI twin of `WeatherBadgeView` for the settings previews.
struct WeatherPreviewContent: View {
    let reading: WeatherReading?
    let settings: WeatherSettings
    let size: CGFloat
    let borderWidth: CGFloat

    var body: some View {
        let inner = size - 2 * borderWidth
        if let reading {
            if settings.showTemperature {
                HStack(spacing: size * 0.10) {
                    Text(reading.temperature(in: settings.unit))
                        .font(.system(size: size * 0.42, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .fixedSize()
                    icon(reading, pointSize: inner * 0.58)
                        .frame(width: size * 0.70)
                }
                .padding(.leading, size * 0.30)
                .padding(.trailing, size * 0.22)
            } else {
                icon(reading, pointSize: inner * 0.58)
            }
        } else {
            Image(systemName: "cloud")
                .font(.system(size: inner * 0.5))
                .foregroundStyle(.white.opacity(0.4))
        }
    }

    @ViewBuilder private func icon(_ reading: WeatherReading, pointSize: CGFloat) -> some View {
        switch settings.iconStyle {
        case .emoji:
            Text(reading.emoji()).font(.system(size: pointSize))
        case .symbol:
            Image(systemName: reading.symbolName())
                .symbolRenderingMode(.multicolor)
                .font(.system(size: pointSize, weight: .medium))
        }
    }
}

// MARK: - Weather

struct WeatherPage: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject private var service = WeatherService.shared
    @ObservedObject private var monitor = SystemStatsMonitor.shared
    @State private var query = ""
    @State private var results: [WeatherPlace] = []
    @State private var searching = false
    @State private var searchMessage: String?

    var body: some View {
        let w = $store.settings.weather
        let weather = store.settings.weather
        let reading = service.currentReading
        Form {
            PreviewSection {
                NotchPreview(params: store.settings.effectiveShape,
                             color: store.settings.notchColor.nsColor,
                             circles: store.settings.circles,
                             stats: store.settings.stats.enabled ? StatsPreview(settings: store.settings.stats, snapshot: monitor.snapshot) : nil,
                             weather: WeatherPreview(settings: weather, reading: reading))
            }
            Section {
                Toggle("Show the weather in the right circle", isOn: w.enabled)
            } footer: {
                Text("The right circle shows the current condition (and the temperature) instead of a plain disc or the system-stats emoji. Click it for a full-screen animation of the weather; this also refreshes the forecast. With system stats on, the expanded panel gains a Weather tab with an animated scene, details and the hourly forecast. Forecast data comes from Open-Meteo; no account is needed.")
            }
            Section {
                Picker("Weather for", selection: w.locationMode) {
                    ForEach(WeatherLocationMode.allCases) { Text($0.title).tag($0) }
                }
                if weather.locationMode == .current {
                    locationAccessRow
                } else {
                    citySearch(place: w.place)
                }
            } header: {
                Text("Location")
            } footer: {
                Text(weather.locationMode == .current
                     ? "Uses your Mac's approximate location (to about a kilometre). macOS asks for permission the first time; the location never leaves your Mac except as coordinates sent to the weather service."
                     : "Type a city and pick a match. Only its coordinates are sent to the weather service.")
            }
            Section {
                Picker("Condition icon", selection: w.iconStyle) {
                    ForEach(WeatherIconStyle.allCases) { Text($0.title).tag($0) }
                }
                Picker("Temperature unit", selection: w.unit) {
                    ForEach(TemperatureUnit.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Show the temperature beside the icon", isOn: w.showTemperature)
                LabeledSlider("Refresh every", value: w.refreshMinutes, range: WeatherSettings.refreshRange, unit: " min", step: 5)
            } header: {
                Text("Display")
            } footer: {
                Text("With the temperature on, the circle stretches into a capsule: temperature on the left, condition on the right. Automatic follows the system's measurement setting.")
            }
            Section {
                Toggle("Play a full-screen animation when the circle is clicked", isOn: w.animateOnClick)
                LabeledSlider("Animation lasts", value: w.burstDuration, range: StatsSettings.burstDurationRange, unit: " s", step: 1)
                    .disabled(!weather.animateOnClick)
            } header: {
                Text("Click")
            } footer: {
                Text("The scene matches the weather: sunshine and drifting suns on a clear day, stars and moons at night, clouds sliding across, fog, rain streaks, lightning flashes in a thunderstorm, or falling snow. Click also refreshes the forecast.")
            }
            Section {
                LabeledContent("Status") {
                    HStack(spacing: 10) {
                        Text(weather.enabled ? service.status.message : "Weather is off")
                            .foregroundStyle(statusIsError ? .red : .secondary)
                            .multilineTextAlignment(.trailing)
                        Button("Refresh") { service.refresh(force: true) }
                            .controlSize(.small)
                            .disabled(!weather.enabled)
                    }
                }
                if let reading {
                    LabeledContent("Condition") {
                        HStack(spacing: 6) {
                            Text(reading.emoji())
                            Text(reading.condition.title).foregroundStyle(.secondary)
                        }
                    }
                    LabeledContent("Temperature") {
                        Text(reading.temperature(in: weather.unit, withUnit: true)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    if let feels = reading.apparent(in: weather.unit) {
                        LabeledContent("Feels like") { Text(feels).monospacedDigit().foregroundStyle(.secondary) }
                    }
                    if let humidity = reading.humidity {
                        LabeledContent("Humidity") { Text("\(Int(humidity.rounded()))%").monospacedDigit().foregroundStyle(.secondary) }
                    }
                    if let wind = reading.windKmh {
                        LabeledContent("Wind") { Text(windText(kmh: wind)).monospacedDigit().foregroundStyle(.secondary) }
                    }
                    LabeledContent("Location") {
                        Text(reading.placeName ?? String(format: "%.2f, %.2f", reading.latitude, reading.longitude))
                            .foregroundStyle(.secondary)
                    }
                    LabeledContent("Updated") {
                        HStack(spacing: 0) {
                            Text(reading.fetchedAt, style: .relative)
                            Text(" ago")
                        }
                        .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Right now")
            }
        }
        .formStyle(.grouped)
        .onAppear { service.refreshAuthorization() }
    }

    private var statusIsError: Bool {
        if case .failed = service.status { return store.settings.weather.enabled }
        return false
    }

    private func windText(kmh: Double) -> String {
        store.settings.weather.unit.usesFahrenheit
            ? "\(Int((kmh * 0.621371).rounded())) mph"
            : "\(Int(kmh.rounded())) km/h"
    }

    @ViewBuilder private var locationAccessRow: some View {
        LabeledContent("Location access") {
            HStack(spacing: 10) {
                Label(locationState.text, systemImage: locationState.symbol)
                    .foregroundStyle(locationState.color)
                    .labelStyle(.titleAndIcon)
                if service.authorization == .notDetermined {
                    Button("Allow…") { service.requestLocationAccess() }.controlSize(.small)
                } else if service.isLocationDenied {
                    Button("Open System Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .controlSize(.small)
                }
            }
        }
    }

    private var locationState: (text: String, symbol: String, color: Color) {
        switch service.authorization {
        case .authorizedAlways, .authorizedWhenInUse, .authorized:
            return ("Allowed", "checkmark.circle.fill", .green)
        case .denied:     return ("Denied", "xmark.circle.fill", .red)
        case .restricted: return ("Restricted", "xmark.circle.fill", .red)
        case .notDetermined: return ("Not asked yet", "questionmark.circle", .secondary)
        @unknown default: return ("Unknown", "questionmark.circle", .secondary)
        }
    }

    @ViewBuilder private func citySearch(place: Binding<WeatherPlace?>) -> some View {
        LabeledContent("Chosen city") {
            Text(place.wrappedValue?.name ?? "None yet")
                .foregroundStyle(place.wrappedValue == nil ? .red : .secondary)
                .multilineTextAlignment(.trailing)
        }
        HStack(spacing: 8) {
            TextField("Search for a city", text: $query)
                .textFieldStyle(.roundedBorder)
                .onSubmit(search)
            Button(action: search) {
                if searching { ProgressView().controlSize(.small) } else { Text("Search") }
            }
            .disabled(searching || query.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        if let searchMessage {
            Text(searchMessage).font(.caption).foregroundStyle(.secondary)
        }
        ForEach(Array(results.enumerated()), id: \.offset) { _, result in
            Button {
                place.wrappedValue = result
                results = []
                searchMessage = nil
            } label: {
                HStack {
                    Image(systemName: "mappin.and.ellipse").foregroundStyle(.secondary)
                    Text(result.name)
                    Spacer()
                    Text(String(format: "%.2f, %.2f", result.latitude, result.longitude))
                        .font(.caption).monospacedDigit().foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func search() {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty, !searching else { return }
        searching = true
        searchMessage = nil
        WeatherService.searchPlaces(q) { result in
            searching = false
            switch result {
            case .success(let places):
                results = places
                searchMessage = places.isEmpty ? "No places found for “\(q)”." : nil
            case .failure(let error):
                results = []
                searchMessage = "Search failed: \(error.localizedDescription)"
            }
        }
    }
}

// MARK: - Previews

/// Grouped-form section that frames a live preview with a caption.
struct PreviewSection<Content: View>: View {
    var caption = "Live preview · 1:1 scale"
    @ViewBuilder var content: () -> Content

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                content()
                    .frame(height: 120)
                Text(caption).font(.caption).foregroundStyle(.tertiary)
            }
            .padding(.vertical, 2)
        }
    }
}

/// Subdued desktop-like backdrop shared by the previews.
private let previewBackdrop = LinearGradient(
    colors: [Color(red: 0.16, green: 0.20, blue: 0.32), Color(red: 0.30, green: 0.22, blue: 0.40)],
    startPoint: .topLeading, endPoint: .bottomTrailing)

/// 1:1 preview of the top of a 14"/16" MacBook Pro screen.
struct NotchPreview: View {
    let params: NotchShapeParams?
    let color: NSColor
    let circles: CircleSettings
    var stats: StatsPreview? = nil
    var weather: WeatherPreview? = nil

    var body: some View {
        GeometryReader { geo in
            let notch = CGRect(x: (geo.size.width - 185) / 2, y: 0, width: 185, height: 32)
            let extra = CGFloat(params?.extraWidth ?? 0)
            let size = CGFloat(circles.size)
            let rightWidth = weather.map { WeatherBadgeView.preferredWidth(height: size, reading: $0.reading, settings: $0.settings) } ?? size
            let cy = notch.midY + CGFloat(circles.verticalOffset)
            ZStack(alignment: .topLeading) {
                previewBackdrop
                Rectangle().fill(.white.opacity(0.14)).frame(height: 32)   // menu bar
                Path(NotchShapeBuilder.hardwarePath(notch: notch)).fill(Color.black)
                if let params {
                    let embraced: [CGRect] = circles.enabled && circles.attachToNotch
                        ? [(circles.showLeft, notch.minX - extra - CGFloat(circles.gap) - size, size),
                           (circles.showRight, notch.maxX + extra + CGFloat(circles.gap), rightWidth)]
                            .filter { $0.0 }
                            .map { CGRect(x: $0.1, y: cy - size / 2, width: $0.2, height: size) }
                        : []
                    Path(NotchShapeBuilder.path(notch: notch, params: params, embracing: embraced,
                                                padding: CGFloat(circles.attachPadding)))
                        .fill(Color(nsColor: color))
                }
                if circles.enabled {
                    ForEach([(-1.0, circles.showLeft), (1.0, circles.showRight)], id: \.0) { side, shown in
                        if shown {
                            let width = side < 0 ? size : rightWidth
                            let x = side < 0 ? notch.minX - extra - CGFloat(circles.gap) - size / 2
                                             : notch.maxX + extra + CGFloat(circles.gap) + width / 2
                            circleContent(side: side, size: size)
                                .frame(width: width, height: size)
                                .position(x: x, y: cy)
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.1)))
        }
    }

    @ViewBuilder private func circleContent(side: Double, size: CGFloat) -> some View {
        let disc = Circle()
            .fill(.black.opacity(0.35))
            .overlay(Circle().stroke(Color(nsColor: circles.borderColor.nsColor), lineWidth: CGFloat(circles.borderWidth)))
        if side > 0, let weather {
            // Capsule: same look as the disc but stretches to fit the temperature.
            Capsule()
                .fill(.black.opacity(0.35))
                .overlay(Capsule().stroke(Color(nsColor: circles.borderColor.nsColor), lineWidth: CGFloat(circles.borderWidth)))
                .overlay(WeatherPreviewContent(reading: weather.reading, settings: weather.settings,
                                               size: size, borderWidth: CGFloat(circles.borderWidth)))
        } else if let stats {
            let value = stats.snapshot.value(for: stats.settings.metric)
            if side < 0 {
                disc.overlay(GaugePreviewContent(metric: stats.settings.metric, value: value,
                                                 isHot: stats.settings.isHot(value), showLabel: stats.settings.showLabel,
                                                 size: size, borderWidth: CGFloat(circles.borderWidth)))
            } else {
                disc.overlay(Text(stats.settings.emoji(for: value)).font(.system(size: size * 0.58)))
            }
        } else {
            disc
        }
    }
}

// MARK: - Dynamic Island (external displays)

struct IslandPage: View {
    @EnvironmentObject var store: SettingsStore

    var body: some View {
        let i = $store.settings.island
        Form {
            PreviewSection(caption: "Live preview · external display") {
                IslandPreview(island: store.settings.island,
                              shape: store.settings.shape,
                              color: store.settings.notchColor.nsColor,
                              circles: store.settings.circles)
            }
            Section {
                Toggle("Show a Dynamic Island on displays without a notch", isOn: i.enabled)
            } footer: {
                Text("External monitors and Macs without a notch get a virtual island at the top centre, with the circles beside or inside it. Displays with a real notch are unaffected.")
            }
            Section {
                LabeledSlider("Width", value: i.width, range: 80...500, unit: " pt")
                LabeledSlider("Height", value: i.height, range: 16...80, unit: " pt")
                LabeledSlider("Distance from top", value: i.topOffset, range: 0...80, unit: " pt")
                LabeledSlider("Corner radius", value: i.cornerRadius, range: 0...40, unit: " pt")
            } header: {
                Text("Size & position")
            } footer: {
                Text("A distance of 0 hangs the island from the screen edge like a notch. Any other value floats it as a pill. Colour, border and attach mode are shared with the notch.")
            }
            .disabled(!store.settings.island.enabled)
        }
        .formStyle(.grouped)
    }
}

/// 1:1 preview of the top of an external display (24 pt menu bar).
struct IslandPreview: View {
    let island: IslandSettings
    let shape: NotchShapeParams
    let color: NSColor
    let circles: CircleSettings

    var body: some View {
        GeometryReader { geo in
            let rect = CGRect(x: (geo.size.width - island.width) / 2, y: island.topOffset,
                              width: island.width, height: island.height)
            let size = CGFloat(circles.size)
            let cy = rect.midY + CGFloat(circles.verticalOffset)
            let frames: [(Bool, CGRect)] = [
                (circles.showLeft,  CGRect(x: rect.minX - CGFloat(circles.gap) - size, y: cy - size / 2, width: size, height: size)),
                (circles.showRight, CGRect(x: rect.maxX + CGFloat(circles.gap),        y: cy - size / 2, width: size, height: size)),
            ]
            let embraced = circles.enabled && circles.attachToNotch ? frames.filter { $0.0 }.map { $0.1 } : []
            ZStack(alignment: .topLeading) {
                previewBackdrop
                Rectangle().fill(.white.opacity(0.14)).frame(height: 24)   // external menu bar
                if island.enabled {
                    Path(NotchShapeBuilder.islandPath(rect: rect, cornerRadius: CGFloat(island.cornerRadius), shape: shape,
                                                      embracing: embraced, padding: CGFloat(circles.attachPadding)))
                        .fill(Color(nsColor: color))
                    if circles.enabled {
                        ForEach(Array(frames.enumerated()), id: \.offset) { _, item in
                            if item.0 {
                                Circle()
                                    .fill(.black.opacity(0.35))
                                    .overlay(Circle().stroke(Color(nsColor: circles.borderColor.nsColor), lineWidth: CGFloat(circles.borderWidth)))
                                    .frame(width: size, height: size)
                                    .position(x: item.1.midX, y: item.1.midY)
                            }
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.1)))
        }
    }
}

// MARK: - Face Transform

/// Everything video: the Camera tab's preview, then Face Transform — the local
/// deep-facial server, the face to appear as, quality and the virtual camera.
struct FacePage: View {
    @EnvironmentObject var store: SettingsStore
    @ObservedObject private var face = FaceTransform.shared

    var body: some View {
        let f = $store.settings.stats.face
        let s = store.settings.stats.face
        Form {
            Section {
                if !store.settings.stats.enabled {
                    Text("The Camera tab is part of the expanded panel, which needs System Stats mode to be on.")
                        .font(.caption).foregroundStyle(.orange)
                }
                Picker("Preview shape", selection: $store.settings.stats.cameraShape) {
                    ForEach(CameraShape.allCases) { Text($0.title).tag($0) }
                }
                LabeledContent("Preview") {
                    CameraShapePreview(shape: store.settings.stats.cameraShape)
                }
            } header: {
                Text("Camera tab")
            } footer: {
                Text("A live webcam preview with a microphone level meter beside it and a shutter button for photos (saved to the folder under General › Captures). Circle and square keep equal sides; the other shapes fill the available width. The camera is only on while the tab is open.")
            }
            Section {
                Toggle("Face swap in the Camera tab", isOn: f.enabled)
            } header: {
                Text("Face swap")
            } footer: {
                Text("Puts an output feed beside the webcam preview in the Camera tab, with a row of controls below both: Transform, the face to appear as, and Enroll Face. Transform asks the person on camera to agree, then shows the transformed feed next to the camera input: the chosen identity's face on your head pose, expression and lip movement. Every transformed frame carries an AI TRANSFORMED badge that can't be switched off. Use it only with the permission of the identity's owner and of everyone on camera, never to pass as someone on an identity or liveness check, and tell the people you are talking to.")
            }
            Section {
                FaceFolderRow(path: f.projectPath)
                LabeledContent("Server") {
                    HStack(spacing: 8) {
                        Image(systemName: serverIcon.name).foregroundStyle(serverIcon.color)
                        Text(serverText).foregroundStyle(.secondary).lineLimit(2)
                        if face.ownsServer {
                            Button("Stop") { face.stopServer() }.controlSize(.small)
                        } else if face.serverState != .ready, face.serverState != .starting, face.serverState != .loadingModels {
                            Button("Start") { face.startServer() }.controlSize(.small).disabled(s.projectPath == nil)
                        }
                        Button {
                            face.refresh(launch: false)
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .controlSize(.small)
                        .help("Check again")
                    }
                }
                Toggle("Start the server when a session needs it", isOn: f.autoStartServer)
                LabeledContent("Port") {
                    TextField("", value: f.port, format: .number.grouping(.never))
                        .frame(width: 70)
                        .multilineTextAlignment(.trailing)
                }
            } header: {
                Text("Face server")
            } footer: {
                Text("The work is done by the deep-facial project: a Python server that listens on this Mac only (127.0.0.1) and runs the face models through Core ML. A server that is already running on the port is used as it is. Otherwise NotchOrbit starts it from the folder above (run “make setup” and “make models” there once), writes its output to ~/Library/Logs/NotchOrbit/face-server.log, and stops it five minutes after the last session and on quit. It holds about 1 GB of models while it runs.")
            }
            Section {
                Picker("Appear as", selection: identityBinding) {
                    Text("Not chosen").tag("")
                    ForEach(face.identities) { identity in
                        Text("\(identity.name)  (\(identity.samples) sample\(identity.samples == 1 ? "" : "s"))").tag(identity.id)
                    }
                    if let chosen = s.identityID, !face.identities.contains(where: { $0.id == chosen }) {
                        Text(s.identityName ?? "Chosen identity").tag(chosen)
                    }
                }
                if let chosen = face.identities.first(where: { $0.id == s.identityID }),
                   let data = chosen.thumbnail, let image = NSImage(data: data) {
                    LabeledContent("Enrolled face") {
                        Image(nsImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
                LabeledContent("Identities") {
                    HStack(spacing: 8) {
                        Button("Enroll Face…") { FaceEnrollWindowController.show() }.controlSize(.small)
                        Button("Manage in the Web App…") { face.openWebApp() }.controlSize(.small)
                    }
                }
            } header: {
                Text("Face")
            } footer: {
                Text(face.identities.isEmpty && face.serverState != .ready
                     ? "The list is read from the server; start it to choose a face. Enrolling takes photos or clips plus two consent attestations (the face's owner and the performers), which the server records with it. Faces are stored encrypted by the server; delete them in its web app."
                     : "Enrolling takes photos or clips plus two consent attestations (the face's owner and the performers), which the server records with it. Faces are stored encrypted by the server; delete them in its web app. The face can also be picked and enrolled from the Camera tab, and switched during a session.")
            }
            Section {
                Toggle("Swap my face", isOn: f.swap)
                Picker("Profile", selection: f.profile) {
                    ForEach(FaceProfile.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Match skin colour to the camera", isOn: f.colorMatch)
                Toggle("Stabilise the face between frames", isOn: f.stabilize)
                Toggle("Keep my own mouth", isOn: f.preserveMouth)
                Toggle("Swap every second frame", isOn: f.swapEverySecondFrame)
            } header: {
                Text("Swap quality")
            } footer: {
                Text("The profile sets the detector size and the width of the frames sent to the server. The swap itself costs about 75 ms a frame on an M1 Pro (around 11 fps); swapping every second frame re-warps the previous face in between for about twice the frame rate, with the expression one frame behind. Keeping your own mouth gives sharper lip-sync and a weaker likeness. Changes apply to a running session.")
            }
            Section {
                Toggle("Replace my room with a 3D set", isOn: f.backdrop)
                Picker("Set", selection: Binding(get: { s.backdropTag },
                                                 set: { store.settings.stats.face.chooseBackdrop(tag: $0) })) {
                    ForEach(BackdropScene.allCases) { Text($0.title).tag($0.rawValue) }
                    if !s.customBackdrops.isEmpty {
                        Divider()
                        ForEach(s.customBackdrops) { Text($0.name).tag($0.id) }
                    }
                }
                .disabled(!s.backdrop)
                CustomBackdropRows(face: f)
            } header: {
                Text("3D background")
            } footer: {
                Text("During a session NotchOrbit cuts you out of the camera picture and draws the chosen set behind you before the frame goes to the face server, so the output feed, saved photos and the virtual camera all show it. The set moves a little as you move, at the session's frame rate. It adds 22 to 28 ms a frame on an M1 Pro, depending on the picture size. If the set can't be drawn the session stops rather than show your room. Changes apply to a running session; frames already on their way when you switch it on still show the room, so switch it on before you start if that matters. With “Swap my face” off, a session shows your own face in front of the set: it needs no chosen face and no confirmation, and its frames carry no AI TRANSFORMED badge, because no face is changed. Add 3D Model… takes a .usdz file of up to 100 MB and 2 million triangles, keeps its own copy and plays the model's animation in a loop, without its sound. NotchOrbit reads the file itself, so add models only from a source you trust.")
            }
            Section {
                Toggle("Send the transformed feed to the virtual camera", isOn: f.virtualCamera)
                    .disabled(!cameraUsable && !s.virtualCamera)
                LabeledContent("Virtual camera") {
                    Text(cameraText).foregroundStyle(.secondary).lineLimit(3).multilineTextAlignment(.trailing)
                }
                Picker("When no face is found", selection: f.cameraFallback) {
                    ForEach(FaceCameraFallback.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Keep running after the panel closes", isOn: f.stayOn)
                    .disabled(!s.virtualCamera)
            } header: {
                Text("Video calls")
            } footer: {
                Text("During a session the server feeds its output into OBS Virtual Camera (install OBS Studio 30+ and click Start Virtual Camera in it once so macOS enables the camera extension). Pick “OBS Virtual Camera” as the camera in FaceTime, Teams, Zoom or Meet. The AI TRANSFORMED badge is part of that feed; tell the other participants as well. With Keep running, the session and the camera stay on after the panel closes: stop it with the Stop button in the Camera tab, or with Stop Face Transform in the menu-bar menu. Sessions are started with Transform in the Camera tab, where the person on camera confirms each one.")
            }
        }
        .formStyle(.grouped)
        .onAppear { face.refresh(launch: false) }
    }

    private var identityBinding: Binding<String> {
        Binding(
            get: { store.settings.stats.face.identityID ?? "" },
            set: { id in
                store.settings.stats.face.identityName = face.identities.first { $0.id == id }?.name
                store.settings.stats.face.identityID = id.isEmpty ? nil : id
            })
    }

    private var serverText: String {
        switch face.serverState {
        case .unknown:       return "Checking…"
        case .stopped:       return "Not running"
        case .starting:      return "Starting…"
        case .loadingModels: return "Loading the face models…"
        case .ready:
            let via = face.providers.map { " · \($0)" } ?? ""
            return (face.ownsServer ? "Ready (started by NotchOrbit)" : "Ready") + via
        case .failed(let message): return message
        }
    }

    private var serverIcon: (name: String, color: Color) {
        switch face.serverState {
        case .ready:  return ("checkmark.circle.fill", .green)
        case .failed: return ("xmark.circle.fill", .red)
        case .starting, .loadingModels: return ("hourglass", .secondary)
        default:      return ("moon.zzz.fill", .secondary)
        }
    }

    private var cameraUsable: Bool {
        face.virtualCamera.allowed && (face.virtualCamera.available || face.serverState != .ready)
    }

    private var cameraText: String {
        let camera = face.virtualCamera
        if face.serverState != .ready { return "Known once the server is running" }
        if !camera.allowed { return "Switched off in the server's configuration" }
        if !camera.available { return "Unavailable: \(camera.reason)" }
        if camera.active { return "Live on “\(camera.device ?? "OBS Virtual Camera")”" }
        if let error = camera.error { return "Retrying: \(error)" }
        if camera.pending { return "Opening…" }
        return "Available"
    }

}

/// The deep-facial project folder (holds `.venv` and `server/`).
struct FaceFolderRow: View {
    @Binding var path: String?

    var body: some View {
        LabeledContent("deep-facial folder") {
            HStack(spacing: 8) {
                Image(systemName: "folder.fill").foregroundStyle(.secondary)
                Text(displayPath)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(path ?? "")
                Button("Choose…", action: choose)
                    .controlSize(.small)
            }
        }
    }

    private var displayPath: String {
        guard let path else { return "Not chosen" }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.message = "Choose the deep-facial project folder (the one with “server” and “.venv” in it)"
        panel.prompt = "Choose"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if let path { panel.directoryURL = URL(fileURLWithPath: path, isDirectory: true) }
        guard panel.runModal() == .OK, let chosen = panel.url else { return }
        if let problem = FaceTransform.projectProblem(at: chosen) {
            // Keep the previous folder: a wrong one only shows up later as a session that won't start.
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "That isn't the deep-facial folder"
            alert.informativeText = problem.message
            alert.runModal()
            return
        }
        path = chosen.path
    }
}

// MARK: - General

/// Screen Ripple: the master switch, what sets a ripple off, and the music effects.
struct RipplePage: View {
    @EnvironmentObject var store: SettingsStore
    @State private var screenAllowed = ScreenCaptureService.shared.hasPermission

    var body: some View {
        let r = $store.settings.ripple
        let ripple = store.settings.ripple
        Form {
            Section {
                Toggle("Screen ripple effects", isOn: r.enabled)
            } footer: {
                Text("A shockwave of light crosses every display, bending what is on screen as it passes. Off by default: until this is on, NotchOrbit does not look at the screen or listen to what the Mac is playing.")
            }
            Section {
                Toggle("Keyboard shortcuts", isOn: r.hotkeys)
                Toggle("When an AirDrop arrives", isOn: r.onAirDrop)
                Toggle("When the Mac locks and unlocks", isOn: r.onLock)
                LabeledContent("Try it") {
                    HStack {
                        Button("From Top") { ScreenRipple.shared.ripple(from: .top) }
                        Button("From Centre") { ScreenRipple.shared.ripple(from: .center) }
                    }
                }
            } header: {
                Text("Shockwave")
            } footer: {
                Text("⌃⌥T sends a ripple down from the top of the screen and ⌃⌥R starts one at the pointer; both are also in the menu-bar menu. An AirDrop into Downloads ripples from the centre and shows what arrived in a preview card (macOS asks once for access to Downloads). On the lock screen the ripple is light only, and anything received while locked waits for you to unlock.")
            }
            .disabled(!ripple.enabled)
            Section {
                Toggle("Ripple with music", isOn: r.withMusic)
                Picker("Effect", selection: r.musicEffect) {
                    ForEach(RippleMusicEffect.allCases) { Text($0.title).tag($0) }
                }
                .disabled(!ripple.withMusic)
            } header: {
                Text("Music")
            } footer: {
                Text("\(ripple.musicEffect.summary) NotchOrbit listens to the Mac's sound output to find the beat, so anything audible sets it off, not only music. The sound is analysed as it plays and never recorded or stored. While something is playing the effects use a live picture of each display, which costs some CPU and shows the system's screen-recording indicator; the picture is dropped six seconds after the last beat.")
            }
            .disabled(!ripple.enabled)
            Section {
                PermissionRow(title: "Screen Recording", state: screenAllowed ? .allowed : .notAsked("Not allowed"),
                              anchor: "Privacy_ScreenCapture")
            } header: {
                Text("Permission")
            } footer: {
                Text("Bending the screen and hearing the music both come through Screen Recording; after allowing it, relaunch NotchOrbit. Without it the shockwave is drawn as light only and the music effects stay off. The one-shot shockwave bends the screen on macOS 14 or later.")
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            screenAllowed = ScreenCaptureService.shared.hasPermission
        }
    }
}

struct GeneralPage: View {
    let overlay: OverlayController
    @EnvironmentObject var store: SettingsStore
    @State private var confirmReset = false
    @State private var cameraStatus = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
    @State private var screenAllowed = ScreenCaptureService.shared.hasPermission
    @ObservedObject private var weather = WeatherService.shared

    var body: some View {
        Form {
            Section("Overlay") {
                Toggle("Show overlay", isOn: $store.settings.overlayVisible)
                LabeledContent("Displays") {
                    Text(overlay.targets.isEmpty ? "No notch and Dynamic Island disabled"
                                                 : overlay.targets.map(\.description).joined(separator: "\n"))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }
            }
            Section {
                Toggle("Launch at login", isOn: launchAtLoginBinding)
                if let loginError = store.launchAtLoginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
            } header: {
                Text("Startup")
            } footer: {
                Text("NotchOrbit lives in the menu bar and has no Dock icon.")
            }
            Section {
                PhotoFolderRow(directory: $store.settings.stats.photoDirectory)
            } header: {
                Text("Captures")
            } footer: {
                Text("Photos from the Camera tab, screenshots, screen recordings and voice recordings are all saved here. NotchOrbit's own overlay is left out of screenshots and recordings.")
            }
            Section {
                PermissionRow(title: "Camera", state: .init(cameraStatus), anchor: "Privacy_Camera")
                PermissionRow(title: "Microphone", state: .init(micStatus), anchor: "Privacy_Microphone")
                PermissionRow(title: "Screen Recording", state: screenAllowed ? .allowed : .notAsked("Not allowed"),
                              anchor: "Privacy_ScreenCapture")
                PermissionRow(title: "Location", state: .init(weather.authorization), anchor: "Privacy_LocationServices")
            } header: {
                Text("Privacy")
            } footer: {
                Text("The camera is used only by the Camera tab of the stats panel while it is open (and by a Face Transform session you chose to keep running for the virtual camera); the microphone by the Camera and Mic tabs (and, if you choose Keep running, by the Mic tab's playthrough after the panel closes). Screen Recording is needed for the screenshot and recording buttons and for Screen Ripple (which also hears the Mac's sound output through it, only while it is switched on); after allowing it, relaunch NotchOrbit. Location is used only by the Weather feature when it is set to your current location.")
            }
            Section {
                LabeledContent("Reset") {
                    Button("Reset All Settings…", role: .destructive) { confirmReset = true }
                }
            } header: {
                Text("Maintenance")
            } footer: {
                Text("Restores every option to its default. Launch at login is left as it is.")
            }
            Section {
                LabeledContent("Version") { Text(AppInfo.version).foregroundStyle(.secondary) }
                LabeledContent("Requires") { Text("macOS 13 or later").foregroundStyle(.secondary) }
                LabeledContent("Developed by") { Text(AppInfo.developer).foregroundStyle(.secondary) }
                LabeledContent("Source code") {
                    Link("github.com/MUHAMMAD-TALHA-TARIQ/NotchOrbit", destination: AppInfo.repository)
                }
                LabeledContent("License") { Text("MIT, free and open source").foregroundStyle(.secondary) }
                HStack {
                    Spacer()
                    Button("Quit NotchOrbit") { NSApp.terminate(nil) }
                }
            } header: {
                Text("About")
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Reset all settings to their defaults?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset All Settings", role: .destructive) { store.resetToDefaults() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Notch shape, circles, Dynamic Island, system stats, weather and Screen Ripple options will all go back to their defaults.")
        }
        .onAppear { weather.refreshAuthorization() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            cameraStatus = AVCaptureDevice.authorizationStatus(for: .video)
            micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
            screenAllowed = ScreenCaptureService.shared.hasPermission
        }
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { store.settings.launchAtLogin },
            set: { enabled in
                do {
                    if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                    store.settings.launchAtLogin = enabled
                    store.launchAtLoginError = nil
                } catch {
                    store.launchAtLoginError = "Couldn't update the login item: \(error.localizedDescription). Run the built .app bundle, not the bare executable."
                }
            })
    }
}

enum PermissionState {
    case allowed, denied(String), notAsked(String)

    init(_ status: AVAuthorizationStatus) {
        switch status {
        case .authorized:    self = .allowed
        case .denied:        self = .denied("Denied")
        case .restricted:    self = .denied("Restricted")
        case .notDetermined: self = .notAsked("Not asked yet")
        @unknown default:    self = .notAsked("Unknown")
        }
    }

    init(_ status: CLAuthorizationStatus) {
        switch status {
        case .authorizedAlways, .authorizedWhenInUse, .authorized: self = .allowed
        case .denied:        self = .denied("Denied")
        case .restricted:    self = .denied("Restricted")
        case .notDetermined: self = .notAsked("Not asked yet")
        @unknown default:    self = .notAsked("Unknown")
        }
    }
}

struct PermissionRow: View {
    let title: String
    let state: PermissionState
    let anchor: String

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 10) {
                Label(statusText, systemImage: statusSymbol)
                    .foregroundStyle(statusColor)
                    .labelStyle(.titleAndIcon)
                Button("Open System Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .controlSize(.small)
            }
        }
    }

    private var statusText: String {
        switch state {
        case .allowed: return "Allowed"
        case .denied(let text), .notAsked(let text): return text
        }
    }

    private var statusSymbol: String {
        switch state {
        case .allowed:  return "checkmark.circle.fill"
        case .denied:   return "xmark.circle.fill"
        case .notAsked: return "questionmark.circle"
        }
    }

    private var statusColor: Color {
        switch state {
        case .allowed:  return .green
        case .denied:   return .red
        case .notAsked: return .secondary
        }
    }
}

// MARK: - Helpers

struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let unit: String
    let step: Double?

    init(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, unit: String = "", step: Double? = nil) {
        self.title = title
        self._value = value
        self.range = range
        self.unit = unit
        self.step = step
    }

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 10) {
                if let step {
                    Slider(value: $value, in: range, step: step)
                } else {
                    Slider(value: $value, in: range)
                }
                Text("\(Int(value.rounded()))\(unit)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 56, alignment: .trailing)
            }
            .frame(maxWidth: 300)
        }
    }
}

func colorBinding(_ binding: Binding<CodableColor>) -> Binding<Color> {
    Binding(
        get: { Color(nsColor: binding.wrappedValue.nsColor) },
        set: { binding.wrappedValue = CodableColor(NSColor($0)) })
}
