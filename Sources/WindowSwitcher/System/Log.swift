import os

enum Log {
    /// `log stream --predicate 'subsystem == "local.windowswitcher.app"'`
    static let main = Logger(subsystem: "local.windowswitcher.app", category: "switcher")
}
