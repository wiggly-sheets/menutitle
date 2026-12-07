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

    /// Top edge of a screen in AX (top-left origin) coordinates.
    private static func axTop(for screen: NSScreen) -> CGFloat {
        (NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY) - screen.frame.maxY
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
    /// `rect`. Window bounds are Quartz (top-left origin), so they are flipped
    /// with the height of the primary display.
    static func windowCovers(
        _ rect: NSRect,
        windows: [[String: Any]],
        excluding pid: pid_t,
        primaryHeight: CGFloat
    ) -> Bool {
        let area = rect.width * rect.height
        guard area >= 1 else { return false }

        for window in windows {
            guard let layer = window[kCGWindowLayer as String] as? Int, layer == 0,
                  let owner = window[kCGWindowOwnerPID as String] as? Int,
                  owner != Int(pid),
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let x = (bounds["X"] as? NSNumber)?.doubleValue,
                  let y = (bounds["Y"] as? NSNumber)?.doubleValue,
                  let width = (bounds["Width"] as? NSNumber)?.doubleValue,
                  let height = (bounds["Height"] as? NSNumber)?.doubleValue,
                  width >= 1, height >= 1 else { continue }

            let frame = NSRect(
                x: x,
                y: primaryHeight - y - height,
                width: width,
                height: height
            )
            let overlap = frame.intersection(rect)
            guard !overlap.isNull, overlap.width * overlap.height >= area * 0.5 else { continue }
            return true
        }
        return false
    }

    /// True when the pointer sits at the very top edge of `screen`, so a title
    /// hidden there can be revealed like an auto-hidden menu bar.
    static func pointerAtTopEdge(of screen: NSScreen, threshold: CGFloat = 5) -> Bool {
        let pointer = NSEvent.mouseLocation
        let frame = screen.frame
        // Not frame.contains: that is half-open, and the pointer resting on the
        // top edge reports exactly maxY, so contains says no and the reveal
        // never fires until the pointer drops a pixel inside.
        return pointer.x >= frame.minX && pointer.x <= frame.maxX
            && pointer.y >= frame.maxY - threshold && pointer.y <= frame.maxY
    }

    /// Screen containing an AX-space point. AX y grows downward from the top.
    static func screen(forAXPoint point: CGPoint) -> NSScreen? {
        let screens = NSScreen.screens
        guard let primary = screens.first else { return nil }
        let appKitPoint = CGPoint(x: point.x, y: primary.frame.maxY - point.y)
        return screens.first { $0.frame.contains(appKitPoint) } ?? NSScreen.main ?? primary
    }

    /// One on-screen window list snapshot for callers that run several queries.
    static func windowSnapshot() -> [[String: Any]] {
        (CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]]) ?? []
    }

    /// True when the given app has a menu bar menu open. Menus that drop from
    /// the menu bar start at the top of the screen; other popups are ignored.
    /// When `overlappingX` is given, the menu must also cover that range.
    static func hasOpenMenu(
        pid: pid_t?,
        overlappingX: ClosedRange<CGFloat>? = nil,
        windows: [[String: Any]]
    ) -> Bool {
        guard let pid else { return false }

        let menuLevel = Int(CGWindowLevelForKey(.popUpMenuWindow))
        for window in windows {
            guard let layer = window[kCGWindowLayer as String] as? Int,
                  layer >= menuLevel, layer <= menuLevel + 2,
                  let owner = window[kCGWindowOwnerPID as String] as? Int, owner == Int(pid),
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let x = (bounds["X"] as? NSNumber)?.doubleValue,
                  let y = (bounds["Y"] as? NSNumber)?.doubleValue,
                  let width = (bounds["Width"] as? NSNumber)?.doubleValue,
                  let height = (bounds["Height"] as? NSNumber)?.doubleValue,
                  width > 40, height > 40,
                  // Probe just inside the top edge, since a point on the edge
                  // itself belongs to no screen.
                  let screen = screen(forAXPoint: CGPoint(x: x + width / 2, y: y + 1)),
                  abs(y - Double(axTop(for: screen))) <= 2,
                  width < Double(screen.frame.width) * 0.6 else { continue }
            if let overlappingX,
               x + width <= overlappingX.lowerBound || x >= overlappingX.upperBound {
                continue
            }
            return true
        }
        return false
    }

    /// True while Mission Control or Exposé is on screen. WindowManager draws a
    /// full-screen layer 19 shield in those modes and nothing on screen otherwise.
    static func isMissionControlActive(windows: [[String: Any]]) -> Bool {
        for window in windows {
            guard let layer = window[kCGWindowLayer as String] as? Int, layer == 19,
                  let owner = window[kCGWindowOwnerPID as String] as? Int,
                  NSRunningApplication(processIdentifier: pid_t(owner))?.bundleIdentifier == "com.apple.WindowManager",
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let x = (bounds["X"] as? NSNumber)?.doubleValue,
                  let y = (bounds["Y"] as? NSNumber)?.doubleValue,
                  let width = (bounds["Width"] as? NSNumber)?.doubleValue,
                  let height = (bounds["Height"] as? NSNumber)?.doubleValue,
                  let screen = screen(forAXPoint: CGPoint(x: x + width / 2, y: y + height / 2)),
                  width >= Double(screen.frame.width) * 0.5,
                  height >= Double(screen.frame.height) * 0.5 else { continue }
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
        guard let windows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else { return nil }

        let primaryHeight = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY
        let menuBarTop = primaryHeight - screen.frame.maxY

        var leftmost: CGFloat?
        for window in windows {
            guard let layer = window[kCGWindowLayer as String] as? Int, layer >= 24,
                  let owner = window[kCGWindowOwnerPID as String] as? Int, owner != Int(excludingPid),
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let x = (bounds["X"] as? NSNumber)?.doubleValue,
                  let y = (bounds["Y"] as? NSNumber)?.doubleValue,
                  let width = (bounds["Width"] as? NSNumber)?.doubleValue,
                  let height = (bounds["Height"] as? NSNumber)?.doubleValue else { continue }

            guard width > 20, width < Double(screen.frame.width) * 0.9,
                  height <= Double(barHeight) + 8,
                  abs(y - Double(menuBarTop)) <= 2,
                  x + width > Double(afterX) + 20 else { continue }

            let limit = CGFloat(x)
            leftmost = min(leftmost ?? limit, limit)
        }
        return leftmost
    }
}
