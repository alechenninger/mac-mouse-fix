// Run from the project root with the command in Tests/run-radial-tests.sh.
import Cocoa
import Carbon.HIToolbox

// The standalone target has no app bundle or translation fallback machinery.
func MFLocalizedString(_ key: String, comment: String) -> String {
    NSLocalizedString(key, comment: comment)
}

@main
enum RadialMenuTests {
    static func main() throws {
        tapsAndHoldsHaveDifferentOutcomes()
        everyDirectionWorksBeforeAndAfterReveal()
        selectionIsStableNearBoundaries()
        returningToCenterCancelsEvenAFlick()
        defaultWheelUsesMacShortcuts()
        try customizationsSurviveAPropertyListRoundTrip()
        invalidEntriesCannotRunUnintendedActions()
        onlyAnUnassignedMiddleClickGetsAFallback()
        onlyTheOriginalButtonCanCommit()
        wheelStaysOnTheDisplayWhereThePressBegan()
        previewMatchesMouseDirections()
        try recordedKeysKeepTheirLabelsAndFlags()
        try oldBuildsOnlySeeOrdinaryMappings()
        editsInAnOlderBuildTakePriority()
        everyPresetResolvesToAnExistingAction()
        aSecondPointerCannotChangeTheSelection()
        olderSystemsHaveUsableDefaults()
        print("17 radial menu tests passed")
    }

    static func tapsAndHoldsHaveDifferentOutcomes() {
        var gesture = RadialGesture()
        gesture.move(dx: 3, dy: -2)
        assert(gesture.selection == nil)
        assert(gesture.release == .tap)
        gesture.reveal()
        assert(gesture.release == .cancel)
    }

    static func everyDirectionWorksBeforeAndAfterReveal() {
        // CGEvent deltas have positive Y pointing down. The wheel starts at noon.
        let motions: [(Double, Double)] = [
            (0, -40), (40, -40), (40, 0), (40, 40),
            (0, 40), (-40, 40), (-40, 0), (-40, -40)
        ]
        for (index, offset) in motions.enumerated() {
            var gesture = RadialGesture()
            gesture.move(dx: offset.0, dy: offset.1)
            assert(gesture.release == .perform(index))
            gesture.reveal()
            assert(gesture.selection == index)
            assert(gesture.release == .perform(index))
        }
    }

    static func selectionIsStableNearBoundaries() {
        var gesture = RadialGesture()
        gesture.reveal()
        gesture.move(dx: 100, dy: 40)
        assert(gesture.selection == 2)
        gesture.move(dx: 0, dy: 3)
        assert(gesture.selection == 2)
        gesture.move(dx: 0, dy: 35)
        assert(gesture.selection == 3)
        gesture.move(dx: -100, dy: -58)
        assert(gesture.selection == 4)
        gesture.move(dx: 0, dy: -10)
        assert(gesture.selection == nil)
        gesture.move(dx: 0, dy: 10)
        assert(gesture.selection == nil)
    }

    static func returningToCenterCancelsEvenAFlick() {
        var gesture = RadialGesture()
        gesture.move(dx: 0, dy: -50)
        gesture.move(dx: 0, dy: 50)
        assert(gesture.release == .cancel)
        gesture.move(dx: -65, dy: 0)
        assert(gesture.release == .perform(6))
    }

    static func defaultWheelUsesMacShortcuts() {
        guard #available(macOS 15, *) else { return }
        let menu = RadialMenu()
        assert(menu.items.count == 8)
        let expected: [(Int, CGEventFlags)] = [
            (kVK_ANSI_F, [.maskSecondaryFn, .maskControl]),
            (kVK_ANSI_F, [.maskCommand, .maskControl]),
            (kVK_RightArrow, [.maskSecondaryFn, .maskControl]),
            (kVK_ANSI_RightBracket, [.maskCommand, .maskShift]),
            (kVK_ANSI_M, .maskCommand),
            (kVK_ANSI_LeftBracket, [.maskCommand, .maskShift]),
            (kVK_LeftArrow, [.maskSecondaryFn, .maskControl]),
            (kVK_ANSI_W, .maskCommand)
        ]
        for (item, shortcut) in zip(menu.items, expected) {
            let action = item.action!
            assert(action["type"] as? String == "keyboardShortcut")
            assert(action["keycode"] as? Int == shortcut.0)
            assert(action["flags"] as? UInt64 == shortcut.1.rawValue)
        }
    }

    static func customizationsSurviveAPropertyListRoundTrip() throws {
        var menu = RadialMenu()
        menu.items[0] = .preset(.missionControl)
        menu.items[4] = .preset(.none)
        menu.items[7] = .shortcut(keyCode: UInt16(kVK_ANSI_W), flags: CGEventFlags.maskCommand.rawValue,
                                  display: "⌘W", name: "Close tab")
        let data = try PropertyListSerialization.data(fromPropertyList: menu.effect, format: .xml, options: 0)
        let effect = try PropertyListSerialization.propertyList(from: data, format: nil) as! NSDictionary
        assert(effect["type"] as? String == "radialMenu")
        let restored = RadialMenu(effect: effect)
        assert(restored.items == menu.items)
        assert(restored.items[0].action?["variant"] as? Int == 32)
        assert(restored.items[4].action == nil)
        assert(restored.items[7].action == RadialMenu().items[7].action)
        assert(restored.items[7].title == "Close tab")
    }

    static func invalidEntriesCannotRunUnintendedActions() {
        let effect: NSDictionary = ["type": "radialMenu", "items": [
            ["preset": "unknown"], ["keycode": -1, "flags": 0, "display": "invalid"], ["type": "radialMenu"]
        ]]
        let menu = RadialMenu(effect: effect)
        assert(menu.items.count == 8)
        assert(menu.items.allSatisfy { $0.action == nil })
    }

    static func onlyAnUnassignedMiddleClickGetsAFallback() {
        let hold = [RadialMenu().effect]
        let mapping: NSDictionary = ["hold": hold]
        let middle = RadialBinding(mapping: mapping, button: 3, level: 1)!
        let click = middle.fallbackClick?.firstObject as? NSDictionary
        assert(click == ["type": "mouseButton", "button": 3, "nOfClicks": 1])
        let custom: NSDictionary = ["click": [["type": "smartZoom"]], "hold": hold]
        assert(RadialBinding(mapping: custom, button: 3, level: 1)!.fallbackClick == nil)
        assert(RadialBinding(mapping: mapping, button: 3, level: 2)!.fallbackClick == nil)
        assert(RadialBinding(mapping: mapping, button: 4, level: 1)!.fallbackClick == nil)
        assert(RadialBinding(mapping: ["hold": [["type": "smartZoom"]]], button: 3, level: 1) == nil)
        assert(RadialBinding(mapping: ["click": hold], button: 3, level: 1) == nil)
    }

    static func onlyTheOriginalButtonCanCommit() {
        let binding = RadialBinding(mapping: ["hold": [RadialMenu().effect]], button: 3, level: 1)!
        // Like Device.strangeDevice, these sources have no hardware identifier.
        let mouse = NSObject()
        let other = NSObject()
        let press = RadialPress(binding: binding, device: mouse)
        press.gesture.move(dx: -50, dy: -50)
        assert(press.release(device: other, button: 3) == nil)
        assert(press.release(device: mouse, button: 4) == nil)
        assert(press.release(device: mouse, button: 3) == .perform(7))
        assert(press.release(device: mouse, button: 3) == nil)
        let lost = RadialPress(binding: binding, device: mouse)
        lost.gesture.move(dx: -50, dy: -50)
        lost.cancel()
        assert(lost.release(device: mouse, button: 3) == nil)
    }

    static func wheelStaysOnTheDisplayWhereThePressBegan() {
        let left = CGRect(x: -1440, y: -160, width: 1440, height: 900)
        let size = RadialWheelView.diameter
        let middle = RadialMenuOverlay.frame(at: CGPoint(x: -300, y: 300), in: left)
        assert(middle.midX == -300 && middle.midY == 300)
        let corner = RadialMenuOverlay.frame(at: CGPoint(x: -1, y: -160), in: left)
        assert(corner.width == size && corner.height == size)
        assert(left.contains(corner))
    }

    static func previewMatchesMouseDirections() {
        let center = RadialWheelView.diameter / 2
        assert(RadialWheelView.hit(at: .init(x: center, y: center)) == nil)
        assert(RadialWheelView.hit(at: .zero) == nil)
        for i in 0..<8 {
            let angle = CGFloat(i) * .pi / 4
            let p = CGPoint(x: center + 104 * sin(angle), y: center + 104 * cos(angle))
            assert(RadialWheelView.hit(at: p) == i)
            var gesture = RadialGesture()
            gesture.move(dx: p.x - center, dy: center - p.y)
            assert(gesture.selection == i)
        }
    }

    static func recordedKeysKeepTheirLabelsAndFlags() throws {
        var menu = RadialMenu()
        menu.items[0] = RadialItem.systemKey(type: 16, flags: 0, display: "Play", name: "").named("Play / Pause")
        menu.items[1] = RadialItem.shortcut(keyCode: 0, flags: CGEventFlags.maskCommand.rawValue,
                                            display: "⌘A", name: "").named("Select All")
        let data = try PropertyListSerialization.data(fromPropertyList: menu.effect, format: .binary, options: 0)
        let restored = RadialMenu(effect: try PropertyListSerialization.propertyList(from: data, format: nil) as! NSDictionary)
        assert(restored.items == menu.items)
        assert(restored.items[0].action == ["type": "systemDefinedEvent", "flags": 0, "systemDefinedEventType": 16])
        assert(restored.items[0].title == "Play / Pause")
        assert(restored.items[1].action == ["type": "keyboardShortcut", "flags": 1048576, "keycode": 0])
        assert(restored.items[1].customName == "Select All")
    }

    static func oldBuildsOnlySeeOrdinaryMappings() throws {
        let back = row(4, effect: ["type": "navigationSwipe", "variant": "back"])
        let forward = row(5, effect: ["type": "navigationSwipe", "variant": "forward"])
        let ordinary: NSDictionary = ["Remaps": [back, forward], "Constants": ["configVersion": 24]]
        assert(RadialMenuConfig.forStorage(ordinary) === ordinary)

        let combined = ordinary.mutableCopy() as! NSMutableDictionary
        let middle = row(3, effect: RadialMenu().effect)
        let extra = row(6, effect: RadialMenu().effect)
        combined["Remaps"] = [middle, back, forward, extra]
        let stored = RadialMenuConfig.forStorage(combined)
        assert(stored["Remaps"] as? NSArray == [back, forward])
        assert(stored["Constants"] as? NSDictionary == ordinary["Constants"] as? NSDictionary)
        assert(combined["Remaps"] as? NSArray == [middle, back, forward, extra])

        let data = try PropertyListSerialization.data(fromPropertyList: stored, format: .xml, options: 0)
        let loaded = try PropertyListSerialization.propertyList(from: data, options: .mutableContainersAndLeaves,
                                                               format: nil) as! NSMutableDictionary
        RadialMenuConfig.restoreMappings(in: loaded)
        assert(loaded == combined)
        let rows = loaded["Remaps"] as! NSMutableArray
        assert(rows[0] is NSMutableDictionary && rows[1] is NSMutableDictionary)
        rows.removeObject(at: 3)
        rows.removeObject(at: 0)
        assert(RadialMenuConfig.forStorage(loaded) == ordinary)
    }

    static func editsInAnOlderBuildTakePriority() {
        let middle = row(3, effect: RadialMenu().effect)
        let stored = RadialMenuConfig.forStorage(["Remaps": [middle]]).mutableCopy() as! NSMutableDictionary
        let replacement = row(3, effect: ["type": "smartZoom"])
        stored["Remaps"] = [replacement]
        RadialMenuConfig.restoreMappings(in: stored)
        assert(stored == ["Remaps": [replacement]])
    }

    static func everyPresetResolvesToAnExistingAction() {
        for preset in RadialPreset.allCases {
            let item = RadialItem.preset(preset)
            if preset == .none || !preset.isAvailable { assert(item.action == nil) }
            else {
                let type = item.action?["type"] as? String
                assert(type == "keyboardShortcut" || type == "symbolicHotkey")
            }
        }
    }

    static func aSecondPointerCannotChangeTheSelection() {
        let binding = RadialBinding(mapping: ["hold": [RadialMenu().effect]], button: 3, level: 1)!
        let mouse = NSObject()
        let press = RadialPress(binding: binding, device: mouse, senderID: 18)
        assert(press.move(dx: 40, dy: 0, senderID: 18))
        assert(!press.move(dx: -100, dy: 0, senderID: 19))
        assert(press.release(device: mouse, button: 3) == .perform(2))
        assert(!press.move(dx: 40, dy: 0, senderID: 18))
        // Logitech HID++ button presses do not carry CGEvent sender information.
        let direct = RadialPress(binding: binding, device: mouse)
        assert(direct.move(dx: 40, dy: 0, senderID: 18))
        assert(direct.release(device: mouse, button: 3) == .perform(2))
    }

    static func olderSystemsHaveUsableDefaults() {
        let menu = RadialMenu(windowTiling: false)
        assert(menu.items[0] == .preset(.missionControl))
        assert(menu.items[2] == .preset(.rightSpace))
        assert(menu.items[6] == .preset(.leftSpace))
        assert(menu.items[7] == .preset(.closeTab))
        assert(menu.items.allSatisfy { $0.action != nil })
    }

    private static func row(_ button: Int, effect: NSDictionary) -> NSDictionary {
        ["trigger": ["button": button, "duration": "hold", "level": 1], "modifiers": [:], "effect": effect]
    }
}
