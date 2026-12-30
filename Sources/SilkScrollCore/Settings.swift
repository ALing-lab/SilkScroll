import Foundation

public enum SideButtonAction: String, CaseIterable, Sendable {
    case none, back, forward, missionControl, appExpose, showDesktop, spaceLeft, spaceRight

    public var displayName: String {
        switch self {
        case .none: return "无动作（透传）"
        case .back: return "后退 (⌘[)"
        case .forward: return "前进 (⌘])"
        case .missionControl: return "调度中心 (Mission Control)"
        case .appExpose: return "应用程序窗口 (App Exposé)"
        case .showDesktop: return "显示桌面"
        case .spaceLeft: return "切换到左侧桌面"
        case .spaceRight: return "切换到右侧桌面"
        }
    }
}

public struct SilkScrollSettings: Equatable, Sendable {
    // Scroll settings (exact Mos defaults)
    public var smoothEnabled = true
    public var reverseDirection = true
    public var step = 33.6
    public var speed = 2.70
    public var duration = 4.35
    public var deadZone = 1.00
    public var optionBoostEnabled = true
    public var shiftHorizontalEnabled = true
    public var commandSkipEnabled = true

    // Side-button gesture settings
    public var sideButtonsEnabled = true
    public var dragGesturesEnabled = true
    public var dragThreshold = 32.0
    public var invertHorizontalGesture = false
    public var button3ClickAction: SideButtonAction = .back
    public var button4ClickAction: SideButtonAction = .forward
    public var dragUpAction: SideButtonAction = .missionControl
    public var dragDownAction: SideButtonAction = .appExpose
    public var dragLeftAction: SideButtonAction = .spaceRight
    public var dragRightAction: SideButtonAction = .spaceLeft

    // UI setting
    public var hideMenuBarIcon = false

    public init() {}

    /// Exact Mos formula: 1 - sqrt(duration / (5.0 + 0.2)), rounded to 3 decimals.
    public static func durationTransition(for duration: Double) -> Double {
        let clamped = min(max(duration, 0.5), 5.0)
        return (1000.0 * (1.0 - (clamped / 5.2).squareRoot())).rounded() / 1000.0
    }

    private static var boolKeys: [(String, WritableKeyPath<Self, Bool>)] {[
        ("ss.smoothEnabled", \.smoothEnabled),
        ("ss.reverseDirection", \.reverseDirection),
        ("ss.optionBoostEnabled", \.optionBoostEnabled),
        ("ss.shiftHorizontalEnabled", \.shiftHorizontalEnabled),
        ("ss.commandSkipEnabled", \.commandSkipEnabled),
        ("ss.sideButtonsEnabled", \.sideButtonsEnabled),
        ("ss.dragGesturesEnabled", \.dragGesturesEnabled),
        ("ss.invertHorizontalGesture", \.invertHorizontalGesture),
        ("ss.hideMenuBarIcon", \.hideMenuBarIcon)
    ]}

    private static var doubleKeys: [(String, WritableKeyPath<Self, Double>)] {[
        ("ss.step", \.step),
        ("ss.speed", \.speed),
        ("ss.duration", \.duration),
        ("ss.deadZone", \.deadZone),
        ("ss.dragThreshold", \.dragThreshold)
    ]}

    private static var actionKeys: [(String, WritableKeyPath<Self, SideButtonAction>)] {[
        ("ss.button3ClickAction", \.button3ClickAction),
        ("ss.button4ClickAction", \.button4ClickAction),
        ("ss.dragUpAction", \.dragUpAction),
        ("ss.dragDownAction", \.dragDownAction),
        ("ss.dragLeftAction", \.dragLeftAction),
        ("ss.dragRightAction", \.dragRightAction)
    ]}

    public static func load(from defaults: UserDefaults = .standard) -> Self {
        var s = Self()
        for (k, path) in boolKeys where defaults.object(forKey: k) != nil { s[keyPath: path] = defaults.bool(forKey: k) }
        for (k, path) in doubleKeys where defaults.object(forKey: k) != nil { s[keyPath: path] = defaults.double(forKey: k) }
        for (k, path) in actionKeys {
            if let raw = defaults.string(forKey: k), let v = SideButtonAction(rawValue: raw) { s[keyPath: path] = v }
        }
        return s
    }

    public func save(to defaults: UserDefaults = .standard) {
        for (k, path) in Self.boolKeys { defaults.set(self[keyPath: path], forKey: k) }
        for (k, path) in Self.doubleKeys { defaults.set(self[keyPath: path], forKey: k) }
        for (k, path) in Self.actionKeys { defaults.set(self[keyPath: path].rawValue, forKey: k) }
    }
}
