import AppKit
import SwiftUI

/// A button that opens the shared color panel and writes the chosen color
/// as hex back to the given binding.
///
/// Replaces SwiftUI's ColorPicker: its panel changes never reached the
/// hex-string binding underneath it, so the title color stayed stuck on
/// the registered default no matter what was picked.
struct ColorPanelButton: NSViewRepresentable {
    @Binding var hex: String
    var fallback: NSColor

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(
            title: "Choose…",
            target: context.coordinator,
            action: #selector(Coordinator.open(_:))
        )
        button.bezelStyle = .rounded
        button.controlSize = .small
        return button
    }

    func updateNSView(_ nsView: NSButton, context: Context) {
        context.coordinator.parent = self
    }

    static func dismantleNSView(_ nsView: NSButton, coordinator: Coordinator) {
        if Coordinator.active === coordinator {
            Coordinator.active = nil
        }
    }

    final class Coordinator: NSObject {
        /// The coordinator that opened the shared panel. Every button
        /// observes the panel, so only the active one may write its hex;
        /// the panel itself has no target/action of its own.
        static weak var active: Coordinator?

        var parent: ColorPanelButton

        init(_ parent: ColorPanelButton) {
            self.parent = parent
            super.init()
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(colorDidChange(_:)),
                name: NSColorPanel.colorDidChangeNotification,
                object: NSColorPanel.shared
            )
        }

        deinit {
            NotificationCenter.default.removeObserver(self)
        }

        @objc func open(_ sender: Any?) {
            let panel = NSColorPanel.shared
            panel.showsAlpha = false
            panel.color = NSColor(hex: parent.hex) ?? parent.fallback
            Self.active = self
            panel.makeKeyAndOrderFront(sender)
        }

        @objc private func colorDidChange(_ notification: Notification) {
            guard Self.active === self else { return }
            parent.hex = NSColorPanel.shared.color.hexRGB
        }
    }
}
