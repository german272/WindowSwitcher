import AppKit
import Combine

final class SwitcherModel: ObservableObject {
    @Published private(set) var items: [SwitcherItem] = []
    @Published var selectedIndex = 0
    @Published var thumbnails: [CGWindowID: NSImage] = [:]
    @Published private(set) var columns = 1
    @Published private(set) var tileWidth: CGFloat = PreviewSize.medium.tileWidth

    static let spacing: CGFloat = 8
    static let gridPadding: CGFloat = 10
    static let thumbnailAspect: CGFloat = 0.62
    static let minPanelWidth: CGFloat = 340
    /// Header + footer + paddings around the grid.
    static let chromeHeight: CGFloat = 96

    var selectedItem: SwitcherItem? { items.indices.contains(selectedIndex) ? items[selectedIndex] : nil }

    var panelWidth: CGFloat {
        let cols = CGFloat(max(columns, 1))
        return max(cols * tileWidth + (cols - 1) * Self.spacing + 2 * Self.gridPadding, Self.minPanelWidth)
    }

    var rows: [[Int]] {
        stride(from: 0, to: items.count, by: max(columns, 1)).map { Array($0..<min($0 + max(columns, 1), items.count)) }
    }

    static func thumbnailHeight(tileWidth: CGFloat) -> CGFloat { (tileWidth - 16) * thumbnailAspect }
    static func tileHeight(_ width: CGFloat) -> CGFloat { thumbnailHeight(tileWidth: width) + 56 }

    func setItems(_ newItems: [SwitcherItem], thumbnails cached: [CGWindowID: NSImage], screen: NSRect) {
        let keepID = selectedItem?.id
        thumbnails = cached
        items = newItems
        layout(in: screen)
        if let keepID, let index = newItems.firstIndex(where: { $0.id == keepID }) {
            selectedIndex = index
        } else {
            selectedIndex = min(selectedIndex, max(newItems.count - 1, 0))
        }
    }

    /// Picks the tile size and column count so the whole grid fits on `screen`.
    private func layout(in screen: NSRect) {
        let count = max(items.count, 1)
        let maxWidth = screen.width * 0.9 - 2 * Self.gridPadding
        let maxHeight = screen.height * 0.85 - Self.chromeHeight
        var width = Prefs.previewSize.tileWidth
        while true {
            let cols = max(1, min(count, Int((maxWidth + Self.spacing) / (width + Self.spacing))))
            let rowCount = (count + cols - 1) / cols
            let height = CGFloat(rowCount) * (Self.tileHeight(width) + Self.spacing)
            if height <= maxHeight || width <= 112 {
                columns = cols
                tileWidth = width
                return
            }
            width -= 12
        }
    }

    func move(_ delta: Int) {
        let n = items.count
        guard n > 0 else { return }
        selectedIndex = ((selectedIndex + delta) % n + n) % n
    }

    func moveRow(_ delta: Int) {
        let target = selectedIndex + delta * columns
        if items.indices.contains(target) {
            selectedIndex = target
        } else if delta > 0, selectedIndex / columns < (items.count - 1) / columns {
            selectedIndex = items.count - 1 // shorter last row
        }
    }
}
