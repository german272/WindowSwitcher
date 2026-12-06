import AppKit
import ApplicationServices

// Private but long-stable APIs that every serious window switcher relies on.
// SkyLight functions are looked up at runtime, so a missing symbol degrades
// gracefully instead of crashing at launch.

/// Maps an Accessibility window element to its CGWindowID (exported by HIServices).
@_silgen_name("_AXUIElementGetWindow") @discardableResult
func _AXUIElementGetWindow(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

/// Builds an AX element from a remote token; lets us reach windows AX hides (other Spaces).
@_silgen_name("_AXUIElementCreateWithRemoteToken")
func _AXUIElementCreateWithRemoteToken(_ token: CFData) -> Unmanaged<AXUIElement>?

enum SkyLight {
    private typealias SetFrontProcess = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, CGWindowID, UInt32) -> CGError
    private typealias PostEventRecord = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>) -> CGError
    private typealias SetSymbolicHotKey = @convention(c) (Int32, Bool) -> CGError
    private typealias GetPSN = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus

    private static let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static let carbon = dlopen("/System/Library/Frameworks/Carbon.framework/Carbon", RTLD_LAZY)

    private static func symbol<T>(_ names: [String], in lib: UnsafeMutableRawPointer?, as: T.Type) -> T? {
        for name in names {
            if let ptr = dlsym(lib ?? UnsafeMutableRawPointer(bitPattern: -2), name) { // -2 = RTLD_DEFAULT
                return unsafeBitCast(ptr, to: T.self)
            }
        }
        return nil
    }

    private static let setFrontProcess = symbol(["_SLPSSetFrontProcessWithOptions"], in: handle, as: SetFrontProcess.self)
    private static let postEventRecord = symbol(["SLPSPostEventRecordTo"], in: handle, as: PostEventRecord.self)
    private static let setSymbolicHotKey = symbol(["SLSSetSymbolicHotKeyEnabled", "CGSSetSymbolicHotKeyEnabled"],
                                                  in: handle, as: SetSymbolicHotKey.self)
    private static let getPSN = symbol(["GetProcessForPID"], in: carbon, as: GetPSN.self)

    static var canFocusWindows: Bool { setFrontProcess != nil && postEventRecord != nil && getPSN != nil }

    /// Brings `pid` to the front with `windowID` as its key window, switching Space if needed.
    @discardableResult
    static func focus(pid: pid_t, windowID: CGWindowID) -> Bool {
        guard let setFrontProcess, let postEventRecord, let getPSN else { return false }
        var psn = ProcessSerialNumber()
        guard getPSN(pid, &psn) == noErr else { return false }
        let kCPSUserGenerated: UInt32 = 0x200
        guard setFrontProcess(&psn, windowID, kCPSUserGenerated) == .success else { return false }

        // Synthesised "make key window" event record (same layout as yabai / AltTab use).
        var bytes = [UInt8](repeating: 0, count: 0xF8)
        bytes[0x04] = 0xF8
        bytes[0x3A] = 0x10
        var wid = windowID
        withUnsafeBytes(of: &wid) { raw in
            for i in 0..<4 { bytes[0x3C + i] = raw[i] }
        }
        for i in 0x20..<0x30 { bytes[i] = 0xFF }
        bytes[0x08] = 0x01
        _ = postEventRecord(&psn, &bytes)
        bytes[0x08] = 0x02
        _ = postEventRecord(&psn, &bytes)
        return true
    }

    // MARK: Spaces

    private typealias MainConnection = @convention(c) () -> Int32
    private typealias CopySpacesForWindows = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private typealias CopyManagedDisplaySpaces = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private typealias HWCaptureWindowList = @convention(c) (Int32, UnsafeMutablePointer<CGWindowID>, Int, UInt32) -> Unmanaged<CFArray>?

    private static let mainConnection = symbol(["SLSMainConnectionID", "CGSMainConnectionID"], in: handle, as: MainConnection.self)
    private static let copySpacesForWindows = symbol(["SLSCopySpacesForWindows", "CGSCopySpacesForWindows"],
                                                     in: handle, as: CopySpacesForWindows.self)
    private static let copyManagedDisplaySpaces = symbol(["SLSCopyManagedDisplaySpaces", "CGSCopyManagedDisplaySpaces"],
                                                         in: handle, as: CopyManagedDisplaySpaces.self)
    private static let hwCapture = symbol(["SLSHWCaptureWindowList", "CGSHWCaptureWindowList"],
                                          in: handle, as: HWCaptureWindowList.self)
    private static let connection: Int32 = mainConnection?() ?? 0

    /// Spaces currently shown on each display.
    static func currentSpaces() -> Set<UInt64> {
        guard let copyManagedDisplaySpaces,
              let displays = copyManagedDisplaySpaces(connection)?.takeRetainedValue() as? [[String: Any]]
        else { return [] }
        var result = Set<UInt64>()
        for display in displays {
            guard let current = display["Current Space"] as? [String: Any] else { continue }
            if let id = (current["id64"] ?? current["ManagedSpaceID"]) as? NSNumber { result.insert(id.uint64Value) }
        }
        return result
    }

    /// Spaces a window belongs to; empty for helper windows that live on no Space.
    static func spaces(of windowID: CGWindowID) -> [UInt64] {
        guard let copySpacesForWindows,
              let ids = copySpacesForWindows(connection, 0x7, [NSNumber(value: windowID)] as CFArray)?
                .takeRetainedValue() as? [NSNumber]
        else { return [] }
        return ids.map(\.uint64Value)
    }

    /// Window server snapshot of one window. Unlike ScreenCaptureKit it also works for windows on
    /// other Spaces (incl. full-screen apps). Needs Screen Recording access.
    static func captureWindow(_ windowID: CGWindowID) -> CGImage? {
        guard let hwCapture else { return nil }
        var wid = windowID
        let ignoreGlobalClipShape: UInt32 = 1 << 11
        let nominalResolution: UInt32 = 1 << 9
        guard let images = hwCapture(connection, &wid, 1, ignoreGlobalClipShape | nominalResolution)?
            .takeRetainedValue() as? [CGImage], let image = images.first, image.width > 1, image.height > 1
        else { return nil }
        return image
    }

    // MARK: Native ⌘⇥

    /// Symbolic hotkey ids of the Dock's app switcher.
    private static let commandTab: Int32 = 1
    private static let commandShiftTab: Int32 = 2

    static var canToggleNativeSwitcher: Bool { setSymbolicHotKey != nil }

    /// Turns the system ⌘⇥ switcher on or off for this login session.
    static func setNativeSwitcherEnabled(_ enabled: Bool) {
        guard let setSymbolicHotKey else { return }
        _ = setSymbolicHotKey(commandTab, enabled)
        _ = setSymbolicHotKey(commandShiftTab, enabled)
    }
}
