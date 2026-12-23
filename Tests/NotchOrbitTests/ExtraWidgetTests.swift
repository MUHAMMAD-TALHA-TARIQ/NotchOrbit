import XCTest
@testable import NotchOrbit

/// The Timer, Notes, Clipboard and Keep Awake widgets.
final class ExtraWidgetTests: XCTestCase {
    private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)

    // MARK: Timer

    func testCountdownRunsPausesResumesAndFinishes() {
        var timer = CountdownTimer()
        XCTAssertEqual(timer.remaining(at: t0), 25 * 60)
        timer.setDuration(5 * 60)
        timer.start(at: t0)
        XCTAssertTrue(timer.isRunning)
        XCTAssertEqual(timer.remaining(at: t0.addingTimeInterval(60)), 240)
        XCTAssertEqual(timer.fractionLeft(at: t0.addingTimeInterval(150)), 0.5, accuracy: 0.001)

        timer.pause(at: t0.addingTimeInterval(60))
        XCTAssertEqual(timer.phase, .paused(remaining: 240))
        // Time spent paused does not count.
        XCTAssertEqual(timer.remaining(at: t0.addingTimeInterval(1000)), 240)
        timer.start(at: t0.addingTimeInterval(1000))
        XCTAssertFalse(timer.finishIfDue(at: t0.addingTimeInterval(1239)))
        XCTAssertTrue(timer.finishIfDue(at: t0.addingTimeInterval(1240)))
        XCTAssertEqual(timer.phase, .finished)
        XCTAssertEqual(timer.remaining(at: t0.addingTimeInterval(5000)), 0)
        XCTAssertFalse(timer.finishIfDue(at: t0.addingTimeInterval(5000)), "finishes once")

        timer.start(at: t0)   // "Start again" runs the full length
        XCTAssertEqual(timer.remaining(at: t0), 300)
    }

    func testCountdownLengthIsClampedAndANewLengthStopsIt() {
        var timer = CountdownTimer()
        timer.start(at: t0)
        timer.setDuration(10)
        XCTAssertEqual(timer.duration, 60)
        XCTAssertEqual(timer.phase, .idle)
        timer.setDuration(100_000)
        XCTAssertEqual(timer.duration, 180 * 60)
        timer.pause(at: t0)   // pausing an idle timer does nothing
        XCTAssertEqual(timer.phase, .idle)
        timer.start(at: t0)
        timer.reset()
        XCTAssertEqual(timer.remaining(at: t0.addingTimeInterval(99)), 180 * 60)
    }

    func testCountdownFormat() {
        XCTAssertEqual(CountdownTimer.format(25 * 60), "25:00")
        XCTAssertEqual(CountdownTimer.format(59.2), "1:00")
        XCTAssertEqual(CountdownTimer.format(0.4), "0:01")
        XCTAssertEqual(CountdownTimer.format(0), "0:00")
        XCTAssertEqual(CountdownTimer.format(3900), "1:05:00")
        XCTAssertEqual(CountdownTimer.format(-5), "0:00")
    }

    func testTimerControlsDoNotOverlapAndHitTheRightAction() {
        let bounds = CGRect(x: 0, y: 44, width: 468, height: 146)
        let layout = TimerPanelView.layout(in: bounds)
        var rects = layout.presets.map(\.rect) + [layout.ring, layout.minus, layout.plus, layout.primary, layout.reset]
        for rect in rects { XCTAssertTrue(bounds.contains(rect), "\(rect) is outside \(bounds)") }
        while let rect = rects.popLast() {
            for other in rects { XCTAssertFalse(rect.intersects(other), "\(rect) overlaps \(other)") }
        }
        func center(_ rect: CGRect) -> CGPoint { CGPoint(x: rect.midX, y: rect.midY) }
        XCTAssertEqual(TimerPanelView.action(at: center(layout.presets[4].rect), in: bounds), .preset(minutes: 25))
        XCTAssertEqual(TimerPanelView.action(at: center(layout.minus), in: bounds), .adjust(minutes: -1))
        XCTAssertEqual(TimerPanelView.action(at: center(layout.plus), in: bounds), .adjust(minutes: 1))
        XCTAssertEqual(TimerPanelView.action(at: center(layout.primary), in: bounds), .toggle)
        XCTAssertEqual(TimerPanelView.action(at: center(layout.reset), in: bounds), .reset)
        XCTAssertNil(TimerPanelView.action(at: center(layout.ring), in: bounds))
    }

    // MARK: Clipboard

    func testClipboardHistoryKeepsNewestFirstWithoutRepeats() {
        var history = ClipboardHistory()
        XCTAssertTrue(history.add("one"))
        XCTAssertTrue(history.add("two"))
        XCTAssertFalse(history.add("two"), "the same copy twice in a row is one entry")
        XCTAssertTrue(history.add("one"), "copying an older entry moves it to the front")
        XCTAssertEqual(history.items, ["one", "two"])
        XCTAssertFalse(history.add("  \n\t"))
        XCTAssertFalse(history.add(""))
        XCTAssertFalse(history.add(String(repeating: "x", count: ClipboardHistory.maxLength + 1)))
        XCTAssertEqual(history.items, ["one", "two"])
        history.clear()
        XCTAssertTrue(history.items.isEmpty)
    }

    func testClipboardHistoryDropsTheOldestBeyondItsCapacity() {
        var history = ClipboardHistory()
        for i in 1 ... ClipboardHistory.capacity + 5 { history.add("item \(i)") }
        XCTAssertEqual(history.items.count, ClipboardHistory.capacity)
        XCTAssertEqual(history.items.first, "item \(ClipboardHistory.capacity + 5)")
        XCTAssertEqual(history.items.last, "item 6")
    }

    func testClipboardPreviewIsOneLine() {
        XCTAssertEqual(ClipboardHistory.preview("  first line\n\tsecond   line \n"), "first line second line")
        XCTAssertEqual(ClipboardHistory.preview(String(repeating: "a", count: 50), limit: 10), "aaaaaaaaaa…")
    }

    func testCopiesMarkedSecretAreNotKept() {
        XCTAssertTrue(ClipboardHistory.isPrivate(types: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"]))
        XCTAssertTrue(ClipboardHistory.isPrivate(types: ["org.nspasteboard.TransientType"]))
        XCTAssertFalse(ClipboardHistory.isPrivate(types: ["public.utf8-plain-text", "public.html"]))
        XCTAssertFalse(ClipboardHistory.isPrivate(types: []))
    }

    func testClipboardRowsFitUnderTheHeader() {
        let bounds = CGRect(x: 0, y: 44, width: 468, height: 176)
        let rows = ClipboardPanelView.rowRects(count: 20, in: bounds)
        XCTAssertEqual(rows.count, 5)
        XCTAssertLessThanOrEqual(rows.last?.maxY ?? .infinity, bounds.maxY)
        XCTAssertGreaterThan(rows.first?.minY ?? 0, ClipboardPanelView.clearRect(in: bounds).maxY)
        XCTAssertEqual(ClipboardPanelView.rowRects(count: 2, in: bounds).count, 2)
        XCTAssertTrue(ClipboardPanelView.rowRects(count: 3, in: CGRect(x: 0, y: 0, width: 468, height: 10)).isEmpty)
    }

    func testMonitorKeepsNewCopiesOnlyAndForgetsWhenSwitchedOff() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("NotchOrbitTests-\(UUID().uuidString)"))
        addTeardownBlock { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString("copied before the widget was added", forType: .string)
        let monitor = ClipboardMonitor(pasteboard: pasteboard)
        monitor.wanted = true
        defer { monitor.wanted = false }
        monitor.poll()
        XCTAssertTrue(monitor.history.items.isEmpty)

        pasteboard.clearContents()
        pasteboard.setString("hello", forType: .string)
        monitor.poll()
        monitor.poll()
        XCTAssertEqual(monitor.history.items, ["hello"])

        pasteboard.clearContents()
        pasteboard.setString("hunter2", forType: .string)
        pasteboard.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        monitor.poll()
        XCTAssertEqual(monitor.history.items, ["hello"], "a password manager's copy is not kept")

        pasteboard.clearContents()
        pasteboard.setString("world", forType: .string)
        monitor.poll()
        monitor.copy("hello")
        XCTAssertEqual(pasteboard.string(forType: .string), "hello")
        monitor.poll()
        XCTAssertEqual(monitor.history.items, ["hello", "world"])

        monitor.wanted = false
        XCTAssertTrue(monitor.history.items.isEmpty)
    }

    // MARK: Notes

    private func temporaryNotes() -> NotesStore {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("NotchOrbitTests-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return NotesStore(url: folder.appendingPathComponent("nested/notes.txt"))
    }

    func testNotesStoreStartsEmptyAndRoundTrips() throws {
        let store = temporaryNotes()
        XCTAssertEqual(store.load(), "")
        try store.save("Buy milk\nRing Sam — 3 pm ☕️")
        XCTAssertEqual(store.load(), "Buy milk\nRing Sam — 3 pm ☕️")
        try store.save("")
        XCTAssertEqual(store.load(), "")
    }

    func testNotesAreSavedWhenTheTabClosesAndLoadedWhenItOpens() throws {
        let store = temporaryNotes()
        try store.save("from disk")
        let view = NotesPanelView(frame: CGRect(x: 0, y: 0, width: 468, height: 176), store: store)
        view.setActive(true)
        XCTAssertEqual(view.text, "from disk")
        view.replaceText("edited")
        XCTAssertEqual(store.load(), "from disk", "saving waits until typing pauses")
        view.setActive(false)
        XCTAssertEqual(store.load(), "edited")

        // Another display's panel changed the file: an unedited view picks that up.
        try store.save("changed elsewhere")
        view.setActive(true)
        XCTAssertEqual(view.text, "changed elsewhere")
    }

    // MARK: Keep Awake

    func testKeepAwakeSwitchesOnAndOff() {
        let keepAwake = KeepAwake()
        XCTAssertFalse(keepAwake.isOn)
        XCTAssertTrue(keepAwake.set(true))
        XCTAssertTrue(keepAwake.isOn)
        XCTAssertTrue(keepAwake.set(true), "switching on twice is harmless")
        XCTAssertTrue(keepAwake.set(false))
        XCTAssertFalse(keepAwake.isOn)
    }

    // MARK: Panel

    func testOnlyTheNotesTabTakesTheKeyboardWithoutBringingTheAppForward() {
        let notes = OverlayView.keyboardFocus(expanded: true, maximized: false, tabWantsKeyboard: true)
        XCTAssertTrue(notes.key)
        XCTAssertFalse(notes.active)
        let other = OverlayView.keyboardFocus(expanded: true, maximized: false, tabWantsKeyboard: false)
        XCTAssertFalse(other.key)
        let maximized = OverlayView.keyboardFocus(expanded: true, maximized: true, tabWantsKeyboard: false)
        XCTAssertTrue(maximized.key)
        XCTAssertTrue(maximized.active)
        let closed = OverlayView.keyboardFocus(expanded: false, maximized: true, tabWantsKeyboard: true)
        XCTAssertFalse(closed.key)
        XCTAssertFalse(closed.active)
    }

    func testNewTabsHaveHeightsAndWidgets() {
        XCTAssertEqual(StatsPanelView.preferredHeight(tab: .timer, faceEnabled: false, maximized: false), 200)
        XCTAssertEqual(StatsPanelView.preferredHeight(tab: .notes, faceEnabled: false, maximized: false), 230)
        XCTAssertEqual(StatsPanelView.preferredHeight(tab: .clipboard, faceEnabled: false, maximized: true), 230 + 412)
        XCTAssertEqual(StatsPanelView.tabs(widgets: [.timer, .notes, .clipboard, .keepAwake], weatherEnabled: false),
                       [.timer, .notes, .clipboard])
        for tab in StatsPanelView.Tab.allCases { XCTAssertTrue(tab.widget.isTab) }
        XCTAssertFalse(PanelWidget.keepAwake.isTab)
    }
}
