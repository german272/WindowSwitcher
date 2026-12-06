import AppKit
import ApplicationServices
import ServiceManagement

enum PreviewSize: Int, CaseIterable, Identifiable {
    case small, medium, large
    var id: Int { rawValue }

    var title: String {
        switch self {
        case .small: "Маленькие"
        case .medium: "Средние"
        case .large: "Большие"
        }
    }

    /// Width of one tile in points.
    var tileWidth: CGFloat {
        switch self {
        case .small: 168
        case .medium: 216
        case .large: 268
        }
    }
}

/// UserDefaults keys shared by the code and the SwiftUI settings (`@AppStorage`).
enum Prefs {
    static let replaceCommandTabKey = "replaceCommandTab"
    static let showOtherSpacesKey = "showOtherSpaces"
    static let showMinimizedKey = "showMinimized"
    static let showWindowlessAppsKey = "showWindowlessApps"
    static let previewSizeKey = "previewSize"
    static let showDelayKey = "showDelay"

    private static let defaults = UserDefaults.standard

    static func registerDefaults() {
        defaults.register(defaults: [
            replaceCommandTabKey: true,
            showOtherSpacesKey: true,
            showMinimizedKey: true,
            showWindowlessAppsKey: false,
            previewSizeKey: PreviewSize.medium.rawValue,
            showDelayKey: 0.12,
        ])
    }

    static var replaceCommandTab: Bool { defaults.bool(forKey: replaceCommandTabKey) }
    static var showOtherSpaces: Bool { defaults.bool(forKey: showOtherSpacesKey) }
    static var showMinimized: Bool { defaults.bool(forKey: showMinimizedKey) }
    static var showWindowlessApps: Bool { defaults.bool(forKey: showWindowlessAppsKey) }
    static var previewSize: PreviewSize { PreviewSize(rawValue: defaults.integer(forKey: previewSizeKey)) ?? .medium }
    /// A quick ⌘⇥ tap shorter than this switches without flashing the panel.
    static var showDelay: Double { defaults.double(forKey: showDelayKey) }
}

enum Permissions {
    static var accessibility: Bool { AXIsProcessTrusted() }
    static var screenRecording: Bool { CGPreflightScreenCaptureAccess() }
    static var launchAtLogin: Bool { SMAppService.mainApp.status == .enabled }

    static func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func openAccessibilitySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    static func requestScreenRecording() {
        if !CGRequestScreenCaptureAccess() {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        }
    }
}
