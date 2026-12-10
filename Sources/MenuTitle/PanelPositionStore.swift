import AppKit

/// Per-display custom panel positions, stored in `UserDefaults`.
enum PanelPositionStore {
    /// Saves `origin` for the display it belongs to: the given `screen` if
    /// any, else the screen containing `origin`, else `fallbackScreen`
    /// (the panel's current screen when saving after a drag).
    static func save(
        origin: NSPoint,
        screen: NSScreen? = nil,
        fallbackScreen: NSScreen? = nil,
        defaults: UserDefaults = .standard
    ) {
        let target = screen
            ?? NSScreen.screens.first { $0.frame.contains(origin) }
            ?? fallbackScreen
        guard let target else { return }
        let key = displayKey(target)
        var xs = positionMap(Pref.positionXByDisplay, defaults: defaults)
        var ys = positionMap(Pref.positionYByDisplay, defaults: defaults)
        xs[key] = origin.x
        ys[key] = origin.y
        defaults.set(xs, forKey: Pref.positionXByDisplay)
        defaults.set(ys, forKey: Pref.positionYByDisplay)
    }

    static func savedPosition(for screen: NSScreen, defaults: UserDefaults = .standard) -> NSPoint? {
        let key = displayKey(screen)
        let xs = positionMap(Pref.positionXByDisplay, defaults: defaults)
        let ys = positionMap(Pref.positionYByDisplay, defaults: defaults)
        if let x = xs[key], let y = ys[key] {
            return NSPoint(x: x, y: y)
        }
        return nil
    }

    static func displayKey(_ screen: NSScreen) -> String {
        let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        return number?.stringValue ?? "\(screen.frame.origin.x),\(screen.frame.origin.y)"
    }

    private static func positionMap(_ key: String, defaults: UserDefaults) -> [String: Double] {
        let stored = defaults.dictionary(forKey: key) ?? [:]
        return stored.compactMapValues { ($0 as? NSNumber)?.doubleValue }
    }
}
