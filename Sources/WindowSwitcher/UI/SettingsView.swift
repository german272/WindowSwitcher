import AppKit
import ServiceManagement
import SwiftUI

final class SettingsWindowController {
    private var window: NSWindow?

    func show() {
        if window == nil {
            let hosting = NSHostingController(rootView: SettingsView())
            let window = NSWindow(contentViewController: hosting)
            window.title = "Настройки WindowSwitcher"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

/// Polls states that have no change notifications.
private final class SystemState: ObservableObject {
    @Published var accessibility = false
    @Published var screenRecording = false
    @Published var launchAtLogin = false
    @Published var conflictingApp: NSRunningApplication?
    private var timer: Timer?

    static let conflictingBundleIDs = ["com.lwouis.alt-tab-macos"]

    init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.refresh() }
    }

    deinit { timer?.invalidate() }

    func refresh() {
        accessibility = Permissions.accessibility
        screenRecording = Permissions.screenRecording
        launchAtLogin = Permissions.launchAtLogin
        conflictingApp = NSWorkspace.shared.runningApplications.first {
            Self.conflictingBundleIDs.contains($0.bundleIdentifier ?? "")
        }
    }
}

struct SettingsView: View {
    @StateObject private var state = SystemState()
    @State private var loginError: String?

    @AppStorage(Prefs.replaceCommandTabKey) private var replaceCommandTab = true
    @AppStorage(Prefs.showOtherSpacesKey) private var showOtherSpaces = true
    @AppStorage(Prefs.showMinimizedKey) private var showMinimized = true
    @AppStorage(Prefs.showWindowlessAppsKey) private var showWindowlessApps = false
    @AppStorage(Prefs.previewSizeKey) private var previewSize = PreviewSize.medium.rawValue
    @AppStorage(Prefs.showDelayKey) private var showDelay = 0.12

    var body: some View {
        Form {
            Section("Общие") {
                Toggle("Запускать при входе в систему", isOn: Binding(
                    get: { state.launchAtLogin },
                    set: { setLaunchAtLogin($0) }
                ))
                if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }

                Toggle("Заменить системный переключатель ⌘⇥", isOn: $replaceCommandTab)
                LabeledContent("Горячая клавиша") {
                    Text("⌘⇥  ·  ⌘⇧⇥").font(.system(.body, design: .rounded).weight(.medium))
                }
                if let app = state.conflictingApp {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text("Запущен \(app.localizedName ?? "AltTab") — он тоже перехватывает ⌘⇥. Работать должен кто-то один.")
                            .font(.caption)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button("Закрыть его") { app.terminate() }.controlSize(.small)
                    }
                }
                PermissionRow(
                    title: "Универсальный доступ",
                    detail: "Нужен, чтобы перехватывать ⌘⇥ и переключать, сворачивать и закрывать окна.",
                    granted: state.accessibility,
                    action: {
                        Permissions.requestAccessibility()
                        Permissions.openAccessibilitySettings()
                    }
                )
                PermissionRow(
                    title: "Запись экрана",
                    detail: "Нужна для превью окон. Без неё вместо превью — иконки приложений.",
                    granted: state.screenRecording,
                    action: Permissions.requestScreenRecording
                )
            }

            Section("Список окон") {
                Toggle("Окна с других рабочих столов", isOn: $showOtherSpaces)
                Toggle("Свёрнутые окна", isOn: $showMinimized)
                Toggle("Приложения без окон", isOn: $showWindowlessApps)
                Picker("Превью", selection: $previewSize) {
                    ForEach(PreviewSize.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                Picker("Показывать панель", selection: $showDelay) {
                    Text("Сразу").tag(0.0)
                    Text("Через 0,1 с").tag(0.12)
                    Text("Через 0,25 с").tag(0.25)
                }
                Text("Если отпустить ⌘ раньше, окно переключится без панели — удобно для быстрого ⌘⇥ туда-обратно.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Управление") {
                VStack(alignment: .leading, spacing: 6) {
                    ShortcutLine(keys: "⌘⇥ / ⌘⇧⇥", text: "следующее / предыдущее окно, отпустить ⌘ — переключиться")
                    ShortcutLine(keys: "← → ↑ ↓", text: "выбор стрелками, мышью — наведением и кликом")
                    ShortcutLine(keys: "W  M  H  Q", text: "закрыть окно, свернуть, скрыть приложение, выйти")
                    ShortcutLine(keys: "Esc", text: "отмена")
                }
                .padding(.vertical, 2)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { state.refresh() }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        state.refresh()
    }
}

private struct ShortcutLine: View {
    let keys: String
    let text: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(keys).font(.system(size: 12, weight: .medium, design: .rounded)).frame(width: 96, alignment: .leading)
            Text(text).font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct PermissionRow: View {
    let title: String
    let detail: String
    let granted: Bool
    let action: () -> Void

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if granted {
                Label("Есть", systemImage: "checkmark.circle.fill").foregroundStyle(.green).labelStyle(.titleAndIcon)
            } else {
                Button("Разрешить", action: action)
            }
        }
    }
}
