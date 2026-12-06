import AppKit
import SwiftUI

struct SwitcherView: View {
    @ObservedObject var model: SwitcherModel
    var onHover: (Int) -> Void
    var onClick: (Int) -> Void
    var openSettings: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            if model.items.isEmpty {
                Text("Нет открытых окон")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
            } else {
                grid
            }
            Divider()
            footer
        }
        .frame(width: model.panelWidth)
        .panelChrome()
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(model.selectedItem?.title ?? "Окна")
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 12)
            if let item = model.selectedItem, item.title != item.appName {
                Text(item.appName)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 4)
    }

    private var grid: some View {
        VStack(spacing: SwitcherModel.spacing) {
            ForEach(model.rows, id: \.self) { row in
                HStack(spacing: SwitcherModel.spacing) {
                    ForEach(row, id: \.self) { index in
                        let item = model.items[index]
                        TileView(item: item,
                                 thumbnail: item.windowID.flatMap { model.thumbnails[$0] },
                                 isSelected: index == model.selectedIndex,
                                 width: model.tileWidth)
                            .contentShape(Rectangle())
                            .onContinuousHover { phase in
                                if case .active = phase, index != model.selectedIndex { onHover(index) }
                            }
                            .onTapGesture { onClick(index) }
                    }
                }
            }
        }
        .padding(.horizontal, SwitcherModel.gridPadding)
        .padding(.top, 6)
        .padding(.bottom, 10)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Text("⌘⇥").font(.system(size: 11)).foregroundStyle(.tertiary)
            Spacer(minLength: 0)
            if model.panelWidth >= 460 {
                KeyHint(key: "W", label: "закрыть")
                KeyHint(key: "M", label: "свернуть")
                KeyHint(key: "H", label: "скрыть")
                KeyHint(key: "Q", label: "выйти")
                Spacer(minLength: 0)
            }
            IconButton(systemName: "gearshape", help: "Настройки", action: openSettings)
        }
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .padding(.vertical, 6)
    }
}

private struct TileView: View {
    let item: SwitcherItem
    let thumbnail: NSImage?
    let isSelected: Bool
    let width: CGFloat
    @State private var hovering = false

    private var previewWidth: CGFloat { width - 16 }
    private var previewHeight: CGFloat { SwitcherModel.thumbnailHeight(tileWidth: width) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            preview
                .frame(width: previewWidth, height: previewHeight)
            HStack(spacing: 6) {
                appIcon(size: 16)
                Text(item.title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
            }
            HStack(spacing: 5) {
                Text(item.title == item.appName ? "" : item.appName)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let badge = item.badge { Badge(text: badge) }
            }
            .frame(height: 14)
        }
        .padding(8)
        .frame(width: width)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(hovering ? 0.05 : 0))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor.opacity(0.85) : .clear, lineWidth: 1.5)
        )
        .onHover { hovering = $0 }
    }

    @ViewBuilder
    private var preview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(0.05))
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                    .padding(4)
                    .opacity(item.isMinimized || item.isAppHidden ? 0.55 : 1)
                    .overlay(alignment: .bottomTrailing) {
                        appIcon(size: 30).shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                    }
            } else {
                appIcon(size: min(64, previewHeight * 0.55))
                    .opacity(item.isWindowless ? 0.85 : 1)
            }
        }
    }

    @ViewBuilder
    private func appIcon(size: CGFloat) -> some View {
        if let icon = item.appIcon {
            Image(nsImage: icon).resizable().interpolation(.high).frame(width: size, height: size)
        } else {
            RoundedRectangle(cornerRadius: size * 0.22).fill(Color.primary.opacity(0.08))
                .overlay(Image(systemName: "app").foregroundStyle(.secondary))
                .frame(width: size, height: size)
        }
    }
}
