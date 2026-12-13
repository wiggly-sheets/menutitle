import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let bar = BarController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: Pref.defaults)
        installMainMenu()

        DispatchQueue.global(qos: .userInitiated).async {
            let available = Yabai.isAvailable()
            DispatchQueue.main.async {
                guard available else {
                    self.showYabaiAlert()
                    return
                }
                Permissions.showMissingAlertIfNeeded()
                AppFontUpdater.startBackground()
                self.bar.start()
            }
        }
    }

    /// Accessory apps show a menu bar only while active (here: while Settings
    /// is open). It carries the commands a keyboard user needs: Settings...
    /// (Command-comma) and Quit, plus responder-chain Edit and Window items
    /// for the text fields and window in Settings.
    private func installMainMenu() {
        let mainMenu = NSMenu()

        let appMenu = NSMenu(title: "MenuTitle")
        appMenu.addItem(NSMenuItem(title: "About MenuTitle",
                                   action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                                   keyEquivalent: ""))
        appMenu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings\u{2026}", action: #selector(openSettingsFromMenu), keyEquivalent: ",")
        settings.keyEquivalentModifierMask = .command
        appMenu.addItem(settings)
        appMenu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit MenuTitle", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.keyEquivalentModifierMask = .command
        appMenu.addItem(quit)
        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let editMenu = NSMenu(title: "Edit")
        for (title, selector, key) in [
            ("Undo", Selector(("undo:")), "z"),
            ("Redo", Selector(("redo:")), "Z"),
            ("Cut", Selector(("cut:")), "x"),
            ("Copy", Selector(("copy:")), "c"),
            ("Paste", Selector(("paste:")), "v"),
            ("Select All", Selector(("selectAll:")), "a"),
        ] {
            let item = NSMenuItem(title: title, action: selector, keyEquivalent: key)
            item.keyEquivalentModifierMask = title == "Redo" ? [.command, .shift] : .command
            editMenu.addItem(item)
        }
        let editItem = NSMenuItem()
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        let windowMenu = NSMenu(title: "Window")
        let minimize = NSMenuItem(title: "Minimize", action: Selector(("performMiniaturize:")), keyEquivalent: "m")
        minimize.keyEquivalentModifierMask = .command
        windowMenu.addItem(minimize)
        let close = NSMenuItem(title: "Close", action: Selector(("performClose:")), keyEquivalent: "w")
        close.keyEquivalentModifierMask = .command
        windowMenu.addItem(close)
        let windowItem = NSMenuItem()
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)

        NSApp.mainMenu = mainMenu
    }

    @objc private func openSettingsFromMenu() {
        SettingsWindow.shared.show()
    }

    private func showYabaiAlert() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "MenuTitle needs yabai"
        alert.informativeText = """
            MenuTitle reads the focused window from yabai. Install yabai with Homebrew, \
            then open MenuTitle again.
            """
        alert.addButton(withTitle: "Install yabai")
        alert.addButton(withTitle: "Quit")
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "https://github.com/koekeishiya/yabai") {
            NSWorkspace.shared.open(url)
        }
        NSApp.terminate(nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsWindow.shared.show()
        return true
    }
}
