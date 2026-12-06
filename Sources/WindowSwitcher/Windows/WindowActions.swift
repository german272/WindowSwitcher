import AppKit
import ApplicationServices

enum WindowActions {
    static func focus(_ item: SwitcherItem) {
        guard let app = NSRunningApplication(processIdentifier: item.pid) else { return }
        if app.isHidden { app.unhide() }

        guard let windowID = item.windowID else {
            activate(app, bundleURL: item.bundleURL)
            return
        }
        Recency.shared.touch(windowID)

        let element = item.axElement ?? WindowList.axElement(pid: item.pid, windowID: windowID)
        if let element, item.isMinimized {
            AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        // Brings the process forward with this exact window as key; macOS follows it to its Space.
        let focused = SkyLight.focus(pid: item.pid, windowID: windowID)
        if !focused { activate(app, bundleURL: item.bundleURL) }
        if let element {
            AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        }

        // Make sure the window really came up (macOS sometimes activates the app but stays on
        // the current Space). If not, fall back to what a Dock click does.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            let onScreen = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? [])
                .contains { ($0[kCGWindowNumber as String] as? CGWindowID) == windowID }
            guard !onScreen else { return }
            Log.main.notice("focus fallback for \(item.appName, privacy: .public) window \(windowID) (skylight: \(focused), ax: \(element != nil))")
            activate(app, bundleURL: item.bundleURL)
        }
    }

    /// Same as clicking the Dock icon: activates the app and switches to its Space
    /// (apps like Finder also open a window if they have none).
    private static func activate(_ app: NSRunningApplication, bundleURL: URL?) {
        if let bundleURL {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: bundleURL, configuration: config)
        } else {
            app.activate()
        }
    }

    static func close(_ item: SwitcherItem) {
        guard let windowID = item.windowID else { quit(item); return }
        guard let element = item.axElement ?? WindowList.axElement(pid: item.pid, windowID: windowID),
              let button = AX.value(element, kAXCloseButtonAttribute) else { return }
        AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString)
    }

    static func toggleMinimize(_ item: SwitcherItem) {
        guard let windowID = item.windowID,
              let element = item.axElement ?? WindowList.axElement(pid: item.pid, windowID: windowID) else { return }
        AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString,
                                     item.isMinimized ? kCFBooleanFalse : kCFBooleanTrue)
    }

    static func toggleHide(_ item: SwitcherItem) {
        guard let app = NSRunningApplication(processIdentifier: item.pid) else { return }
        if app.isHidden { app.unhide() } else { app.hide() }
    }

    static func quit(_ item: SwitcherItem) {
        NSRunningApplication(processIdentifier: item.pid)?.terminate()
    }
}
