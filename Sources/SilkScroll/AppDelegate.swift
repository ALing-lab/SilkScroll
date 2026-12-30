import AppKit
import ApplicationServices
import ServiceManagement
import SilkScrollCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var settings = SilkScrollSettings.load()
    private lazy var eventTap = EventTapController(initialSettings: settings)
    private var prefsController: PreferencesWindowController?
    private var permissionTimer: Timer?
    private var statusItem: NSStatusItem?
    private let menu = NSMenu()
    private var permissionItem: NSMenuItem!
    private var smoothItem: NSMenuItem!
    private var reverseItem: NSMenuItem!
    private var sideButtonsItem: NSMenuItem!
    private var launchAtLoginItem: NSMenuItem!
    private var hasPermission = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        menu.delegate = self
        permissionItem = addMenuItem("", #selector(openAccessibilitySettings))
        menu.addItem(.separator())
        smoothItem = addMenuItem("平滑滚动", #selector(toggleSmooth))
        reverseItem = addMenuItem("反转滚轮方向", #selector(toggleReverse))
        sideButtonsItem = addMenuItem("侧键与拖拽手势", #selector(toggleSideButtons))
        menu.addItem(.separator())
        _ = addMenuItem("偏好设置…", #selector(openPreferences), key: ",")
        _ = addMenuItem("隐藏菜单栏图标", #selector(hideMenuBarIcon))
        launchAtLoginItem = addMenuItem("开机自启动", #selector(toggleLaunchAtLogin))
        menu.addItem(.separator())
        _ = addMenuItem("退出 SilkScroll", #selector(quitApp), key: "q")

        hasPermission = AXIsProcessTrusted()
        refreshStatusUI()

        if hasPermission {
            startEventTapIfTrusted()
        } else {
            promptAccessibility()
            permissionTimer = Timer.scheduledTimer(
                timeInterval: 1.5, target: self,
                selector: #selector(pollAccessibilityPermission),
                userInfo: nil, repeats: true
            )
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        permissionTimer?.invalidate()
        permissionTimer = nil
        eventTap.stop()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if settings.hideMenuBarIcon { mutate { $0.hideMenuBarIcon = false } }
        openPreferences()
        return false
    }

    func menuWillOpen(_ menu: NSMenu) { syncMenuItems() }

    private func addMenuItem(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
        return item
    }

    private func mutate(_ block: (inout SilkScrollSettings) -> Void) {
        block(&settings)
        apply(settings)
    }

    private func apply(_ updated: SilkScrollSettings) {
        settings = updated
        settings.save()
        eventTap.updateSettings(updated)
        hasPermission = AXIsProcessTrusted()
        refreshStatusUI()
        prefsController?.updateSettings(updated)
    }

    private func refreshStatusUI() {
        if settings.hideMenuBarIcon && hasPermission {
            if let item = statusItem {
                NSStatusBar.system.removeStatusItem(item)
                statusItem = nil
            }
        } else {
            if statusItem == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
                item.menu = menu
                statusItem = item
            }
            if let button = statusItem?.button {
                let (symbol, desc): (String, String) = !hasPermission
                    ? ("exclamationmark.triangle", "SilkScroll（需要辅助功能权限）")
                    : (settings.smoothEnabled || settings.sideButtonsEnabled)
                        ? ("computermouse.fill", "SilkScroll（运行中）")
                        : ("computermouse", "SilkScroll（已暂停）")
                if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: desc) {
                    img.isTemplate = true
                    button.image = img
                    button.title = ""
                } else {
                    button.image = nil
                    button.title = hasPermission ? "S" : "!"
                }
                button.toolTip = desc
            }
        }
        syncMenuItems()
    }

    private func syncMenuItems() {
        permissionItem.title = hasPermission ? "辅助功能权限：已授权" : "⚠️ 未授权辅助功能，点击前往设置…"
        permissionItem.isEnabled = !hasPermission
        smoothItem.state = settings.smoothEnabled ? .on : .off
        reverseItem.state = settings.reverseDirection ? .on : .off
        sideButtonsItem.state = settings.sideButtonsEnabled ? .on : .off
        launchAtLoginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    private func startEventTapIfTrusted() {
        let maxFPS = NSScreen.screens.map(\.maximumFramesPerSecond).max() ?? 60
        let started = eventTap.start(initialMaxFPS: maxFPS)
        if started {
            permissionTimer?.invalidate()
            permissionTimer = nil
        }
        hasPermission = started && AXIsProcessTrusted()
        refreshStatusUI()
    }

    private func promptAccessibility() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt" as CFString: true] as CFDictionary)
    }

    private func showAlert(_ title: String, _ message: String, buttons: [String]) -> NSApplication.ModalResponse {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        buttons.forEach { alert.addButton(withTitle: $0) }
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal()
    }

    @objc private func pollAccessibilityPermission() {
        guard AXIsProcessTrusted() else { return }
        permissionTimer?.invalidate()
        permissionTimer = nil
        startEventTapIfTrusted()
    }

    @objc private func toggleSmooth() { mutate { $0.smoothEnabled.toggle() } }
    @objc private func toggleReverse() { mutate { $0.reverseDirection.toggle() } }
    @objc private func toggleSideButtons() { mutate { $0.sideButtonsEnabled.toggle() } }
    @objc private func quitApp() { NSApp.terminate(nil) }

    @objc private func openPreferences() {
        if let controller = prefsController {
            controller.updateSettings(settings)
        } else {
            prefsController = PreferencesWindowController(
                settings: settings,
                onSettingsChanged: { [weak self] in self?.apply($0) },
                onClose: { [weak self] in self?.prefsController = nil }
            )
        }
        NSApp.activate(ignoringOtherApps: true)
        prefsController?.showWindow(nil)
        prefsController?.window?.makeKeyAndOrderFront(nil)
    }

    @objc private func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        promptAccessibility()
    }

    @objc private func hideMenuBarIcon() {
        let res = showAlert(
            "隐藏菜单栏图标？",
            "隐藏后 SilkScroll 仍会在后台运行。再次从 Spotlight 或“应用程序”打开 SilkScroll 即可恢复图标并打开偏好设置。",
            buttons: ["隐藏", "取消"]
        )
        if res == .alertFirstButtonReturn { mutate { $0.hideMenuBarIcon = true } }
    }

    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() }
            else { try service.register() }
        } catch {
            _ = showAlert("无法更改开机自启动设置", error.localizedDescription, buttons: ["好"])
        }
        syncMenuItems()
    }
}
