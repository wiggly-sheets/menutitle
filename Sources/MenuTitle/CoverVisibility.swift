import AppKit

/// Pure decision for the hide-behind-windows feature, so the transitions can
/// be tested without a panel or a window server.
enum CoverDecision {
    static func isHidden(
        showPanel: Bool,
        featureOn: Bool,
        hasPanelFrame: Bool,
        covered: Bool,
        pointerAtTop: Bool,
        revealEnabled: Bool
    ) -> Bool {
        guard showPanel, featureOn, hasPanelFrame, covered else { return false }
        return !(revealEnabled && pointerAtTop)
    }
}

/// Owns the hide-behind-windows state and the grace period before a covering
/// window takes the title away.
final class CoverVisibility {
    /// Grace before a covering window takes the title away. Spacemap's panel
    /// fades out over its HUD animation duration, so a dip below the top edge
    /// only hides it once the pointer stays away; an instant orderOut loses
    /// the title on the first pixel of movement.
    private static let hideDelay: TimeInterval = 0.28

    /// True while a covering window says the title should stay away. The grace
    /// may still be pending, so this is not yet "the panel is out".
    private(set) var isHiding = false
    /// Whether a grace hide is currently queued. Tracked on its own so a re-arm
    /// can never restart a timer that is already running.
    private var hidePending = false
    private var hideWork: DispatchWorkItem?

    /// Fired as soon as `isHiding` flips, before the grace elapses.
    var onStateChange: ((Bool) -> Void)?
    /// Fired once the grace passes with the window still covering the title.
    var onHideReady: (() -> Void)?

    func update(windows: [MenuBarGeometry.WindowInfo], panelFrame: NSRect, screen: NSScreen?) {
        let defaults = UserDefaults.standard
        let hasPanelFrame = panelFrame.width >= 1
        let showPanel = defaults.bool(forKey: Pref.showPanel)
        let featureOn = defaults.bool(forKey: Pref.hideWhenWindowCoversMenuBar)
        var covered = false
        var pointerAtTop = false
        if showPanel, featureOn, hasPanelFrame, let screen {
            covered = MenuBarGeometry.windowCovers(
                panelFrame,
                windows: windows,
                excluding: ProcessInfo.processInfo.processIdentifier
            )
            pointerAtTop = MenuBarGeometry.pointerAtTopEdge(of: screen)
        }
        let hidden = CoverDecision.isHidden(
            showPanel: showPanel,
            featureOn: featureOn,
            hasPanelFrame: hasPanelFrame,
            covered: covered,
            pointerAtTop: pointerAtTop,
            revealEnabled: defaults.bool(forKey: Pref.revealAtTopOfScreen)
        )
        guard hidden != isHiding else { return }
        isHiding = hidden
        if hidden {
            scheduleHide()
        } else {
            cancelPendingHide()
        }
        onStateChange?(hidden)
    }

    /// Puts the grace back after another hide path cancelled it, so a covered
    /// panel cannot come back with nothing left to hide it.
    func armPendingHide() {
        if isHiding { scheduleHide() }
    }

    func cancelPendingHide() {
        hideWork?.cancel()
        hideWork = nil
        hidePending = false
    }

    private func scheduleHide() {
        guard !hidePending else { return }
        hidePending = true
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isHiding else {
                self?.hidePending = false
                self?.hideWork = nil
                return
            }
            self.hidePending = false
            self.hideWork = nil
            self.onHideReady?()
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.hideDelay, execute: work)
    }
}
