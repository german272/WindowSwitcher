import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: SwitcherController!
    private var settings: SettingsWindowController!
    private var statusItem: NSStatusItem!
    private var trustTimer: Timer?
    private var signalSources: [DispatchSourceSignal] = []
    private var nativeSwitcherEnabled: Bool?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Prefs.registerDefaults()
        if CommandLine.arguments.contains("--snapshot") {
            DebugSnapshot.run()
            return
        }
        controller = SwitcherController()
        settings = SettingsWindowController()
        Recency.shared.start()

        let args = CommandLine.arguments
        // Debug: `--demo-focus <windowID> out.txt` focuses a window the way a ⌘⇥ commit does.
        if let i = args.firstIndex(of: "--demo-focus"), args.indices.contains(i + 2),
           let wid = CGWindowID(args[i + 1]) {
            let out = URL(fileURLWithPath: args[i + 2])
            guard let item = WindowList.load().first(where: { $0.windowID == wid }) else {
                try? "not in list".write(to: out, atomically: true, encoding: .utf8)
                exit(1)
            }
            let started = Date()
            WindowActions.focus(item)
            let took = Date().timeIntervalSince(started)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                let front = NSWorkspace.shared.frontmostApplication
                let text = "target: \(item.appName) \(wid) focus took \(Int(took * 1000))ms\nfront: \(front?.localizedName ?? "-")\nspaces: \(SkyLight.currentSpaces())\n"
                try? text.write(to: out, atomically: true, encoding: .utf8)
                exit(0)
            }
            return
        }

        // Debug: `--demo-show out.png` runs the real switcher (no key interception), dumps it, quits.
        if let i = args.firstIndex(of: "--demo-show"), args.indices.contains(i + 1) {
            let out = URL(fileURLWithPath: args[i + 1])
            controller.showSticky()
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [controller] in
                controller?.debugDump(to: out)
                exit(0)
            }
            return
        }
        controller.onOpenSettings = { [weak self] in self?.settings.show() }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "macwindow.on.rectangle", accessibilityDescription: "Переключатель окон")
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        LoginItem.enableOnce()
        installRestoreHandlers()
        KeyboardTap.shared.handler = { [weak self] type, event in
            self?.controller.handle(type: type, event: event) ?? false
        }
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) {
            [weak self] _ in self?.updateInterception()
        }

        let firstLaunch = !UserDefaults.standard.bool(forKey: "didLaunchBefore")
        UserDefaults.standard.set(true, forKey: "didLaunchBefore")
        if firstLaunch {
            Permissions.requestAccessibility()
            settings.show()
        }
        updateInterception()
        if !KeyboardTap.shared.isActive {
            // Pick up Accessibility access as soon as the user grants it.
            trustTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
                guard KeyboardTap.shared.start() else { return }
                timer.invalidate()
                self?.updateInterception()
            }
        }
    }

    /// The system ⌘⇥ is switched off only while our tap is live and the user wants the replacement.
    private func updateInterception() {
        let takeOver = KeyboardTap.shared.start() && Prefs.replaceCommandTab
        guard nativeSwitcherEnabled != !takeOver else { return }
        nativeSwitcherEnabled = !takeOver
        SkyLight.setNativeSwitcherEnabled(!takeOver)
    }

    /// Whatever happens to this process, the user must get their ⌘⇥ back.
    private func installRestoreHandlers() {
        SkyLight.setNativeSwitcherEnabled(true) // also warms up the symbol lookup before any signal handler needs it
        atexit { SkyLight.setNativeSwitcherEnabled(true) }
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { exit(0) }
            source.resume()
            signalSources.append(source)
        }
        for sig in [SIGSEGV, SIGBUS, SIGILL, SIGABRT, SIGTRAP, SIGFPE] {
            signal(sig) { s in
                SkyLight.setNativeSwitcherEnabled(true)
                signal(s, SIG_DFL)
                raise(s)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        SkyLight.setNativeSwitcherEnabled(true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settings.show()
        return false
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            let menu = NSMenu()
            menu.addItem(withTitle: "Показать окна", action: #selector(showSwitcher), keyEquivalent: "").target = self
            menu.addItem(withTitle: "Настройки…", action: #selector(openSettings), keyEquivalent: ",").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "Выйти", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            statusItem.menu = menu
            sender.performClick(nil)
            statusItem.menu = nil
            return
        }
        guard let window = sender.window else { return }
        controller.toggleFromStatusItem(window.convertToScreen(sender.convert(sender.bounds, to: nil)))
    }

    @objc private func showSwitcher() {
        guard let button = statusItem.button, let window = button.window else { return }
        controller.toggleFromStatusItem(window.convertToScreen(button.convert(button.bounds, to: nil)))
    }

    @objc private func openSettings() { settings.show() }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
