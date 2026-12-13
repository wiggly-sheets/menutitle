import SwiftUI

/// Title line with its help marker beside it.
struct SettingsHelpLabel: View {
    let title: String
    let help: String?

    init(_ title: String, help: String? = nil) {
        self.title = title
        self.help = help
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
            if let help {
                SettingsHelpBadge(text: help)
            }
        }
    }
}

/// Small info marker: hover shows the tooltip, a click pins the text.
struct SettingsHelpBadge: View {
    let text: String
    @State private var isShowingPopover = false

    var body: some View {
        Button { isShowingPopover.toggle() } label: {
            Image(systemName: "info.circle")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isShowingPopover, arrowEdge: .bottom) {
            Text(text)
                .font(.callout)
                .padding(12)
                .frame(maxWidth: 280, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .help(text)
        .accessibilityLabel(text)
    }
}
