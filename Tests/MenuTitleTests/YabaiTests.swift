import XCTest
@testable import MenuTitle

final class YabaiTests: XCTestCase {
    private func window(space: Int?, fullscreen: Bool?) -> Yabai.Window {
        Yabai.Window(app: "Safari", pid: 9, title: nil, space: space, isNativeFullscreen: fullscreen)
    }

    func testWindowFullscreenFlagIsEnough() {
        XCTAssertTrue(Yabai.isFullscreen(window: window(space: 7, fullscreen: true), space: nil))
    }

    func testFullscreenSpaceIsEnoughWhenWindowFlagIsFalse() {
        XCTAssertTrue(Yabai.isFullscreen(
            window: window(space: 7, fullscreen: false),
            space: Yabai.Space(id: 7, isNativeFullscreen: true)
        ))
    }

    func testWindowDecodesYabaiJSON() throws {
        let json = #"{"app":"Safari","pid":9,"title":"Example","space":7,"is-native-fullscreen":true}"#
        let window = try JSONDecoder().decode(Yabai.Window.self, from: Data(json.utf8))
        XCTAssertEqual(window.app, "Safari")
        XCTAssertEqual(window.pid, 9)
        XCTAssertEqual(window.title, "Example")
        XCTAssertEqual(window.space, 7)
        XCTAssertEqual(window.isNativeFullscreen, true)
    }

    func testWindowDecodesMissingOptionalFieldsAsNil() throws {
        let json = #"{"app":"Safari","pid":9}"#
        let window = try JSONDecoder().decode(Yabai.Window.self, from: Data(json.utf8))
        XCTAssertNil(window.title)
        XCTAssertNil(window.space)
        XCTAssertNil(window.isNativeFullscreen)
    }

    func testSpaceDecodesYabaiJSON() throws {
        let json = #"{"id":7,"is-native-fullscreen":false}"#
        let space = try JSONDecoder().decode(Yabai.Space.self, from: Data(json.utf8))
        XCTAssertEqual(space.id, 7)
        XCTAssertEqual(space.isNativeFullscreen, false)
    }

    func testSpaceOfAnotherWindowDoesNotCount() {
        XCTAssertFalse(Yabai.isFullscreen(
            window: window(space: 1, fullscreen: false),
            space: Yabai.Space(id: 7, isNativeFullscreen: true)
        ))
        XCTAssertFalse(Yabai.isFullscreen(
            window: window(space: 1, fullscreen: false),
            space: Yabai.Space(id: 1, isNativeFullscreen: false)
        ))
    }
}
