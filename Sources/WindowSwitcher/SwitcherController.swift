import AppKit
import Carbon.HIToolbox

/// Drives one switcher session: ⌘⇥ opens it, more ⌘⇥ / arrows move, releasing ⌘ switches.
final class SwitcherController {
    let model = SwitcherModel()
    private let thumbnails = ThumbnailStore()
    private lazy var panel: SwitcherPanelController = {
        let panel = SwitcherPanelController(model: model)
        panel.onHover = { [weak self] index in self?.model.selectedIndex = index }
        panel.onClick = { [weak self] index in
            self?.model.selectedIndex = index
            self?.commit()
        }
        panel.onOpenSettings = { [weak self] in
            self?.cancel()
            self?.onOpenSettings?()
        }
        panel.onOutsideClick = { [weak self] in self?.cancel() }
        panel.onKeyDown = { [weak self] event in
            // Only used when the event tap isn't running (no Accessibility access).
            guard let self, !KeyboardTap.shared.isActive, let cg = event.cgEvent else { return false }
            return self.handle(type: .keyDown, event: cg)
        }
        return panel
    }()

    var onOpenSettings: (() -> Void)?

    private(set) var isActive = false
    /// Opened with ⌘⇥: releasing ⌘ switches. Otherwise (menu bar click) it stays until Return/Esc/click.
    private var holding = false
    private var loaded = false
    private var pendingMoves = 0
    private var commitWhenLoaded = false
    private var reverseStart = false
    private var anchor: PanelAnchor = .center
    private var showWork: DispatchWorkItem?

    // MARK: - Session

    func toggleFromStatusItem(_ rect: NSRect) {
        if isActive { cancel(); return }
        begin(holding: false, reverse: false, anchor: .statusItem(rect))
    }

    func showSticky() {
        if isActive { return }
        begin(holding: false, reverse: false, anchor: .center)
    }

    private func begin(holding: Bool, reverse: Bool, anchor: PanelAnchor) {
        isActive = true
        self.holding = holding
        self.anchor = anchor
        loaded = false
        pendingMoves = 0
        commitWhenLoaded = false
        reverseStart = reverse
        // Leave the event tap callback right away; the window list is built on the next turn.
        DispatchQueue.main.async { [weak self] in self?.load(initial: true) }
    }

    private func load(initial: Bool) {
        guard isActive else { return }
        let items = WindowList.load()
        let screen = panel.screen(for: anchor)
        thumbnails.prune(keeping: Set(items.compactMap(\.windowID)))
        model.setItems(items, thumbnails: thumbnails.images, screen: screen.visibleFrame)

        guard initial else {
            panel.refit()
            captureThumbnails(on: screen)
            return
        }
        model.selectedIndex = initialSelection(items)
        model.move(pendingMoves)
        loaded = true
        if commitWhenLoaded { commit(); return }

        if holding && Prefs.showDelay > 0 {
            let work = DispatchWorkItem { [weak self] in self?.showPanel(on: screen) }
            showWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Prefs.showDelay, execute: work)
        } else {
            showPanel(on: screen)
        }
    }

    private func showPanel(on screen: NSScreen) {
        guard isActive else { return }
        panel.show(anchor: anchor, screen: screen, makeKey: !holding)
        captureThumbnails(on: screen)
    }

    private func captureThumbnails(on screen: NSScreen) {
        thumbnails.refresh(model.items, pixelWidth: model.tileWidth * screen.backingScaleFactor) { [weak self] id, image in
            self?.model.thumbnails[id] = image
        }
    }

    private func initialSelection(_ items: [SwitcherItem]) -> Int {
        guard !items.isEmpty else { return 0 }
        if reverseStart { return items.count - 1 }
        // Item 0 is usually the window you're in; ⌘⇥ goes to the one before it.
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if items.count > 1, items[0].pid == front, !items[0].isWindowless { return 1 }
        return 0
    }

    func commit() {
        guard isActive else { return }
        guard loaded else { commitWhenLoaded = true; return }
        let item = model.selectedItem
        dismiss()
        if let item { WindowActions.focus(item) }
    }

    func cancel() {
        guard isActive else { return }
        dismiss()
    }

    private func dismiss() {
        isActive = false
        holding = false
        showWork?.cancel()
        showWork = nil
        panel.hide()
    }

    private func move(_ delta: Int) {
        if loaded { model.move(delta) } else { pendingMoves += delta }
    }

    private func perform(_ action: (SwitcherItem) -> Void, reloadAfter delay: Double = 0.25) {
        guard loaded, let item = model.selectedItem else { return }
        action(item)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.load(initial: false) }
    }

    /// Debug: the real panel, rendered to a PNG, plus a text dump next to it.
    func debugDump(to url: URL) {
        panel.renderPNG(to: url)
        var text = "accessibility: \(Permissions.accessibility)  screenRecording: \(Permissions.screenRecording)\n"
        text += "spaces: \(SkyLight.currentSpaces())  thumbnails: \(model.thumbnails.count)/\(model.items.count)\n"
        for item in model.items {
            let thumb = item.windowID.flatMap { model.thumbnails[$0] }.map { "\(Int($0.size.width))px" } ?? "-"
            text += "\(item.id)\t\(item.appName)\t\(item.title)\t\(item.badge ?? "")\tthumb=\(thumb)\n"
        }
        text += "\n--- raw windows ---\n" + WindowList.debugDescription()
        try? text.write(to: url.appendingPathExtension("txt"), atomically: true, encoding: .utf8)
    }

    // MARK: - Keyboard

    /// Called for every key event from the tap (main thread). Returns `true` to swallow it.
    func handle(type: CGEventType, event: CGEvent) -> Bool {
        let flags = event.flags
        let command = flags.contains(.maskCommand)
        let shift = flags.contains(.maskShift)
        let otherModifiers = !flags.intersection([.maskControl, .maskAlternate]).isEmpty

        if type == .flagsChanged {
            if isActive && holding && !command { commit() }
            return false
        }
        guard type == .keyDown || type == .keyUp else { return false }
        let key = Int(event.getIntegerValueField(.keyboardEventKeycode))
        let isDown = type == .keyDown

        if key == kVK_Tab && command && !otherModifiers && (isActive || Prefs.replaceCommandTab) {
            if isDown {
                if !isActive { begin(holding: true, reverse: shift, anchor: .center) } else { move(shift ? -1 : 1) }
            }
            return true
        }
        guard isActive else { return false }
        guard isDown else { return holding || Self.navigationKeys.contains(key) }

        switch key {
        case kVK_Escape: cancel()
        case kVK_Return, kVK_ANSI_KeypadEnter: commit()
        case kVK_Tab: move(shift ? -1 : 1)
        case kVK_LeftArrow: move(-1)
        case kVK_RightArrow: move(1)
        case kVK_UpArrow: if loaded { model.moveRow(-1) }
        case kVK_DownArrow: if loaded { model.moveRow(1) }
        case kVK_ANSI_Grave where command: move(shift ? 1 : -1)
        case kVK_ANSI_W: perform(WindowActions.close)
        case kVK_ANSI_M: perform(WindowActions.toggleMinimize)
        case kVK_ANSI_H: perform(WindowActions.toggleHide)
        case kVK_ANSI_Q: perform(WindowActions.quit, reloadAfter: 0.5)
        default:
            // While ⌘ is held, stray shortcuts would hit the app underneath — swallow them.
            return holding
        }
        return true
    }

    private static let navigationKeys: Set<Int> = [
        kVK_Escape, kVK_Return, kVK_ANSI_KeypadEnter, kVK_Tab, kVK_LeftArrow, kVK_RightArrow,
        kVK_UpArrow, kVK_DownArrow, kVK_ANSI_W, kVK_ANSI_M, kVK_ANSI_H, kVK_ANSI_Q,
    ]
}
