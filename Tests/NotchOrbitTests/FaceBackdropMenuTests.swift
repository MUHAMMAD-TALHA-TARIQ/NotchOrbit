import XCTest
import AppKit
@testable import NotchOrbit

/// The Camera tab's ⋯ menu offers the background and its sets.
final class FaceBackdropMenuTests: XCTestCase {
    private func menu(on: Bool, scene: BackdropScene) -> NSMenu {
        let bar = FaceControlBar(frame: CGRect(x: 0, y: 0, width: 600, height: 30))
        var settings = FaceSettings()
        settings.backdrop = on
        settings.backdropScene = scene
        bar.settings = settings
        return bar.makeMoreMenu()
    }

    func testTheMenuShowsTheBackgroundOnWithItsSetTicked() throws {
        let menu = menu(on: true, scene: .skyline)
        let toggle = try XCTUnwrap(menu.items.first { $0.title == "3D Background" })
        XCTAssertEqual(toggle.state, .on)
        XCTAssertTrue(toggle.isEnabled)
        let sets = try XCTUnwrap(menu.items.first { $0.title == "Set" }?.submenu)
        XCTAssertEqual(sets.items.map(\.title), BackdropScene.allCases.map(\.title))
        XCTAssertEqual(sets.items.filter { $0.state == .on }.map(\.title), ["Skyline"])
        XCTAssertEqual(sets.items.compactMap { $0.representedObject as? String }, BackdropScene.allCases.map(\.rawValue))
    }

    func testTheMenuShowsTheBackgroundOff() throws {
        let menu = menu(on: false, scene: .studio)
        XCTAssertEqual(try XCTUnwrap(menu.items.first { $0.title == "3D Background" }).state, .off)
    }

    /// What was in the menu before is still there.
    func testTheOtherItemsAreKept() {
        let titles = menu(on: false, scene: .studio).items.map(\.title)
        XCTAssertTrue(titles.contains("Keep Running After the Panel Closes"))
        XCTAssertTrue(titles.contains("Manage Faces in the Web App…"))
        XCTAssertTrue(titles.contains("Camera & Face Swap Settings…"))
    }

    func testImportedModelsAreListedAfterTheBuiltInSets() throws {
        let bar = FaceControlBar(frame: CGRect(x: 0, y: 0, width: 600, height: 30))
        var settings = FaceSettings()
        settings.backdrop = true
        settings.addBackdrop(CustomBackdrop(id: "11111111-1111-1111-1111-111111111111", name: "Loft"))
        settings.addBackdrop(CustomBackdrop(id: "22222222-2222-2222-2222-222222222222", name: "Garden"))
        bar.settings = settings
        let sets = try XCTUnwrap(bar.makeMoreMenu().items.first { $0.title == "Set" }?.submenu)
        XCTAssertEqual(sets.items.map(\.title), ["Studio", "Skyline", "Orbit", "", "Loft", "Garden"])
        XCTAssertTrue(sets.items[3].isSeparatorItem)
        XCTAssertEqual(sets.items.filter { $0.state == .on }.map(\.title), ["Garden"], "only the chosen model is ticked")
        XCTAssertEqual(sets.items.last?.representedObject as? String, "22222222-2222-2222-2222-222222222222")
    }

    func testWithNoModelsTheMenuHasNoDivider() throws {
        let sets = try XCTUnwrap(menu(on: true, scene: .orbit).items.first { $0.title == "Set" }?.submenu)
        XCTAssertFalse(sets.items.contains(where: \.isSeparatorItem))
    }
}
