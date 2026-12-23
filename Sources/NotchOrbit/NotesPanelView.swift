import AppKit

/// Where the Notes widget keeps its text: one plain-text file.
struct NotesStore {
    let url: URL

    /// `~/Library/Application Support/NotchOrbit/notes.txt`
    static let standard: NotesStore = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return NotesStore(url: base.appendingPathComponent("NotchOrbit/notes.txt"))
    }()

    /// The saved note; empty when there is none yet.
    func load() -> String {
        (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }

    func save(_ text: String) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url, options: .atomic)
    }
}

/// The panel's Notes tab: a scratchpad that saves itself shortly after you stop typing,
/// and when the tab or the app closes. The overlay makes its window key while this tab
/// is open, so it can take the keyboard.
final class NotesPanelView: NSView, NSTextViewDelegate {
    var onToast: ((String) -> Void)?

    private let store: NotesStore
    private let scroll = NSScrollView()
    private let textView = NSTextView()
    private let placeholder = NSTextField(labelWithString: "Type a note. It is saved as you go.")
    private var saveTimer: Timer?
    private var isDirty = false
    private var terminateObserver: NSObjectProtocol?

    init(frame: NSRect, store: NotesStore = .standard) {
        self.store = store
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.white.withAlphaComponent(0.06).cgColor
        layer?.cornerRadius = 10
        appearance = NSAppearance(named: .darkAqua)

        textView.delegate = self
        textView.isRichText = false
        textView.allowsUndo = true
        textView.font = .systemFont(ofSize: 13)
        textView.textColor = .white
        textView.insertionPointColor = NSColor(srgbRed: 0.40, green: 0.78, blue: 1.0, alpha: 1)
        textView.drawsBackground = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true

        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.documentView = textView
        addSubview(scroll)

        placeholder.font = .systemFont(ofSize: 13)
        placeholder.textColor = NSColor.white.withAlphaComponent(0.35)
        addSubview(placeholder)

        terminateObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil,
                                                                   queue: .main) { [weak self] _ in self?.flush() }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit {
        saveTimer?.invalidate()
        if let terminateObserver { NotificationCenter.default.removeObserver(terminateObserver) }
    }

    override func layout() {
        super.layout()
        scroll.frame = bounds
        let size = placeholder.fittingSize
        // Lines up with the first line of text (container inset + line-fragment padding).
        placeholder.frame = CGRect(x: 13, y: isFlipped ? 8 : bounds.height - 8 - size.height, width: min(size.width, bounds.width - 26),
                                   height: size.height)
    }

    var text: String { textView.string }

    /// Showing: pick up the saved note (another display's panel may have changed it) and
    /// take the keyboard. Hiding: save.
    func setActive(_ active: Bool) {
        if active {
            if !isDirty {
                textView.string = store.load()
                placeholder.isHidden = !textView.string.isEmpty
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.isHidden else { return }
                self.window?.makeFirstResponder(self.textView)
            }
        } else {
            flush()
        }
    }

    func textDidChange(_ notification: Notification) {
        placeholder.isHidden = !textView.string.isEmpty
        isDirty = true
        saveTimer?.invalidate()
        saveTimer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: false) { [weak self] _ in self?.flush() }
    }

    /// Writes unsaved text now.
    func flush() {
        saveTimer?.invalidate()
        saveTimer = nil
        guard isDirty else { return }
        do {
            try store.save(textView.string)
            isDirty = false
        } catch {
            onToast?("The note could not be saved: \(error.localizedDescription)")
        }
    }

    /// Replaces the text as typing would (used by tests).
    func replaceText(_ text: String) {
        textView.string = text
        textDidChange(Notification(name: NSText.didChangeNotification, object: textView))
    }
}
