import Cocoa

/// Lives on the helper's I/O run loop for the duration of one press. Only
/// discrete selection changes cross over to AppKit, even on a high-rate mouse.
final class RadialMenuController {
    let press: RadialPress<Device>
    let menu: RadialMenu
    private static let senderField = CGEventField(rawValue: MFCGEventField.senderID.rawValue)!
    private let origin: CGPoint
    private var tracking = false

    init(binding: RadialBinding, device: Device, event: CGEvent?) {
        let senderID = event?.getIntegerValueField(Self.senderField) ?? 0
        press = RadialPress(binding: binding, device: device, senderID: senderID)
        menu = RadialMenu(effect: binding.effect)
        origin = getPointerLocationWithEvent(event)
        mfrun(CFRunLoopGetMain()) { [menu] in
            RadialMenuOverlay.shared.prepare(menu)
        }
    }

    func trackMovement() {
        if tracking { return }
        tracking = true
        ButtonInputReceiver.setRadialTrackingEnabled(true)
    }

    func reveal() {
        trackMovement()
        press.gesture.reveal()
        let selection = press.gesture.selection
        mfrun(CFRunLoopGetMain()) { [origin] in
            RadialMenuOverlay.shared.show(at: origin, selection: selection)
        }
    }

    func move(_ event: CGEvent) -> Bool {
        let previous = press.gesture.selection
        guard press.move(dx: Double(event.getIntegerValueField(.mouseEventDeltaX)),
                         dy: Double(event.getIntegerValueField(.mouseEventDeltaY)),
                         senderID: event.getIntegerValueField(Self.senderField)) else { return false }
        let selection = press.gesture.selection
        if press.gesture.isVisible, previous != selection {
            mfrun(CFRunLoopGetMain()) {
                RadialMenuOverlay.shared.select(selection)
            }
        }
        return true
    }

    func release(device: Device, button: NSNumber) -> RadialGesture.Release? {
        guard let result = press.release(device: device, button: button) else { return nil }
        stop()
        return result
    }

    func cancel() {
        press.cancel()
        stop()
    }

    private func stop() {
        if tracking { ButtonInputReceiver.setRadialTrackingEnabled(false) }
        if press.gesture.isVisible {
            mfrun(CFRunLoopGetMain()) {
                RadialMenuOverlay.shared.hide()
            }
        }
    }
}
