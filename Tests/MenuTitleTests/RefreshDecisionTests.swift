import XCTest
@testable import MenuTitle

final class RefreshDecisionTests: XCTestCase {
    private func keep(
        missing: Bool = true,
        noWindows: Bool = false,
        renderedForFrontApp: Bool = true,
        showingFrontAppTitle: Bool = true
    ) -> Bool {
        RefreshDecision.keepCurrentTitle(
            missing: missing,
            noWindows: noWindows,
            renderedForFrontApp: renderedForFrontApp,
            showingFrontAppTitle: showingFrontAppTitle
        )
    }

    func testTransientQueryFailureKeepsTheShowingTitle() {
        // Regression: swiping through menus made both queries fail for over
        // half a second, and the exhausted refresh hid the title mid-swipe
        // until the menu closed.
        XCTAssertTrue(keep(), "missing queries with windows present keep the title")
    }

    func testOtherMissingResultsStillApply() {
        XCTAssertFalse(keep(noWindows: true), "a front app with no windows has no title to keep")
        XCTAssertFalse(keep(renderedForFrontApp: false), "nothing shown means nothing to keep")
        XCTAssertFalse(keep(showingFrontAppTitle: false), "another app's title must not stay up")
        XCTAssertFalse(keep(missing: false), "a successful query applies its result")
    }
}
