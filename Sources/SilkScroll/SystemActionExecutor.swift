import AppKit
import CoreGraphics
import SilkScrollCore

enum SystemActionExecutor {
    @MainActor
    static func execute(_ action: SideButtonAction) {
        switch action {
        case .none: return
        case .back: postKey(0x21, .maskCommand)     // ⌘[
        case .forward: postKey(0x1E, .maskCommand)  // ⌘]
        case .missionControl:
            let config = NSWorkspace.OpenConfiguration()
            config.activates = false
            NSWorkspace.shared.openApplication(
                at: URL(fileURLWithPath: "/System/Applications/Mission Control.app"),
                configuration: config, completionHandler: nil
            )
        case .appExpose: postSymbolic(33, 0x7D, .maskControl)   // Ctrl+Down
        case .showDesktop: postSymbolic(36, 0x67, [])           // F11
        case .spaceLeft: postSymbolic(79, 0x7B, .maskControl)   // Ctrl+Left
        case .spaceRight: postSymbolic(81, 0x7C, .maskControl)  // Ctrl+Right
        }
    }

    private static func postSymbolic(_ id: Int, _ fallbackKey: CGKeyCode, _ fallbackFlags: CGEventFlags) {
        if let s = readSymbolicHotkey(id) { postKey(s.0, s.1) }
        else { postKey(fallbackKey, fallbackFlags) }
    }

    private static func readSymbolicHotkey(_ id: Int) -> (CGKeyCode, CGEventFlags)? {
        guard let dict = UserDefaults(suiteName: "com.apple.symbolichotkeys")?.dictionary(forKey: "AppleSymbolicHotKeys"),
              let entry = dict["\(id)"] as? [String: Any],
              (entry["enabled"] as? Bool) != false,
              let params = (entry["value"] as? [String: Any])?["parameters"] as? [Int],
              params.count >= 3,
              params[1] >= 0, params[1] != 0xFFFF else { return nil }

        let mask = UInt(bitPattern: params[2])
        var flags: CGEventFlags = []
        if mask & NSEvent.ModifierFlags.command.rawValue != 0 { flags.insert(.maskCommand) }
        if mask & NSEvent.ModifierFlags.control.rawValue != 0 { flags.insert(.maskControl) }
        if mask & NSEvent.ModifierFlags.option.rawValue != 0 { flags.insert(.maskAlternate) }
        if mask & NSEvent.ModifierFlags.shift.rawValue != 0 { flags.insert(.maskShift) }
        if mask & NSEvent.ModifierFlags.function.rawValue != 0 { flags.insert(.maskSecondaryFn) }
        return (CGKeyCode(params[1]), flags)
    }

    private static func postKey(_ key: CGKeyCode, _ flags: CGEventFlags) {
        guard let src = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: src, virtualKey: key, keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: key, keyDown: false) else { return }
        down.flags = flags
        down.setIntegerValueField(.eventSourceUserData, value: SyntheticEventTag.value)
        down.post(tap: .cgSessionEventTap)
        up.flags = flags
        up.setIntegerValueField(.eventSourceUserData, value: SyntheticEventTag.value)
        up.post(tap: .cgSessionEventTap)
    }
}
