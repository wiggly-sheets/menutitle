import AppKit
import Darwin
import IconBridge

final class BarPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    // The menu bar area is excluded from normal window placement.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

final class BarController: NSObject {
    private var panel: BarPanel
    private let container = NSView()
    private let view = BarView()
    private var glassHost: NSView?
    private let queue = DispatchQueue(label: "com.wigglysheets.menutitle.query")
    private let statusItem = StatusItemController()
    private var currentInfo: FrontWindowInfo?
    private var timer: Timer?
    private var menuTimer: Timer?
    private var menuOpen = false
    // Set once a covering window's grace has elapsed, so the panel stays out
    // of the way.
    private var coverHidden = false
    private let cover = CoverVisibility()
    // True while the panel holds rendered content for the front app, so a
    // reveal can order it in without flashing the previous app's title.
    private var renderedForFrontApp = false
    private let observer = FrontWindowObserver()
    private var refreshWork: DispatchWorkItem?
    private var lastRenderKey: String?
    private var iconAppearanceSignature: String?
    private var busy = false
    private var pending = false
    private var lastFrontPid: pid_t?
    private var clampTimer: Timer?
    private var clampBusy = false
    private var clampUntil = Date.distantPast
    private var clampTracker = StableEndXTracker()
    private let iconQueue = DispatchQueue(label: "com.wigglysheets.menutitle.icon")
    // Reserves the icon slot while the real icon loads, so the panel width
    // does not jump when it arrives.
    private static let placeholderIcon = NSImage(size: NSSize(width: 1, height: 1))
    private var icons: [pid_t: NSImage] = [:]
    private var iconSignatures: [pid_t: String] = [:]
    private var iconLoads: [pid_t: String] = [:]
    private var iconGeneration: [pid_t: Int] = [:]
    private var retryCount = 0
    private var lastPanelRebuild = Date.distantPast
    private var skipNextFade = false
    private let panelBehavior: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

    override init() {
        panel = BarPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        super.init()
        configurePanel(panel)

        view.frame = container.bounds
        view.autoresizingMask = [.width, .height]
        container.addSubview(view)
        panel.contentView = container

        view.onLeftClick = { [weak self] in self?.performClick(button: 0) }
        view.onMiddleClick = { [weak self] in self?.performClick(button: 2) }
        view.onRightClick = { [weak self] point in self?.performClick(button: 1, panelPoint: point) }
        view.onDragEnd = { [weak self] origin in PanelPositionStore.save(origin: origin, fallbackScreen: self?.panel.screen) }
        statusItem.onAction = { [weak self] number in self?.performStatusClick(button: number) }

        // Hiding waits for the grace; only a reveal acts at once.
        cover.onStateChange = { [weak self] hiding in
            guard let self, !hiding else { return }
            self.coverHidden = false
            self.updateVisibility()
        }
        cover.onHideReady = { [weak self] in
            guard let self else { return }
            self.coverHidden = true
            self.updateVisibility()
        }
    }

    private func configurePanel(_ target: BarPanel) {
        target.isFloatingPanel = true
        target.level = .statusBar
        target.collectionBehavior = panelBehavior
        target.hidesOnDeactivate = false
        target.isOpaque = false
        target.backgroundColor = .clear
        target.hasShadow = false
        target.animationBehavior = .none
        target.displaysWhenScreenProfileChanges = true
    }

    // Sleep, wake, and login screen switching can strand the panel on a Space
    // that no longer exists. Only a new window is placed on the active Space.
    private func rebuildPanel() {
        guard Date().timeIntervalSince(lastPanelRebuild) > 1 else { return }
        lastPanelRebuild = Date()
        let wasVisible = panel.isVisible
        let old = panel
        let replacement = BarPanel(
            contentRect: old.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        configurePanel(replacement)
        view.cancelInteraction()
        replacement.contentView = container
        panel = replacement
        old.contentView = nil
        old.orderOut(nil)
        lastRenderKey = nil
        if wasVisible {
            replacement.alphaValue = old.alphaValue
            replacement.orderFrontRegardless()
            scheduleRefresh(after: 0.05)
        }
    }

    // Runs after the space transition settles. The panel already lives on every
    // Space, so only the title needs to change.
    @objc private func activeSpaceDidChange() {
        lastRenderKey = nil
        skipNextFade = true
        // Move clear before the slower title query finishes.
        clampToMenus()
        startClampTracking()
        scheduleRefresh(after: 0)
        // A panel can lose its Space binding after sleep.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.repairSpaceBinding()
        }
    }

    // Rejoining a stranded panel needs a new window, but try the cheaper
    // re-registration first so a healthy panel never flashes.
    private func repairSpaceBinding() {
        guard panel.isVisible, !panel.isOnActiveSpace else { return }
        panel.collectionBehavior = []
        panel.collectionBehavior = panelBehavior
        panel.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, self.panel.isVisible, !self.panel.isOnActiveSpace else { return }
            self.rebuildPanel()
        }
    }

    @objc private func systemDidWake() {
        observer.stop()
        view.cancelInteraction()
        lastFrontPid = nil
        lastRenderKey = nil
        retryCount = 0
        // A window made during wake can stay tied to the Space that was active
        // before sleep. Replace it once the WindowServer has settled.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self else { return }
            self.rebuildPanel()
            self.scheduleRefresh(after: 0.05)
        }
        scheduleRefresh(after: 0.5)
    }

    func start() {
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(refresh),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(refresh),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(activeSpaceDidChange),
            name: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appFontChanged),
            name: AppIconFont.didChangeNotification,
            object: nil
        )
        for name in [
            NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidBecomeActiveNotification,
        ] {
            NSWorkspace.shared.notificationCenter.addObserver(
                self,
                selector: #selector(systemDidWake),
                name: name,
                object: nil
            )
        }

        observer.start { [weak self] in self?.scheduleRefresh() }

        iconAppearanceSignature = MTIconAppearanceSignature()
        refresh()
        let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        RunLoop.main.add(timer, forMode: .default)
        self.timer = timer

        let menuTimer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.updateMenuState()
            self?.checkNativeIconChanges()
        }
        RunLoop.main.add(menuTimer, forMode: .common)
        self.menuTimer = menuTimer
    }

    @objc private func appFontChanged() {
        lastRenderKey = nil
        refresh()
    }

    // The system posts no notification when Icon & widget style changes, and
    // IconServices offers no change event for custom icons. Poll both: the
    // preference read is the event source for style, the index stamp for icons.
    private func checkNativeIconChanges() {
        guard nativeIconInUse() else { return }
        let appearance = MTIconAppearanceSignature()
        if appearance != iconAppearanceSignature {
            iconAppearanceSignature = appearance
            lastRenderKey = nil
            refresh()
            return
        }
        guard let pid = lastFrontPid, let stored = iconSignatures[pid],
              stored != iconSignature(for: pid) else { return }
        lastRenderKey = nil
        loadIcon(pid)
    }

    private static func fileStamp(_ url: URL) -> String {
        guard let values = try? url.resourceValues(forKeys: [
            .contentModificationDateKey, .fileSizeKey, .fileResourceIdentifierKey,
        ]), let date = values.contentModificationDate else { return "-" }
        let id = values.fileResourceIdentifier.map { String(describing: $0) } ?? "-"
        return "\(date.timeIntervalSince1970):\(values.fileSize ?? 0):\(id)"
    }

    private static func iconServicesIndexURL() -> URL? {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard confstr(_CS_DARWIN_USER_CACHE_DIR, &buffer, buffer.count) > 0 else { return nil }
        return URL(fileURLWithPath: String(cString: buffer) + "com.apple.iconservices/store.index")
    }

    // Changes when the app's custom icon or the IconServices override changes.
    private func iconSignature(for pid: pid_t) -> String {
        var parts: [String] = [MTIconAppearanceSignature()]
        if let index = Self.iconServicesIndexURL() {
            parts.append(Self.fileStamp(index))
        }
        if let bundleURL = NSRunningApplication(processIdentifier: pid)?.bundleURL {
            parts.append(Self.fileStamp(bundleURL.appendingPathComponent("Icon\r")))
        }
        return parts.joined(separator: "|")
    }

    // App icons can load lazily from disk. Load them off the main thread so a
    // space change never waits for one.
    private func cachedIcon(for pid: pid_t) -> NSImage? {
        if let icon = icons[pid], iconSignatures[pid] == iconSignature(for: pid) {
            return icon
        }
        loadIcon(pid)
        return icons[pid]
    }

    // Eager loading only pays off when a native icon can be on screen.
    private func nativeIconInUse() -> Bool {
        let defaults = UserDefaults.standard
        let panelStyle = IconStyle(rawValue: defaults.string(forKey: Pref.iconStyle) ?? "") ?? .appFont
        if defaults.bool(forKey: Pref.showPanel), panelStyle == .native { return true }
        guard defaults.bool(forKey: Pref.showStatusItem) else { return false }
        let statusStyle = defaults.bool(forKey: Pref.statusItemMirrorsTitle)
            ? panelStyle
            : IconStyle(rawValue: defaults.string(forKey: Pref.statusItemIconStyle) ?? "") ?? .appFont
        return statusStyle == .native
    }

    private func loadIcon(_ pid: pid_t) {
        let signature = iconSignature(for: pid)
        if icons[pid] != nil, iconSignatures[pid] == signature { return }
        guard iconLoads[pid] != signature else { return }
        iconLoads[pid] = signature
        let generation = (iconGeneration[pid] ?? 0) + 1
        iconGeneration[pid] = generation
        iconQueue.async { [weak self] in
            let app = NSRunningApplication(processIdentifier: pid)
            let bundleURL = app?.bundleURL
            let icon = bundleURL.flatMap { MTAppIconForBundle($0) }
                ?? bundleURL.map { NSWorkspace.shared.icon(forFile: $0.path) }
                ?? app?.icon
            DispatchQueue.main.async {
                guard let self, self.iconGeneration[pid] == generation else { return }
                self.iconLoads.removeValue(forKey: pid)
                guard let icon else { return }
                if self.icons.count > 32 {
                    self.icons.removeAll()
                    self.iconSignatures.removeAll()
                }
                self.icons[pid] = icon
                self.iconSignatures[pid] = signature
                // Only a current native icon needs a new render.
                guard pid == self.lastFrontPid, self.nativeIconInUse() else { return }
                self.lastRenderKey = nil
                self.scheduleRefresh(after: 0)
            }
        }
    }

    // Moves the panel clear of the current app's menus without rebuilding its
    // content, so a long title cannot cover them while the title query runs.
    // The AX walk runs on the query queue, so a hung app cannot block the main
    // thread. Reports the menu end to `onEnd` for tracking.
    private func clampToMenus(onEnd: ((CGFloat?) -> Void)? = nil) {
        let defaults = UserDefaults.standard
        guard panel.isVisible,
              !view.isDragging,
              let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              !clampBusy else { return }
        let gap = CGFloat(defaults.double(forKey: Pref.gap))
        let inset = CGFloat(defaults.double(forKey: Pref.leftInset))
        let screenFrames = NSScreen.screens.map { $0.frame }
        let menuScreenFrames = NSScreen.screens.filter {
            PanelPosition.current(
                notched: MenuBarGeometry.notchBounds(for: $0) != nil,
                defaults: defaults
            ) == .menus
        }.map(\.frame)
        guard !menuScreenFrames.isEmpty else { return }
        clampBusy = true
        queue.async { [weak self] in
            let menuBar = MenuBarGeometry.menuBar(pid: pid, timeout: 0.05)
            var endX: CGFloat?
            var screenFrame: NSRect?
            if let menuBar, let primary = screenFrames.first {
                let point = CGPoint(x: menuBar.anchor.x, y: primary.maxY - menuBar.anchor.y)
                if let screen = screenFrames.first(where: { $0.contains(point) }) ?? screenFrames.first,
                   menuScreenFrames.contains(screen) {
                    endX = menuBar.endX
                    screenFrame = screen
                }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.clampBusy = false
                guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
                    onEnd?(nil)
                    return
                }
                // Read the frame now: apply() can resize the panel while the query runs.
                let current = self.panel.frame
                if let endX, let screenFrame {
                    switch ClampPolicy.decision(
                        current: current,
                        endX: endX,
                        gap: gap,
                        inset: inset,
                        screen: screenFrame
                    ) {
                    case .keep:
                        break
                    case .hide:
                        self.skipNextFade = true
                        self.hide()
                        // Free room can come back without another title change.
                        self.scheduleRefresh(after: 0.25)
                    case .move(let frame):
                        if self.panel.isVisible, !self.view.isDragging {
                            self.panel.setFrame(frame, display: true)
                        }
                    }
                }
                onEnd?(endX)
            }
        }
    }

    // The destination Space's menus can keep changing after the app activates.
    // Track them for a while, but stop as soon as their width holds steady.
    private func startClampTracking() {
        guard NSScreen.screens.contains(where: {
            PanelPosition.current(notched: MenuBarGeometry.notchBounds(for: $0) != nil) == .menus
        }) else { return }
        clampUntil = Date().addingTimeInterval(2.5)
        clampTracker.reset()
        guard clampTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 15.0, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            if Date() >= self.clampUntil {
                self.stopClampTracking()
                return
            }
            // Stay alive while hidden, so a panel that comes back is placed at once.
            guard self.panel.isVisible else {
                self.clampTracker.resetTicks()
                return
            }
            self.clampToMenus { endX in
                if self.clampTracker.record(endX) {
                    self.stopClampTracking()
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        clampTimer = timer
    }

    private func stopClampTracking() {
        clampTimer?.invalidate()
        clampTimer = nil
        clampTracker.reset()
    }

    private func scheduleRefresh(after delay: TimeInterval = 0.05) {
        refreshWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refresh() }
        refreshWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, delay), execute: work)
    }

    // Nothing reports another app's window moving, so the poll also checks
    // whether a menu, Mission Control or a covering window hides the title.
    private func updateMenuState() {
        let defaults = UserDefaults.standard
        // A hidden panel still needs ticks to notice a menu, Mission Control or
        // a window covering the title again. The window snapshot is the
        // expensive part, so every other case skips it.
        let pollsCover = defaults.bool(forKey: Pref.hideWhenWindowCoversMenuBar)
            && defaults.bool(forKey: Pref.showPanel) && panel.frame.width >= 1
        guard pollsCover || cover.isHiding || panel.isVisible || menuOpen else { return }

        let windows = MenuBarGeometry.windowSnapshot()
        var menusChanged = false
        if panel.isVisible || menuOpen {
            let hidden = menusHideTitle(windows: windows)
            if hidden != menuOpen {
                menuOpen = hidden
                menusChanged = true
            }
        }
        let screen = NSScreen.screens.first {
            $0.frame.contains(NSPoint(x: panel.frame.midX, y: panel.frame.midY))
        } ?? NSScreen.screens.first
        // A cover transition runs updateVisibility from its own callback.
        let wasVisible = panel.isVisible
        cover.update(windows: windows, panelFrame: panel.frame, screen: screen)
        if menusChanged {
            if menuOpen { hide() } else { updateVisibility() }
        } else if !wasVisible && menusHideTitle(windows: windows) {
            // The panel was hidden at tick entry, so the menu check above was
            // skipped. Set the flag from this snapshot anyway: a reveal that
            // takes the async refresh path must not let apply() order the
            // panel in over an open menu.
            menuOpen = true
            hide()
        }
    }

    /// True when a menu dropped from the menu bar, or Mission Control, takes
    /// the title away.
    private func menusHideTitle(windows: [MenuBarGeometry.WindowInfo]) -> Bool {
        let frontPid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let hides = UserDefaults.standard.bool(forKey: Pref.hideOnMenuOpen)
        let range = panel.frame.width > 1 ? panel.frame.minX...panel.frame.maxX : nil
        let open = hides && MenuBarGeometry.hasOpenMenu(
            pid: frontPid,
            overlappingX: range,
            windows: windows
        )
        return open || MenuBarGeometry.isMissionControlActive(windows: windows)
    }

    /// The one place the panel is shown or hidden for a menu, Mission Control
    /// or a covering window. Rendering stays in apply().
    private func updateVisibility() {
        guard !menuOpen, !coverHidden,
              UserDefaults.standard.bool(forKey: Pref.showPanel) else {
            hide()
            return
        }
        // The cover grace is still pending: leave the panel where it is and
        // let the cover timer decide.
        if cover.isHiding {
            cover.armPendingHide()
            return
        }
        let frontPid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        // Only a panel already holding this app's title can come back at once;
        // otherwise the refresh below renders before showing.
        if renderedForFrontApp, let frontPid, currentInfo?.pid == frontPid,
           panel.frame.width >= 1 {
            lastRenderKey = nil
            panel.alphaValue = 1
            panel.orderFrontRegardless()
            view.resumeScrolling()
        }
        scheduleRefresh()
    }

    @objc func refresh() {
        guard AXIsProcessTrusted() else {
            lastFrontPid = nil
            renderedForFrontApp = false
            hide()
            statusItem.update(nil)
            return
        }

        let frontmost = NSWorkspace.shared.frontmostApplication
        guard let frontPid = frontmost?.processIdentifier,
              frontPid != ProcessInfo.processInfo.processIdentifier else {
            lastFrontPid = nil
            renderedForFrontApp = false
            hide()
            statusItem.update(nil)
            return
        }

        if frontPid != lastFrontPid {
            lastFrontPid = frontPid
            retryCount = 0
            // The menus change before the title query returns. Move clear now
            // and keep measuring the menus while they change.
            clampToMenus()
            startClampTracking()
        }
        if nativeIconInUse() { loadIcon(frontPid) }

        if busy {
            pending = true
            return
        }
        busy = true
        observer.observe(pid: frontPid)

        queue.async { [weak self] in
            let info = Yabai.queryFrontWindow()
            let menuBar = MenuBarGeometry.menuBar(pid: frontPid)
            let windowCount = MenuBarGeometry.windowCount(pid: frontPid)
            DispatchQueue.main.async {
                guard let self else { return }
                self.busy = false
                let sameApp = NSWorkspace.shared.frontmostApplication?.processIdentifier == frontPid
                // yabai can keep reporting a window that is gone or belongs to
                // another app. A front app with no windows has no title to show.
                let noWindows = windowCount == 0
                let usable = info.flatMap { $0.pid == frontPid ? $0 : nil }
                let missing = usable == nil || menuBar == nil
                    || (usable?.title.isEmpty ?? true) || noWindows
                if sameApp, missing, self.retryCount < 2 {
                    self.retryCount += 1
                    self.scheduleRefresh(after: 0.12)
                    return
                }
                if sameApp {
                    self.retryCount = 0
                    // Menu tracking makes both queries fail transiently
                    // (usable and menuBar nil) while the shown title stays
                    // the same. Keep showing it instead of hiding the
                    // panel mid-swipe; the next refresh updates it once
                    // the menu closes. A front app with no windows still
                    // goes through apply(nil) and hides.
                    let keepCurrentTitle = RefreshDecision.keepCurrentTitle(
                        missing: missing,
                        noWindows: noWindows,
                        renderedForFrontApp: self.renderedForFrontApp,
                        showingFrontAppTitle: self.currentInfo?.pid == frontPid
                    )
                    if !keepCurrentTitle {
                        self.apply(info: noWindows ? nil : usable, menuBar: menuBar)
                    }
                }
                if self.pending {
                    self.pending = false
                    self.refresh()
                }
            }
        }
    }

    private func apply(info: FrontWindowInfo?, menuBar: MenuBarGeometry.MenuBar?) {
        let defaults = UserDefaults.standard
        guard let info,
              !info.title.isEmpty,
              !info.fullscreen,
              let menuBar,
              let screen = MenuBarGeometry.screen(forAXPoint: menuBar.anchor) else {
            renderedForFrontApp = false
            hide()
            statusItem.update(nil)
            return
        }

        let barHeight = MenuBarGeometry.height(for: screen)
        let background = BarBackgroundStyle(rawValue: defaults.string(forKey: Pref.backgroundStyle) ?? "") ?? .liquidGlass
        let backgroundColor = defaults.bool(forKey: Pref.useCustomBackgroundColor)
            ? NSColor(hex: defaults.string(forKey: Pref.backgroundColorHex) ?? "")
            : nil
        let backgroundOpacity = CGFloat(defaults.double(forKey: Pref.backgroundOpacity))
        // Resolved before the render key so a wallpaper change that flips
        // auto black/white re-renders on the next refresh poll.
        let textColorMode = TextColorMode.current(defaults)
        // Custom floating position: sample wallpaper behind the panel's
        // actual frame, not the menu bar strip. Frame estimate comes
        // from the live panel frame once shown, else the saved drag
        // origin with a nominal width; the next poll after first show
        // uses the real frame. Preset positions keep probe/strip logic.
        var sampleRect: NSRect?
        var sampleScreen: NSScreen?
        if PanelPosition.current(notched: MenuBarGeometry.notchBounds(for: screen) != nil, defaults: defaults) == .custom,
           defaults.bool(forKey: Pref.showPanel) {
            let estimated: NSRect?
            if panel.frame.width >= 1, panel.frame.height >= 1 {
                estimated = panel.frame
            } else if let saved = PanelPositionStore.savedPosition(for: panel.screen ?? screen) ?? PanelPositionStore.savedPosition(for: screen) {
                estimated = NSRect(origin: saved, size: NSSize(width: 200, height: barHeight))
            } else {
                estimated = nil
            }
            if let estimated {
                let center = NSPoint(x: estimated.midX, y: estimated.midY)
                if let containing = NSScreen.screens.first(where: { $0.frame.contains(center) }) {
                    let clipped = estimated.intersection(containing.frame)
                    if !clipped.isNull, clipped.width >= 1, clipped.height >= 1 {
                        sampleRect = clipped
                        sampleScreen = containing
                    }
                }
            }
        }
        let textColor = AutoTextColor.resolvedColor(
            mode: textColorMode,
            customHex: defaults.string(forKey: Pref.textColorHex) ?? "",
            screen: sampleScreen ?? screen,
            barHeight: barHeight,
            background: background,
            backgroundColor: backgroundColor,
            backgroundOpacity: backgroundOpacity,
            sampleRect: sampleRect
        )
        // Status item text sits directly on the menu bar, with no panel fill
        // behind it, so auto mode resolves it from the wallpaper alone.
        // Sampling fallback (probe unavailable) needs primary screen bar
        // height, not panel screen height (notch vs external differ).
        let statusBarHeight = NSScreen.screens.first.map { MenuBarGeometry.height(for: $0) } ?? barHeight
        let statusTextColor = textColorMode == .automatic
            ? AutoTextColor.resolvedColor(
                mode: .automatic,
                customHex: "",
                // Status item lives in the primary menu bar (same bar as
                // the appearance probe), whatever screen the panel is on.
                screen: NSScreen.screens.first,
                barHeight: statusBarHeight,
                background: .transparent,
                backgroundColor: nil,
                backgroundOpacity: 1
            )
            : textColor

        let positionScreen = panel.screen ?? screen
        let keyParts: [String] = [
            info.app, info.title, String(info.pid), String(info.fullscreen),
            "\(menuBar.endX)", "\(menuBar.anchor.x)", "\(menuBar.anchor.y)", String(describing: screen.frame),
            String(menuOpen), String(coverHidden),
            PanelPosition.current(notched: true, defaults: defaults).rawValue,
            PanelPosition.current(notched: false, defaults: defaults).rawValue,
            PanelPositionStore.displayKey(screen),
            PanelPositionStore.savedPosition(for: positionScreen).map { "\($0.x),\($0.y)" } ?? "",
            Pref.renderKey(defaults: defaults), textColor.hexRGB, statusTextColor.hexRGB,
            MTIconAppearanceSignature(),
        ]
        let key = keyParts.joined(separator: "\u{1}")

        guard key != lastRenderKey || !panel.isVisible || panel.alphaValue < 1 else { return }
        lastRenderKey = key
        currentInfo = info

        let showPanel = defaults.bool(forKey: Pref.showPanel)
        let showStatusItem = defaults.bool(forKey: Pref.showStatusItem)

        let fontSize = CGFloat(defaults.double(forKey: Pref.fontSize))
        let fontFamily = defaults.string(forKey: Pref.fontFamily) ?? ""
        let fontTraits = defaults.integer(forKey: Pref.fontTraits)
        let iconStyle = IconStyle(rawValue: defaults.string(forKey: Pref.iconStyle) ?? "") ?? .appFont
        let iconSizeLinked = defaults.bool(forKey: Pref.iconSizeLinked)
        let customIconSize = CGFloat(defaults.double(forKey: Pref.iconSize))
        let padding = CGFloat(defaults.double(forKey: Pref.padding))
        let paddingLinked = defaults.bool(forKey: Pref.paddingLinked)
        let paddingLeft = paddingLinked ? padding : CGFloat(defaults.double(forKey: Pref.paddingLeft))
        let paddingRight = paddingLinked ? padding : CGFloat(defaults.double(forKey: Pref.paddingRight))
        let paddingTop = paddingLinked ? padding : CGFloat(defaults.double(forKey: Pref.paddingTop))
        let paddingBottom = paddingLinked ? padding : CGFloat(defaults.double(forKey: Pref.paddingBottom))
        let letterSpacing = CGFloat(defaults.double(forKey: Pref.letterSpacing))
        let wordSpacing = CGFloat(defaults.double(forKey: Pref.wordSpacing))
        let gap = CGFloat(defaults.double(forKey: Pref.gap))
        let inset = CGFloat(defaults.double(forKey: Pref.leftInset))
        let maxWidth = CGFloat(defaults.double(forKey: Pref.maxWidth))
        let truncation = TruncationStyle(rawValue: defaults.string(forKey: Pref.truncationStyle) ?? "") ?? .end
        let cornerRadius = CGFloat(defaults.double(forKey: Pref.backgroundCornerRadius))
        let backgroundInsetY = CGFloat(defaults.double(forKey: Pref.backgroundInsetY))
        let scrolling = defaults.bool(forKey: Pref.scrollTitles)
        let scrollSpeed = CGFloat(defaults.double(forKey: Pref.scrollSpeed))

        let browserContext = defaults.bool(forKey: Pref.stripBrowserNames)
            ? BrowserDetector.context(
                appName: info.app,
                pid: info.pid,
                customSuffixesText: defaults.string(forKey: Pref.customBrowserSuffixes) ?? ""
            )
            : nil
        let cleanedTitle = TitleCleaner.clean(
            info.title,
            stripBrowserNames: defaults.bool(forKey: Pref.stripBrowserNames),
            context: browserContext
        )
        let title = scrolling
            ? cleanedTitle
            : TitleCleaner.truncate(cleanedTitle, maxLength: defaults.integer(forKey: Pref.maxLength), style: truncation)

        let menuX = max(menuBar.endX + gap + inset, screen.frame.minX + 2)
        let notch = MenuBarGeometry.notchBounds(for: screen)
        let position = PanelPosition.current(notched: notch != nil, defaults: defaults)
        let customPosition = position == .custom
        let lockPosition = defaults.bool(forKey: Pref.lockPosition)
        let obstructionX: CGFloat?
        switch position {
        case .menus:
            obstructionX = MenuBarGeometry.leftmostObstructionX(
                screen: screen,
                barHeight: barHeight,
                afterX: menuX,
                excludingPid: ProcessInfo.processInfo.processIdentifier
            )
        case .notchRight:
            obstructionX = MenuBarGeometry.leftmostObstructionX(
                screen: screen,
                barHeight: barHeight,
                afterX: (notch?.right ?? menuX) + gap,
                excludingPid: ProcessInfo.processInfo.processIdentifier
            )
        case .center:
            obstructionX = MenuBarGeometry.leftmostObstructionX(
                screen: screen,
                barHeight: barHeight,
                afterX: screen.frame.midX,
                excludingPid: ProcessInfo.processInfo.processIdentifier
            )
        case .notchLeft, .custom:
            obstructionX = nil
        }
        guard let placement = TitlePlacement.place(
            position: position,
            screen: screen.frame,
            menuEndX: menuBar.endX,
            notch: notch,
            gap: gap,
            inset: inset,
            maximumWidth: maxWidth,
            obstructionX: obstructionX
        ) else {
            renderedForFrontApp = false
            hide()
            return
        }
        let cap = placement.maximumWidth

        func makeContent(_ size: CGFloat, _ family: String, _ traits: Int, _ style: IconStyle, color: NSColor) -> BarContent {
            let font = FontResolver.font(family: family, size: size, traits: traits)
            let iconSize = iconSizeLinked ? size : customIconSize
            var glyph: NSAttributedString?
            var icon: NSImage?
            switch style {
            case .none:
                break
            case .appFont:
                if let character = AppIconFont.shared.glyph(for: info.app) {
                    let iconFont = AppIconFont.shared.font(size: iconSize) ?? font
                    glyph = NSAttributedString(
                        string: character,
                        attributes: [.font: iconFont, .foregroundColor: color]
                    )
                }
            case .native:
                icon = cachedIcon(for: info.pid) ?? Self.placeholderIcon
            }
            return BarContent(
                title: title,
                font: font,
                color: color,
                icon: icon,
                glyph: glyph,
                iconSize: iconSize,
                paddingLeft: paddingLeft,
                paddingRight: paddingRight,
                paddingTop: paddingTop,
                paddingBottom: paddingBottom,
                spacing: 5,
                letterSpacing: letterSpacing,
                wordSpacing: wordSpacing,
                truncation: truncation,
                scrolling: scrolling,
                scrollSpeed: scrollSpeed,
                background: background,
                backgroundColor: backgroundColor,
                backgroundOpacity: backgroundOpacity,
                cornerRadius: cornerRadius,
                backgroundInsetY: backgroundInsetY
            )
        }

        let titleContent = makeContent(fontSize, fontFamily, fontTraits, iconStyle, color: textColor)
        var size = fontSize
        var content = titleContent
        view.content = content
        var natural = view.naturalWidth(forHeight: barHeight)

        if defaults.bool(forKey: Pref.autoScale) {
            let minimum = max(8, fontSize * 0.6)
            while natural > cap && size > minimum + 0.001 {
                size = max(minimum, size - 0.5)
                content = makeContent(size, fontFamily, fontTraits, iconStyle, color: textColor)
                view.content = content
                natural = view.naturalWidth(forHeight: barHeight)
            }
        }

        var statusContent: BarContent?
        if showStatusItem {
            if defaults.bool(forKey: Pref.statusItemMirrorsTitle) {
                statusContent = makeContent(fontSize, fontFamily, fontTraits, iconStyle, color: statusTextColor)
            } else {
                let statusStyle = IconStyle(
                    rawValue: defaults.string(forKey: Pref.statusItemIconStyle) ?? ""
                ) ?? .appFont
                statusContent = makeContent(
                    CGFloat(defaults.double(forKey: Pref.statusItemFontSize)),
                    defaults.string(forKey: Pref.statusItemFontFamily) ?? "",
                    defaults.integer(forKey: Pref.statusItemFontTraits),
                    statusStyle,
                    color: statusTextColor
                )
            }
        }
        statusItem.update(statusContent)
        // Content now matches the front app, so a later reveal can show it.
        renderedForFrontApp = true
        guard showPanel, !menuOpen, !coverHidden else {
            hide()
            return
        }
        if cover.isHiding {
            // Grace pending: leave the panel as it is and keep the hide queued.
            cover.armPendingHide()
            return
        }
        if view.isDragging { return }

        view.isDraggable = customPosition && !lockPosition
        let width = min(natural, cap)

        let frame: NSRect
        if customPosition {
            var origin: NSPoint
            // The panel may have been dragged to another display, so prefer the
            // position saved for the display it is on now.
            if let saved = PanelPositionStore.savedPosition(for: positionScreen) ?? PanelPositionStore.savedPosition(for: screen) {
                origin = saved
            } else {
                origin = NSPoint(x: menuX, y: screen.frame.maxY - barHeight)
                PanelPositionStore.save(origin: origin, screen: screen)
            }
            let target = NSScreen.screens.first { $0.frame.contains(origin) } ?? screen
            origin.x = min(max(origin.x, target.frame.minX), target.frame.maxX - width)
            origin.y = min(max(origin.y, target.frame.minY), target.frame.maxY - barHeight)
            frame = NSRect(origin: origin, size: NSSize(width: width, height: barHeight))
        } else {
            frame = NSRect(
                x: placement.x(for: width),
                y: screen.frame.maxY - barHeight,
                width: width,
                height: barHeight
            )
        }

        if panel.frame != frame {
            panel.setFrame(frame, display: true)
        }
        updateGlass(
            background == .liquidGlass,
            tint: backgroundColor,
            cornerRadius: cornerRadius,
            insetY: view.backgroundInsetY(for: content, height: barHeight)
        )
        view.needsDisplay = true
        if !panel.isVisible {
            panel.alphaValue = skipNextFade ? 1 : 0
            panel.orderFrontRegardless()
            view.resumeScrolling()
        }
        skipNextFade = false
        if panel.alphaValue < 1 {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.12
                panel.animator().alphaValue = 1
            }
        }
    }

    private func updateGlass(
        _ enabled: Bool,
        tint: NSColor?,
        cornerRadius: CGFloat,
        insetY: CGFloat
    ) {
        if enabled {
            if glassHost == nil {
                if #available(macOS 26.0, *) {
                    let glass = NSGlassEffectView()
                    glass.style = .regular
                    glass.cornerRadius = cornerRadius
                    glass.frame = container.bounds
                    container.addSubview(glass)
                    glassHost = glass
                } else {
                    let blur = NSVisualEffectView()
                    blur.material = .underWindowBackground
                    blur.blendingMode = .behindWindow
                    blur.state = .active
                    blur.wantsLayer = true
                    blur.layer?.cornerRadius = cornerRadius
                    blur.layer?.masksToBounds = true
                    blur.frame = container.bounds
                    container.addSubview(blur)
                    glassHost = blur
                }
            }
            guard let glassHost else { return }

            glassHost.frame = container.bounds.insetBy(dx: 0, dy: insetY)
            if #available(macOS 26.0, *), let glass = glassHost as? NSGlassEffectView {
                glass.cornerRadius = cornerRadius
                glass.tintColor = tint
            } else if let blur = glassHost as? NSVisualEffectView {
                blur.layer?.cornerRadius = cornerRadius
            }

            if view.superview !== glassHost {
                view.frame = glassHost.bounds
                view.autoresizingMask = [.width, .height]
                if #available(macOS 26.0, *), let glass = glassHost as? NSGlassEffectView {
                    glass.contentView = view
                } else {
                    glassHost.addSubview(view)
                }
            }
            view.frame = glassHost.bounds
            glassHost.isHidden = false
        } else {
            if view.superview !== container {
                view.frame = container.bounds
                view.autoresizingMask = [.width, .height]
                container.addSubview(view)
            }
            view.frame = container.bounds
            glassHost?.isHidden = true
        }
    }

    // One hide path, so no queued cover hide can outlive it and order a fresh
    // panel back out.
    private func hide() {
        cover.cancelPendingHide()
        lastRenderKey = nil
        panel.alphaValue = 0
        view.pauseScrolling()
        if panel.isVisible {
            panel.orderOut(nil)
        }
    }

    private func clickAction(button: Int) -> ClickAction {
        let key: String
        switch button {
        case 0: key = Pref.leftClickAction
        case 1: key = Pref.rightClickAction
        case 2: key = Pref.middleClickAction
        default: return .none
        }
        return ClickAction(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .none
    }

    private func performClick(button: Int, panelPoint: NSPoint = .zero) {
        perform(clickAction(button: button), point: panelPoint, target: view)
    }

    private func performStatusClick(button: Int) {
        let defaults = UserDefaults.standard
        let action: ClickAction
        if defaults.bool(forKey: Pref.statusItemMirrorsClicks) {
            action = clickAction(button: button)
        } else {
            let key: String
            switch button {
            case 0: key = Pref.statusItemLeftClickAction
            case 1: key = Pref.statusItemRightClickAction
            case 2: key = Pref.statusItemMiddleClickAction
            default: return
            }
            action = ClickAction(rawValue: defaults.string(forKey: key) ?? "") ?? .none
        }
        perform(action, point: statusItem.menuPoint, target: statusItem.anchorView)
    }

    private func perform(_ action: ClickAction, point: NSPoint, target: NSView?) {
        switch action {
        case .none:
            return
        case .openSettings:
            SettingsWindow.shared.show()
        case .showMenu:
            if let target {
                showMenu(at: point, in: target)
            }
        case .focusApp:
            frontApp?.activate()
        case .hideApp:
            frontApp?.hide()
        case .minimizeApp:
            minimizeCurrentWindow()
        case .quitApp:
            frontApp?.terminate()
        }
    }

    private var frontApp: NSRunningApplication? {
        currentInfo.flatMap { NSRunningApplication(processIdentifier: $0.pid) }
    }

    private func minimizeCurrentWindow() {
        guard let pid = currentInfo?.pid else { return }
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.25)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &value) == .success,
              let value,
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return }
        AXUIElementSetAttributeValue(
            value as! AXUIElement,
            kAXMinimizedAttribute as CFString,
            kCFBooleanTrue
        )
    }

    private func showMenu(at point: NSPoint, in target: NSView) {
        let menu = NSMenu()

        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: "")
        settings.target = self
        menu.addItem(settings)

        let refresh = NSMenuItem(title: "Refresh", action: #selector(refresh), keyEquivalent: "")
        refresh.target = self
        menu.addItem(refresh)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Quit MenuTitle", action: #selector(quit), keyEquivalent: "")
        quit.target = self
        menu.addItem(quit)

        let previous = NSWorkspace.shared.frontmostApplication
        menu.popUp(positioning: nil, at: point, in: target)
        if let previous, previous.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previous.activate()
        }
    }

    @objc private func openSettings() {
        SettingsWindow.shared.show()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
