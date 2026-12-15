import Cocoa

/// Main-thread only. Reuse one small panel without taking key status from the
/// application that should receive the shortcut.
final class RadialMenuOverlay {
    static let shared = RadialMenuOverlay()
    private let wheel = RadialWheelView()
    private let panel: NSPanel

    private init() {
        panel = NSPanel(contentRect: wheel.bounds, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.contentView = wheel
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.animationBehavior = .none
    }

    func prepare(_ menu: RadialMenu) {
        wheel.configure(menu)
    }

    func show(at origin: CGPoint, selection: Int?) {
        let screens = NSScreen.screens
        guard let primary = screens.first else { return }
        // Quartz measures down from the top of the primary screen. All NSScreen
        // frames share the same AppKit coordinate space, including stacked displays.
        let point = CGPoint(x: origin.x, y: primary.frame.maxY - origin.y)
        let screen = screens.first { $0.frame.contains(point) } ?? primary
        panel.setFrame(Self.frame(at: point, in: screen.visibleFrame), display: false)
        wheel.select(selection, animated: false)
        panel.orderFrontRegardless()
    }

    func select(_ index: Int?) {
        wheel.select(index)
    }

    func hide() {
        panel.orderOut(nil)
    }

    static func frame(at point: CGPoint, in bounds: CGRect) -> CGRect {
        let size = RadialWheelView.diameter
        let x = min(max(bounds.minX, point.x - size / 2), bounds.maxX - size)
        let y = min(max(bounds.minY, point.y - size / 2), bounds.maxY - size)
        return CGRect(x: x.rounded(), y: y.rounded(), width: size, height: size)
    }
}
