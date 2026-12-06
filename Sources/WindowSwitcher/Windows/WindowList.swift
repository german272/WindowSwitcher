import AppKit
import ApplicationServices

/// One entry in the switcher: a window, or an app that has no windows.
struct SwitcherItem: Identifiable {
    let id: String
    let pid: pid_t
    let windowID: CGWindowID?
    let appName: String
    let appIcon: NSImage?
    let bundleURL: URL?
    let title: String
    let frame: CGRect
    let isMinimized: Bool
    let isAppHidden: Bool
    let isOnOtherSpace: Bool
    let axElement: AXUIElement?

    var isWindowless: Bool { windowID == nil }

    /// Short status shown as a badge on the tile.
    var badge: String? {
        if isWindowless { return "нет окон" }
        if isMinimized { return "свёрнуто" }
        if isAppHidden { return "скрыто" }
        if isOnOtherSpace { return "другой стол" }
        return nil
    }
}

enum WindowList {
    private struct AXWindow {
        let element: AXUIElement
        let title: String
        let isMinimized: Bool
        let subrole: String?
    }

    /// Windows in most-recently-used order (the z-order), then windowless apps.
    static func load() -> [SwitcherItem] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier > 0 && $0.processIdentifier != ownPID && !$0.isTerminated
        }
        let appsByPID = Dictionary(apps.map { ($0.processIdentifier, $0) }, uniquingKeysWith: { a, _ in a })
        let axTrusted = AXIsProcessTrusted()
        let currentSpaces = SkyLight.currentSpaces()

        // On-screen windows come front-to-back, which is exactly the recency order we want.
        let onScreen = windowInfos([.optionOnScreenOnly, .excludeDesktopElements])
        let onScreenIDs = Set(onScreen.compactMap { $0[kCGWindowNumber as String] as? CGWindowID })
        let offScreen = windowInfos([.optionAll, .excludeDesktopElements]).filter {
            guard let id = $0[kCGWindowNumber as String] as? CGWindowID else { return false }
            return !onScreenIDs.contains(id)
        }

        var axCache: [pid_t: [CGWindowID: AXWindow]] = [:]
        func axWindows(_ pid: pid_t) -> [CGWindowID: AXWindow] {
            if let cached = axCache[pid] { return cached }
            let result = axTrusted ? loadAXWindows(pid: pid) : [:]
            axCache[pid] = result
            return result
        }

        var items: [SwitcherItem] = []
        var pidsWithWindows = Set<pid_t>()

        for info in onScreen + offScreen {
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  let app = appsByPID[pid],
                  let wid = info[kCGWindowNumber as String] as? CGWindowID,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict),
                  bounds.width >= 60, bounds.height >= 40,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0
            else { continue }

            let isOnScreen = onScreenIDs.contains(wid)
            let cgTitle = info[kCGWindowName as String] as? String ?? ""
            let ax = axWindows(pid)[wid]
            // Helper windows (tab strips, hidden panels…) belong to no Space at all.
            let spaces = isOnScreen ? [] : SkyLight.spaces(of: wid)
            let elsewhere = !spaces.isEmpty && (currentSpaces.isEmpty || currentSpaces.isDisjoint(with: spaces))
            var otherSpace = false

            if let ax {
                if let subrole = ax.subrole,
                   subrole != kAXStandardWindowSubrole as String, subrole != kAXDialogSubrole as String { continue }
                if ax.isMinimized && !Prefs.showMinimized { continue }
                if elsewhere && !Prefs.showOtherSpaces { continue }
                otherSpace = elsewhere && !ax.isMinimized
            } else if axTrusted {
                // AX only sees the current Space; other desktops and full-screen apps show up here.
                // Full-screen apps also keep toolbar / tab-strip overlays on their Space: skip the thin ones.
                guard !isOnScreen, !app.isHidden, Prefs.showOtherSpaces, elsewhere,
                      bounds.width >= 200, bounds.height >= 160 else { continue }
                otherSpace = true
            } else if !isOnScreen {
                continue
            }

            let title = [ax?.title, cgTitle, app.localizedName].compactMap { $0 }.first { !$0.isEmpty } ?? "Окно"
            pidsWithWindows.insert(pid)
            items.append(SwitcherItem(
                id: "w\(wid)", pid: pid, windowID: wid,
                appName: app.localizedName ?? "Приложение", appIcon: app.icon, bundleURL: app.bundleURL,
                title: title, frame: bounds,
                isMinimized: ax?.isMinimized ?? false, isAppHidden: app.isHidden, isOnOtherSpace: otherSpace,
                axElement: ax?.element
            ))
        }

        // Most recently used first; windows we never saw focused keep their z-order after those.
        if let front = NSWorkspace.shared.frontmostApplication?.processIdentifier,
           let current = items.first(where: { $0.pid == front && !$0.isOnOtherSpace && !$0.isMinimized }),
           let id = current.windowID, onScreenIDs.contains(id) {
            Recency.shared.touch(id)
        }
        items = items.enumerated().sorted { a, b in
            let ra = a.element.windowID.flatMap { Recency.shared.rank(of: $0) } ?? Int.max
            let rb = b.element.windowID.flatMap { Recency.shared.rank(of: $0) } ?? Int.max
            return ra != rb ? ra < rb : a.offset < b.offset
        }.map(\.element)

        if Prefs.showWindowlessApps {
            for app in apps where !pidsWithWindows.contains(app.processIdentifier) {
                items.append(SwitcherItem(
                    id: "a\(app.processIdentifier)", pid: app.processIdentifier, windowID: nil,
                    appName: app.localizedName ?? "Приложение", appIcon: app.icon, bundleURL: app.bundleURL,
                    title: app.localizedName ?? "Приложение", frame: .zero,
                    isMinimized: false, isAppHidden: app.isHidden, isOnOtherSpace: false, axElement: nil
                ))
            }
        }
        return items
    }

    private static func windowInfos(_ options: CGWindowListOption) -> [[String: Any]] {
        CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
    }

    private static func loadAXWindows(pid: pid_t) -> [CGWindowID: AXWindow] {
        let app = AXUIElementCreateApplication(pid)
        // A hung app must not freeze the switcher.
        AXUIElementSetMessagingTimeout(app, 0.15)
        guard let windows = AX.value(app, kAXWindowsAttribute) as? [AXUIElement] else { return [:] }
        var result: [CGWindowID: AXWindow] = [:]
        for window in windows {
            var wid: CGWindowID = 0
            guard _AXUIElementGetWindow(window, &wid) == .success, wid != 0 else { continue }
            AXUIElementSetMessagingTimeout(window, 0.15)
            result[wid] = AXWindow(
                element: window,
                title: AX.value(window, kAXTitleAttribute) as? String ?? "",
                isMinimized: AX.value(window, kAXMinimizedAttribute) as? Bool ?? false,
                subrole: AX.value(window, kAXSubroleAttribute) as? String
            )
        }
        return result
    }

    static func debugDescription() -> String {
        var out = ""
        let onScreen = Set(windowInfos([.optionOnScreenOnly]).compactMap { $0[kCGWindowNumber as String] as? CGWindowID })
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        for app in apps {
            let ax = loadAXWindows(pid: app.processIdentifier)
            for info in windowInfos([.optionAll, .excludeDesktopElements])
            where (info[kCGWindowOwnerPID as String] as? pid_t) == app.processIdentifier
                && (info[kCGWindowLayer as String] as? Int) == 0 {
                guard let wid = info[kCGWindowNumber as String] as? CGWindowID,
                      let b = (info[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }),
                      b.width >= 60 else { continue }
                let a = ax[wid]
                let axText = a.map { "\($0.subrole ?? "-") min=\($0.isMinimized) '\($0.title)'" } ?? "nil"
                out += "\(wid)\t\(app.localizedName ?? "")\ton=\(onScreen.contains(wid))\tspaces=\(SkyLight.spaces(of: wid))\t\(Int(b.width))x\(Int(b.height))\tax=\(axText)\n"
            }
        }
        return out
    }

    /// Finds the AX element of a window, including windows on other Spaces that
    /// `kAXWindowsAttribute` doesn't report.
    static func axElement(pid: pid_t, windowID: CGWindowID) -> AXUIElement? {
        loadAXWindows(pid: pid)[windowID]?.element ?? axElementByToken(pid: pid, windowID: windowID)
    }

    /// AX element ids are small per-process counters, so the element of a hidden window can be
    /// rebuilt by trying ids in a remote token (pid, 0, 'coco', id).
    private static func axElementByToken(pid: pid_t, windowID: CGWindowID) -> AXUIElement? {
        var token = Data(count: 20)
        token.replaceSubrange(0..<4, with: withUnsafeBytes(of: pid) { Data($0) })
        token.replaceSubrange(4..<8, with: withUnsafeBytes(of: Int32(0)) { Data($0) })
        token.replaceSubrange(8..<12, with: withUnsafeBytes(of: Int32(0x636F_636F)) { Data($0) })
        for elementID: UInt64 in 0..<2000 {
            token.replaceSubrange(12..<20, with: withUnsafeBytes(of: elementID) { Data($0) })
            guard let element = _AXUIElementCreateWithRemoteToken(token as CFData)?.takeRetainedValue() else { continue }
            var wid: CGWindowID = 0
            if _AXUIElementGetWindow(element, &wid) == .success, wid == windowID { return element }
        }
        return nil
    }
}

enum AX {
    static func value(_ element: AXUIElement, _ attribute: String) -> AnyObject? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value
    }
}
