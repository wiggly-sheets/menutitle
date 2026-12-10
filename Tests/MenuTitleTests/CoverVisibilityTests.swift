import XCTest
@testable import MenuTitle

final class CoverVisibilityTests: XCTestCase {
    private func hidden(
        featureOn: Bool = true,
        covered: Bool = true,
        pointerAtTop: Bool = false,
        revealEnabled: Bool = true
    ) -> Bool {
        CoverDecision.isHidden(
            showPanel: true,
            featureOn: featureOn,
            hasPanelFrame: true,
            covered: covered,
            pointerAtTop: pointerAtTop,
            revealEnabled: revealEnabled
        )
    }

    func testCoverDecision() {
        XCTAssertFalse(hidden(featureOn: false), "pref off never hides")
        XCTAssertFalse(hidden(pointerAtTop: true), "a revealed cover stays visible")
        XCTAssertTrue(hidden(), "a cover without a reveal hides")
        XCTAssertTrue(hidden(pointerAtTop: true, revealEnabled: false), "reveal pref off hides")
        XCTAssertFalse(hidden(covered: false, pointerAtTop: true), "no cover never hides")
    }

    func testCoverDecisionNeedsAPanelAndThePanelPref() {
        XCTAssertFalse(CoverDecision.isHidden(
            showPanel: false,
            featureOn: true,
            hasPanelFrame: true,
            covered: true,
            pointerAtTop: false,
            revealEnabled: true
        ))
        XCTAssertFalse(CoverDecision.isHidden(
            showPanel: true,
            featureOn: true,
            hasPanelFrame: false,
            covered: true,
            pointerAtTop: false,
            revealEnabled: true
        ))
    }

    func testPointerAtTopEdgeIncludesTheBoundaries() {
        let frame = NSRect(x: 0, y: 0, width: 1920, height: 1080)
        XCTAssertTrue(MenuBarGeometry.pointerAtTopEdge(
            point: NSPoint(x: 1920, y: 1080),
            frame: frame
        ))
        XCTAssertTrue(MenuBarGeometry.pointerAtTopEdge(
            point: NSPoint(x: 0, y: 1075),
            frame: frame
        ))
        XCTAssertFalse(MenuBarGeometry.pointerAtTopEdge(
            point: NSPoint(x: 0, y: 1074),
            frame: frame
        ))
        XCTAssertFalse(MenuBarGeometry.pointerAtTopEdge(
            point: NSPoint(x: 1921, y: 1080),
            frame: frame
        ))
    }

    private func window(
        pid: pid_t = 9,
        layer: Int = 0,
        x: CGFloat,
        y: CGFloat,
        width: CGFloat,
        height: CGFloat
    ) -> MenuBarGeometry.WindowInfo {
        MenuBarGeometry.WindowInfo(
            layer: layer,
            pid: pid,
            frame: NSRect(x: x, y: y, width: width, height: height)
        )
    }

    func testWindowCoveringTheTitleIsDetected() {
        let title = NSRect(x: 0, y: 1056, width: 200, height: 24)
        XCTAssertTrue(MenuBarGeometry.windowCovers(
            title,
            windows: [window(x: 0, y: 0, width: 1920, height: 1080)],
            excluding: 8
        ))
    }

    func testWindowBelowTheMenuBarDoesNotCoverTheTitle() {
        let title = NSRect(x: 0, y: 1056, width: 200, height: 24)
        XCTAssertFalse(MenuBarGeometry.windowCovers(
            title,
            windows: [window(x: 0, y: 0, width: 1920, height: 1032)],
            excluding: 8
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
            excluding: 8
        ))
    }
}
