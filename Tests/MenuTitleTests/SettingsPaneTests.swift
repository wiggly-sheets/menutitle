import XCTest
@testable import MenuTitle

final class SettingsPaneTests: XCTestCase {
    func testSanitizedKeepsValidPane() {
        XCTAssertEqual(SettingsPane.sanitized("position"), .position)
        XCTAssertEqual(SettingsPane.sanitized("appearance"), .appearance)
    }

    func testSanitizedFallsBackToAppearanceOnStaleValue() {
        XCTAssertEqual(SettingsPane.sanitized("removedPane"), .appearance)
        XCTAssertEqual(SettingsPane.sanitized(""), .appearance)
    }
}
