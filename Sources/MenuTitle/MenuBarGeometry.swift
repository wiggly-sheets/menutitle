import AppKit
import ApplicationServices

enum MenuBarGeometry {
    struct MenuBar {
        let endX: CGFloat
        /// A point on the menu bar in AX (top-left origin) coordinates.
        let anchor: CGPoint
    }

    static func height(for screen: NSScreen) -> CGFloat {
        let height = screen.frame.maxY - screen.visibleFrame.maxY
        if height >= 20 { return height }
        return max(NSStatusBar.system.thickness, 24)
    }

    /// Left and right edges of the camera housing on screens that have a notch.
    static func notchBounds(for screen: NSScreen) -> (left: CGFloat, right: CGFloat)? {
        guard screen.safeAreaInsets.top > 0,
              let left = screen.auxiliaryTopLeftArea,
              let right = screen.auxiliaryTopRightArea,
              left.maxX < right.minX else { return nil }
        return (left.maxX, right.minX)
    }

    /// Left edge of the camera housing on screens that have a notch.
    static func notchLeftX(for screen: NSScreen) -> CGFloat? {
        notchBounds(for: screen)?.left
    }

    /// Right edge of the front app's menu bar items and a point on that menu bar.
    static func menuBar(pid: pid_t?, timeout: Float = 0.25) -> MenuBar? {
        guard let pid else { return nil }

        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, timeout)

        var menuBarRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, kAXMenuBarAttribute as CFString, &menuBarRef) == .success,
              let menuBarRef, CFGetTypeID(menuBarRef) == AXUIElementGetTypeID() else { return nil }
        let menuBar = menuBarRef as! AXUIElement

        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(menuBar, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let items = childrenRef as? [AXUIElement], !items.isEmpty else { return nil }

        var endX: CGFloat = 0
        var anchor: CGPoint?
        for item in items {
            var positionRef: CFTypeRef?
            var sizeRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(item, kAXPositionAttribute as CFString, &positionRef) == .success,
                  AXUIElementCopyAttributeValue(item, kAXSizeAttribute as CFString, &sizeRef) == .success,
                  let positionRef, let sizeRef,
                  CFGetTypeID(positionRef) == AXValueGetTypeID(),
                  CFGetTypeID(sizeRef) == AXValueGetTypeID() else { continue }

            var position = CGPoint.zero
            var size = CGSize.zero
            guard AXValueGetValue(positionRef as! AXValue, .cgPoint, &position),
                  AXValueGetValue(sizeRef as! AXValue, .cgSize, &size) else { continue }

            endX = max(endX, position.x + size.width)
            if anchor == nil, size.width > 0, size.height > 0 {
                anchor = CGPoint(x: position.x + size.width / 2, y: position.y + size.height / 2)
            }
        }

        guard endX > 1, let anchor else { return nil }
        return MenuBar(endX: endX, anchor: anchor)
    }

    /// Number of windows an app reports. Nil when AX cannot answer, so callers
    /// can tell "no windows" from "unknown".
    static func windowCount(pid: pid_t?) -> Int? {
        guard let pid else { return nil }

        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, 0.25)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let windows = windowsRef as? [AXUIElement] else { return nil }
        return windows.count
    }

    /// True when a normal window other than `pid` covers at least half of
    /// `rect`.
    static func windowCovers(_ rect: NSRect, windows: [WindowInfo], excluding pid: pid_t) -> Bool {
        let area = rect.width * rect.height
        guard area >= 1 else { return false }

        for window in windows {
            guard window.layer == 0, window.pid != pid,
                  window.frame.width >= 1, window.frame.height >= 1 else { continue }
            let overlap = window.frame.intersection(rect)
            guard !overlap.isNull, overlap.width * overlap.height >= area * 0.5 else { continue }
            return true
        }
        return false
    }

    /// True when the pointer sits at the very top edge of `screen`, so a title
    /// hidden there can be revealed like an auto-hidden menu bar.
    static func pointerAtTopEdge(of screen: NSScreen, threshold: CGFloat = 5) -> Bool {
        pointerAtTopEdge(point: NSEvent.mouseLocation, frame: screen.frame, threshold: threshold)
    }

    static func pointerAtTopEdge(point: NSPoint, frame: NSRect, threshold: CGFloat = 5) -> Bool {
        // Not frame.contains: that is half-open, and the pointer resting on the
        // top edge reports exactly maxY, so contains says no and the reveal
        // never fires until the pointer drops a pixel inside.
        point.x >= frame.minX && point.x <= frame.maxX
            && point.y >= frame.maxY - threshold && point.y <= frame.maxY
    }

    /// Screen containing an AX-space point. AX y grows downward from the top.
    static func screen(forAXPoint point: CGPoint) -> NSScreen? {
        let screens = NSScreen.screens
        guard let primary = screens.first else { return nil }
        let appKitPoint = CGPoint(x: point.x, y: primary.frame.maxY - point.y)
        return screens.first { $0.frame.contains(appKitPoint) } ?? NSScreen.main ?? primary
    }

    /// One on-screen window, with bounds flipped once into AppKit coordinates
    /// so no consumer unpacks the dictionary again.
    struct WindowInfo {
        let layer: Int
        let pid: pid_t
        let frame: NSRect
    }

    /// One on-screen window list snapshot for callers that run several queries.
    /// Entries without a layer, owner or bounds are dropped.
    static func windowSnapshot() -> [WindowInfo] {
        guard let windows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else { return [] }

        // Window bounds are Quartz (top-left origin), so they are flipped with
        // the height of the primary display.
        let primaryHeight = NSScreen.screens.first?.frame.maxY ?? 0
        return windows.compactMap { window in
            guard let layer = window[kCGWindowLayer as String] as? Int,
                  let owner = window[kCGWindowOwnerPID as String] as? Int,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let x = (bounds["X"] as? NSNumber)?.doubleValue,
                  let y = (bounds["Y"] as? NSNumber)?.doubleValue,
                  let width = (bounds["Width"] as? NSNumber)?.doubleValue,
                  let height = (bounds["Height"] as? NSNumber)?.doubleValue else { return nil }
            return WindowInfo(
                layer: layer,
                pid: pid_t(owner),
                frame: NSRect(x: x, y: primaryHeight - y - height, width: width, height: height)
            )
        }
    }

    /// Screen containing a point in AppKit coordinates.
    static func screen(for point: NSPoint) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main ?? NSScreen.screens.first
    }

    /// True when the given app has a menu bar menu open. Menus that drop from
    /// the menu bar start at the top of the screen; other popups are ignored.
    /// When `overlappingX` is given, the menu must also cover that range.
    static func hasOpenMenu(
        pid: pid_t?,
        overlappingX: ClosedRange<CGFloat>? = nil,
        windows: [WindowInfo]
    ) -> Bool {
        guard let pid else { return false }

        let menuLevel = Int(CGWindowLevelForKey(.popUpMenuWindow))
        for window in windows {
            guard window.layer >= menuLevel, window.layer <= menuLevel + 2,
                  window.pid == pid,
                  window.frame.width > 40, window.frame.height > 40,
                  // Probe just inside the top edge, since a point on the edge
                  // itself belongs to no screen.
                  let screen = screen(for: NSPoint(x: window.frame.midX, y: window.frame.maxY - 1)),
                  abs(window.frame.maxY - screen.frame.maxY) <= 2,
                  window.frame.width < screen.frame.width * 0.6 else { continue }
            if let overlappingX,
               window.frame.maxX <= overlappingX.lowerBound
                || window.frame.minX >= overlappingX.upperBound {
                continue
            }
            return true
        }
        return false
    }

    /// True while Mission Control or Exposé is on screen. WindowManager draws a
    /// full-screen layer 19 shield in those modes and nothing on screen otherwise.
    static func isMissionControlActive(windows: [WindowInfo]) -> Bool {
        for window in windows {
            guard window.layer == 19,
                  NSRunningApplication(processIdentifier: window.pid)?.bundleIdentifier
                    == "com.apple.WindowManager",
                  let screen = screen(for: NSPoint(x: window.frame.midX, y: window.frame.midY)),
                  window.frame.width >= screen.frame.width * 0.5,
                  window.frame.height >= screen.frame.height * 0.5 else { continue }
            return true
        }
        return false
    }

    /// Left edge of the first other menu-bar-level window that overlaps the
    /// region right of `afterX`. Catches overlays such as custom menu bar
    /// widgets that the system status items do not cover.
    static func leftmostObstructionX(
        screen: NSScreen,
        barHeight: CGFloat,
        afterX: CGFloat,
        excludingPid: pid_t
    ) -> CGFloat? {
        var leftmost: CGFloat?
        for window in windowSnapshot() {
            guard window.layer >= 24, window.pid != excludingPid,
                  window.frame.width > 20, window.frame.width < screen.frame.width * 0.9,
                  window.frame.height <= barHeight + 8,
                  abs(window.frame.maxY - screen.frame.maxY) <= 2,
                  window.frame.maxX > afterX + 20 else { continue }
            leftmost = min(leftmost ?? window.frame.minX, window.frame.minX)
        }
        return leftmost
    }
}
