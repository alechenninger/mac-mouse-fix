import Foundation

/// One physical press. Tracking starts immediately, independently of the visual reveal.
struct RadialGesture {
    enum Release: Equatable {
        case tap, cancel, perform(Int)
    }

    static let revealDelay: TimeInterval = 0.13
    private(set) var selection: Int?
    private(set) var isVisible = false
    private var leftCenter = false
    private var x = 0.0
    private var y = 0.0

    var release: Release {
        if let selection { return .perform(selection) }
        return isVisible || leftCenter ? .cancel : .tap
    }

    mutating func reveal() {
        isVisible = true
    }

    mutating func move(dx: Double, dy: Double) {
        x += dx
        y += dy
        // A little hysteresis prevents bouncing between cancel and a selection.
        let threshold = selection == nil ? 26.0 : 18.0
        guard x * x + y * y >= threshold * threshold else {
            selection = nil
            return
        }

        // Count clockwise from twelve o'clock. CGEvent Y increases downwards.
        let step = 2 * Double.pi / Double(RadialMenu.count)
        let angle = atan2(x, -y) / step
        if let selection {
            // Give the current wedge another 4.5° at either edge, including across noon.
            let distance = (angle - Double(selection)).remainder(dividingBy: Double(RadialMenu.count))
            if abs(distance) < 0.6 { return }
        }
        selection = (Int(angle.rounded()) + RadialMenu.count) % RadialMenu.count
        leftCenter = true
    }
}
