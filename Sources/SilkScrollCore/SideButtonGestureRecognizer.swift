import Foundation

public enum SideButtonResult: Equatable, Sendable {
    case passthrough, consume, trigger(SideButtonAction)
}

/// Click and 4-direction hold+drag gesture recognizer for mouse buttons 3 & 4.
/// Uses Quartz coordinates where +X is right and +Y is down.
public struct SideButtonGestureRecognizer: Sendable {
    private var pressedButton: Int64?
    private var startX = 0.0
    private var startY = 0.0
    private var gestureTriggered = false

    public init() {}

    public mutating func handleMouseDown(
        buttonNumber: Int64, x: Double, y: Double, settings: SilkScrollSettings
    ) -> SideButtonResult {
        guard settings.sideButtonsEnabled, buttonNumber == 3 || buttonNumber == 4 else { return .passthrough }
        let clickAction = buttonNumber == 3 ? settings.button3ClickAction : settings.button4ClickAction
        guard clickAction != .none || settings.dragGesturesEnabled else { return .passthrough }
        pressedButton = buttonNumber
        startX = x
        startY = y
        gestureTriggered = false
        return .consume
    }

    public mutating func handleMouseDragged(
        buttonNumber: Int64, x: Double, y: Double, settings: SilkScrollSettings
    ) -> SideButtonResult {
        guard pressedButton == buttonNumber else { return .passthrough }
        if settings.dragGesturesEnabled && !gestureTriggered {
            let dx = x - startX, dy = y - startY
            if hypot(dx, dy) >= settings.dragThreshold {
                gestureTriggered = true
                let action: SideButtonAction
                if abs(dx) >= abs(dy) {
                    let left = dx < 0.0
                    action = (left != settings.invertHorizontalGesture) ? settings.dragLeftAction : settings.dragRightAction
                } else {
                    action = dy < 0.0 ? settings.dragUpAction : settings.dragDownAction
                }
                return action == .none ? .consume : .trigger(action)
            }
        }
        return .consume
    }

    public mutating func handleMouseUp(
        buttonNumber: Int64, settings: SilkScrollSettings
    ) -> SideButtonResult {
        guard pressedButton == buttonNumber else { return .passthrough }
        let didDrag = gestureTriggered
        reset()
        guard !didDrag else { return .consume }
        let action = buttonNumber == 3 ? settings.button3ClickAction : settings.button4ClickAction
        return action == .none ? .consume : .trigger(action)
    }

    public mutating func reset() {
        pressedButton = nil
        startX = 0.0
        startY = 0.0
        gestureTriggered = false
    }
}
