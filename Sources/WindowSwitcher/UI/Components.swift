import AppKit
import SwiftUI

// Shared look with VolumeMixer and DropShelf: popover glass, 14pt continuous corners,
// hairline border, 26pt icon buttons with a soft hover fill, accent capsule badges.

struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

extension View {
    func panelChrome() -> some View {
        background(VisualEffectBackground())
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
            )
    }
}

struct IconButton: View {
    let systemName: String
    let help: String
    var tint: Color?
    let action: () -> Void
    @State private var hovering = false

    init(systemName: String, help: String, tint: Color? = nil, action: @escaping () -> Void) {
        self.systemName = systemName
        self.help = help
        self.tint = tint
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13))
                .frame(width: 26, height: 26)
                .foregroundStyle(tint ?? Color.secondary)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(hovering ? 0.08 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

struct Badge: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 10))
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Capsule().fill(Color.accentColor.opacity(0.15)))
            .foregroundStyle(Color.accentColor)
            .lineLimit(1)
            .fixedSize()
    }
}

/// A key cap plus what it does, for the footer.
struct KeyHint: View {
    let key: String
    let label: String
    var body: some View {
        HStack(spacing: 4) {
            Text(key)
                .font(.system(size: 10, weight: .medium).monospaced())
                .frame(minWidth: 16, minHeight: 16)
                .padding(.horizontal, 2)
                .background(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.primary.opacity(0.2), lineWidth: 0.5))
            Text(label)
        }
        .font(.system(size: 11))
        .foregroundStyle(.tertiary)
    }
}
