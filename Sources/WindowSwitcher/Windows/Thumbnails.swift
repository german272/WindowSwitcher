import AppKit
import ScreenCaptureKit

/// Captures window previews with ScreenCaptureKit and keeps the last good one per window,
/// so minimized windows and windows on other Spaces still show something sensible.
/// State is only touched on the main thread; captures run off it.
final class ThumbnailStore: @unchecked Sendable {
    private(set) var images: [CGWindowID: NSImage] = [:]
    private var generation = 0

    /// Calls `onUpdate` on the main thread each time a fresh preview arrives.
    func refresh(_ items: [SwitcherItem], pixelWidth: CGFloat, onUpdate: @escaping (CGWindowID, NSImage) -> Void) {
        guard CGPreflightScreenCaptureAccess() else { return }
        // Minimized/hidden windows can't be captured meaningfully: keep the cached shot if any.
        let wanted = items.filter { item in
            guard let id = item.windowID else { return false }
            return !(item.isMinimized || item.isAppHidden) || images[id] == nil
        }.compactMap(\.windowID)
        guard !wanted.isEmpty else { return }

        generation += 1
        let gen = generation
        Task.detached(priority: .userInitiated) { [self] in
            let deliver: (CGWindowID, CGImage) async -> Void = { id, image in
                let ns = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
                await MainActor.run {
                    self.images[id] = ns
                    if gen == self.generation { onUpdate(id, ns) }
                }
            }

            // ScreenCaptureKit first: sharp, scaled by the window server.
            var captured = Set<CGWindowID>()
            if let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) {
                let wantedSet = Set(wanted)
                let windows = content.windows.filter { wantedSet.contains($0.windowID) }
                await withTaskGroup(of: (CGWindowID, CGImage)?.self) { group in
                    for window in windows {
                        group.addTask { await Self.capture(window, pixelWidth: pixelWidth).map { (window.windowID, $0) } }
                    }
                    for await result in group {
                        guard let (id, image) = result else { continue }
                        captured.insert(id)
                        await deliver(id, image)
                    }
                }
            }

            // ScreenCaptureKit can't see windows on other Spaces / full-screen apps: ask the window server.
            let missing = wanted.filter { !captured.contains($0) }
            for id in missing {
                if let image = SkyLight.captureWindow(id) { await deliver(id, image) }
            }
            Log.main.notice("thumbnails: \(captured.count) via SCK, \(missing.count) fallback of \(wanted.count)")
        }
    }

    func prune(keeping ids: Set<CGWindowID>) {
        images = images.filter { ids.contains($0.key) }
    }

    private static func capture(_ window: SCWindow, pixelWidth: CGFloat) async -> CGImage? {
        let frame = window.frame
        guard frame.width > 1, frame.height > 1 else { return nil }
        let width = min(pixelWidth, frame.width * 2)
        let config = SCStreamConfiguration()
        config.width = Int(width)
        config.height = Int(width * frame.height / frame.width)
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        let filter = SCContentFilter(desktopIndependentWindow: window)
        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }
}
