import XCTest
@testable import MenuTitle

final class RenderKeyTests: XCTestCase {
    func testCoverPreferencesChangeTheRenderKey() {
        let name = "MenuTitleTests.renderKey.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: name) else {
            return XCTFail("could not create a defaults suite")
        }
        defer { defaults.removePersistentDomain(forName: name) }

        let base = Pref.renderKey(defaults: defaults)
        defaults.set(true, forKey: Pref.hideWhenWindowCoversMenuBar)
        let afterHide = Pref.renderKey(defaults: defaults)
        XCTAssertNotEqual(base, afterHide)

        defaults.set(false, forKey: Pref.revealAtTopOfScreen)
        XCTAssertNotEqual(afterHide, Pref.renderKey(defaults: defaults))
    }

    func testEveryRenderRelevantKeyChangesTheRenderKey() {
        let name = "MenuTitleTests.renderKeyAll.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: name) else {
            return XCTFail("could not create a defaults suite")
        }
        defer { defaults.removePersistentDomain(forName: name) }

        // Inclusion guard: every listed key reaches the render key.
        // Completeness against what apply() reads is pinned by the count
        // tripwire — bump it deliberately when the list changes.
        XCTAssertEqual(Pref.renderRelevantKeys.count, 42)
        let base = Pref.renderKey(defaults: defaults)
        for key in Pref.renderRelevantKeys {
            defaults.set("sentinel", forKey: key)
            XCTAssertNotEqual(Pref.renderKey(defaults: defaults), base, "\(key) must be in the render key")
            defaults.removeObject(forKey: key)
        }
    }
}
