import AppKit
import SwiftUI

/// An app whose sound can be put through the voice effects.
struct AppChoice: Identifiable, Equatable {
    /// Bundle identifier.
    let id: String
    let name: String
    let isRunning: Bool

    /// The rows of the list: every running app by name, then ticked apps that aren't
    /// running (so they can be unticked), each once.
    static func list(running: [(id: String, name: String)], selected: [String]) -> [AppChoice] {
        var seen = Set<String>()
        var rows = running
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            .filter { seen.insert($0.id).inserted }
            .map { AppChoice(id: $0.id, name: $0.name, isRunning: true) }
        for id in selected where seen.insert(id).inserted {
            rows.append(AppChoice(id: id, name: id.split(separator: ".").last.map(String.init) ?? id, isRunning: false))
        }
        return rows
    }

    /// Apps with a Dock icon, other than NotchOrbit itself.
    static func runningApps() -> [(id: String, name: String)] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, let id = app.bundleIdentifier, id != Bundle.main.bundleIdentifier else { return nil }
            return (id: id, name: app.localizedName ?? id)
        }
    }

    static func toggled(_ id: String, in selected: [String]) -> [String] {
        selected.contains(id) ? selected.filter { $0 != id } : selected + [id]
    }
}

/// Settings › Microphone: tick the apps whose sound should be changed like your voice.
struct AppSoundList: View {
    @Binding var selected: [String]
    @ObservedObject private var changer = VoiceChanger.shared
    @State private var running = AppChoice.runningApps()

    private let refresh = Timer.publish(every: 3, on: .main, in: .common).autoconnect()

    var body: some View {
        let rows = AppChoice.list(running: running, selected: selected)
        VStack(alignment: .leading, spacing: 6) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(rows) { app in
                        Toggle(isOn: Binding(get: { selected.contains(app.id) },
                                             set: { _ in selected = AppChoice.toggled(app.id, in: selected) })) {
                            HStack(spacing: 6) {
                                Image(nsImage: Self.icon(for: app.id))
                                    .resizable().frame(width: 18, height: 18)
                                Text(app.name)
                                if !app.isRunning {
                                    Text("not running").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .toggleStyle(.checkbox)
                        .padding(.vertical, 2)
                    }
                }
                .padding(6)
            }
            .frame(height: 150)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
            if let problem = changer.appSoundProblem, !selected.isEmpty {
                Text(problem).font(.caption).foregroundStyle(.red)
            }
        }
        .onReceive(refresh) { _ in
            let now = AppChoice.runningApps()
            if now.map(\.id) != running.map(\.id) { running = now }
        }
    }

    private static func icon(for bundleID: String) -> NSImage {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage()
        }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}
