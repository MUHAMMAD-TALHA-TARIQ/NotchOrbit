import AppKit
import AVFoundation

/// A sound, song or video that can be played into the voice.
struct MediaItem: Equatable, Identifiable {
    let url: URL
    var id: URL { url }
    var name: String { url.deletingPathExtension().lastPathComponent }
    var isVideo: Bool { MediaLibrary.videoExtensions.contains(url.pathExtension.lowercased()) }
}

/// The files in the folder chosen under Settings › Microphone that the Mic tab lists.
enum MediaLibrary {
    static let audioExtensions: Set<String> = ["mp3", "m4a", "m4b", "aac", "wav", "aif", "aiff", "caf", "flac"]
    static let videoExtensions: Set<String> = ["mp4", "m4v", "mov"]
    /// A folder of thousands of files (someone's whole music library) is cut off here.
    static let limit = 500

    static func isPlayable(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return audioExtensions.contains(ext) || videoExtensions.contains(ext)
    }

    /// Every playable file in `folder` and the folders inside it, by name. Hidden files
    /// and the insides of packages (apps, photo libraries) are skipped.
    static func items(in folder: URL) -> [MediaItem] {
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey],
                                                          options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        var found: [MediaItem] = []
        for case let url as URL in walker where isPlayable(url) {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
            found.append(MediaItem(url: url))
            if found.count >= limit { break }
        }
        return found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

/// An opened file ready for the player. Audio files are read where they are. Anything
/// the audio file reader can't open (most videos) has its sound track exported to a
/// temporary .m4a first, which is deleted when the source is let go.
final class MediaSource {
    enum Failure: LocalizedError {
        case noSound(String), unreadable(String)

        var errorDescription: String? {
            switch self {
            case .noSound(let name): return "“\(name)” has no sound track to play."
            case .unreadable(let name): return "“\(name)” couldn't be read as audio."
            }
        }
    }

    let file: AVAudioFile
    private let temporary: URL?

    private init(file: AVAudioFile, temporary: URL?) {
        self.file = file
        self.temporary = temporary
    }

    deinit {
        if let temporary { try? FileManager.default.removeItem(at: temporary) }
    }

    /// Blocks while a video's sound track is exported; call it off the main thread.
    static func open(_ url: URL) throws -> MediaSource {
        let name = url.lastPathComponent
        if let file = try? AVAudioFile(forReading: url), file.length > 0 { return MediaSource(file: file, temporary: nil) }
        let asset = AVURLAsset(url: url)
        guard !asset.tracks(withMediaType: .audio).isEmpty else { throw Failure.noSound(name) }
        guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else { throw Failure.unreadable(name) }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("NotchOrbitMedia", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let output = directory.appendingPathComponent(UUID().uuidString + ".m4a")
        export.outputURL = output
        export.outputFileType = .m4a
        let done = DispatchSemaphore(value: 0)
        export.exportAsynchronously { done.signal() }
        done.wait()
        guard export.status == .completed, let file = try? AVAudioFile(forReading: output), file.length > 0 else {
            try? FileManager.default.removeItem(at: output)
            throw Failure.unreadable(name)
        }
        return MediaSource(file: file, temporary: output)
    }
}

/// Where the cells of the Mic tab's sound list sit: rows of two cells, four when the
/// panel is maximized, scrolling vertically.
enum MediaGrid {
    static let rowHeight: CGFloat = 24
    static let gap: CGFloat = 4

    static func columns(width: CGFloat) -> Int { width >= 880 ? 4 : (width >= 640 ? 3 : 2) }

    static func cell(_ index: Int, width: CGFloat) -> CGRect {
        let columns = Self.columns(width: width)
        let cellWidth = (width - gap * CGFloat(columns - 1)) / CGFloat(columns)
        return CGRect(x: CGFloat(index % columns) * (cellWidth + gap), y: CGFloat(index / columns) * (rowHeight + gap),
                      width: cellWidth, height: rowHeight)
    }

    static func height(count: Int, width: CGFloat) -> CGFloat {
        let rows = CGFloat((count + columns(width: width) - 1) / columns(width: width))
        return max(0, rows * rowHeight + (rows - 1) * gap)
    }

    static func index(at point: CGPoint, count: Int, width: CGFloat) -> Int? {
        (0 ..< count).first { cell($0, width: width).contains(point) }
    }
}

/// The scrollable list of sounds at the top of the Mic tab. Click a cell to play it
/// into the voice; click the one that is playing to stop it.
final class MediaListView: NSView {
    var items: [MediaItem] = [] { didSet { refresh() } }
    var playing: URL? { didSet { grid.playing = playing } }
    /// Shown instead of the list (no folder chosen, nothing playable in it).
    var message: String? { didSet { refresh() } }
    var onToggle: ((MediaItem) -> Void)?
    var onMessageClick: (() -> Void)?

    private let scroll = NSScrollView()
    private let grid = MediaGridView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.documentView = grid
        addSubview(scroll)
        grid.onClick = { [weak self] index in
            guard let self, self.items.indices.contains(index) else { return }
            self.onToggle?(self.items[index])
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func layout() {
        super.layout()
        scroll.frame = bounds
        refresh()
    }

    private func refresh() {
        let showsList = message == nil && !items.isEmpty
        scroll.isHidden = !showsList
        grid.items = items
        grid.frame = CGRect(x: 0, y: 0, width: bounds.width, height: max(bounds.height, MediaGrid.height(count: items.count, width: bounds.width)))
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        if scroll.isHidden { onMessageClick?() }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard scroll.isHidden, let message else { return }
        let background = NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10)
        NSColor.white.withAlphaComponent(0.06).setFill()
        background.fill()
        let text = NSAttributedString(string: message, attributes: PanelDrawing.attributes(size: 11, weight: .medium, color: NSColor.white.withAlphaComponent(0.7)))
        let size = text.size()
        let symbolWidth: CGFloat = 22
        let x = max(8, bounds.midX - (size.width + symbolWidth) / 2)
        PanelDrawing.drawSymbol("folder.fill", in: CGRect(x: x, y: 0, width: symbolWidth, height: bounds.height), pointSize: 12,
                                color: NSColor.white.withAlphaComponent(0.6))
        text.draw(with: CGRect(x: x + symbolWidth + 2, y: bounds.midY - size.height / 2, width: bounds.width - x - symbolWidth - 10, height: size.height),
                  options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}

private final class MediaGridView: NSView {
    var items: [MediaItem] = [] { didSet { needsDisplay = true } }
    var playing: URL? { didSet { needsDisplay = true } }
    var onClick: ((Int) -> Void)?

    private let accent = NSColor(srgbRed: 0.55, green: 0.9, blue: 0.6, alpha: 1)

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let index = MediaGrid.index(at: point, count: items.count, width: bounds.width) { onClick?(index) }
    }

    override func draw(_ dirtyRect: NSRect) {
        for (index, item) in items.enumerated() {
            let rect = MediaGrid.cell(index, width: bounds.width)
            guard rect.intersects(dirtyRect) else { continue }
            let isPlaying = item.url == playing
            let background = NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8)
            (isPlaying ? accent.withAlphaComponent(0.26) : NSColor.white.withAlphaComponent(0.06)).setFill()
            background.fill()
            PanelDrawing.drawSymbol(isPlaying ? "stop.fill" : "play.fill", in: CGRect(x: rect.minX + 4, y: rect.minY, width: 20, height: rect.height),
                                    pointSize: 10, color: isPlaying ? accent : NSColor.white.withAlphaComponent(0.8))
            var textRight = rect.maxX - 8
            if item.isVideo {
                PanelDrawing.drawSymbol("film", in: CGRect(x: rect.maxX - 24, y: rect.minY, width: 20, height: rect.height), pointSize: 9,
                                        color: NSColor.white.withAlphaComponent(0.45))
                textRight = rect.maxX - 26
            }
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingMiddle
            var attributes = PanelDrawing.attributes(size: 11, weight: .medium, color: NSColor.white.withAlphaComponent(isPlaying ? 1 : 0.85))
            attributes[.paragraphStyle] = style
            let text = NSAttributedString(string: item.name, attributes: attributes)
            let height = text.size().height
            text.draw(in: CGRect(x: rect.minX + 28, y: rect.midY - height / 2, width: textRight - rect.minX - 28, height: height))
        }
    }
}

/// The folder of sounds, music and videos the Mic tab lists (Settings › Microphone).
import SwiftUI

struct MediaFolderRow: View {
    @Binding var path: String?

    var body: some View {
        LabeledContent("Sounds folder") {
            HStack(spacing: 8) {
                Image(systemName: "folder.fill").foregroundStyle(.secondary)
                Text(displayPath)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(path ?? "")
                Button("Choose…", action: choose)
                    .controlSize(.small)
                if path != nil {
                    Button("Clear") { path = nil }
                        .controlSize(.small)
                }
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
        panel.message = "Choose a folder of sounds, music or videos to play into your microphone"
        panel.prompt = "Choose"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if let path { panel.directoryURL = URL(fileURLWithPath: path, isDirectory: true) }
        guard panel.runModal() == .OK, let chosen = panel.url else { return }
        path = chosen.path
    }
}
