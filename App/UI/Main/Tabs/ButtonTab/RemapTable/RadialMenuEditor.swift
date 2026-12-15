import Cocoa

/// Edit a copy of the Hold effect. Only Done writes it back to the remap table.
@objc final class RadialMenuEditor: NSViewController, NSMenuDelegate {
    @objc static let defaultEffect = RadialMenu().effect

    private var draft = RadialMenu()
    private let wheel = RadialWheelView()
    private var pickers: [NSPopUpButton] = []
    private var arrows: [NSTextField] = []
    private let directions = ["↑", "↗", "→", "↘", "↓", "↙", "←", "↖"]

    @objc(presentForWindow:effect:completion:)
    static func present(for window: NSWindow, effect: NSDictionary?, completion: @escaping (NSDictionary?) -> Void) {
        let editor = RadialMenuEditor()
        if let effect, effect[kMFActionDictKeyType] as? String == kMFActionDictTypeRadialMenu {
            editor.draft = RadialMenu(effect: effect)
        }
        let sheet = NSWindow(contentViewController: editor)
        sheet.styleMask = [.titled]
        sheet.titleVisibility = .hidden
        window.beginSheet(sheet) { response in
            completion(response == .OK ? editor.draft.effect : nil)
        }
    }

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 556, height: 436))
        if #available(macOS 26, *) { view.prefersCompactControlSizeMetrics = true }
        let heading = NSTextField(labelWithString: MFLocalizedString("radial-menu.title", comment: "Editor title"))
        heading.font = .systemFont(ofSize: 17, weight: .semibold)
        let hint = NSTextField(labelWithString: MFLocalizedString("effect.radial-menu.hint", comment: ""))
        hint.textColor = .secondaryLabelColor
        hint.alignment = .center
        hint.font = .systemFont(ofSize: 12)

        let choices = NSStackView()
        choices.orientation = .vertical
        choices.distribution = .equalSpacing
        for index in 0..<RadialMenu.count {
            let arrow = NSTextField(labelWithString: directions[index])
            arrow.font = .systemFont(ofSize: 16, weight: .semibold)
            arrow.alignment = .center
            arrow.widthAnchor.constraint(equalToConstant: 22).isActive = true
            arrows.append(arrow)
            let picker = NSPopUpButton()
            picker.tag = index
            picker.setAccessibilityLabel(directions[index])
            picker.widthAnchor.constraint(equalToConstant: 172).isActive = true
            picker.target = self
            picker.action = #selector(picked(_:))
            picker.menu?.delegate = self
            pickers.append(picker)
            choices.addArrangedSubview(NSStackView(views: [arrow, picker]))
        }
        wheel.enableEditing(preview: { [weak self] in self?.highlight($0) },
                            choose: { [weak self] in self?.pickers[$0].performClick(nil) })

        let reset = NSButton(title: MFLocalizedString("radial-menu.restore", comment: "Reset this radial menu"),
                             target: self, action: #selector(restoreDefaults))
        let cancel = NSButton(title: MFLocalizedString("restore-buttons-alert.back", comment: ""), target: self, action: #selector(cancelEdit))
        cancel.keyEquivalent = "\u{1b}"
        let done = NSButton(title: MFLocalizedString("radial-menu.done", comment: ""), target: self, action: #selector(save))
        done.keyEquivalent = "\r"
        let actions = NSStackView(views: [cancel, done])
        let line = NSBox()
        line.boxType = .separator
        for element in [heading, hint, wheel, choices, line, reset, actions] {
            element.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(element)
        }
        NSLayoutConstraint.activate([
            heading.topAnchor.constraint(equalTo: view.topAnchor, constant: 18),
            heading.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            hint.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 5),
            hint.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            wheel.topAnchor.constraint(equalTo: hint.bottomAnchor, constant: 18),
            wheel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 23),
            choices.topAnchor.constraint(equalTo: wheel.topAnchor, constant: 4),
            choices.bottomAnchor.constraint(equalTo: wheel.bottomAnchor, constant: -4),
            choices.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            line.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            line.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            line.topAnchor.constraint(equalTo: wheel.bottomAnchor, constant: 16),
            actions.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            actions.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -16),
            reset.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            reset.centerYAnchor.constraint(equalTo: actions.centerYAnchor),
            done.widthAnchor.constraint(greaterThanOrEqualToConstant: 76),
            cancel.widthAnchor.constraint(greaterThanOrEqualToConstant: 76),
        ])
        reload()
    }

    func menuWillOpen(_ menu: NSMenu) {
        if let index = pickers.firstIndex(where: { $0.menu === menu }) { highlight(index) }
    }

    private func reload() {
        wheel.configure(draft)
        for index in pickers.indices { updatePicker(index) }
        highlight(nil)
    }

    private func updatePicker(_ index: Int) {
        let picker = pickers[index]
        let current = draft.items[index]
        picker.removeAllItems()
        var selected: NSMenuItem?
        for preset in RadialPreset.allCases {
            // Keep an existing newer-system choice visible when moving a config
            // to an older Mac, without offering it as a new assignment.
            if !preset.isAvailable && current != .preset(preset) { continue }
            if [.previousTab, .missionControl, .none].contains(preset) { picker.menu?.addItem(.separator()) }
            picker.addItem(withTitle: preset.title)
            picker.lastItem?.representedObject = preset.rawValue
            if current == .preset(preset) { selected = picker.lastItem }
        }
        picker.menu?.addItem(.separator())
        picker.addItem(withTitle: MFLocalizedString("effect.record-shortcut", comment: ""))
        picker.lastItem?.representedObject = "record"
        if selected == nil {
            picker.addItem(withTitle: MFLocalizedString("radial-menu.name-shortcut", comment: "Give a recorded shortcut a display name"))
            picker.lastItem?.representedObject = "name"
            let label = current.customName.isEmpty ? (current.shortcut ?? current.title) : current.title
            let custom = NSMenuItem(title: label, action: nil, keyEquivalent: "")
            picker.menu?.addItem(custom)
            selected = custom
        }
        picker.select(selected)
        picker.toolTip = current.title
    }

    private func highlight(_ index: Int?) {
        wheel.select(index)
        for (i, arrow) in arrows.enumerated() {
            arrow.textColor = i == index ? .controlAccentColor : .secondaryLabelColor
        }
    }

    @objc private func picked(_ sender: NSPopUpButton) {
        let index = sender.tag
        let value = sender.selectedItem?.representedObject as? String
        if let value, let preset = RadialPreset(rawValue: value) {
            setItem(.preset(preset), at: index)
        } else if value == "record" {
            recordShortcut(at: index)
        } else if value == "name" {
            updatePicker(index)
            nameShortcut(at: index)
        }
    }

    private func setItem(_ item: RadialItem, at index: Int) {
        draft.items[index] = item
        updatePicker(index)
        wheel.configure(draft)
        highlight(index)
    }

    private func recordShortcut(at index: Int) {
        let picker = pickers[index]
        let capture = KeyCaptureView(frame: picker.convert(picker.bounds, to: view))
        capture.isEditable = false
        capture.isSelectable = true
        capture.isRichText = false
        capture.font = .systemFont(ofSize: NSFont.systemFontSize)
        capture.textContainerInset = NSSize(width: 4, height: 3)
        capture.wantsLayer = true
        capture.layer?.cornerRadius = 6
        view.addSubview(capture)
        capture.setup(captureHandler: { [weak self] code, type, flags in
            let font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
            if code != UInt16.max {
                let text = UIStrings.getStringForKeyCode(code, flags: flags, font: font).stringWithAttachmentDescriptions()
                self?.setItem(.shortcut(keyCode: code, flags: flags.rawValue, display: text, name: ""), at: index)
            } else {
                let text = UIStrings.getStringForSystemDefinedEvent(type, flags: flags, font: font).stringWithAttachmentDescriptions()
                self?.setItem(.systemKey(type: UInt32(type), flags: flags.rawValue, display: text, name: ""), at: index)
            }
        }, cancelHandler: { [weak self, weak capture] in
            capture?.removeFromSuperview()
            self?.updatePicker(index)
        })
    }

    private func nameShortcut(at index: Int) {
        guard let window = view.window else { return }
        let item = draft.items[index]
        let alert = NSAlert()
        alert.messageText = MFLocalizedString("radial-menu.shortcut-name", comment: "Name shown in the center of the wheel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 230, height: 24))
        field.placeholderString = item.shortcut
        if !item.customName.isEmpty { field.stringValue = item.customName }
        alert.accessoryView = field
        alert.addButton(withTitle: MFLocalizedString("radial-menu.done", comment: ""))
        alert.addButton(withTitle: MFLocalizedString("restore-buttons-alert.back", comment: ""))
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { response in
            guard response == .alertFirstButtonReturn else { return }
            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            self.setItem(item.named(name), at: index)
        }
    }

    @objc private func restoreDefaults() {
        draft = RadialMenu()
        reload()
    }

    @objc private func cancelEdit() {
        if let sheet = view.window { sheet.sheetParent?.endSheet(sheet, returnCode: .cancel) }
    }

    @objc private func save() {
        if let sheet = view.window { sheet.sheetParent?.endSheet(sheet, returnCode: .OK) }
    }
}
