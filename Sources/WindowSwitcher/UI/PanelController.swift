import AppKit
import SwiftUI

enum PanelAnchor {
    case center
    case statusItem(NSRect)
}

final class SwitcherPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Floating, non-activating panel: the app you're switching from keeps focus until you pick a window.
final class SwitcherPanelController: NSObject {
    private let model: SwitcherModel
    private let panel: SwitcherPanel
    private let hosting: NSHostingController<AnyView>
    private var sizeObservation: NSKeyValueObservation?
    private var keyMonitor: Any?
    private var clickMonitor: Any?
    private var anchor: PanelAnchor = .center
    private var screen: NSScreen?
    private var shownAt = Date.distantPast
    private var mouseAtShow = NSPoint.zero
    private var visible = false

    var onHover: ((Int) -> Void)?
    var onClick: ((Int) -> Void)?
    var onOpenSettings: (() -> Void)?
    var onOutsideClick: (() -> Void)?
    var onKeyDown: ((NSEvent) -> Bool)?

    init(model: SwitcherModel) {
        self.model = model
        panel = SwitcherPanel(contentRect: NSRect(x: 0, y: 0, width: 400, height: 240),
                              styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
                              backing: .buffered, defer: false)
        hosting = NSHostingController(rootView: AnyView(EmptyView()))
        super.init()

        hosting.rootView = AnyView(SwitcherView(
            model: model,
            onHover: { [weak self] index in self?.hover(index) },
            onClick: { [weak self] index in self?.onClick?(index) },
            openSettings: { [weak self] in self?.onOpenSettings?() }
        ))
        hosting.sizingOptions = [.preferredContentSize]

        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.contentViewController = hosting

        sizeObservation = hosting.observe(\.preferredContentSize, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async { self?.refit() }
        }
    }

    func screen(for anchor: PanelAnchor) -> NSScreen {
        let point: NSPoint
        switch anchor {
        case .center: point = NSEvent.mouseLocation
        case .statusItem(let rect): point = NSPoint(x: rect.midX, y: rect.midY)
        }
        return NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    func show(anchor: PanelAnchor, screen: NSScreen, makeKey: Bool) {
        self.anchor = anchor
        self.screen = screen
        visible = true
        shownAt = Date()
        mouseAtShow = NSEvent.mouseLocation

        hosting.view.layoutSubtreeIfNeeded()
        let size = hosting.view.fittingSize
        panel.setFrame(frame(for: size), display: true)
        panel.alphaValue = 0
        if makeKey { panel.makeKeyAndOrderFront(nil) } else { panel.orderFrontRegardless() }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.08
            panel.animator().alphaValue = 1
        }
        installMonitors()
    }

    func hide() {
        guard visible else { return }
        visible = false
        removeMonitors()
        // Hide instantly: the window being focused next must not end up behind a fading panel.
        panel.orderOut(nil)
    }

    func refit() {
        guard visible else { return }
        let size = hosting.view.fittingSize
        guard abs(size.height - panel.frame.height) > 0.5 || abs(size.width - panel.frame.width) > 0.5 else { return }
        panel.setFrame(frame(for: size), display: true)
        panel.invalidateShadow()
    }

    /// Debug: renders what the panel currently shows.
    func renderPNG(to url: URL) {
        let view = hosting.view
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    private func frame(for size: NSSize) -> NSRect {
        let visibleFrame = (screen ?? NSScreen.main)?.visibleFrame ?? .zero
        switch anchor {
        case .center:
            return NSRect(x: (visibleFrame.midX - size.width / 2).rounded(),
                          y: (visibleFrame.midY - size.height / 2).rounded(),
                          width: size.width, height: size.height)
        case .statusItem(let rect):
            var x = rect.midX - size.width / 2
            x = min(max(x, visibleFrame.minX + 8), visibleFrame.maxX - size.width - 8)
            return NSRect(x: x, y: rect.minY - 6 - size.height, width: size.width, height: size.height)
        }
    }

    /// Hover selects only after the mouse actually moved: a cursor that happens to rest
    /// where the panel appears must not steal the selection.
    private func hover(_ index: Int) {
        let mouse = NSEvent.mouseLocation
        guard hypot(mouse.x - mouseAtShow.x, mouse.y - mouseAtShow.y) > 3 else { return }
        onHover?(index)
    }

    private func installMonitors() {
        removeMonitors()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.onKeyDown?(event) == true ? nil : event
        }
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.onOutsideClick?()
        }
    }

    private func removeMonitors() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        keyMonitor = nil
        clickMonitor = nil
    }
}
