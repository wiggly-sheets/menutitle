import AppKit
import ApplicationServices
import SwiftUI

enum SettingsPane: String, CaseIterable, Identifiable {
    case appearance
    case clicking
    case title
    case position
    case general
    case permissions

    var id: String { rawValue }

    /// Stored pane for a saved raw value. A stale or corrupt value (for
    /// example after a pane rename) falls back to Appearance instead of
    /// trapping the detail view on a placeholder.
    static func sanitized(_ raw: String) -> SettingsPane {
        SettingsPane(rawValue: raw) ?? .appearance
    }

    var title: String {
        switch self {
        case .appearance: return "Appearance"
        case .clicking: return "Clicking"
        case .title: return "Title"
        case .position: return "Position"
        case .general: return "General"
        case .permissions: return "Permissions"
        }
    }

    var icon: String {
        switch self {
        case .appearance: return "paintbrush"
        case .clicking: return "cursorarrow.click"
        case .title: return "textformat"
        case .position: return "arrow.left.and.right"
        case .general: return "gearshape"
        case .permissions: return "lock.shield"
        }
    }
}

struct SettingsView: View {
    @AppStorage(Pref.fontFamily) private var fontFamily = "Liga SFMono Nerd Font"
    @AppStorage(Pref.fontTraits) private var fontTraits = 0
    @AppStorage(Pref.fontSize) private var fontSize = 11.0
    @AppStorage(Pref.padding) private var padding = 8.0
    @AppStorage(Pref.paddingLinked) private var paddingLinked = true
    @AppStorage(Pref.paddingLeft) private var paddingLeft = 8.0
    @AppStorage(Pref.paddingRight) private var paddingRight = 8.0
    @AppStorage(Pref.paddingTop) private var paddingTop = 8.0
    @AppStorage(Pref.paddingBottom) private var paddingBottom = 8.0
    @AppStorage(Pref.letterSpacing) private var letterSpacing = 0.0
    @AppStorage(Pref.wordSpacing) private var wordSpacing = 0.0
    @AppStorage(Pref.gap) private var gap = 6.0
    @AppStorage(Pref.leftInset) private var leftInset = 0.0
    @AppStorage(Pref.maxWidth) private var maxWidth = 360.0
    @AppStorage(Pref.iconStyle) private var iconStyle = IconStyle.appFont.rawValue
    @AppStorage(Pref.iconSizeLinked) private var iconSizeLinked = true
    @AppStorage(Pref.iconSize) private var iconSize = 14.0
    @AppStorage(Pref.fontUpdateMode) private var fontUpdateMode = FontUpdateMode.automatic.rawValue
    @AppStorage(Pref.backgroundStyle) private var backgroundStyle = BarBackgroundStyle.liquidGlass.rawValue
    @AppStorage(Pref.textColorMode) private var textColorMode = TextColorMode.standard.rawValue
    @AppStorage(Pref.useCustomTextColor) private var useCustomTextColor = false
    @AppStorage(Pref.textColorHex) private var textColorHex = "#FFFFFF"
    @AppStorage(Pref.useCustomBackgroundColor) private var useCustomBackgroundColor = false
    @AppStorage(Pref.backgroundColorHex) private var backgroundColorHex = "#1E1E1E"
    @AppStorage(Pref.backgroundOpacity) private var backgroundOpacity = 0.95
    @AppStorage(Pref.backgroundCornerRadius) private var backgroundCornerRadius = 6.0
    @AppStorage(Pref.backgroundInsetY) private var backgroundInsetY = 0.0
    @AppStorage(Pref.truncationStyle) private var truncationStyle = TruncationStyle.end.rawValue
    @AppStorage(Pref.maxLength) private var maxLength = 0
    @AppStorage(Pref.scrollTitles) private var scrollTitles = false
    @AppStorage(Pref.scrollSpeed) private var scrollSpeed = 30.0
    @AppStorage(Pref.autoScale) private var autoScale = false
    @AppStorage(Pref.hideOnMenuOpen) private var hideOnMenuOpen = true
    @AppStorage(Pref.hideWhenWindowCoversMenuBar) private var hideWhenWindowCoversMenuBar = false
    @AppStorage(Pref.revealAtTopOfScreen) private var revealAtTopOfScreen = true
    @AppStorage(Pref.stripBrowserNames) private var stripBrowserNames = false
    @AppStorage(Pref.customBrowserSuffixes) private var customBrowserSuffixes = ""
    @AppStorage(Pref.leftClickAction) private var leftClickAction = ClickAction.openSettings.rawValue
    @AppStorage(Pref.middleClickAction) private var middleClickAction = ClickAction.none.rawValue
    @AppStorage(Pref.rightClickAction) private var rightClickAction = ClickAction.showMenu.rawValue
    @AppStorage(Pref.showPanel) private var showPanel = true
    @AppStorage(Pref.showStatusItem) private var showStatusItem = false
    @AppStorage(Pref.statusItemMirrorsTitle) private var statusItemMirrorsTitle = true
    @AppStorage(Pref.statusItemIconStyle) private var statusItemIconStyle = IconStyle.appFont.rawValue
    @AppStorage(Pref.statusItemFontFamily) private var statusItemFontFamily = "Liga SFMono Nerd Font"
    @AppStorage(Pref.statusItemFontTraits) private var statusItemFontTraits = 0
    @AppStorage(Pref.statusItemFontSize) private var statusItemFontSize = 11.0
    @AppStorage(Pref.statusItemMirrorsClicks) private var statusItemMirrorsClicks = true
    @AppStorage(Pref.statusItemLeftClickAction) private var statusItemLeftClickAction = ClickAction.openSettings.rawValue
    @AppStorage(Pref.statusItemMiddleClickAction) private var statusItemMiddleClickAction = ClickAction.none.rawValue
    @AppStorage(Pref.statusItemRightClickAction) private var statusItemRightClickAction = ClickAction.showMenu.rawValue
    @AppStorage(Pref.lockPosition) private var lockPosition = false
    @AppStorage(Pref.notchedPosition) private var notchedPosition = PanelPosition.menus.rawValue
    @AppStorage(Pref.notNotchedPosition) private var notNotchedPosition = PanelPosition.menus.rawValue

    @AppStorage(Pref.settingsPane) private var paneRaw = SettingsPane.appearance.rawValue
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var loginError: String?
    @State private var loginNeedsApproval = LaunchAtLogin.needsApproval
    @State private var accessibilityTrusted = AXIsProcessTrusted()
    @State private var fontLoaded = AppIconFont.shared.loaded
    @State private var fontRelease = AppIconFont.shared.release
    @State private var fontStatus: String?
    @State private var fontChecking = false

    private var previewFont: Font {
        Font(FontResolver.font(family: fontFamily, size: fontSize, traits: fontTraits))
    }

    private var paneSelection: Binding<SettingsPane?> {
        Binding(
            get: { SettingsPane.sanitized(paneRaw) },
            set: { if let pane = $0 { paneRaw = pane.rawValue } }
        )
    }

    private var paddingLinkBinding: Binding<Bool> {
        Binding(
            get: { paddingLinked },
            set: { linked in
                if !linked {
                    paddingLeft = padding
                    paddingRight = padding
                    paddingTop = padding
                    paddingBottom = padding
                }
                paddingLinked = linked
            }
        )
    }

    /// Effective mode without writing defaults: a stored mode wins,
    /// otherwise fall back to the legacy custom-color toggle. Writing
    /// the migrated value back would shadow that fallback on downgrade.
    private var effectiveTextColorMode: TextColorMode {
        if UserDefaults.standard.object(forKey: Pref.textColorMode) != nil,
           let mode = TextColorMode(rawValue: textColorMode) {
            return mode
        }
        return TextColorMode.current()
    }

    private var textColorModeBinding: Binding<TextColorMode> {
        Binding(
            get: { effectiveTextColorMode },
            set: { mode in
                textColorMode = mode.rawValue
                // Keep the legacy toggle in sync for downgrades to older builds.
                useCustomTextColor = mode == .custom
            }
        )
    }

    private var previewTextNSColor: NSColor {
        switch effectiveTextColorMode {
        case .custom:
            return NSColor(hex: textColorHex) ?? .labelColor
        case .standard:
            return .labelColor
        case .automatic:
            guard let screen = NSScreen.main else { return .secondaryLabelColor }
            return AutoTextColor.resolvedColor(
                mode: .automatic,
                customHex: textColorHex,
                screen: screen,
                barHeight: MenuBarGeometry.height(for: screen),
                background: BarBackgroundStyle(rawValue: backgroundStyle) ?? .liquidGlass,
                backgroundColor: useCustomBackgroundColor
                    ? NSColor(hex: backgroundColorHex)
                    : nil,
                backgroundOpacity: backgroundOpacity
            )
        }
    }

    private var previewTextColor: Color {
        Color(nsColor: previewTextNSColor)
    }

    private var previewStyle: BarBackgroundStyle {
        BarBackgroundStyle(rawValue: backgroundStyle) ?? .liquidGlass
    }

    // Preview mirrors the real background type: Solid/LiquidGlass fill the
    // strip, Outline only strokes it, Transparent leaves it bare. Fill color
    // is nudged toward black/white just enough to keep 4.5:1 contrast with
    // preview text; Outline/Transparent sit on a contrasting stage instead.
    // shortcut: glass approximated by wallpaper tint plus material overlay.
    private var previewFillColor: Color {
        switch previewStyle {
        case .solid, .liquidGlass:
            guard let screen = NSScreen.main,
                  let base = AutoTextColor.backdropColor(
                      screen: screen,
                      barHeight: MenuBarGeometry.height(for: screen),
                      background: previewStyle,
                      backgroundColor: useCustomBackgroundColor
                          ? NSColor(hex: backgroundColorHex)
                          : nil,
                      backgroundOpacity: backgroundOpacity
                  )
            else { return previewStageColor }
            return Color(nsColor: adjustedForContrast(base, text: previewTextNSColor))
        case .outline, .transparent:
            return previewStageColor
        }
    }

    private var previewStageColor: Color {
        if effectiveTextColorMode == .standard { return .clear }
        let text = previewTextNSColor
        let dark = NSColor(white: 0.15, alpha: 1)
        let light = NSColor(white: 0.92, alpha: 1)
        return Color(nsColor: contrastRatio(text, dark) >= contrastRatio(text, light) ? dark : light)
    }

    private var previewOutlineColor: Color {
        let base = (useCustomBackgroundColor ? NSColor(hex: backgroundColorHex) : nil) ?? .separatorColor
        return Color(nsColor: base.withAlphaComponent(CGFloat(backgroundOpacity)))
    }

    private func adjustedForContrast(_ base: NSColor, text: NSColor) -> NSColor {
        if contrastRatio(text, base) >= 4.5 { return base }
        let black = NSColor(white: 0, alpha: 1)
        let white = NSColor(white: 1, alpha: 1)
        let target = contrastRatio(text, black) >= contrastRatio(text, white) ? black : white
        for step in 1...50 {
            let candidate = blended(base, toward: target, fraction: Double(step) / 50)
            if contrastRatio(text, candidate) >= 4.5 { return candidate }
        }
        return target
    }

    private func blended(_ color: NSColor, toward target: NSColor, fraction: Double) -> NSColor {
        let from = color.usingColorSpace(.sRGB) ?? color
        let to = target.usingColorSpace(.sRGB) ?? target
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * CGFloat(fraction) }
        return NSColor(
            srgbRed: mix(from.redComponent, to.redComponent),
            green: mix(from.greenComponent, to.greenComponent),
            blue: mix(from.blueComponent, to.blueComponent),
            alpha: 1
        )
    }

    private func relativeLuminance(_ color: NSColor) -> Double {
        let rgb = color.usingColorSpace(.sRGB) ?? color
        func linearized(_ value: CGFloat) -> Double {
            let value = Double(value)
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.04045) / 1.055, 2.4)
        }
        return 0.2126 * linearized(rgb.redComponent)
            + 0.7152 * linearized(rgb.greenComponent)
            + 0.0722 * linearized(rgb.blueComponent)
    }

    private func contrastRatio(_ lhs: NSColor, _ rhs: NSColor) -> Double {
        let lumL = relativeLuminance(lhs)
        let lumR = relativeLuminance(rhs)
        return (max(lumL, lumR) + 0.05) / (min(lumL, lumR) + 0.05)
    }

    private var placementMode: Binding<PlacementMode> {
        Binding(
            get: {
                if showPanel && showStatusItem { return .both }
                if showStatusItem { return .menuBarItem }
                return .titleBar
            },
            set: { mode in
                showPanel = mode != .menuBarItem
                showStatusItem = mode != .titleBar
            }
        )
    }

    var body: some View {
        NavigationSplitView {
            List(SettingsPane.allCases, selection: paneSelection) { section in
                Label(section.title, systemImage: section.icon)
                    .tag(section)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 160, ideal: 185, max: 220)
        } detail: {
            Form {
                content(for: SettingsPane.sanitized(paneRaw))
            }
            .formStyle(.grouped)
        }
        .frame(minWidth: 680, minHeight: 520)
        .noInitialFocus()
        .onAppear {
            accessibilityTrusted = AXIsProcessTrusted()
            launchAtLogin = LaunchAtLogin.isEnabled
            loginNeedsApproval = LaunchAtLogin.needsApproval
            // Move the old single position into the two display kinds.
            notchedPosition = PanelPosition.current(notched: true).rawValue
            notNotchedPosition = PanelPosition.current(notched: false).rawValue
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            accessibilityTrusted = AXIsProcessTrusted()
        }
        .onReceive(NotificationCenter.default.publisher(for: AppIconFont.didChangeNotification)) { _ in
            fontLoaded = AppIconFont.shared.loaded
            fontRelease = AppIconFont.shared.release
        }
    }

    @ViewBuilder
    private func content(for pane: SettingsPane) -> some View {
        switch pane {
        case .appearance: appearance
        case .clicking: clicking
        case .title: titleSettings
        case .position: position
        case .general: general
        case .permissions: permissions
        }
    }

    private func checkAppFont() {
        guard !fontChecking else { return }
        fontChecking = true
        fontStatus = "Checking GitHub…"
        let installed = AppIconFont.shared.release
        Task {
            do {
                let result = try await AppFontUpdater.runCheck(installedTag: installed)
                switch result {
                case .upToDate(let tag):
                    AppFontUpdater.recordCheck(installedTag: tag)
                    await MainActor.run {
                        fontStatus = "Up to date"
                        fontLoaded = AppIconFont.shared.loaded
                        fontRelease = AppIconFont.shared.release
                        fontChecking = false
                    }
                case .updated(let info):
                    AppFontUpdater.recordCheck(installedTag: info.tag)
                    await MainActor.run {
                        fontStatus = "Updated to \(info.tag)"
                        fontChecking = false
                    }
                }
            } catch {
                await MainActor.run {
                    fontStatus = error.localizedDescription
                    fontChecking = false
                }
            }
        }
    }

    @ViewBuilder
    private var appearance: some View {
        Section {
            Picker("Next to the title", selection: $iconStyle) {
                ForEach(IconStyle.allCases) { style in
                    Text(style.title).tag(style.rawValue)
                }
            }

            LabeledContent {
                HStack {
                    Text(fontDescription(fontFamily, fontTraits))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    FontPanelButton(family: $fontFamily, size: $fontSize, traits: $fontTraits)
                }
            } label: {
                SettingsHelpLabel("Font", help: "The font panel sets the family, style, and size. The size slider stays in sync.")
            }

            sliderRow("Size", value: $fontSize, range: 8...18, unit: "pt")
            if iconStyle != IconStyle.none.rawValue {
                Toggle("Icon size follows text size", isOn: $iconSizeLinked)
                if !iconSizeLinked {
                    sliderRow("Icon size", value: $iconSize, range: 8...28, unit: "pt")
                }
            }
            Toggle(isOn: paddingLinkBinding) {
                SettingsHelpLabel("Padding is the same on all sides", help: "Linked padding applies one value to all four sides. Unlinked, each side is independent.")
            }
            if paddingLinked {
                sliderRow("Padding", value: $padding, range: 0...24, unit: "pt")
            } else {
                sliderRow("Left", value: $paddingLeft, range: 0...24, unit: "pt")
                sliderRow("Right", value: $paddingRight, range: 0...24, unit: "pt")
                sliderRow("Top", value: $paddingTop, range: 0...24, unit: "pt")
                sliderRow("Bottom", value: $paddingBottom, range: 0...24, unit: "pt")
            }
            sliderRow("Letter spacing", value: $letterSpacing, range: -1...5, step: 0.5, unit: "pt")
            sliderRow("Word spacing", value: $wordSpacing, range: 0...12, unit: "pt")

            Picker("Background", selection: $backgroundStyle) {
                ForEach(BarBackgroundStyle.allCases) { style in
                    Text(style.title).tag(style.rawValue)
                }
            }

            if backgroundStyle != BarBackgroundStyle.transparent.rawValue {
                Toggle("Use a custom background color", isOn: $useCustomBackgroundColor)
                if useCustomBackgroundColor {
                    LabeledContent("Background color") {
                        ColorPanelButton(hex: $backgroundColorHex, fallback: .windowBackgroundColor)
                    }
                }
                sliderRow("Opacity", value: $backgroundOpacity, range: 0...1, step: 0.05, unit: "")
                sliderRow("Corner radius", value: $backgroundCornerRadius, range: 0...24, unit: "pt")
                sliderRow("Extra vertical inset", value: $backgroundInsetY, range: 0...14, unit: "pt", help: "Trims the top and bottom of the panel further.")
            }

            Picker(selection: textColorModeBinding) {
                ForEach(TextColorMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            } label: {
                SettingsHelpLabel("Text color", help: "Auto from wallpaper reads the system menu bar appearance, the same black-or-white decision native menus make. With a solid background, the fill blends over the wallpaper first and the color is computed from that blend. A panel in Custom position samples the wallpaper behind the panel itself instead.")
            }
            if effectiveTextColorMode == .custom {
                LabeledContent("Custom text color") {
                    ColorPanelButton(hex: $textColorHex, fallback: .labelColor)
                }
            }

            Text("Window Title")
                .font(previewFont)
                .foregroundColor(previewTextColor)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .frame(maxWidth: .infinity, minHeight: 34, alignment: .center)
                .background {
                    ZStack {
                        RoundedRectangle(cornerRadius: 5).fill(previewFillColor)
                        if previewStyle == .liquidGlass {
                            RoundedRectangle(cornerRadius: 5).fill(.ultraThinMaterial).opacity(0.35)
                        }
                    }
                }
                .overlay {
                    if previewStyle == .outline {
                        RoundedRectangle(cornerRadius: 5)
                            .strokeBorder(previewOutlineColor, lineWidth: 1)
                    }
                }
        } header: {
            Text("Appearance")
        }
    }

    @ViewBuilder
    private var clicking: some View {
        Section {
            Picker("Left click", selection: $leftClickAction) {
                ForEach(ClickAction.allCases) { action in
                    Text(action.title).tag(action.rawValue)
                }
            }
            Picker("Middle click", selection: $middleClickAction) {
                ForEach(ClickAction.allCases) { action in
                    Text(action.title).tag(action.rawValue)
                }
            }
            Picker("Right click", selection: $rightClickAction) {
                ForEach(ClickAction.allCases) { action in
                    Text(action.title).tag(action.rawValue)
                }
            }
        } header: {
            HStack(spacing: 6) {
                Text("Title clicks")
                SettingsHelpBadge(text: "App actions apply to the app that owns the shown window.")
            }
        }

        if showStatusItem {
            Section {
                Toggle("Menu bar item uses the same click actions", isOn: $statusItemMirrorsClicks)
                if !statusItemMirrorsClicks {
                    Picker("Item left click", selection: $statusItemLeftClickAction) {
                        ForEach(ClickAction.allCases) { action in
                            Text(action.title).tag(action.rawValue)
                        }
                    }
                    Picker("Item middle click", selection: $statusItemMiddleClickAction) {
                        ForEach(ClickAction.allCases) { action in
                            Text(action.title).tag(action.rawValue)
                        }
                    }
                    Picker("Item right click", selection: $statusItemRightClickAction) {
                        ForEach(ClickAction.allCases) { action in
                            Text(action.title).tag(action.rawValue)
                        }
                    }
                }
            } header: {
                Text("Menu bar item clicks")
            }
        }
    }

    @ViewBuilder
    private var titleSettings: some View {
        Section {
            Picker("Shorten", selection: $truncationStyle) {
                ForEach(TruncationStyle.allCases) { style in
                    Text(style.title).tag(style.rawValue)
                }
            }

            LabeledContent {
                HStack {
                    Slider(
                        value: Binding(
                            get: { Double(maxLength) },
                            set: { maxLength = Int($0) }
                        ),
                        in: 0...120,
                        step: 1
                    )
                    Text(maxLength == 0 ? "Off" : "\(maxLength)")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 56, alignment: .trailing)
                }
            } label: {
                SettingsHelpLabel("Maximum title length", help: "Counts characters. Applies when scrolling is off.")
            }

            Toggle(isOn: $scrollTitles) {
                SettingsHelpLabel("Scroll titles that are too long", help: "Scrolling moves a title that is wider than the space available.")
            }
            if scrollTitles {
                sliderRow("Scroll speed", value: $scrollSpeed, range: 10...120, step: 5, unit: "pt/s", help: "How fast the scrolling title moves.")
            }
            Toggle(isOn: $autoScale) {
                SettingsHelpLabel("Shrink text to fit the available width", help: "Reduces the font size before shortening the title.")
            }
                .controlSize(.mini)
            Toggle("Hide the title while a menu is open", isOn: $hideOnMenuOpen)
                .controlSize(.mini)
            Toggle("Hide the title when a window covers the menu bar", isOn: $hideWhenWindowCoversMenuBar)
            if hideWhenWindowCoversMenuBar {
                Toggle("Reveal the title at the top edge of the screen", isOn: $revealAtTopOfScreen)
                    .controlSize(.mini)
            }
            Toggle(isOn: $stripBrowserNames) {
                SettingsHelpLabel("Strip browser and profile names", help: "Browser names are detected from the window's app. Custom suffixes apply only in browsers.")
            }
            if stripBrowserNames {
                TextField(
                    "Custom suffixes",
                    text: $customBrowserSuffixes,
                    prompt: Text("Comma separated, e.g. YouTube, Notion")
                )
            }
        } header: {
            Text("Long titles")
        }
    }

    @ViewBuilder
    private var position: some View {
        Section {
            Picker(selection: placementMode) {
                ForEach(PlacementMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            } label: {
                SettingsHelpLabel("Show the title", help: "Both can be shown at once. The menu bar item always uses the same title text.")
            }
        } header: {
            Text("Where to show")
        }

        Section {
            Picker(selection: $notchedPosition) {
                ForEach(PanelPosition.options(notched: true)) { mode in
                    Text(mode.title).tag(mode.rawValue)
                }
            } label: {
                SettingsHelpLabel("Notched display", help: "Next to app menus follows the front app's menus. Left and right of notch sit beside the camera housing. Centered centers the title on displays without a notch. Custom position follows the drag position saved for each display and can be locked.")
            }

            Picker(selection: $notNotchedPosition) {
                ForEach(PanelPosition.options(notched: false)) { mode in
                    Text(mode.title).tag(mode.rawValue)
                }
            } label: {
                SettingsHelpLabel("Display without a notch", help: "Next to app menus follows the front app's menus. Left and right of notch sit beside the camera housing. Centered centers the title on displays without a notch. Custom position follows the drag position saved for each display and can be locked.")
            }

            if notchedPosition == PanelPosition.custom.rawValue
                || notNotchedPosition == PanelPosition.custom.rawValue {
                Toggle(isOn: $lockPosition) {
                    SettingsHelpLabel("Lock the custom position", help: "Drag the title to move it. The position is remembered.")
                }
                    .controlSize(.mini)
            }

            sliderRow("Gap", value: $gap, range: 0...40, unit: "pt")
            sliderRow("Left inset", value: $leftInset, range: 0...600, unit: "pt")
            sliderRow("Max width", value: $maxWidth, range: 80...800, unit: "pt")
        } header: {
            HStack(spacing: 6) {
                Text("Title bar position")
                SettingsHelpBadge(text: "Each display uses the position for its kind.")
            }
        }

        if showStatusItem {
            Section {
                Toggle(isOn: $statusItemMirrorsTitle) {
                    SettingsHelpLabel("Menu bar item uses the title appearance", help: "Turn this off to give the menu bar item its own font and icon.")
                }

                if !statusItemMirrorsTitle {
                    Picker("Item icon", selection: $statusItemIconStyle) {
                        ForEach(IconStyle.allCases) { style in
                            Text(style.title).tag(style.rawValue)
                        }
                    }

                    LabeledContent("Item font") {
                        HStack {
                            Text(fontDescription(statusItemFontFamily, statusItemFontTraits))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            FontPanelButton(
                                family: $statusItemFontFamily,
                                size: $statusItemFontSize,
                                traits: $statusItemFontTraits
                            )
                        }
                    }

                    sliderRow("Item size", value: $statusItemFontSize, range: 8...18, unit: "pt")
                }
            } header: {
                Text("Menu bar item")
            }
        }
    }

    @ViewBuilder
    private var general: some View {
        Section {
            Toggle("Open MenuTitle at login", isOn: Binding(
                get: { launchAtLogin },
                set: { enabled in
                    launchAtLogin = enabled
                    if let message = LaunchAtLogin.set(enabled) {
                        loginError = message
                        launchAtLogin = LaunchAtLogin.isEnabled
                    } else {
                        loginError = nil
                    }
                    loginNeedsApproval = LaunchAtLogin.needsApproval
                }
            ))
            .controlSize(.mini)
        } footer: {
            if loginNeedsApproval {
                Text("Approve MenuTitle in System Settings > General > Login Items.")
            }
            if let loginError {
                Text(loginError).foregroundStyle(.red)
            }
        }

        Section {
            LabeledContent {
                HStack {
                    Text(fontLoaded
                        ? (fontRelease.isEmpty ? "Installed" : "Installed \(fontRelease)")
                        : "Not installed")
                    Spacer()
                    Button(fontChecking ? "Checking…" : "Check Now") {
                        checkAppFont()
                    }
                    .disabled(fontChecking)
                }
            } label: {
                SettingsHelpLabel("App font", help: fontLoaded ? nil : "sketchybar-app-font.ttf is not installed. MenuTitle downloads it from GitHub in the background. You can also install it with SketchyBar.")
            }

            Picker("Font updates", selection: $fontUpdateMode) {
                ForEach(FontUpdateMode.allCases) { mode in
                    Text(mode.title).tag(mode.rawValue)
                }
            }
        } header: {
            Text("App font")
        } footer: {
            if let fontStatus {
                Text(fontStatus)
            }
        }

        Section {
            LabeledContent {
                Text(Yabai.path ?? "Not found")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } label: {
                SettingsHelpLabel("yabai", help: "MenuTitle reads the focused window's title from yabai.")
            }

            Button("Quit MenuTitle") {
                NSApp.terminate(nil)
            }
        }
    }

    @ViewBuilder
    private var permissions: some View {
        Section {
            HStack(spacing: 8) {
                Circle()
                    .fill(accessibilityTrusted ? Color.green : Color.orange)
                    .frame(width: 8, height: 8)
                Text(accessibilityTrusted ? "Accessibility: Allowed" : "Accessibility: Not allowed")
                SettingsHelpBadge(text: "MenuTitle reads the front app's menu bar so the title stays clear of the menus. Positioning pauses until access is granted.")
                Spacer()
                if !accessibilityTrusted {
                    Button("Grant…") {
                        grantAccessibility()
                    }
                }
            }
        } header: {
            Text("Permissions")
        }
    }

    private func fontDescription(_ family: String, _ traits: Int) -> String {
        let mask = NSFontTraitMask(rawValue: UInt(traits))
        var parts: [String] = []
        if mask.contains(.boldFontMask) { parts.append("Bold") }
        if mask.contains(.italicFontMask) { parts.append("Italic") }
        let base = family.isEmpty ? "System" : family
        return parts.isEmpty ? base : "\(base) \(parts.joined(separator: " "))"
    }

    private func grantAccessibility() {
        Permissions.requestAndOpen()
    }

    private func sliderRow(
        _ label: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double = 1,
        unit: String,
        help: String? = nil
    ) -> some View {
        LabeledContent {
            HStack {
                Slider(value: value, in: range, step: step)
                Text(step < 1 ? String(format: "%.1f %@", value.wrappedValue, unit) : "\(Int(value.wrappedValue)) \(unit)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 56, alignment: .trailing)
            }
        } label: {
            SettingsHelpLabel(label, help: help)
        }
    }
}
