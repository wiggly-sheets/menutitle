import AppKit
import CoreGraphics

/// Text color resolution, including the wallpaper-based automatic mode.
/// Automatic mode samples the wallpaper strip behind the menu bar and picks
/// solid black or white, like the native menu bar.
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

    static func resolvedColor(
        mode: TextColorMode,
        customHex: String,
        screen: NSScreen?,
        barHeight: CGFloat,
        background: BarBackgroundStyle,
        backgroundColor: NSColor?,
        backgroundOpacity: CGFloat
    ) -> NSColor {
        switch mode {
        case .standard:
            return .labelColor
        case .custom:
            return NSColor(hex: customHex) ?? .labelColor
        case .automatic:
            let wallpaper = screen.flatMap { wallpaperAverageColor(for: $0, barHeight: barHeight) }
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

    /// Average color of the wallpaper's menu bar strip on `screen`, cached
    /// per picture file and modification date. Main thread only, like the
    /// cache's other callers in the panel and settings.
    static func wallpaperAverageColor(for screen: NSScreen, barHeight: CGFloat) -> SampledColor? {
        guard let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return nil }
        let modified = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        let key = "\(url.path)|\(modified?.timeIntervalSinceReferenceDate ?? 0)|\(Int(screen.frame.width))x\(Int(screen.frame.height))|\(Int(barHeight))"
        if let cached = cache[key] { return cached }

        guard let image = NSImage(contentsOf: url) else { return nil }
        var proposed = NSRect(origin: .zero, size: image.size)
        guard let cgImage = image.cgImage(forProposedRect: &proposed, context: nil, hints: nil),
              cgImage.width > 0, cgImage.height > 0,
              screen.frame.height > 0 else { return nil }

        // CGImage cropping uses a top-left origin. Fill scaling center-crops
        // the source to the screen aspect, so the strip starts at the
        // visible rect's top, not the source top.
        let visible = visibleRect(
            imageWidth: cgImage.width,
            imageHeight: cgImage.height,
            screenWidth: screen.frame.width,
            screenHeight: screen.frame.height
        )
        let stripHeight = max(1, min(Int(visible.height), Int(visible.height * Double(barHeight) / Double(screen.frame.height))))
        guard let strip = cgImage.cropping(to: CGRect(x: visible.minX, y: visible.minY, width: visible.width, height: CGFloat(stripHeight))) else { return nil }

        let sampleWidth = 48
        let sampleHeight = max(1, min(4, Int(Double(sampleWidth) * Double(stripHeight) / max(visible.width, 1))))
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
