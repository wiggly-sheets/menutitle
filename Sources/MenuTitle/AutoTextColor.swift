import AppKit
import CoreGraphics

/// Text color resolution, including the wallpaper-based automatic mode.
/// For non-solid backgrounds, automatic mode reads the system's own
/// menu-bar black/white decision through a probe status item's
/// effectiveAppearance, the same signal template menu-bar icons use, so
/// it matches native menus exactly. A solid background ignores the probe:
/// its fill blends over the wallpaper sample and the color is computed
/// from that blend. If the probe is unavailable, automatic mode falls
/// back to sampling the wallpaper strip. A custom floating panel
/// position samples the wallpaper behind the panel's actual frame
/// instead: the probe decision describes the menu bar strip, not
/// wherever the panel was dragged.
///
/// Sampling uses the desktop picture file, not screen capture, so it needs
/// no extra permission. The trade-off: dynamic and light/dark wallpaper
/// variants may sample a different variant than the one on screen.
enum AutoTextColor {
    struct SampledColor {
        var red: Double
        var green: Double
        var blue: Double
    }

    // WCAG contrast crossover: black and white text tie at this luminance.
    static let lightThreshold = 0.179

    private static var cache: [String: SampledColor] = [:]

    /// Wallpaper shown on screen per WallpaperAgent's store. Apps like
    /// Vorssaint write this file directly, and NSWorkspace's
    /// desktopImageURL can stay stale after such writes, so automatic
    /// mode reads the URL from here first.
    static var wallpaperIndexPath: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/com.apple.wallpaper/Store/Index.plist")
    }

    private static var cachedIndexData: Data?
    private static var cachedIndexModified: Date?
    private static var displayUUIDCache: [CGDirectDisplayID: String] = [:]

    static func resolvedColor(
        mode: TextColorMode,
        customHex: String,
        screen: NSScreen?,
        barHeight: CGFloat,
        background: BarBackgroundStyle,
        backgroundColor: NSColor?,
        backgroundOpacity: CGFloat,
        systemAppearanceIsDark: Bool? = nil,
        sampleRect: NSRect? = nil
    ) -> NSColor {
        switch mode {
        case .standard:
            return .labelColor
        case .custom:
            return NSColor(hex: customHex) ?? .labelColor
        case .automatic:
            // sampleRect set (custom floating panel): sample wallpaper
            // behind the panel frame, skip the probe entirely.
            if background != .solid, sampleRect == nil {
                // Probe item sits in primary menu bar; secondary display
                // may show different wallpaper, so fall through to sampling.
                let isPrimaryScreen = screen == nil || screen == NSScreen.screens.first
                let isDark = systemAppearanceIsDark ?? (isPrimaryScreen ? MenuBarAppearanceProbe.isDark : nil)
                if let isDark { return isDark ? .white : .black }
            }
            let wallpaper = screen.flatMap { scr -> SampledColor? in
                if let sampleRect {
                    return wallpaperAverageColor(for: scr, screenRect: sampleRect)
                }
                return wallpaperAverageColor(for: scr, barHeight: barHeight)
            }
            guard let backdrop = backdropLuminance(
                background: background,
                backgroundColor: backgroundColor,
                backgroundOpacity: backgroundOpacity,
                wallpaper: wallpaper
            ) else { return .labelColor }
            return textColor(forLuminance: backdrop)
        }
    }

    static func textColor(forLuminance luminance: Double) -> NSColor {
        isLight(luminance: luminance) ? .black : .white
    }

    static func isLight(luminance: Double) -> Bool {
        luminance >= lightThreshold
    }

    /// Luminance of what sits behind the text. A solid background covers the
    /// wallpaper almost fully, so blend it over the wallpaper sample. Other
    /// backgrounds (glass, outline, transparent) show the wallpaper itself.
    static func backdropLuminance(
        background: BarBackgroundStyle,
        backgroundColor: NSColor?,
        backgroundOpacity: CGFloat,
        wallpaper: SampledColor?
    ) -> Double? {
        backdropSample(
            background: background,
            backgroundColor: backgroundColor,
            backgroundOpacity: backgroundOpacity,
            wallpaper: wallpaper
        ).map { luminance(of: $0) }
    }

    static func backdropSample(
        background: BarBackgroundStyle,
        backgroundColor: NSColor?,
        backgroundOpacity: CGFloat,
        wallpaper: SampledColor?
    ) -> SampledColor? {
        if background == .solid {
            let fill = (backgroundColor ?? .windowBackgroundColor).sampledColor
            guard let fill else { return nil }
            guard let wallpaper else { return fill }
            let alpha = Double(min(max(backgroundOpacity, 0), 1))
            return SampledColor(
                red: fill.red * alpha + wallpaper.red * (1 - alpha),
                green: fill.green * alpha + wallpaper.green * (1 - alpha),
                blue: fill.blue * alpha + wallpaper.blue * (1 - alpha)
            )
        }
        return wallpaper
    }

    /// Backdrop behind auto text on `screen`, for preview chips. Nil when
    /// no wallpaper sample exists and no solid fill covers it.
    static func backdropColor(
        screen: NSScreen?,
        barHeight: CGFloat,
        background: BarBackgroundStyle,
        backgroundColor: NSColor?,
        backgroundOpacity: CGFloat
    ) -> NSColor? {
        let wallpaper = screen.flatMap { wallpaperAverageColor(for: $0, barHeight: barHeight) }
        guard let sample = backdropSample(
            background: background,
            backgroundColor: backgroundColor,
            backgroundOpacity: backgroundOpacity,
            wallpaper: wallpaper
        ) else { return nil }
        return NSColor(srgbRed: CGFloat(sample.red), green: CGFloat(sample.green), blue: CGFloat(sample.blue), alpha: 1)
    }

    /// Source rect visible when an image fills a screen (Fill scaling
    /// center-crops the source to the screen aspect).
    static func visibleRect(imageWidth: Int, imageHeight: Int, screenWidth: CGFloat, screenHeight: CGFloat) -> CGRect {
        guard imageWidth > 0, imageHeight > 0, screenWidth > 0, screenHeight > 0 else {
            return CGRect(x: 0, y: 0, width: max(imageWidth, 0), height: max(imageHeight, 0))
        }
        let imageAspect = Double(imageWidth) / Double(imageHeight)
        let screenAspect = Double(screenWidth) / Double(screenHeight)
        if imageAspect > screenAspect {
            let visibleWidth = Double(imageHeight) * screenAspect
            return CGRect(x: (Double(imageWidth) - visibleWidth) / 2, y: 0, width: visibleWidth, height: Double(imageHeight))
        }
        let visibleHeight = Double(imageWidth) / screenAspect
        return CGRect(x: 0, y: (Double(imageHeight) - visibleHeight) / 2, width: Double(imageWidth), height: visibleHeight)
    }

    /// Map a rect in screen points (AppKit bottom-left origin) into
    /// image pixels (top-left origin) within the visible (Fill-cropped)
    /// rect. Clamped to the visible rect; degenerate input gives a 1px
    /// rect at its top-left.
    static func imageCropRect(visible: CGRect, screenRect: NSRect, screenFrame: NSRect) -> CGRect {
        let fallback = CGRect(x: visible.minX, y: visible.minY, width: min(1, visible.width), height: min(1, visible.height))
        guard screenFrame.width > 0, screenFrame.height > 0, visible.width > 0, visible.height > 0 else {
            return fallback
        }
        func fracX(_ x: CGFloat) -> Double {
            min(max(Double((x - screenFrame.minX) / screenFrame.width), 0), 1)
        }
        func fracFromTop(_ screenY: CGFloat) -> Double {
            min(max(1 - Double((screenY - screenFrame.minY) / screenFrame.height), 0), 1)
        }
        let x0 = fracX(screenRect.minX)
        let x1 = fracX(screenRect.maxX)
        let y0 = fracFromTop(screenRect.maxY)
        let y1 = fracFromTop(screenRect.minY)
        let mapped = CGRect(
            x: visible.minX + CGFloat(x0) * visible.width,
            y: visible.minY + CGFloat(y0) * visible.height,
            width: CGFloat(max(x1 - x0, 0)) * visible.width,
            height: CGFloat(max(y1 - y0, 0)) * visible.height
        )
        let clipped = mapped.intersection(visible)
        guard !clipped.isNull, clipped.width > 0, clipped.height > 0 else { return fallback }
        return clipped
    }

    static func luminance(of color: SampledColor) -> Double {
        relativeLuminance(red: color.red, green: color.green, blue: color.blue)
    }

    static func relativeLuminance(red: Double, green: Double, blue: Double) -> Double {
        func linear(_ value: Double) -> Double {
            let value = min(max(value, 0), 1)
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// Average color of the wallpaper's menu bar strip on screen, cached
    /// per picture file and modification date. Main thread only, like the
    /// cache's other callers in the panel and settings.
    static func wallpaperAverageColor(for screen: NSScreen, barHeight: CGFloat) -> SampledColor? {
        wallpaperAverageColor(
            for: screen,
            screenRect: NSRect(x: screen.frame.minX, y: screen.frame.maxY - barHeight, width: screen.frame.width, height: barHeight)
        )
    }

    /// Average color of the wallpaper behind a rect in screen points
    /// (AppKit bottom-left origin) on screen.
    static func wallpaperAverageColor(for screen: NSScreen, screenRect: NSRect) -> SampledColor? {
        let indexModified = (try? FileManager.default.attributesOfItem(atPath: wallpaperIndexPath.path))?[.modificationDate] as? Date
        var urls = wallpaperCandidates(for: screen)
        if let desktop = NSWorkspace.shared.desktopImageURL(for: screen), !urls.contains(desktop) {
            urls.append(desktop)
        }
        for url in urls {
            if let sampled = sampledWallpaper(url: url, screen: screen, screenRect: screenRect, indexModified: indexModified) {
                return sampled
            }
        }
        return nil
    }

    private static func sampledWallpaper(url: URL, screen: NSScreen, screenRect: NSRect, indexModified: Date?) -> SampledColor? {
        let modified = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        let rectKey = "\(Int(screenRect.minX.rounded())),\(Int(screenRect.minY.rounded())),\(Int(screenRect.width.rounded()))x\(Int(screenRect.height.rounded()))"
        let key = "\(url.path)|\(modified?.timeIntervalSinceReferenceDate ?? 0)|idx\(indexModified?.timeIntervalSinceReferenceDate ?? 0)|\(Int(screen.frame.width))x\(Int(screen.frame.height))|\(rectKey)"
        if let cached = cache[key] { return cached }

        guard let image = NSImage(contentsOf: url) else { return nil }
        var proposed = NSRect(origin: .zero, size: image.size)
        guard let cgImage = image.cgImage(forProposedRect: &proposed, context: nil, hints: nil),
              cgImage.width > 0, cgImage.height > 0,
              screen.frame.height > 0 else { return nil }

        // CGImage cropping uses a top-left origin. Fill scaling center-crops
        // the source to the screen aspect; map the screen rect into that
        // visible rect in image pixels.
        let visible = visibleRect(
            imageWidth: cgImage.width,
            imageHeight: cgImage.height,
            screenWidth: screen.frame.width,
            screenHeight: screen.frame.height
        )
        let crop = imageCropRect(visible: visible, screenRect: screenRect, screenFrame: screen.frame)
        guard crop.width >= 1, crop.height >= 1,
              let strip = cgImage.cropping(to: crop) else { return nil }

        let sampleWidth = 48
        let sampleHeight = max(1, min(48, Int((Double(sampleWidth) * Double(crop.height) / max(Double(crop.width), 1)).rounded())))
        guard let context = CGContext(
            data: nil,
            width: sampleWidth,
            height: sampleHeight,
            bitsPerComponent: 8,
            bytesPerRow: sampleWidth * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.draw(strip, in: CGRect(x: 0, y: 0, width: sampleWidth, height: sampleHeight))
        guard let data = context.data else { return nil }
        let pixels = data.assumingMemoryBound(to: UInt8.self)

        var red = 0.0
        var green = 0.0
        var blue = 0.0
        let count = sampleWidth * sampleHeight
        for index in 0..<count {
            let offset = index * 4
            red += Double(pixels[offset])
            green += Double(pixels[offset + 1])
            blue += Double(pixels[offset + 2])
        }
        let divisor = Double(count * 255)
        let average = SampledColor(red: red / divisor, green: green / divisor, blue: blue / divisor)
        if cache.count > 32 { cache.removeAll() }
        cache[key] = average
        return average
    }

    static func displayUUID(for screen: NSScreen) -> String? {
        let desc = screen.deviceDescription as NSDictionary
        guard let number = desc.object(forKey: "NSScreenNumber") as? NSNumber else { return nil }
        let displayID = CGDirectDisplayID(number.uint32Value)
        if let cached = displayUUIDCache[displayID] { return cached }
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID) else { return nil }
        // Retained values are managed by Swift bridging; the cached
        // string also means this runs once per display.
        let uuidValue = uuid.takeRetainedValue()
        guard let cfString = CFUUIDCreateString(nil, uuidValue) else { return nil }
        let string = cfString as String
        displayUUIDCache[displayID] = string
        return string
    }

    static func wallpaperURL(for screen: NSScreen) -> URL? {
        wallpaperCandidates(for: screen).first
    }

    /// All wallpaper candidates for screen, best first. The parsed
    /// Index.plist is cached by modification date; anything writing the
    /// file (System Settings, Vorssaint) busts it on the next read.
    static func wallpaperCandidates(for screen: NSScreen) -> [URL] {
        let modified = (try? FileManager.default.attributesOfItem(atPath: wallpaperIndexPath.path))?[.modificationDate] as? Date
        if let modified, modified == cachedIndexModified, let cachedIndexData {
            return wallpaperCandidates(indexData: cachedIndexData, displayUUID: displayUUID(for: screen)) {
                FileManager.default.fileExists(atPath: $0.path)
            }
        }
        guard let data = try? Data(contentsOf: wallpaperIndexPath) else { return [] }
        cachedIndexData = data
        cachedIndexModified = modified
        return wallpaperCandidates(indexData: data, displayUUID: displayUUID(for: screen)) {
            FileManager.default.fileExists(atPath: $0.path)
        }
    }

    /// File URL for a wallpaper path string. file:// strings may be
    /// unencoded (spaces, #, %), so percent-decode the path part.
    /// Plain paths: absolute stays, ~ expands to home, other relative
    /// paths anchor at home.
    static func fileURL(from string: String, home: String) -> URL? {
        guard !string.isEmpty else { return nil }
        let path: String
        if string.hasPrefix("file://") {
            var rest = String(string.dropFirst("file://".count))
            if !rest.hasPrefix("/") {
                guard let slash = rest.firstIndex(of: "/") else { return nil }
                rest = String(rest[slash...])
            }
            path = rest.removingPercentEncoding ?? rest
        } else if string.hasPrefix("~/") {
            path = home + String(string.dropFirst(1))
        } else if string.hasPrefix("/") {
            path = string
        } else {
            path = home + "/" + string
        }
        guard !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path)
    }

    /// Wallpaper file for a display from WallpaperAgent's Index.plist.
    /// Precedence: per-space per-display, per-space default, per-display,
    /// all spaces and displays, system default. The image URL sits in each
    /// choice's Configuration blob (older stores may list Files instead).
    /// Ties across spaces go to the most recently used entry.
    static func wallpaperURL(indexData: Data, displayUUID: String?, fileExists: (URL) -> Bool, home: String = NSHomeDirectory()) -> URL? {
        wallpaperCandidates(indexData: indexData, displayUUID: displayUUID, fileExists: fileExists, home: home).first
    }

    static func wallpaperCandidates(indexData: Data, displayUUID: String?, fileExists: (URL) -> Bool, home: String = NSHomeDirectory()) -> [URL] {
        guard let object = try? PropertyListSerialization.propertyList(from: indexData, options: [], format: nil),
              let root = object as? [String: Any] else { return [] }

        struct Candidate {
            var priority: Int
            var lastUse: TimeInterval
            var url: URL
        }
        var candidates: [Candidate] = []

        func configDict(from value: Any?) -> [String: Any]? {
            if let data = value as? Data,
               let configObject = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
               let dict = configObject as? [String: Any] {
                return dict
            }
            return value as? [String: Any]
        }

        func url(fromChoice choice: [String: Any]) -> URL? {
            if let config = configDict(from: choice["Configuration"]),
               let urlValue = config["url"] {
                let relative: String?
                if let urlDict = urlValue as? [String: Any] {
                    relative = urlDict["relative"] as? String
                } else if let string = urlValue as? String {
                    relative = string
                } else {
                    relative = nil
                }
                if let relative, let url = fileURL(from: relative, home: home), fileExists(url) { return url }
            }
            if let files = choice["Files"] as? [Any] {
                for file in files {
                    let url: URL?
                    if let string = file as? String {
                        url = fileURL(from: string, home: home)
                    } else if let value = file as? URL {
                        url = value
                    } else {
                        continue
                    }
                    if let url, fileExists(url) { return url }
                }
            }
            return nil
        }

        var shufflePriority = Int.max

        func consider(_ desktop: Any?, priority: Int) {
            guard let desktop = desktop as? [String: Any],
                  let content = desktop["Content"] as? [String: Any],
                  let rawChoices = content["Choices"] as? [Any]
            else { return }
            // Shuffle/rotate mode: first choice is arbitrary, WallpaperAgent
            // picks current image. Skip node and remember its priority:
            // candidates ranked below a shuffled node are stale defaults,
            // so wallpaperCandidates drops them and desktopImageURL wins.
            if let shuffle = content["Shuffle"], !(shuffle is NSNull) {
                let active: Bool
                if let string = shuffle as? String {
                    active = !string.isEmpty && string != "$null"
                } else if let number = shuffle as? NSNumber {
                    active = number.boolValue
                } else if let dict = shuffle as? [String: Any] {
                    active = !dict.isEmpty
                } else if let array = shuffle as? [Any] {
                    active = !array.isEmpty
                } else {
                    active = true
                }
                if active {
                    shufflePriority = min(shufflePriority, priority)
                    return
                }
            }
            let lastUse: TimeInterval
            switch desktop["LastUse"] {
            case let date as Date:
                lastUse = date.timeIntervalSinceReferenceDate
            case let number as NSNumber:
                lastUse = number.doubleValue
            case let string as String:
                lastUse = Double(string) ?? 0
            default:
                lastUse = 0
            }
            for rawChoice in rawChoices {
                guard let choice = rawChoice as? [String: Any] else { continue }
                if let url = url(fromChoice: choice) {
                    candidates.append(Candidate(priority: priority, lastUse: lastUse, url: url))
                    return
                }
            }
        }

        func value(forKey key: String, in dict: [String: Any]) -> Any? {
            if let value = dict[key] { return value }
            return dict.first { $0.key.caseInsensitiveCompare(key) == .orderedSame }?.value
        }

        // Type=linked containers carry no Desktop; Linked points at the
        // node to use, either inline or by top-level container name.
        func containerDesktop(_ container: [String: Any]?, depth: Int = 0) -> Any? {
            guard let container, depth < 3 else { return nil }
            if let desktop = container["Desktop"] { return desktop }
            guard let linked = value(forKey: "Linked", in: container) else { return nil }
            if let linkedDict = linked as? [String: Any] {
                if linkedDict["Content"] != nil { return linkedDict }
                return containerDesktop(linkedDict, depth: depth + 1)
            }
            if let name = linked as? String, !name.isEmpty,
               let target = root[name] as? [String: Any] {
                return containerDesktop(target, depth: depth + 1)
            }
            return nil
        }

        if let spaces = root["Spaces"] as? [String: Any] {
            for space in spaces.values {
                guard let space = space as? [String: Any] else { continue }
                if let displayUUID,
                   let displays = space["Displays"] as? [String: Any],
                   let perDisplay = value(forKey: displayUUID, in: displays) as? [String: Any] {
                    consider(containerDesktop(perDisplay), priority: 0)
                }
                consider(containerDesktop(space["Default"] as? [String: Any]), priority: 1)
            }
        }
        if let displays = root["Displays"] as? [String: Any] {
            if let displayUUID,
               let perDisplay = value(forKey: displayUUID, in: displays) as? [String: Any] {
                consider(containerDesktop(perDisplay), priority: 2)
            } else if displayUUID == nil, displays.count == 1,
                      let only = displays.values.first as? [String: Any] {
                consider(containerDesktop(only), priority: 2)
            }
        }
        consider(containerDesktop(root["AllSpacesAndDisplays"] as? [String: Any]), priority: 3)
        consider(containerDesktop(root["SystemDefault"] as? [String: Any]), priority: 4)

        candidates.sort { lhs, rhs in
            if lhs.priority != rhs.priority { return lhs.priority < rhs.priority }
            if lhs.lastUse != rhs.lastUse { return lhs.lastUse > rhs.lastUse }
            return lhs.url.path < rhs.url.path
        }
        // A shuffled node outranks every candidate below it; those are
        // stale defaults, not the rotating current image.
        if let best = candidates.first, shufflePriority <= best.priority { return [] }
        return candidates.map { $0.url }
    }
}

/// Invisible status item used as a sensor for the system's menu-bar
/// appearance. WindowServer assigns each status button an
/// effectiveAppearance that follows the wallpaper behind the menu bar,
/// not the system Dark Mode setting; this is how template menu-bar icons
/// flip between black and white. A zero-length item takes no space.
enum MenuBarAppearanceProbe {
    private static var item: NSStatusItem?

    static var isDark: Bool? {
        guard !NSScreen.screens.isEmpty else { return nil }
        if item == nil {
            let probe = NSStatusBar.system.statusItem(withLength: 0)
            probe.isVisible = true
            item = probe
        }
        guard let button = item?.button,
              let match = button.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
        else { return nil }
        return match == .darkAqua
    }
}

extension NSColor {
    var sampledColor: AutoTextColor.SampledColor? {
        guard let color = usingColorSpace(.sRGB) else { return nil }
        return AutoTextColor.SampledColor(
            red: Double(color.redComponent),
            green: Double(color.greenComponent),
            blue: Double(color.blueComponent)
        )
    }
}
