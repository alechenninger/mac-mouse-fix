import Foundation

/// The resolved click level after applying the current keyboard and mouse modifiers.
struct RadialBinding {
    let button: NSNumber
    let effect: NSDictionary
    let fallbackClick: NSArray?

    init?(mapping: NSDictionary?, button: NSNumber, level: Int) {
        guard let hold = mapping?.object(forKey: kMFButtonTriggerDurationHold) as? NSArray,
              let effect = hold.firstObject as? NSDictionary,
              effect.object(forKey: kMFActionDictKeyType) as? String == kMFActionDictTypeRadialMenu else { return nil }
        self.button = button
        self.effect = effect
        if button.uint32Value == kMFMouseButtonNumberMiddle.rawValue, level == 1,
           mapping?.object(forKey: kMFButtonTriggerDurationClick) == nil {
            fallbackClick = [[kMFActionDictKeyType: kMFActionDictTypeMouseButtonClicks,
                              kMFActionDictKeyMouseButtonClicksVariantButtonNumber: button,
                              kMFActionDictKeyMouseButtonClicksVariantNumberOfClicks: 1]]
        } else {
            fallbackClick = nil
        }
    }
}

/// Confined to the input run loop. Only an actual release from this mouse can
/// execute an action. ClickCycle also runs its cleanup callbacks on disconnect.
final class RadialPress<Mouse: AnyObject> {
    let binding: RadialBinding
    let device: Mouse
    var gesture = RadialGesture()
    private let senderID: Int64
    private var ended = false

    init(binding: RadialBinding, device: Mouse, senderID: Int64 = 0) {
        self.binding = binding
        self.device = device
        self.senderID = senderID
    }

    /// Compare the event fields directly so a second mouse or trackpad can
    /// still move the pointer without a device lookup on every movement.
    func move(dx: Double, dy: Double, senderID: Int64) -> Bool {
        guard !ended, self.senderID == 0 || senderID == 0 || self.senderID == senderID else { return false }
        gesture.move(dx: dx, dy: dy)
        return true
    }

    func release(device: Mouse, button: NSNumber) -> RadialGesture.Release? {
        guard !ended, self.device === device, binding.button == button else { return nil }
        ended = true
        return gesture.release
    }

    func cancel() {
        ended = true
    }
}
