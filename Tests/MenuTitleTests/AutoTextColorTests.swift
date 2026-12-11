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
}
