import AppKit
import SilkScrollCore

@MainActor
final class PreferencesWindowController: NSWindowController, NSWindowDelegate {
    private var settings: SilkScrollSettings
    private let onSettingsChanged: (SilkScrollSettings) -> Void
    private let onClose: () -> Void
    private var syncers: [() -> Void] = []
    private var handlers: [Int: (NSControl) -> Void] = [:]
    private var nextTag = 1

    init(
        settings: SilkScrollSettings,
        onSettingsChanged: @escaping (SilkScrollSettings) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.settings = settings
        self.onSettingsChanged = onSettingsChanged
        self.onClose = onClose

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 500),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered, defer: false
        )
        window.title = "SilkScroll 偏好设置"
        window.isReleasedWhenClosed = false
        window.center()

        super.init(window: window)
        window.delegate = self
        buildUI()
        syncUI()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func updateSettings(_ settings: SilkScrollSettings) {
        self.settings = settings
        syncUI()
    }

    func windowWillClose(_ notification: Notification) {
        window?.contentView = nil
        onClose()
    }

    private func bind(_ control: NSControl, _ handler: @escaping (NSControl) -> Void) {
        control.tag = nextTag
        handlers[nextTag] = handler
        nextTag += 1
        control.target = self
        control.action = #selector(controlFired(_:))
    }

    @objc private func controlFired(_ sender: NSControl) {
        handlers[sender.tag]?(sender)
        syncUI()
        onSettingsChanged(settings)
    }

    private func syncUI() { syncers.forEach { $0() } }

    private func buildUI() {
        guard let contentView = window?.contentView else { return }
        let tabView = NSTabView()
        tabView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(tabView)
        for (id, label, view) in [("scroll", "滚轮平滑", buildScrollTab()), ("side", "侧键手势", buildSideButtonsTab())] {
            let item = NSTabViewItem(identifier: id)
            item.label = label
            item.view = view
            tabView.addTabViewItem(item)
        }
        NSLayoutConstraint.activate([
            tabView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 14),
            tabView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            tabView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            tabView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -16)
        ])
    }

    private func makeTabStack(_ container: NSView) -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor, constant: -12)
        ])
        return stack
    }

    private func makeCheck(_ title: String, _ keyPath: WritableKeyPath<SilkScrollSettings, Bool>) -> NSButton {
        let cb = NSButton(checkboxWithTitle: title, target: nil, action: nil)
        bind(cb) { [weak self] ctrl in self?.settings[keyPath: keyPath] = (ctrl as? NSButton)?.state == .on }
        syncers.append { [weak self] in guard let self else { return }; cb.state = self.settings[keyPath: keyPath] ? .on : .off }
        return cb
    }

    private func makeSlider(
        _ title: String, _ keyPath: WritableKeyPath<SilkScrollSettings, Double>,
        min: Double, max: Double, decimals: Int, suffix: String = "",
        enabledWhen: (() -> Bool)? = nil
    ) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.widthAnchor.constraint(equalToConstant: 96).isActive = true

        let slider = NSSlider(value: settings[keyPath: keyPath], minValue: min, maxValue: max, target: nil, action: nil)
        slider.isContinuous = true
        slider.widthAnchor.constraint(equalToConstant: 215).isActive = true

        let valueLabel = NSTextField(labelWithString: "")
        valueLabel.alignment = .right
        valueLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        valueLabel.widthAnchor.constraint(equalToConstant: 56).isActive = true

        let scale = pow(10.0, Double(decimals))
        bind(slider) { [weak self] ctrl in
            self?.settings[keyPath: keyPath] = (ctrl.doubleValue * scale).rounded() / scale
        }
        syncers.append { [weak self] in
            guard let self else { return }
            let val = self.settings[keyPath: keyPath]
            slider.doubleValue = val
            valueLabel.stringValue = String(format: "%.\(decimals)f%@", val, suffix)
            if let cond = enabledWhen { slider.isEnabled = cond() }
        }

        let row = NSStackView(views: [label, slider, valueLabel])
        row.orientation = .horizontal; row.alignment = .centerY; row.spacing = 10
        return row
    }

    private func makeActionPopup(
        _ title: String, _ keyPath: WritableKeyPath<SilkScrollSettings, SideButtonAction>,
        enabledWhen: @escaping () -> Bool
    ) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.widthAnchor.constraint(equalToConstant: 150).isActive = true

        let popup = NSPopUpButton()
        popup.widthAnchor.constraint(equalToConstant: 225).isActive = true
        for action in SideButtonAction.allCases {
            popup.addItem(withTitle: action.displayName)
            popup.lastItem?.representedObject = action.rawValue
        }
        bind(popup) { [weak self] ctrl in
            if let raw = (ctrl as? NSPopUpButton)?.selectedItem?.representedObject as? String,
               let action = SideButtonAction(rawValue: raw) {
                self?.settings[keyPath: keyPath] = action
            }
        }
        syncers.append { [weak self] in
            guard let self else { return }
            let raw = self.settings[keyPath: keyPath].rawValue
            if let idx = popup.itemArray.firstIndex(where: { ($0.representedObject as? String) == raw }) {
                popup.selectItem(at: idx)
            }
            popup.isEnabled = enabledWhen()
        }

        let row = NSStackView(views: [label, popup])
        row.orientation = .horizontal; row.alignment = .centerY; row.spacing = 10
        return row
    }

    private func addSeparator(_ stack: NSStackView) {
        let sep = NSBox(); sep.boxType = .separator
        stack.addArrangedSubview(sep)
        sep.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    private func addResetFooter(_ stack: NSStackView, _ action: Selector) {
        let spacer = NSView(); spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let btn = NSButton(title: "恢复默认", target: self, action: action)
        btn.bezelStyle = .rounded
        let footer = NSStackView(views: [spacer, btn])
        stack.addArrangedSubview(footer)
        footer.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    private func buildScrollTab() -> NSView {
        let container = NSView()
        let stack = makeTabStack(container)
        let checks: [(String, WritableKeyPath<SilkScrollSettings, Bool>)] = [
            ("启用平滑滚动 (Mos 算法)", \.smoothEnabled),
            ("反转滚轮方向", \.reverseDirection),
            ("按住 ⌥ Option 5倍加速", \.optionBoostEnabled),
            ("按住 ⇧ Shift 横向滚动", \.shiftHorizontalEnabled),
            ("按住 ⌘ Command 临时跳过平滑（缩放）", \.commandSkipEnabled)
        ]
        for (title, kp) in checks { stack.addArrangedSubview(makeCheck(title, kp)) }
        addSeparator(stack)
        stack.addArrangedSubview(makeSlider("步长 Step", \.step, min: 10, max: 100, decimals: 1))
        stack.addArrangedSubview(makeSlider("速度 Speed", \.speed, min: 1, max: 5, decimals: 2))
        stack.addArrangedSubview(makeSlider("惯性 Duration", \.duration, min: 1, max: 5, decimals: 2))

        let previewLabel = NSTextField(labelWithString: "滚动测试区（调整滑块后在此滚动体验手感）：")
        previewLabel.font = .systemFont(ofSize: 12, weight: .medium)
        previewLabel.textColor = .secondaryLabelColor
        stack.addArrangedSubview(previewLabel)

        let scrollView = makeScrollPreview()
        stack.addArrangedSubview(scrollView)
        scrollView.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        scrollView.heightAnchor.constraint(equalToConstant: 150).isActive = true

        addResetFooter(stack, #selector(resetScrollDefaults))
        return container
    }

    private func buildSideButtonsTab() -> NSView {
        let container = NSView()
        let stack = makeTabStack(container)
        stack.addArrangedSubview(makeCheck("启用侧键功能 (Button 3 / Button 4)", \.sideButtonsEnabled))
        stack.addArrangedSubview(makeCheck("启用按住侧键拖拽手势", \.dragGesturesEnabled))
        let invertCB = makeCheck("反转左右切桌面方向", \.invertHorizontalGesture)
        syncers.append { [weak self] in
            guard let self else { return }
            invertCB.isEnabled = self.settings.sideButtonsEnabled && self.settings.dragGesturesEnabled
        }
        stack.addArrangedSubview(invertCB)
        stack.addArrangedSubview(makeSlider("拖拽阈值", \.dragThreshold, min: 16, max: 80, decimals: 0, suffix: " pt") { [weak self] in
            self.map { $0.settings.sideButtonsEnabled && $0.settings.dragGesturesEnabled } ?? false
        })
        addSeparator(stack)

        let sideOn = { [weak self] in self?.settings.sideButtonsEnabled ?? false }
        let dragOn = { [weak self] in (self?.settings.sideButtonsEnabled ?? false) && (self?.settings.dragGesturesEnabled ?? false) }
        let popups: [(String, WritableKeyPath<SilkScrollSettings, SideButtonAction>, () -> Bool)] = [
            ("侧键 1 短按 (Button 3)", \.button3ClickAction, sideOn),
            ("侧键 2 短按 (Button 4)", \.button4ClickAction, sideOn),
            ("按住上滑", \.dragUpAction, dragOn),
            ("按住下滑", \.dragDownAction, dragOn),
            ("按住左滑", \.dragLeftAction, dragOn),
            ("按住右滑", \.dragRightAction, dragOn)
        ]
        for (title, kp, cond) in popups { stack.addArrangedSubview(makeActionPopup(title, kp, enabledWhen: cond)) }

        let hint = NSTextField(wrappingLabelWithString: "提示：按住任意侧键（Button 3 或 4）超过阈值并拖动即可触发方向手势，释放时不会误触发短按。鼠标中键始终透传。")
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        stack.addArrangedSubview(hint)

        addResetFooter(stack, #selector(resetSideButtonDefaults))
        return container
    }

    /// Single NSTextField (no TextKit / NSTextView overhead) supporting vertical & Shift-horizontal scrolling.
    private func makeScrollPreview() -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.borderType = .bezelBorder
        scrollView.drawsBackground = true

        let text = (1...40)
            .map { String(format: "%02d  SilkScroll · Mos 丝滑滚动测试行 — 按住 ⇧Shift 可测试横向滚动          →→→", $0) }
            .joined(separator: "\n")
        let label = NSTextField(labelWithString: text)
        label.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        label.textColor = .secondaryLabelColor
        label.usesSingleLineMode = false
        label.lineBreakMode = .byClipping
        label.preferredMaxLayoutWidth = 0
        let size = label.fittingSize
        label.frame = NSRect(x: 10, y: 8, width: size.width, height: size.height)

        let doc = NSView(frame: NSRect(x: 0, y: 0, width: size.width + 20, height: size.height + 16))
        doc.addSubview(label)
        scrollView.documentView = doc
        doc.scroll(NSPoint(x: 0, y: doc.frame.height))
        return scrollView
    }

    @objc private func resetScrollDefaults() {
        let d = SilkScrollSettings()
        settings.smoothEnabled = d.smoothEnabled
        settings.reverseDirection = d.reverseDirection
        settings.step = d.step
        settings.speed = d.speed
        settings.duration = d.duration
        settings.deadZone = d.deadZone
        settings.optionBoostEnabled = d.optionBoostEnabled
        settings.shiftHorizontalEnabled = d.shiftHorizontalEnabled
        settings.commandSkipEnabled = d.commandSkipEnabled
        syncUI()
        onSettingsChanged(settings)
    }

    @objc private func resetSideButtonDefaults() {
        let d = SilkScrollSettings()
        settings.sideButtonsEnabled = d.sideButtonsEnabled
        settings.dragGesturesEnabled = d.dragGesturesEnabled
        settings.dragThreshold = d.dragThreshold
        settings.invertHorizontalGesture = d.invertHorizontalGesture
        settings.button3ClickAction = d.button3ClickAction
        settings.button4ClickAction = d.button4ClickAction
        settings.dragUpAction = d.dragUpAction
        settings.dragDownAction = d.dragDownAction
        settings.dragLeftAction = d.dragLeftAction
        settings.dragRightAction = d.dragRightAction
        syncUI()
        onSettingsChanged(settings)
    }
}
