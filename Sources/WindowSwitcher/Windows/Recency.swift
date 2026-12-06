import AppKit

/// Most-recently-used window order. The z-order alone can't tell which full-screen Space or
/// other desktop you came from, so we remember focus changes ourselves.
final class Recency {
    static let shared = Recency()

    /// Window ids, most recent first.
    private var order: [CGWindowID] = []
    private var observer: NSObjectProtocol?

    func start() {
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            // Let the window server settle on the new key window first.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self?.noteFrontWindow(of: app.processIdentifier) }
        }
        if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier { noteFrontWindow(of: pid) }
    }

    func touch(_ windowID: CGWindowID) {
        order.removeAll { $0 == windowID }
        order.insert(windowID, at: 0)
        if order.count > 300 { order.removeLast(order.count - 300) }
    }

    /// Position in the MRU list, `nil` if never seen.
    func rank(of windowID: CGWindowID) -> Int? { order.firstIndex(of: windowID) }

    private func noteFrontWindow(of pid: pid_t) {
        let infos = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        let front = infos.first {
            ($0[kCGWindowLayer as String] as? Int) == 0 && ($0[kCGWindowOwnerPID as String] as? pid_t) == pid
                && (($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }?
                    .height ?? 0) >= 80
        }
        if let id = front?[kCGWindowNumber as String] as? CGWindowID { touch(id) }
    }
}
