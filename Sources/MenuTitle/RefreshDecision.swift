import Foundation

/// Pure decision for a refresh whose queries came back missing, so the rule
/// can be tested without a panel or a window server.
enum RefreshDecision {
    /// Menu tracking makes the title and menu-bar queries fail transiently
    /// while the shown title stays the same, so keep showing it instead of
    /// hiding the panel mid-swipe. A front app with no windows has no title
    /// to keep, and a missing result for any other reason goes through the
    /// normal apply path.
    static func keepCurrentTitle(
        missing: Bool,
        noWindows: Bool,
        renderedForFrontApp: Bool,
        showingFrontAppTitle: Bool
    ) -> Bool {
        missing && !noWindows && renderedForFrontApp && showingFrontAppTitle
    }
}
