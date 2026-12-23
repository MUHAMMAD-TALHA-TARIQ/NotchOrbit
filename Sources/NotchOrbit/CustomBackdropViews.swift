import AppKit
import SceneKit
import SwiftUI
import UniformTypeIdentifiers

/// Whether an imported model's file is being checked. One for the whole app: the rows
/// below are shown in the Settings window and in the maximized panel, and either copy is
/// built again when another page is opened, so a flag kept in the view would be lost
/// while a check is still running and `prune` could then delete the copy being checked.
/// Main thread only.
final class BackdropImportState: ObservableObject {
    static let shared = BackdropImportState()
    @Published var checking = false
}

/// The rows of Settings › Camera & Face Swap › 3D background that concern imported
/// models: the preview and sliders of the chosen one, and adding and removing.
struct CustomBackdropRows: View {
    @Binding var face: FaceSettings
    /// Adding and removing both wait while a file is being checked, so pruning cannot
    /// delete a copy whose check has not finished.
    @ObservedObject private var imports = BackdropImportState.shared
    @State private var previewFailed = false

    var body: some View {
        if case .custom(let model) = face.backdropChoice {
            LabeledContent("Preview") {
                BackdropPreview(model: model, failed: $previewFailed)
                    // Another model starts with no verdict, not the last one's.
                    .onChange(of: model.id) { _ in previewFailed = false }
                    .frame(width: 240, height: 135)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay {
                        if previewFailed {
                            Text("This model could not be loaded.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
            }
            row("Zoom", \.zoom, of: model, range: BackdropFraming.zoomRange, reads: String(format: "%.1f×", model.zoom))
            row("Turn", \.turn, of: model, range: BackdropFraming.turnRange, reads: "\(Int(model.turn.rounded()))°")
            row("Height", \.height, of: model, range: BackdropFraming.heightRange, reads: String(format: "%+.1f", model.height))
        }
        LabeledContent("Your models") {
            HStack(spacing: 8) {
                Button(imports.checking ? "Checking…" : "Add 3D Model…") { add() }
                    .controlSize(.small)
                    .disabled(imports.checking)
                if case .custom(let model) = face.backdropChoice {
                    Button("Remove Model…") { remove(model) }
                        .controlSize(.small)
                        .disabled(imports.checking)
                }
            }
        }
    }

    /// A slider row laid out like `LabeledSlider`, which shows whole numbers only: Zoom
    /// and Height need a decimal.
    private func row(_ title: String, _ value: WritableKeyPath<CustomBackdrop, Double>, of model: CustomBackdrop,
                     range: ClosedRange<Double>, reads: String) -> some View {
        LabeledContent(title) {
            HStack(spacing: 10) {
                Slider(value: slider(value, of: model), in: range)
                Text(reads)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 56, alignment: .trailing)
            }
            .frame(maxWidth: 300)
        }
    }

    /// One slider of one model in the list.
    private func slider(_ value: WritableKeyPath<CustomBackdrop, Double>, of model: CustomBackdrop) -> Binding<Double> {
        Binding(
            get: { model[keyPath: value] },
            set: { new in
                guard let index = face.customBackdrops.firstIndex(where: { $0.id == model.id }) else { return }
                face.customBackdrops[index][keyPath: value] = new
            })
    }

    private func add() {
        let panel = NSOpenPanel()
        panel.message = "Choose a 3D model (.usdz) to use as a background"
        panel.prompt = "Add"
        panel.allowedContentTypes = [.usdz]
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        // The panel is modal, but the other copy of these rows can start a check while
        // it is open.
        guard panel.runModal() == .OK, let chosen = panel.url, !imports.checking else { return }
        imports.checking = true
        let existing = face.customBackdrops
        // The check parses the file, which can take a moment for a large one.
        DispatchQueue.global(qos: .userInitiated).async {
            let result = CustomBackdropLibrary.add(chosen, to: existing)
            DispatchQueue.main.async {
                switch result {
                case .success(let model):
                    face.addBackdrop(model)
                    CustomBackdropLibrary.prune(keeping: face.customBackdrops)
                    BackdropImportState.shared.checking = false
                case .failure(let refusal):
                    BackdropImportState.shared.checking = false
                    let alert = NSAlert()
                    alert.alertStyle = .warning
                    alert.messageText = "That model can't be used"
                    alert.informativeText = refusal.message
                    alert.runModal()
                }
            }
        }
    }

    private func remove(_ model: CustomBackdrop) {
        let alert = NSAlert()
        alert.messageText = "Remove “\(model.name)”?"
        alert.informativeText = "NotchOrbit deletes its copy of the model. The file you imported it from is not touched."
        alert.addButton(withTitle: "Remove")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn, !imports.checking else { return }
        // Settings first: a session showing this model changes to the built-in set
        // before the file goes.
        face.removeBackdrop(id: model.id)
        CustomBackdropLibrary.remove(model)
        CustomBackdropLibrary.prune(keeping: face.customBackdrops)
    }
}

/// A still picture of an imported model as a session would frame it. It reads its own
/// copy of the model, off the main thread, and draws only when something changes, so it
/// costs nothing while Settings sits open.
struct BackdropPreview: NSViewRepresentable {
    let model: CustomBackdrop
    @Binding var failed: Bool

    final class Coordinator {
        /// The model being shown or loaded.
        var id: String?
        /// Its sliders as last seen, for a load that finishes after they moved.
        var latest: CustomBackdrop?
        var set: BackdropSet?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.antialiasingMode = .multisampling4X
        view.autoenablesDefaultLighting = false
        view.allowsCameraControl = false
        view.rendersContinuously = false
        view.isPlaying = false
        view.backgroundColor = .black
        return view
    }

    func updateNSView(_ view: SCNView, context: Context) {
        let coordinator = context.coordinator
        coordinator.latest = model
        if coordinator.id == model.id {
            coordinator.set?.reframe(model)
            view.needsDisplay = true
            return
        }
        coordinator.id = model.id
        coordinator.set = nil
        view.scene = nil
        let model = model
        let failed = $failed
        // The view is held weakly all the way: Settings may close while the file loads.
        DispatchQueue.global(qos: .userInitiated).async { [weak view] in
            let set = BackdropSet.make(.custom(model))
            DispatchQueue.main.async {
                guard coordinator.id == model.id else { return } // another model was chosen meanwhile
                if set == nil { NSLog("NotchOrbit: 3D model preview: the model could not be loaded") }
                if let latest = coordinator.latest { set?.reframe(latest) }
                coordinator.set = set
                view?.scene = set?.scene
                view?.pointOfView = set?.camera
                failed.wrappedValue = set == nil
            }
        }
    }
}
