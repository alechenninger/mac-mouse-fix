import Cocoa

/// The settings preview and the helper display the same wheel at the same size.
final class RadialWheelView: NSView {
    static let diameter: CGFloat = 280

    private var choose: ((Int) -> Void)?
    private var preview: ((Int?) -> Void)?
    private let face = RadialFace()
    private let title = NSTextField(wrappingLabelWithString: "")
    private let detail = NSTextField(labelWithString: "")
    private var buttons: [NSButton] = []
    private var items: [RadialItem] = []
    private var selection: Int?

    init() {
        let size = Self.diameter
        super.init(frame: NSRect(x: 0, y: 0, width: size, height: size))
        wantsLayer = true
        layer?.cornerRadius = size / 2
        layer?.masksToBounds = true
        face.frame = bounds
        face.autoresizingMask = [.width, .height]
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView(frame: bounds)
            glass.cornerRadius = size / 2
            glass.contentView = face
            addSubview(glass)
        } else {
            let material = NSVisualEffectView(frame: bounds)
            material.material = .popover
            material.blendingMode = .behindWindow
            material.state = .active
            material.addSubview(face)
            addSubview(material)
        }
        for index in 0..<RadialMenu.count {
            let button = NSButton(title: "", target: self, action: #selector(clicked(_:)))
            let center = RadialFace.point(index: CGFloat(index), radius: 104)
            button.frame = NSRect(x: round(center.x - 25), y: round(center.y - 25), width: 50, height: 50)
            button.tag = index
            button.isBordered = false
            button.imagePosition = .imageOnly
            button.wantsLayer = true
            face.addSubview(button)
            buttons.append(button)
        }
        title.maximumNumberOfLines = 2
        title.alignment = .center
        title.lineBreakMode = .byWordWrapping
        title.cell?.truncatesLastVisibleLine = true
        detail.font = .systemFont(ofSize: 13, weight: .medium)
        detail.alphaValue = 0.76
        detail.alignment = .center
        detail.lineBreakMode = .byTruncatingMiddle
        face.addSubview(title)
        face.addSubview(detail)
    }

    required init?(coder: NSCoder) { fatalError("Use init()") }

    override var intrinsicContentSize: NSSize { NSSize(width: Self.diameter, height: Self.diameter) }

    func configure(_ menu: RadialMenu) {
        guard items != menu.items else { return }
        items = menu.items
        for (index, item) in items.enumerated() {
            let button = buttons[index]
            button.setAccessibilityLabel([item.title, item.shortcut].compactMap { $0 }.joined(separator: " "))
            // Give recorded shortcuts distinct faces, even if all eight are custom.
            if case .shortcut(_, _, let display, _) = item, display.count <= 6 {
                button.imagePosition = .noImage
                button.title = display
            } else if #available(macOS 11, *),
               let image = NSImage(systemSymbolName: item.symbol, accessibilityDescription: item.title) {
                button.image = image.withSymbolConfiguration(.init(pointSize: 21, weight: .medium))
                button.imagePosition = .imageOnly
            } else {
                button.imagePosition = .noImage
                button.title = item.shortcut ?? String(item.title.prefix(3))
            }
        }
        select(selection, animated: false)
    }

    func select(_ index: Int?, animated: Bool = true) {
        if animated && selection == index { return }
        selection = index
        face.selection = index
        for (i, button) in buttons.enumerated() {
            let tint: NSColor = i == index ? .white : (items[i] == .preset(.none) ? .tertiaryLabelColor : .labelColor)
            button.contentTintColor = tint
            if button.imagePosition == .noImage {
                let font = NSFont.systemFont(ofSize: button.title.count > 3 ? 12 : 15, weight: .semibold)
                button.attributedTitle = NSAttributedString(string: button.title, attributes: [.foregroundColor: tint, .font: font])
            }
            button.setAccessibilityValue(i == index)
            button.layer?.removeAnimation(forKey: "selection")
        }
        if let index {
            let item = items[index]
            title.stringValue = item.title
            detail.stringValue = item.shortcut ?? ""
            if animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                // Highlight immediately. Only the selected icon springs into place.
                let bounce = CASpringAnimation(keyPath: "transform.scale")
                bounce.fromValue = 0.87
                bounce.toValue = 1.0
                bounce.stiffness = 480
                bounce.damping = 26
                bounce.duration = 0.26
                buttons[index].layer?.add(bounce, forKey: "selection")
            }
        } else if choose != nil {
            title.stringValue = MFLocalizedString("radial-menu.move-to-preview", comment: "Radial menu editor")
            detail.stringValue = MFLocalizedString("radial-menu.click-to-edit", comment: "Radial menu editor")
        } else {
            title.stringValue = MFLocalizedString("radial-menu.move-to-select", comment: "Radial menu, no selection")
            detail.stringValue = MFLocalizedString("radial-menu.release-to-cancel", comment: "Radial menu, pointer in center")
        }
        // Leave the center clear for the pointer. Longer names wrap into the
        // narrower area near the top of the circle.
        title.font = .systemFont(ofSize: 15, weight: .semibold)
        let wrap = title.attributedStringValue.size().width > 116
        if wrap { title.font = .systemFont(ofSize: 13, weight: .semibold) }
        let width: CGFloat = wrap ? 104 : 120
        let height = title.sizeThatFits(NSSize(width: width, height: 36)).height
        title.frame = NSRect(x: bounds.midX - width / 2, y: bounds.midY + 12, width: width, height: height)
        detail.frame = NSRect(x: bounds.midX - 62, y: bounds.midY - 32, width: 124, height: 18)
    }

    // MARK: Settings preview

    func enableEditing(preview: @escaping (Int?) -> Void, choose: @escaping (Int) -> Void) {
        self.preview = preview
        self.choose = choose
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInKeyWindow, .mouseMoved,
                                                              .mouseEnteredAndExited], owner: self))
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Let the entire sector respond to clicks, including the space around the icon.
        if choose != nil, Self.hit(at: convert(point, from: superview)) != nil { return self }
        return super.hitTest(point)
    }

    override func mouseMoved(with event: NSEvent) {
        let index = Self.hit(at: convert(event.locationInWindow, from: nil))
        if index != selection { preview?(index) }
    }

    override func mouseExited(with event: NSEvent) {
        preview?(nil)
    }

    override func mouseDown(with event: NSEvent) {
        if let index = Self.hit(at: convert(event.locationInWindow, from: nil)) { choose?(index) }
    }

    static func hit(at point: NSPoint) -> Int? {
        let x = point.x - diameter / 2
        let y = diameter / 2 - point.y
        guard (72...diameter / 2).contains(hypot(x, y)) else { return nil }
        var gesture = RadialGesture()
        gesture.move(dx: x, dy: y)
        return gesture.selection
    }

    @objc private func clicked(_ sender: NSButton) {
        choose?(sender.tag)
    }
}

private final class RadialFace: NSView {
    var selection: Int? {
        didSet { needsDisplay = true }
    }

    static func point(index: CGFloat, radius: CGFloat) -> NSPoint {
        let angle = index * .pi / 4
        let center = RadialWheelView.diameter / 2
        return NSPoint(x: center + radius * sin(angle), y: center + radius * cos(angle))
    }

    override func draw(_ dirtyRect: NSRect) {
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let rim = NSBezierPath(ovalIn: bounds.insetBy(dx: 0.5, dy: 0.5))
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        NSColor.windowBackgroundColor.withAlphaComponent(reduce ? 1 : 0.28).setFill()
        rim.fill()
        let contrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        NSColor.labelColor.withAlphaComponent(contrast ? 0.42 : 0.12).setStroke()
        rim.lineWidth = 0.5
        rim.stroke()

        let hub = NSBezierPath(ovalIn: bounds.insetBy(dx: 68, dy: 68))
        NSColor.controlBackgroundColor.withAlphaComponent(0.37).setFill()
        hub.fill()
        NSGradient(starting: .white.withAlphaComponent(0.08), ending: .black.withAlphaComponent(0.035))?
            .draw(in: hub, angle: -90)
        hub.lineWidth = 0.5
        hub.stroke()

        for i in 0..<RadialMenu.count {
            let tick = NSBezierPath()
            tick.move(to: Self.point(index: CGFloat(i) + 0.5, radius: 85))
            tick.line(to: Self.point(index: CGFloat(i) + 0.5, radius: 123))
            tick.lineWidth = 1
            tick.stroke()
        }
        guard let selection else { return }
        // Round both ends of the arc and keep a small gap around the dividers.
        let angle = CGFloat(90 - selection * 45) * .pi / 180
        let index = CGFloat(selection)
        let wedge = CGMutablePath()
        wedge.addArc(center: center, radius: 134, startAngle: angle - 0.33 * .pi / 4,
                     endAngle: angle + 0.33 * .pi / 4, clockwise: false)
        wedge.addQuadCurve(to: Self.point(index: index - 0.4, radius: 127),
                           control: Self.point(index: index - 0.4, radius: 134))
        wedge.addLine(to: Self.point(index: index - 0.4, radius: 85))
        wedge.addQuadCurve(to: Self.point(index: index - 0.29, radius: 78),
                           control: Self.point(index: index - 0.4, radius: 78))
        wedge.addArc(center: center, radius: 78, startAngle: angle + 0.29 * .pi / 4,
                     endAngle: angle - 0.29 * .pi / 4, clockwise: true)
        wedge.addQuadCurve(to: Self.point(index: index + 0.4, radius: 85),
                           control: Self.point(index: index + 0.4, radius: 78))
        wedge.addLine(to: Self.point(index: index + 0.4, radius: 127))
        wedge.addQuadCurve(to: Self.point(index: index + 0.33, radius: 134),
                           control: Self.point(index: index + 0.4, radius: 134))
        wedge.closeSubpath()
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.addPath(wedge)
        context.clip()
        let accent = NSColor.controlAccentColor
        NSGradient(starting: accent.highlight(withLevel: 0.12) ?? accent, ending: accent)?
            .draw(in: wedge.boundingBox, angle: -90)
        context.restoreGState()
    }
}
