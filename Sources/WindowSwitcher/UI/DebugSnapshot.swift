import AppKit
import SwiftUI

/// `WindowSwitcher --snapshot <out.png> [--light]`
/// Builds the real window list, renders the switcher panel off-screen and prints what it found, then quits.
enum DebugSnapshot {
    static func run() {
        let args = CommandLine.arguments
        let out = args.firstIndex(of: "--snapshot").flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil }
            ?? "/tmp/windowswitcher-snapshot.png"
        let model = SwitcherModel()
        let store = ThumbnailStore()
        let screen = NSScreen.main ?? NSScreen.screens[0]

        let items = WindowList.load()
        model.setItems(items, thumbnails: [:], screen: screen.visibleFrame)
        model.selectedIndex = min(1, max(items.count - 1, 0))
        print("accessibility: \(Permissions.accessibility)  screenRecording: \(Permissions.screenRecording)")
        print("skylight focus: \(SkyLight.canFocusWindows)  native ⌘⇥ toggle: \(SkyLight.canToggleNativeSwitcher)")
        print("layout: \(model.columns) columns, tile \(Int(model.tileWidth))pt")
        for item in items {
            print("\(item.id)\t\(item.appName)\t\(item.title)\t\(item.badge ?? "")")
        }
        store.refresh(items, pixelWidth: model.tileWidth * 2) { id, image in model.thumbnails[id] = image }

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            print("thumbnails: \(model.thumbnails.count)")
            let view = NSHostingView(rootView: SwitcherView(model: model, onHover: { _ in }, onClick: { _ in },
                                                            openSettings: {}))
            let size = view.fittingSize
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless,
                                  backing: .buffered, defer: false)
            window.contentView = view
            window.appearance = NSAppearance(named: args.contains("--light") ? .aqua : .darkAqua)
            view.frame = NSRect(origin: .zero, size: size)
            view.layoutSubtreeIfNeeded()
            if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
                print("snapshot: \(out)")
            }
            exit(0)
        }
    }
}
