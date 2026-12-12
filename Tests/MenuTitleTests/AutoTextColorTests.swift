import XCTest
@testable import MenuTitle

final class AutoTextColorTests: XCTestCase {
    func testLuminanceBlackWhite() {
        XCTAssertEqual(AutoTextColor.relativeLuminance(red: 0, green: 0, blue: 0), 0, accuracy: 0.001)
        XCTAssertEqual(AutoTextColor.relativeLuminance(red: 1, green: 1, blue: 1), 1, accuracy: 0.001)
    }

    func testThresholdPicksBlackOnLightWhiteOnDark() {
        XCTAssertEqual(AutoTextColor.textColor(forLuminance: 0), .white)
        XCTAssertEqual(AutoTextColor.textColor(forLuminance: 1), .black)
        XCTAssertEqual(
            AutoTextColor.textColor(forLuminance: AutoTextColor.lightThreshold),
            .black
        )
        XCTAssertEqual(
            AutoTextColor.textColor(forLuminance: AutoTextColor.lightThreshold - 0.001),
            .white
        )
    }

    func testWallpaperUsedForNonSolidBackgrounds() {
        let wallpaper = AutoTextColor.SampledColor(red: 1, green: 1, blue: 1)
        for style in [BarBackgroundStyle.liquidGlass, .outline, .transparent] {
            let luminance = AutoTextColor.backdropLuminance(
                background: style,
                backgroundColor: nil,
                backgroundOpacity: 0.95,
                wallpaper: wallpaper
            )
            XCTAssertEqual(luminance ?? -1, 1, accuracy: 0.001, "\(style)")
        }
    }

    func testSolidBackgroundBlendsOverWallpaper() {
        // Near-opaque dark solid over a light wallpaper stays dark.
        let darkOverLight = AutoTextColor.backdropLuminance(
            background: .solid,
            backgroundColor: NSColor(hex: "#1E1E1E"),
            backgroundOpacity: 0.95,
            wallpaper: AutoTextColor.SampledColor(red: 1, green: 1, blue: 1)
        )
        XCTAssertLessThan(darkOverLight ?? 1, AutoTextColor.lightThreshold)

        // Light solid over a dark wallpaper stays light.
        let lightOverDark = AutoTextColor.backdropLuminance(
            background: .solid,
            backgroundColor: NSColor(hex: "#FFFFFF"),
            backgroundOpacity: 0.95,
            wallpaper: AutoTextColor.SampledColor(red: 0, green: 0, blue: 0)
        )
        XCTAssertGreaterThanOrEqual(lightOverDark ?? 0, AutoTextColor.lightThreshold)
    }

    func testSolidBackgroundWithoutWallpaperUsesFill() {
        let luminance = AutoTextColor.backdropLuminance(
            background: .solid,
            backgroundColor: NSColor(hex: "#000000"),
            backgroundOpacity: 0.5,
            wallpaper: nil
        )
        XCTAssertEqual(luminance ?? -1, 0, accuracy: 0.001)
    }

    func testModeFallsBackToLegacyCustomToggle() {
        let defaults = UserDefaults(suiteName: "AutoTextColorTests.\(UUID().uuidString)")!
        XCTAssertEqual(TextColorMode.current(defaults), .standard)

        defaults.set(true, forKey: Pref.useCustomTextColor)
        XCTAssertEqual(TextColorMode.current(defaults), .custom)

        defaults.set(TextColorMode.automatic.rawValue, forKey: Pref.textColorMode)
        XCTAssertEqual(TextColorMode.current(defaults), .automatic)
    }

    func testRegisteredDefaultsDoNotShadowLegacyCustomToggle() {
        let defaults = UserDefaults(suiteName: "AutoTextColorTests.\(UUID().uuidString)")!
        defaults.register(defaults: Pref.defaults)
        defaults.set(true, forKey: Pref.useCustomTextColor)
        XCTAssertEqual(TextColorMode.current(defaults), .custom)
        defaults.set(false, forKey: Pref.useCustomTextColor)
        XCTAssertEqual(TextColorMode.current(defaults), .standard)
    }

    func testVisibleRectCenterCropsWideImage() {
        // 3:2 image on a 16:9 screen: height cropped, full width shown.
        let rect = AutoTextColor.visibleRect(imageWidth: 3000, imageHeight: 2000, screenWidth: 1920, screenHeight: 1080)
        XCTAssertEqual(rect.width, 3000, accuracy: 0.5)
        XCTAssertEqual(rect.height, 1687.5, accuracy: 0.5)
        XCTAssertEqual(rect.minX, 0, accuracy: 0.5)
        XCTAssertEqual(rect.minY, (2000 - 1687.5) / 2, accuracy: 0.5)
    }

    func testVisibleRectCenterCropsTallImage() {
        // Portrait image on a landscape screen: height cropped to a center band.
        let rect = AutoTextColor.visibleRect(imageWidth: 1000, imageHeight: 2000, screenWidth: 1920, screenHeight: 1080)
        XCTAssertEqual(rect.width, 1000, accuracy: 0.5)
        XCTAssertEqual(rect.height, 1000 * (1080.0 / 1920.0), accuracy: 0.5)
        XCTAssertEqual(rect.minX, 0, accuracy: 0.5)
        XCTAssertEqual(rect.minY, (2000 - 562.5) / 2, accuracy: 0.5)
    }

    func testBackdropSampleSolidBlendsFill() {
        let sample = AutoTextColor.backdropSample(
            background: .solid,
            backgroundColor: NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1),
            backgroundOpacity: 0.5,
            wallpaper: AutoTextColor.SampledColor(red: 1, green: 1, blue: 1)
        )
        XCTAssertEqual(sample?.red ?? -1, 0.5, accuracy: 0.001)
    }

    func testModeInvalidStoredValueFallsBackToLegacy() {
        let defaults = UserDefaults(suiteName: "AutoTextColorTests.\(UUID().uuidString)")!
        defaults.set("nonsense", forKey: Pref.textColorMode)
        defaults.set(true, forKey: Pref.useCustomTextColor)
        XCTAssertEqual(TextColorMode.current(defaults), .custom)
    }

    // MARK: - Wallpaper Index.plist parsing

    private func choice(path: String) throws -> [String: Any] {
        let config: [String: Any] = ["type": "imageFile", "url": ["relative": "file://" + path]]
        let data = try PropertyListSerialization.data(fromPropertyList: config, format: .binary, options: 0)
        return ["Provider": "com.apple.wallpaper.choice.image", "Files": [String](), "Configuration": data]
    }

    private func desktop(path: String, lastUse: TimeInterval = 0) throws -> [String: Any] {
        [
            "LastUse": Date(timeIntervalSinceReferenceDate: lastUse),
            "Content": ["Choices": [try choice(path: path)]],
        ]
    }

    private func indexData(_ root: [String: Any]) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0)
    }

    private func parse(_ root: [String: Any], uuid: String? = "D1", exists: (URL) -> Bool = { _ in true }, home: String = NSHomeDirectory()) -> String? {
        AutoTextColor.wallpaperURL(indexData: try! indexData(root), displayUUID: uuid, fileExists: exists, home: home)?.path
    }

    func testWallpaperURLFromAllSpacesConfiguration() throws {
        let root: [String: Any] = ["AllSpacesAndDisplays": ["Desktop": try desktop(path: "/tmp/all.jpg")]]
        XCTAssertEqual(parse(root), "/tmp/all.jpg")
    }

    func testWallpaperURLPerDisplayWinsOverAllSpaces() throws {
        let root: [String: Any] = [
            "Displays": ["D1": ["Desktop": try desktop(path: "/tmp/display.jpg")]],
            "AllSpacesAndDisplays": ["Desktop": try desktop(path: "/tmp/all.jpg")],
        ]
        XCTAssertEqual(parse(root), "/tmp/display.jpg")
        XCTAssertEqual(parse(root, uuid: "OTHER"), "/tmp/all.jpg")
    }

    func testWallpaperURLPerSpaceWinsAndLatestLastUseWins() throws {
        let older: [String: Any] = ["Default": ["Desktop": try desktop(path: "/tmp/old.jpg", lastUse: 10)]]
        let newer: [String: Any] = ["Displays": ["D1": ["Desktop": try desktop(path: "/tmp/new.jpg", lastUse: 20)]]]
        let root: [String: Any] = [
            "Spaces": ["S1": older, "S2": newer],
            "Displays": ["D1": ["Desktop": try desktop(path: "/tmp/display.jpg", lastUse: 99)]],
        ]
        XCTAssertEqual(parse(root), "/tmp/new.jpg")
    }

    func testWallpaperURLFallsBackToFilesWhenConfigurationUnusable() throws {
        var choice = try choice(path: "/tmp/missing.jpg")
        choice["Configuration"] = Data([0, 1, 2])
        choice["Files"] = ["/tmp/files.jpg"]
        let root: [String: Any] = ["AllSpacesAndDisplays": ["Desktop": [
            "Content": ["Choices": [choice]],
        ]]]
        XCTAssertEqual(parse(root), "/tmp/files.jpg")
        XCTAssertEqual(parse(root, exists: { _ in false }), nil)
    }

    func testWallpaperURLMissingHigherPriorityFileFallsToNext() throws {
        let root: [String: Any] = [
            "Displays": ["D1": ["Desktop": try desktop(path: "/tmp/gone.jpg")]],
            "AllSpacesAndDisplays": ["Desktop": try desktop(path: "/tmp/all.jpg")],
        ]
        XCTAssertEqual(parse(root, exists: { $0.path == "/tmp/all.jpg" }), "/tmp/all.jpg")
    }

    func testWallpaperURLSpacedFileURLPath() throws {
        // choice(path:) stores "file://" + path raw, unencoded.
        let root: [String: Any] = ["AllSpacesAndDisplays": ["Desktop": try desktop(path: "/tmp/My Pic #1.jpg")]]
        XCTAssertEqual(parse(root), "/tmp/My Pic #1.jpg")
    }

    func testWallpaperURLRelativePathAnchoredAtHome() throws {
        let config: [String: Any] = ["type": "imageFile", "url": ["relative": "Wallpapers/rel.jpg"]]
        let data = try PropertyListSerialization.data(fromPropertyList: config, format: .binary, options: 0)
        let choice: [String: Any] = ["Provider": "com.apple.wallpaper.choice.image", "Files": [String](), "Configuration": data]
        let root: [String: Any] = ["AllSpacesAndDisplays": ["Desktop": ["Content": ["Choices": [choice]]]]]
        XCTAssertEqual(parse(root, home: "/tmp/fakehome"), "/tmp/fakehome/Wallpapers/rel.jpg")
    }

    func testWallpaperURLHeterogeneousChoices() throws {
        var valid = try choice(path: "/tmp/valid.jpg")
        valid["Configuration"] = Data([0, 1, 2])
        let choices: [Any] = ["junk", 42, valid]
        let root: [String: Any] = ["AllSpacesAndDisplays": ["Desktop": ["Content": ["Choices": choices]]]]
        XCTAssertNil(parse(root))
        valid["Configuration"] = ["url": ["relative": "file:///tmp/inline.jpg"]] as [String: Any]
        let inlineRoot: [String: Any] = ["AllSpacesAndDisplays": ["Desktop": ["Content": ["Choices": ["junk", 42, valid] as [Any]]]]]
        XCTAssertEqual(parse(inlineRoot), "/tmp/inline.jpg")
    }

    func testWallpaperURLNumericLastUseTieBreaksByPath() throws {
        func numericDesktop(_ path: String) throws -> [String: Any] {
            ["LastUse": NSNumber(value: 10), "Content": ["Choices": [try choice(path: path)]]]
        }
        let root: [String: Any] = ["Spaces": [
            "S1": ["Default": ["Desktop": try numericDesktop("/tmp/z.jpg")]],
            "S2": ["Default": ["Desktop": try numericDesktop("/tmp/a.jpg")]],
        ]]
        XCTAssertEqual(parse(root), "/tmp/a.jpg")
    }

    func testWallpaperURLSystemDefaultOnly() throws {
        let root: [String: Any] = ["SystemDefault": ["Desktop": try desktop(path: "/tmp/sys.jpg")]]
        XCTAssertEqual(parse(root), "/tmp/sys.jpg")
    }

    func testWallpaperURLEmptyRelativeFallsThrough() throws {
        let config: [String: Any] = ["type": "imageFile", "url": ["relative": ""]]
        let data = try PropertyListSerialization.data(fromPropertyList: config, format: .binary, options: 0)
        let emptyChoice: [String: Any] = ["Provider": "com.apple.wallpaper.choice.image", "Files": [String](), "Configuration": data]
        let root: [String: Any] = [
            "AllSpacesAndDisplays": ["Desktop": ["Content": ["Choices": [emptyChoice]]]],
            "SystemDefault": ["Desktop": try desktop(path: "/tmp/sys.jpg")],
        ]
        XCTAssertEqual(parse(root), "/tmp/sys.jpg")
    }

    func testAutomaticResolvedColorUsesSystemAppearanceForNonSolid() {
        func resolved(_ background: BarBackgroundStyle, fill: String, dark: Bool) -> NSColor {
            AutoTextColor.resolvedColor(
                mode: .automatic,
                customHex: "#FFFFFF",
                screen: nil,
                barHeight: 24,
                background: background,
                backgroundColor: NSColor(hex: fill),
                backgroundOpacity: 1,
                systemAppearanceIsDark: dark
            )
        }
        XCTAssertEqual(resolved(.liquidGlass, fill: "#000000", dark: true), .white)
        XCTAssertEqual(resolved(.liquidGlass, fill: "#000000", dark: false), .black)
        // Solid background ignores the probe and blends its fill.
        XCTAssertEqual(resolved(.solid, fill: "#FFFFFF", dark: true), .black)
        XCTAssertEqual(resolved(.solid, fill: "#000000", dark: false), .white)
    }

    func testWallpaperURLLinkedInlineContainer() throws {
        let root: [String: Any] = ["AllSpacesAndDisplays": [
            "Type": "linked",
            "Linked": ["Desktop": try desktop(path: "/tmp/linked.jpg")],
        ]]
        XCTAssertEqual(parse(root), "/tmp/linked.jpg")
    }

    func testWallpaperURLLinkedStringReference() throws {
        let root: [String: Any] = [
            "AllSpacesAndDisplays": ["Type": "linked", "Linked": "SystemDefault"],
            "SystemDefault": ["Desktop": try desktop(path: "/tmp/sys.jpg")],
        ]
        XCTAssertEqual(parse(root), "/tmp/sys.jpg")
    }

    func testWallpaperURLShuffleNodeSkipped() throws {
        let shuffled: [String: Any] = ["Content": [
            "Choices": [try choice(path: "/tmp/shuf.jpg")],
            "Shuffle": ["type": "folder"],
        ]]
        let root: [String: Any] = [
            "AllSpacesAndDisplays": ["Desktop": shuffled],
            "SystemDefault": ["Desktop": try desktop(path: "/tmp/sys.jpg")],
        ]
        // Shuffled AllSpaces (p3) outranks SystemDefault (p4): candidate
        // dropped so caller falls back to desktopImageURL, never stock default.
        XCTAssertNil(parse(root))
    }

    func testAutomaticResolvedColorWithoutInjectionMatchesProbe() {
        let color = AutoTextColor.resolvedColor(
            mode: .automatic,
            customHex: "#FFFFFF",
            screen: NSScreen.screens.first,
            barHeight: 24,
            background: .liquidGlass,
            backgroundColor: nil,
            backgroundOpacity: 1
        )
        guard let dark = MenuBarAppearanceProbe.isDark else {
            // No screens in test env: probe nil, no wallpaper to sample.
            XCTAssertEqual(color, .labelColor)
            return
        }
        XCTAssertEqual(color, dark ? .white : .black)
    }

    func testWallpaperURLGarbageDataReturnsNil() {
        XCTAssertNil(AutoTextColor.wallpaperURL(indexData: Data([1, 2, 3]), displayUUID: "D1", fileExists: { _ in true }))
    }

    func testImageCropRectMapsScreenRectToTopLeftImageRect() {
        let visible = CGRect(x: 0, y: 0, width: 2000, height: 1000)
        let screenFrame = NSRect(x: 0, y: 0, width: 1000, height: 500)
        // Near top in AppKit coords (maxY 450 of 500): top frac 0.1.
        let crop = AutoTextColor.imageCropRect(
            visible: visible,
            screenRect: NSRect(x: 100, y: 400, width: 200, height: 50),
            screenFrame: screenFrame
        )
        XCTAssertEqual(crop.minX, 200, accuracy: 0.01)
        XCTAssertEqual(crop.minY, 100, accuracy: 0.01)
        XCTAssertEqual(crop.width, 400, accuracy: 0.01)
        XCTAssertEqual(crop.height, 100, accuracy: 0.01)
    }

    func testImageCropRectClampsToVisibleRect() {
        let visible = CGRect(x: 0, y: 0, width: 2000, height: 1000)
        let screenFrame = NSRect(x: 0, y: 0, width: 1000, height: 500)
        // Hangs off left and bottom edges: clamped to fracs 0...0.1, 0.9...1.
        let crop = AutoTextColor.imageCropRect(
            visible: visible,
            screenRect: NSRect(x: -100, y: -50, width: 200, height: 100),
            screenFrame: screenFrame
        )
        XCTAssertEqual(crop, CGRect(x: 0, y: 900, width: 200, height: 100))
    }

    func testAutomaticSampleRectSkipsProbe() {
        // Custom floating panel path: no screen to sample, probe must not
        // decide even when injected dark/light would flip the answer.
        for dark in [true, false] {
            let color = AutoTextColor.resolvedColor(
                mode: .automatic,
                customHex: "#FFFFFF",
                screen: nil,
                barHeight: 24,
                background: .liquidGlass,
                backgroundColor: nil,
                backgroundOpacity: 1,
                systemAppearanceIsDark: dark,
                sampleRect: NSRect(x: 0, y: 0, width: 200, height: 24)
            )
            XCTAssertEqual(color, .labelColor)
        }
        // Solid still blends its fill (here fill only, no sample).
        let solid = AutoTextColor.resolvedColor(
            mode: .automatic,
            customHex: "",
            screen: nil,
            barHeight: 24,
            background: .solid,
            backgroundColor: NSColor(hex: "#FFFFFF"),
            backgroundOpacity: 1,
            systemAppearanceIsDark: true,
            sampleRect: NSRect(x: 0, y: 0, width: 200, height: 24)
        )
        XCTAssertEqual(solid, .black)
    }
}
