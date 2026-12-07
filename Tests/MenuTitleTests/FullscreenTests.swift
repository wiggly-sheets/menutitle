import XCTest
@testable import MenuTitle

final class FullscreenTests: XCTestCase {
    func testWindowFullscreenFlagIsEnough() {
        XCTAssertTrue(Yabai.isFullscreen(
            window: ["space": 7, "is-native-fullscreen": true],
            space: nil
        ))
    }

    func testFullscreenSpaceIsEnoughWhenWindowFlagIsFalse() {
        XCTAssertTrue(Yabai.isFullscreen(
            window: ["space": 7, "is-native-fullscreen": false],
            space: ["id": 7, "is-native-fullscreen": true]
        ))
    }

    private func window(
        pid: Int = 9,
        layer: Int = 0,
        x: Double,
        y: Double,
        width: Double,
        height: Double
    ) -> [String: Any] {
        [
            kCGWindowOwnerPID as String: pid,
            kCGWindowLayer as String: layer,
            kCGWindowBounds as String: NSDictionary(dictionary: [
                "X": x, "Y": y, "Width": width, "Height": height,
            ]),
        ]
    }

    func testWindowCoveringTheTitleIsDetected() {
        let title = NSRect(x: 0, y: 1056, width: 200, height: 24)
        XCTAssertTrue(MenuBarGeometry.windowCovers(
            title,
            windows: [window(x: 0, y: 0, width: 1920, height: 1080)],
            excluding: 8,
            primaryHeight: 1080
        ))
    }

    func testWindowBelowTheMenuBarDoesNotCoverTheTitle() {
        let title = NSRect(x: 0, y: 1056, width: 200, height: 24)
        XCTAssertFalse(MenuBarGeometry.windowCovers(
            title,
            windows: [window(x: 0, y: 24, width: 1920, height: 1032)],
            excluding: 8,
            primaryHeight: 1080
        ))
    }

    func testOtherLayersAndOwnWindowsDoNotCount() {
        let title = NSRect(x: 0, y: 1056, width: 200, height: 24)
        XCTAssertFalse(MenuBarGeometry.windowCovers(
            title,
            windows: [
                window(pid: 8, x: 0, y: 0, width: 1920, height: 1080),
                window(layer: 25, x: 0, y: 0, width: 1920, height: 1080),
            ],
            excluding: 8,
            primaryHeight: 1080
        ))
    }

    func testSpaceOfAnotherWindowDoesNotCount() {
        XCTAssertFalse(Yabai.isFullscreen(
            window: ["space": 1, "is-native-fullscreen": false],
            space: ["id": 7, "is-native-fullscreen": true]
        ))
        XCTAssertFalse(Yabai.isFullscreen(
            window: ["space": 1, "is-native-fullscreen": false],
            space: ["id": 1, "is-native-fullscreen": false]
        ))
    }
}
