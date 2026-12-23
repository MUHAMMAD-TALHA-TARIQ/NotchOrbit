import AppKit

/// Transparent, click-through panel that floats above the menu bar.
final class OverlayWindow: NSPanel {
    init() {
        super.init(contentRect: .zero,
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered,
                   defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isMovable = false
        animationBehavior = .none
        // Just above the menu bar / status items.
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }

    /// Only while the maximized panel shows the settings: their text fields need a key window.
    var allowsKey = false

    override var canBecomeKey: Bool { allowsKey }

    /// Escape, when nothing in the panel wants it.
    override func cancelOperation(_ sender: Any?) {
        (contentView as? OverlayView)?.escapePressed()
    }
    override var canBecomeMain: Bool { false }
}
